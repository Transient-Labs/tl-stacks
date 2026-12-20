// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import "forge-std-1.9.4/Test.sol";
import {TLAuctionHouse} from "src/TLAuctionHouse.sol";
import {RoyaltyLookup} from "src/helpers/RoyaltyLookup.sol";
import {IRoyaltyLookup} from "src/helpers/IRoyaltyLookup.sol";
import {TLStacks721} from "src/TLStacks721.sol";
import {TLStacks1155} from "src/TLStacks1155.sol";
import {ListingType, Listing, ListingConfig, ITLAuctionHouseEvents} from "src/utils/TLAuctionHouseUtils.sol";
import {Ownable} from "@openzeppelin-contracts-5.6.1/access/Ownable.sol";
import {DropType, DropErrors} from "src/utils/CommonUtils.sol";
import {Drop as Drop721} from "src/utils/TLStacks721Utils.sol";
import {Drop as Drop1155} from "src/utils/TLStacks1155Utils.sol";
import {ERC721} from "@openzeppelin-contracts-5.6.1/token/ERC721/ERC721.sol";
import {ERC721TL} from "tl-creator-contracts-4.1.1/erc-721/ERC721TL.sol";
import {ERC1155TL} from "tl-creator-contracts-4.1.1/erc-1155/ERC1155TL.sol";

/// @dev burns a fixed amount of gas, so a caller that forwards too little makes it run out
abstract contract GasBurner {
    function _burnGas(uint256 amount) internal view {
        uint256 start = gasleft();
        while (start - gasleft() < amount) {}
    }
}

/// @dev a royalty lookup whose successful answer costs BURN gas
contract GasHungryLookup is IRoyaltyLookup, GasBurner {
    address payable public immutable payee;
    uint256 public immutable burn;

    constructor(address payable payee_, uint256 burn_) {
        payee = payee_;
        burn = burn_;
    }

    function _quote(uint256 value) internal view returns (address payable[] memory r, uint256[] memory a) {
        _burnGas(burn);
        r = new address payable[](1);
        a = new uint256[](1);
        r[0] = payee;
        a[0] = value / 10;
    }

    function getRoyalty(address, uint256, uint256 value)
        external
        view
        returns (address payable[] memory, uint256[] memory)
    {
        return _quote(value);
    }

    function getRoyaltyView(address, uint256, uint256 value)
        external
        view
        returns (address payable[] memory, uint256[] memory)
    {
        return _quote(value);
    }
}

/// @dev a royalty lookup that is simply broken
contract RevertingLookup is IRoyaltyLookup {
    function getRoyalty(address, uint256, uint256) external pure returns (address payable[] memory, uint256[] memory) {
        revert("broken");
    }

    function getRoyaltyView(address, uint256, uint256)
        external
        pure
        returns (address payable[] memory, uint256[] memory)
    {
        revert("broken");
    }
}

/// @dev an NFT whose ERC-2981 answer costs a fixed amount of gas, reverts outright when burn is uint256 max, or
///      hits INVALID (burns all forwarded gas) when burn is uint256 max - 1

contract RoyaltyNft is ERC721, GasBurner {
    address public immutable payee;
    uint256 public immutable burn;

    constructor(address payee_, uint256 burn_) ERC721("R", "R") {
        payee = payee_;
        burn = burn_;
    }

    function mint(address to, uint256 id) external {
        _mint(to, id);
    }

    function royaltyInfo(uint256, uint256 value) external view returns (address, uint256) {
        if (burn == type(uint256).max) revert("no royalty for you");
        if (burn == type(uint256).max - 1) {
            assembly {
                invalid()
            }
        }
        _burnGas(burn);
        return (payee, value / 10);
    }
}

/// @dev an NFT whose royaltyInfo falls into a fallback that writes state: halts under STATICCALL and burns all gas
contract StateWritingFallbackNft is ERC721 {
    uint256 public hits;

    constructor() ERC721("S", "S") {}

    function mint(address to, uint256 id) external {
        _mint(to, id);
    }

    fallback() external {
        hits++;
    }
}

