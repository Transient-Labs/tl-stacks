// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {IRoyaltyLookup} from "./IRoyaltyLookup.sol";
import {IERC2981} from "@openzeppelin-contracts-5.6.1/interfaces/IERC2981.sol";

/// @title RoyaltyLookup.sol
/// @notice Contract to enable TLAuctionHouse to determine royalties to payout on secondary sales
/// @dev Reads the NFT's own ERC-2981 `royaltyInfo` and nothing else. There is no external royalty engine or
///      registry in the path, so the only code consulted is the NFT contract itself. A different royalty source can
///      be introduced later by deploying another `IRoyaltyLookup` and pointing the auction house at it.
/// @author Transient Labs, Inc.
/// @custom:version 2.8.0
contract RoyaltyLookup is IRoyaltyLookup {
    /////////////////////////////////////////////////////////////////////
    // CONSTANTS
    /////////////////////////////////////////////////////////////////////

    string public constant VERSION = "2.8.0";

    /////////////////////////////////////////////////////////////////////
    // LOOKUP FUNCTION
    /////////////////////////////////////////////////////////////////////

    /// @inheritdoc IRoyaltyLookup
    function getRoyalty(address nftAddress, uint256 tokenId, uint256 value)
        external
        view
        returns (address payable[] memory recipients, uint256[] memory amounts)
    {
        return _getERC2981RoyaltyInfo(nftAddress, tokenId, value);
    }

    /// @inheritdoc IRoyaltyLookup
    function getRoyaltyView(address nftAddress, uint256 tokenId, uint256 value)
        external
        view
        returns (address payable[] memory recipients, uint256[] memory amounts)
    {
        return _getERC2981RoyaltyInfo(nftAddress, tokenId, value);
    }

    /////////////////////////////////////////////////////////////////////
    // INTERNAL HELPERS
    /////////////////////////////////////////////////////////////////////

    /// @notice Internal function to get royalty info based on ERC-2981 specification
    /// @dev A reverting NFT yields empty arrays. A successful call with malformed return data reverts this lookup
    ///      while decoding; `TLAuctionHouse` calls this contract inside `try/catch`, so that sale pays no royalty.
    ///      This contract does not guard against being starved of gas: `TLAuctionHouse` checks up front that at
    ///      least `minRoyaltyLookupGas` can be forwarded and then calls this contract with all remaining gas
    ///      (HEX-001). A failure here returns no royalty instead of reverting.
    function _getERC2981RoyaltyInfo(address nftAddress, uint256 tokenId, uint256 value)
        internal
        view
        returns (address payable[] memory recipients, uint256[] memory amounts)
    {
        // make sure nft address is not an EOA
        if (nftAddress.code.length == 0) return (recipients, amounts);

        try IERC2981(nftAddress).royaltyInfo(tokenId, value) returns (address r, uint256 a) {
            recipients = new address payable[](1);
            amounts = new uint256[](1);
            recipients[0] = payable(r);
            amounts[0] = a;
        } catch {}
    }
}
