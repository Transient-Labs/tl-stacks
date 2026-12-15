// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import "forge-std-1.9.4/Test.sol";
import {TLAuctionHouse} from "src/TLAuctionHouse.sol";
import {RoyaltyLookup} from "src/helpers/RoyaltyLookup.sol";
import {IRoyaltyLookup} from "src/helpers/IRoyaltyLookup.sol";
import {TLStacks721} from "src/TLStacks721.sol";
import {TLStacks1155} from "src/TLStacks1155.sol";
import {ListingType, Listing, ListingConfig} from "src/utils/TLAuctionHouseUtils.sol";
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

/// @dev an NFT whose ERC-2981 answer costs a fixed amount of gas, or reverts outright when burn is uint256 max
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
        _burnGas(burn);
        return (payee, value / 10);
    }
}

contract RoyaltyStarvationTest is Test {
    TLAuctionHouse ah;
    RoyaltyNft nft;
    address seller = address(0x5E11E7);
    address payout = address(0xFA70);
    address bidder = address(0xB1D);
    address payable artist = payable(address(0xA7));

    uint256 constant BURN = 20_000_000; // successful lookup cost
    uint256 constant STARVED_GAS = 15_000_000; // forwards < BURN, yet leaves ~1/64 (~230k) to finish the sale
    uint256 constant PRICE = 10 ether;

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

    /// @dev HEX-001: a settler can no longer starve the lookup into a zero-royalty settlement
    function test_starvedLookup_settleReverts() public {
        _nft(0);
        ah.setRoyaltyLookup(address(new GasHungryLookup(artist, BURN)));
        _endedAuction();

        vm.expectRevert(TLAuctionHouse.InsufficientGasForRoyalty.selector);
        ah.settleAuction{gas: STARVED_GAS}(address(nft), 1);

        // with enough gas the same sale settles and pays the royalty
        ah.settleAuction{gas: 40_000_000}(address(nft), 1);
        assertEq(artist.balance, 1 + PRICE / 10, "royalty not paid");
        assertEq(nft.ownerOf(1), bidder);
    }

    function test_starvedLookup_buyNowReverts() public {
        _nft(0);
        ah.setRoyaltyLookup(address(new GasHungryLookup(artist, BURN)));
        vm.prank(seller);
        ah.list(_cfg(ListingType.BUY_NOW));
        uint256 lid = ah.getListing(address(nft), 1).id;

        vm.prank(bidder);
        vm.expectRevert(TLAuctionHouse.InsufficientGasForRoyalty.selector);
        ah.buyNow{value: PRICE, gas: STARVED_GAS}(address(nft), 1, bidder, address(0), PRICE, lid);

        vm.prank(bidder);
        ah.buyNow{value: PRICE, gas: 40_000_000}(address(nft), 1, bidder, address(0), PRICE, lid);
        assertEq(artist.balance, 1 + PRICE / 10, "royalty not paid");
    }

    /// @dev a starved ERC-2981 call inside RoyaltyLookup is reported by RoyaltyLookup and bubbled by the auction
    ///      house, even though the auction house itself still has more than 1/63 of its gas left
    function test_starvedInnerErc2981_bubbles() public {
        _nft(BURN);
        ah.setRoyaltyLookup(address(new RoyaltyLookup(address(this)))); // no engine: direct ERC-2981
        _endedAuction();

        vm.expectRevert(TLAuctionHouse.InsufficientGasForRoyalty.selector);
        ah.settleAuction{gas: STARVED_GAS}(address(nft), 1);

        ah.settleAuction{gas: 40_000_000}(address(nft), 1);
        assertEq(artist.balance, 1 + PRICE / 10, "royalty not paid");
    }

    /// @dev a genuinely broken lookup still falls through to "no royalty" when gas is ample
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
        ah.setRoyaltyLookup(address(new RoyaltyLookup(address(this))));
        _endedAuction();
        ah.settleAuction(address(nft), 1);
        assertEq(artist.balance, 1, "no royalty expected");
        assertEq(payout.balance, 1 + PRICE);
    }

    /// @dev RoyaltyLookup reports starvation directly too
    function test_royaltyLookup_starvedReverts() public {
        _nft(BURN);
        RoyaltyLookup rl = new RoyaltyLookup(address(this));
        vm.expectRevert(RoyaltyLookup.InsufficientGasForRoyalty.selector);
        rl.getRoyalty{gas: STARVED_GAS}(address(nft), 1, PRICE);
        (address payable[] memory r, uint256[] memory a) = rl.getRoyalty{gas: 40_000_000}(address(nft), 1, PRICE);
        assertEq(r[0], artist);
        assertEq(a[0], PRICE / 10);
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