contract RoyaltyStarvationTest is Test {
    TLAuctionHouse ah;
    RoyaltyNft nft;
    address seller = address(0x5E11E7);
    address payout = address(0xFA70);
    address bidder = address(0xB1D);
    address payable artist = payable(address(0xA7));

    uint256 constant BURN = 20_000_000; // successful lookup cost, far above the default floor
    uint256 constant PRICE = 10 ether;
    address constant CREATE2_DEPLOYER = 0x4e59b44847b379578588920cA78FbF26c0B4956C;

    function setUp() public {
        ah = new TLAuctionHouse(address(this), address(0)); // no creator lookup, so every sale is secondary
        vm.deal(bidder, 100 ether);
        vm.deal(payout, 1);
        vm.deal(artist, 1);
    }

    function _nft(uint256 royaltyBurn) internal {
        nft = new RoyaltyNft(artist, royaltyBurn);
        nft.mint(seller, 1);
        vm.prank(seller);
        nft.setApprovalForAll(address(ah), true);
    }

    function _cfg(ListingType t) internal view returns (ListingConfig memory) {
        return ListingConfig({
            nftAddress: address(nft),
            tokenId: 1,
            type_: t,
            payoutReceiver: payout,
            currencyAddress: address(0),
            openTime: 0,
            reservePrice: t == ListingType.BUY_NOW ? 0 : PRICE,
            auctionDuration: t == ListingType.BUY_NOW ? 0 : 1 days,
            buyNowPrice: t == ListingType.BUY_NOW ? PRICE : 0,
            recipient: address(0)
        });
    }

    function _endedAuction() internal {
        vm.prank(seller);
        ah.list(_cfg(ListingType.RESERVE_AUCTION));
        uint256 lid = ah.getListing(address(nft), 1).id;
        vm.prank(bidder);
        ah.bid{value: PRICE}(address(nft), 1, address(0), PRICE, lid);
        vm.warp(block.timestamp + 2 days);
    }

    /// @dev royalty paid now or credited for a later claim; either way it was not skipped
    function _royaltyOwed() internal view returns (uint256) {
        return artist.balance - 1 + ah.claimableFunds(artist, address(0));
    }

    /// @dev HEX-001 sweep: across the gas amount where the upfront check starts passing, every settleAuction attempt
    ///      either reverts or pays the royalty; none settles without it
    function test_settle_gasSweepNeverSkipsRoyalty() public {
        _nft(20_000);
        ah.setRoyaltyLookup(address(new RoyaltyLookup()));
        _endedAuction();

        uint256 snap = vm.snapshotState();
        uint256 settled;
        uint256 reverted;
        for (uint256 g = 60_000; g <= 700_000; g += 2_000) {
            vm.revertToState(snap);
            (bool ok,) = address(ah).call{gas: g}(abi.encodeCall(TLAuctionHouse.settleAuction, (address(nft), 1)));
            if (ok) {
                ++settled;
                assertEq(_royaltyOwed(), PRICE / 10, "settled without the royalty");
            } else {
                ++reverted;
            }
        }
        assertGt(settled, 0, "sweep never reached a settling gas amount");
        assertGt(reverted, 0, "sweep never reached a reverting gas amount");
    }

    function test_buyNow_gasSweepNeverSkipsRoyalty() public {
        _nft(20_000);
        ah.setRoyaltyLookup(address(new RoyaltyLookup()));
        vm.prank(seller);
        ah.list(_cfg(ListingType.BUY_NOW));
        uint256 lid = ah.getListing(address(nft), 1).id;
        bytes memory data = abi.encodeCall(TLAuctionHouse.buyNow, (address(nft), 1, bidder, address(0), PRICE, lid));

        uint256 snap = vm.snapshotState();
        uint256 bought;
        uint256 reverted;
        for (uint256 g = 60_000; g <= 700_000; g += 2_000) {
            vm.revertToState(snap);
            vm.prank(bidder);
            (bool ok,) = address(ah).call{value: PRICE, gas: g}(data);
            if (ok) {
                ++bought;
                assertEq(_royaltyOwed(), PRICE / 10, "bought without the royalty");
            } else {
                ++reverted;
            }
        }
        assertGt(bought, 0, "sweep never reached a succeeding gas amount");
        assertGt(reverted, 0, "sweep never reached a reverting gas amount");
    }

    /// @dev the floor forwards all remaining gas: a lookup that succeeds only after burning far more than the
    ///      200k floor is still paid, so the floor is not a cap
    function test_lookupCostAboveFloor_stillPaid() public {
        _nft(0);
        ah.setRoyaltyLookup(address(new GasHungryLookup(artist, 1_000_000)));
        _endedAuction();
        ah.settleAuction(address(nft), 1);
        assertEq(_royaltyOwed(), PRICE / 10, "expensive but successful lookup not paid");
    }

    function test_erc2981CostAboveFloor_stillPaid() public {
        _nft(1_000_000);
        ah.setRoyaltyLookup(address(new RoyaltyLookup()));
        _endedAuction();
        ah.settleAuction(address(nft), 1);
        assertEq(_royaltyOwed(), PRICE / 10, "expensive but successful ERC-2981 not paid");
    }

    /// @dev Accepted trade-off of the floor: a lookup that needs more than the floor can still be starved by a
    ///      caller that supplies more than the floor but less than the lookup needs; the sale is then best-effort
    function test_starvedLookupAboveFloor_settlesWithoutRoyalty() public {
        _nft(0);
        ah.setRoyaltyLookup(address(new GasHungryLookup(artist, BURN)));
        _endedAuction();
        ah.settleAuction{gas: 15_000_000}(address(nft), 1);
        assertEq(_royaltyOwed(), 0);
        assertEq(nft.ownerOf(1), bidder);
    }

    /// @dev with the floor disabled (0) the upfront check is off, so the same starved call is best-effort
    function test_floorDisabled_starvedLookupSettlesWithoutRoyalty() public {
        _nft(0);
        ah.setRoyaltyLookup(address(new GasHungryLookup(artist, BURN)));
        ah.setMinRoyaltyLookupGas(0);
        _endedAuction();
        ah.settleAuction{gas: 15_000_000}(address(nft), 1);
        assertEq(_royaltyOwed(), 0);
        assertEq(nft.ownerOf(1), bidder);
    }

    /// @dev a starved ERC-2981 call inside RoyaltyLookup is best-effort too: the upfront check rejects callers
    ///      that cannot forward the floor, and above it a starved inner call is caught as no royalty
    function test_starvedInnerErc2981_doesNotBrick() public {
        _nft(BURN);
        ah.setRoyaltyLookup(address(new RoyaltyLookup()));
        _endedAuction();
        vm.expectRevert();
        ah.settleAuction{gas: 150_000}(address(nft), 1);
        ah.settleAuction{gas: 40_000_000}(address(nft), 1);
        assertEq(_royaltyOwed(), PRICE / 10, "royalty not paid");
    }

    /// @dev regression: lookups that fail by burning all their gas (INVALID, a state write under STATICCALL, the
    ///      CREATE2 deployer) settle with no royalty instead of reverting every sale
    function test_allGasErc2981Failure_invalidOpcode_settles() public {
        _nft(type(uint256).max - 1);
        ah.setRoyaltyLookup(address(new RoyaltyLookup()));
        _endedAuction();
        ah.settleAuction(address(nft), 1);
        assertEq(_royaltyOwed(), 0);
        assertEq(nft.ownerOf(1), bidder);
        (address payable[] memory r,) = ah.getRoyalty(address(nft), 1, PRICE);
        assertEq(r.length, 0);
    }

    function test_allGasErc2981Failure_stateWritingFallback_settles() public {
        StateWritingFallbackNft bad = new StateWritingFallbackNft();
        bad.mint(seller, 1);
        vm.prank(seller);
        bad.setApprovalForAll(address(ah), true);
        nft = RoyaltyNft(address(bad));
        ah.setRoyaltyLookup(address(new RoyaltyLookup()));
        _endedAuction();
        ah.settleAuction(address(nft), 1);
        assertEq(bad.ownerOf(1), bidder);
        (address payable[] memory r,) = ah.getRoyalty(address(bad), 1, PRICE);
        assertEq(r.length, 0);
    }

    function test_allGasErc2981Failure_create2Deployer_previewReturnsNoRoyalty() public {
        if (CREATE2_DEPLOYER.code.length == 0) return;
        ah.setRoyaltyLookup(address(new RoyaltyLookup()));
        (address payable[] memory r, uint256[] memory a) = ah.getRoyalty{gas: 5_000_000}(CREATE2_DEPLOYER, 1, PRICE);
        assertEq(r.length, 0);
        assertEq(a.length, 0);
    }

    /// @dev a genuinely broken lookup still falls through to "no royalty"
    function test_revertingLookup_fallsThrough() public {
        _nft(0);
        ah.setRoyaltyLookup(address(new RevertingLookup()));
        _endedAuction();
        ah.settleAuction(address(nft), 1);
        assertEq(artist.balance, 1, "no royalty expected");
        assertEq(payout.balance, 1 + PRICE, "seller gets everything (no protocol fee set)");
        assertEq(nft.ownerOf(1), bidder);
    }

    /// @dev a reverting ERC-2981 implementation behind RoyaltyLookup also still falls through
    function test_revertingErc2981_fallsThrough() public {
        _nft(type(uint256).max);
        ah.setRoyaltyLookup(address(new RoyaltyLookup()));
        _endedAuction();
        ah.settleAuction(address(nft), 1);
        assertEq(artist.balance, 1, "no royalty expected");
        assertEq(payout.balance, 1 + PRICE);
    }

    /// @dev the preview applies the same upfront check as settlement
    function test_getRoyalty_belowFloor_reverts() public {
        _nft(0);
        ah.setRoyaltyLookup(address(new RoyaltyLookup()));
        vm.expectRevert(TLAuctionHouse.InsufficientGasForRoyalty.selector);
        ah.getRoyalty{gas: 150_000}(address(nft), 1, PRICE);
        (address payable[] memory r, uint256[] memory a) = ah.getRoyalty{gas: 2_000_000}(address(nft), 1, PRICE);
        assertEq(r[0], artist);
        assertEq(a[0], PRICE / 10);
    }

    function test_setMinRoyaltyLookupGas() public {
        assertEq(ah.minRoyaltyLookupGas(), 200_000);

        vm.expectEmit(address(ah));
        emit ITLAuctionHouseEvents.MinRoyaltyLookupGasUpdated(200_000, 250_000);
        ah.setMinRoyaltyLookupGas(250_000);
        assertEq(ah.minRoyaltyLookupGas(), 250_000);

        // 0 is allowed and disables the check
        ah.setMinRoyaltyLookupGas(0);
        assertEq(ah.minRoyaltyLookupGas(), 0);
        _nft(0);
        ah.setRoyaltyLookup(address(new RoyaltyLookup()));
        (address payable[] memory r,) = ah.getRoyalty{gas: 150_000}(address(nft), 1, PRICE);
        assertEq(r.length, 1);

        address hacker = address(0xBAD);
        vm.prank(hacker);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, hacker));
        ah.setMinRoyaltyLookupGas(1);
    }
}

