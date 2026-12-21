// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

/// @title IRoyaltyLookup.sol
/// @notice Interface for royalty lookup helper contracts that help the TLAuctionHouse determine the royalty to pay
/// @author Transient Labs, Inc.
interface IRoyaltyLookup {
    /// @notice Function to look up the royalty recipients and amounts for a sale of a given token
    /// @dev Called by `TLAuctionHouse` during settlement
    function getRoyalty(address nftAddress, uint256 tokenId, uint256 value)
        external
        returns (address payable[] memory recipients, uint256[] memory amounts);

    /// @notice Function to look up royalties for a given token in a read-only context
    /// @dev Integrations previewing an auction-house payout should call `TLAuctionHouse.getRoyalty`, which applies
    ///      the same filtering and caps as settlement
    function getRoyaltyView(address nftAddress, uint256 tokenId, uint256 value)
        external
        view
        returns (address payable[] memory recipients, uint256[] memory amounts);
}
