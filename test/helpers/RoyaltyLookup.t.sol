// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import "forge-std-1.9.4/Test.sol";
import {RoyaltyLookup} from "src/helpers/RoyaltyLookup.sol";
import {ERC721TL, ERC2981TLUpgradeable} from "tl-creator-contracts-4.1.1/erc-721/ERC721TL.sol";
import {MalformedRoyaltyNFT} from "test/utils/AuditRecoveryMocks.sol";

/// @dev an NFT whose `royaltyInfo` falls into a fallback that writes state, which halts under STATICCALL and
///      burns all forwarded gas: a genuine failure that is indistinguishable from starvation by gas left alone
contract StateWritingFallbackNFT {
    uint256 public hits;

    fallback() external {
        hits++;
    }
}

/// @dev an NFT whose `royaltyInfo` hits the INVALID opcode, which also burns all forwarded gas
contract InvalidOpcodeNFT {
    function royaltyInfo(uint256, uint256) external pure returns (address, uint256) {
        assembly {
            invalid()
        }
    }
}

contract RoyaltyLookupTest is Test {
    RoyaltyLookup rl;
    ERC721TL nft;

    address badNft = makeAddr("badddd");

    function setUp() public {
        rl = new RoyaltyLookup();

        address[] memory empty = new address[](0);
        nft = new ERC721TL(false);
        nft.initialize("LFG Bro", "LFG", address(this), 1_000, address(this), empty, false, address(0), 0, address(0));
    }

    function test_getRoyalty_erc2981(address fakeNft, uint256 tokenId) public {
        vm.assume(fakeNft != address(nft) && fakeNft != badNft);

        address payable[] memory recipients;
        uint256[] memory amounts;

        // fake nft
        (recipients, amounts) = rl.getRoyalty(fakeNft, tokenId, 10_000);
        assertEq(recipients.length, 0);
        assertEq(amounts.length, 0);

        (recipients, amounts) = rl.getRoyaltyView(fakeNft, tokenId, 10_000);
        assertEq(recipients.length, 0);
        assertEq(amounts.length, 0);

        // bad nft
        vm.mockCallRevert(
            badNft, abi.encodeWithSelector(ERC2981TLUpgradeable.royaltyInfo.selector, tokenId, 10_000), "revert"
        );
        (recipients, amounts) = rl.getRoyalty(badNft, tokenId, 10_000);
        assertEq(recipients.length, 0);
        assertEq(amounts.length, 0);
        vm.clearMockedCalls();

        vm.mockCallRevert(
            badNft, abi.encodeWithSelector(ERC2981TLUpgradeable.royaltyInfo.selector, tokenId, 10_000), "revert"
        );
        (recipients, amounts) = rl.getRoyaltyView(badNft, tokenId, 10_000);
        assertEq(recipients.length, 0);
        assertEq(amounts.length, 0);
        vm.clearMockedCalls();

        // real nft
        (recipients, amounts) = rl.getRoyalty(address(nft), tokenId, 10_000);
        assertEq(recipients.length, 1);
        assertEq(amounts.length, 1);
        assertEq(recipients[0], address(this));
        assertEq(amounts[0], 1_000);

        (recipients, amounts) = rl.getRoyaltyView(address(nft), tokenId, 10_000);
        assertEq(recipients.length, 1);
        assertEq(amounts.length, 1);
        assertEq(recipients[0], address(this));
        assertEq(amounts[0], 1_000);
    }

    /// @dev Lookups that fail by burning all their gas return no royalty rather than reverting, however much gas
    ///      the caller had (the auction house, not this helper, checks the minimum gas up front)
    function test_allGasFailuresReturnNoRoyalty() public {
        address[3] memory tokens = [
            address(new StateWritingFallbackNFT()),
            address(new InvalidOpcodeNFT()),
            0x4e59b44847b379578588920cA78FbF26c0B4956C // the CREATE2 deployer: royaltyInfo calldata makes it CREATE2
        ];
        for (uint256 i; i < tokens.length; ++i) {
            if (tokens[i].code.length == 0) continue;
            // each failure burns all forwarded gas, so give every call its own budget
            (address payable[] memory r, uint256[] memory a) = rl.getRoyalty{gas: 1_000_000}(tokens[i], 1, 10_000);
            assertEq(r.length, 0);
            assertEq(a.length, 0);
            (r, a) = rl.getRoyaltyView{gas: 1_000_000}(tokens[i], 1, 10_000);
            assertEq(r.length, 0);
            assertEq(a.length, 0);
        }
    }

    /// @dev A malformed successful response can't be caught where it is decoded, so the lookup reverts;
    ///      `TLAuctionHouse` calls the helper inside `try/catch` and pays no royalty
    function test_malformedDirectResponsesRevertLookup() public {
        MalformedRoyaltyNFT token = new MalformedRoyaltyNFT();
        for (uint8 mode; mode < 3; ++mode) {
            token.setMode(mode);
            vm.expectRevert();
            rl.getRoyalty(address(token), 1, 10_000);
            vm.expectRevert();
            rl.getRoyaltyView(address(token), 1, 10_000);
        }
        token.setMode(3);
        (address payable[] memory r, uint256[] memory a) = rl.getRoyalty(address(token), 1, 10_000);
        assertEq(r[0], address(0xBEEF));
        assertEq(a[0], 1_000);
        (r, a) = rl.getRoyaltyView(address(token), 1, 10_000);
        assertEq(r[0], address(0xBEEF));
        assertEq(a[0], 1_000);
    }
}