/// @dev storage packing: values round-trip through the unpacked getters and oversized inputs revert, never truncate
contract PackingBoundsTest is Test {
    TLAuctionHouse ah;
    ERC721TL nft;
    address seller = address(0x5E11E7);
    address bidder = address(0xB1D);

    function setUp() public {
        ah = new TLAuctionHouse(address(this), address(0));
        address[] memory empty = new address[](0);
        nft = new ERC721TL(false);
        nft.initialize("x", "x", seller, 1000, seller, empty, false, address(0), 0, address(0));
        vm.startPrank(seller);
        nft.mint(seller, "u1");
        nft.mint(seller, "u2");
        nft.setApprovalForAll(address(ah), true);
        vm.stopPrank();
        vm.deal(bidder, 100 ether);
    }

    function _cfg(ListingType t, uint256 tokenId) internal view returns (ListingConfig memory c) {
        c = ListingConfig({
            nftAddress: address(nft),
            tokenId: tokenId,
            type_: t,
            payoutReceiver: seller,
            currencyAddress: address(0),
            openTime: 0,
            reservePrice: 1 ether,
            auctionDuration: 1 days,
            buyNowPrice: 2 ether,
            recipient: address(0)
        });
    }

    function test_listing_maxValuesRoundTrip() public {
        ListingConfig memory c = _cfg(ListingType.RESERVE_AUCTION_PLUS_BUY_NOW, 1);
        c.openTime = type(uint40).max;
        c.reservePrice = type(uint128).max - 1;
        c.buyNowPrice = type(uint128).max;
        c.auctionDuration = ah.MAX_AUCTION_DURATION();
        vm.prank(seller);
        ah.list(c);
        Listing memory l = ah.getListing(address(nft), 1);
        assertEq(l.openTime, type(uint40).max);
        assertEq(l.reservePrice, type(uint128).max - 1);
        assertEq(l.buyNowPrice, type(uint128).max);
        assertEq(l.duration, ah.MAX_AUCTION_DURATION());
        assertEq(l.seller, seller);
        assertEq(l.payoutReceiver, seller);
        assertEq(l.id, 1);
    }

    function test_listing_oversizedValuesRevert() public {
        ListingConfig memory c = _cfg(ListingType.RESERVE_AUCTION, 1);
        c.openTime = uint256(type(uint40).max) + 1;
        vm.prank(seller);
        vm.expectRevert(TLAuctionHouse.TimestampTooLarge.selector);
        ah.list(c);

        c = _cfg(ListingType.RESERVE_AUCTION, 1);
        c.reservePrice = uint256(type(uint128).max) + 1;
        vm.prank(seller);
        vm.expectRevert(TLAuctionHouse.AmountTooLarge.selector);
        ah.list(c);

        c = _cfg(ListingType.BUY_NOW, 1);
        c.buyNowPrice = uint256(type(uint128).max) + 1;
        vm.prank(seller);
        vm.expectRevert(TLAuctionHouse.AmountTooLarge.selector);
        ah.list(c);
    }

    function test_privateSale_recipientRoundTrip() public {
        ListingConfig memory c = _cfg(ListingType.PRIVATE_SALE, 1);
        c.recipient = bidder;
        vm.prank(seller);
        ah.list(c);
        Listing memory l = ah.getListing(address(nft), 1);
        assertEq(l.recipient, bidder, "recipient");
        assertEq(l.highestBidder, address(0), "private sales never have a bidder");
        assertEq(uint8(l.type_), uint8(ListingType.PRIVATE_SALE));
    }

    function test_auction_bidderAndRecipientRoundTrip() public {
        vm.prank(seller);
        ah.list(_cfg(ListingType.RESERVE_AUCTION, 1));
        Listing memory l = ah.getListing(address(nft), 1);
        assertEq(l.recipient, address(0));
        assertEq(l.highestBidder, address(0));
        vm.prank(bidder);
        ah.bid{value: 1 ether}(address(nft), 1, address(0), 1 ether, l.id);
        l = ah.getListing(address(nft), 1);
        assertEq(l.recipient, bidder);
        assertEq(l.highestBidder, bidder);
        assertEq(l.highestBid, 1 ether);
        assertEq(l.startTime, block.timestamp);
    }

    function test_topUp_overflowReverts() public {
        ListingConfig memory c = _cfg(ListingType.RESERVE_AUCTION, 1);
        c.reservePrice = type(uint128).max;
        vm.prank(seller);
        ah.list(c);
        uint256 lid = ah.getListing(address(nft), 1).id;
        vm.deal(bidder, type(uint256).max);
        vm.prank(bidder);
        ah.bid{value: type(uint128).max}(address(nft), 1, address(0), type(uint128).max, lid);
        vm.prank(bidder);
        vm.expectRevert(TLAuctionHouse.AmountTooLarge.selector);
        ah.topUpBid{value: 1}(address(nft), 1, 1, lid);
    }
}

contract DropPackingBoundsTest is Test {
    TLStacks721 s721;
    TLStacks1155 s1155;
    ERC721TL nft;
    ERC1155TL nft1155;
    address admin = address(0xAD);

    function setUp() public {
        s721 = new TLStacks721(address(this), address(0), address(0x7F), 0, 0, 0);
        s1155 = new TLStacks1155(address(this), address(0), address(0x7F), 0, 0, 0);
        address[] memory empty = new address[](0);
        address[] memory m = new address[](2);
        m[0] = address(s721);
        m[1] = address(s1155);
        nft = new ERC721TL(false);
        nft.initialize("x", "x", admin, 1000, admin, empty, false, address(0), 0, address(0));
        nft1155 = new ERC1155TL(false);
        nft1155.initialize("x", "x", admin, 1000, admin, empty, false, address(0), 0);
        vm.startPrank(admin);
        nft.setApprovedMintContracts(m, true);
        nft1155.setApprovedMintContracts(m, true);
        address[] memory to = new address[](1);
        to[0] = admin;
        uint256[] memory amt = new uint256[](1);
        amt[0] = 1;
        nft1155.createToken("uri", to, amt);
        vm.stopPrank();
    }

    function _d721() internal view returns (Drop721 memory) {
        return Drop721({
            dropType: DropType.REGULAR,
            payoutReceiver: admin,
            initialSupply: type(uint64).max,
            supply: type(uint64).max,
            allowance: type(uint256).max, // "unlimited" allowance still round-trips exactly
            currencyAddress: address(0),
            startTime: block.timestamp,
            presaleDuration: 1 days,
            presaleCost: type(uint128).max,
            presaleMerkleRoot: keccak256("root"),
            publicDuration: type(uint64).max - block.timestamp - 1 days,
            publicCost: type(uint128).max - 1,
            decayRate: 0,
            baseUri: "ipfs://some-long-base-uri-that-spans-more-than-one-storage-slot"
        });
    }

    function _d1155() internal view returns (Drop1155 memory d) {
        Drop721 memory x = _d721();
        d = Drop1155({
            dropType: x.dropType,
            payoutReceiver: x.payoutReceiver,
            initialSupply: x.initialSupply,
            supply: x.supply,
            allowance: x.allowance,
            currencyAddress: x.currencyAddress,
            startTime: x.startTime,
            presaleDuration: x.presaleDuration,
            presaleCost: x.presaleCost,
            presaleMerkleRoot: x.presaleMerkleRoot,
            publicDuration: x.publicDuration,
            publicCost: x.publicCost,
            decayRate: x.decayRate
        });
    }

    function test_drop721_maxValuesRoundTrip() public {
        Drop721 memory d = _d721();
        vm.prank(admin);
        s721.configureDrop(address(nft), d);
        assertEq(abi.encode(s721.getDrop(address(nft))), abi.encode(d), "drop did not round-trip");
    }

    function test_drop1155_maxValuesRoundTrip() public {
        Drop1155 memory d = _d1155();
        vm.prank(admin);
        s1155.configureDrop(address(nft1155), 1, d);
        assertEq(abi.encode(s1155.getDrop(address(nft1155), 1)), abi.encode(d), "drop did not round-trip");
    }

    function test_drop721_oversizedValuesRevert() public {
        Drop721 memory d = _d721();
        d.initialSupply = uint256(type(uint64).max) + 1;
        d.supply = d.initialSupply;
        vm.prank(admin);
        vm.expectRevert(DropErrors.SupplyTooLarge.selector);
        s721.configureDrop(address(nft), d);

        d = _d721();
        d.publicCost = uint256(type(uint128).max) + 1;
        vm.prank(admin);
        vm.expectRevert(DropErrors.CostTooLarge.selector);
        s721.configureDrop(address(nft), d);

        d = _d721();
        vm.prank(admin);
        s721.configureDrop(address(nft), d);
        vm.prank(admin);
        vm.expectRevert(DropErrors.CostTooLarge.selector);
        s721.updateDropPrices(address(nft), address(0), uint256(type(uint128).max) + 1, 0);
    }

    function test_drop1155_oversizedValuesRevert() public {
        Drop1155 memory d = _d1155();
        d.initialSupply = uint256(type(uint64).max) + 1;
        d.supply = d.initialSupply;
        vm.prank(admin);
        vm.expectRevert(DropErrors.SupplyTooLarge.selector);
        s1155.configureDrop(address(nft1155), 1, d);

        d = _d1155();
        d.presaleCost = uint256(type(uint128).max) + 1;
        vm.prank(admin);
        vm.expectRevert(DropErrors.CostTooLarge.selector);
        s1155.configureDrop(address(nft1155), 1, d);
    }

    function test_drop721_closeClearsBaseUri() public {
        vm.prank(admin);
        s721.configureDrop(address(nft), _d721());
        vm.prank(admin);
        s721.closeDrop(address(nft));
        Drop721 memory empty;
        assertEq(abi.encode(s721.getDrop(address(nft))), abi.encode(empty), "closed drop not fully cleared");
    }
}
