// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

enum ListingType {
    NOT_CONFIGURED,
    SCHEDULED_AUCTION,
    RESERVE_AUCTION,
    RESERVE_AUCTION_PLUS_BUY_NOW,
    BUY_NOW,
    PRIVATE_SALE
}

/// @dev The Listing struct contains general information about the sale on the auction house,
/// such as the type of sale, seller, currency, when the listing opens, and the pricing mechanics (based on type)
/// @dev `recipient` is the highest bidder for auctions and the designated nft recipient for private sales
struct Listing {
    ListingType type_;
    bool zeroProtocolFee;
    address seller;
    address payoutReceiver;
    address currencyAddress;
    uint256 openTime;
    uint256 reservePrice;
    uint256 buyNowPrice;
    uint256 startTime;
    uint256 duration;
    address recipient;
    address highestBidder;
    uint256 highestBid;
    uint256 id;
}

/// @dev Storage-only layout for a listing: 6 slots instead of 12. Never exposed externally; it is expanded back
///      to the unpacked `Listing` for every getter and event so the ABI is unchanged.
///      `buyer` holds the seller-chosen recipient for PRIVATE_SALE listings and the highest bidder (who is always
///      also the recipient) for every other listing type, so `recipient` and `highestBidder` share one slot.
struct PackedListing {
    // slot 0
    address seller;
    ListingType type_;
    bool zeroProtocolFee;
    uint40 openTime;
    uint40 duration;
    // slot 1
    address payoutReceiver;
    uint40 startTime;
    uint56 id;
    // slot 2
    address currencyAddress;
    // slot 3
    address buyer;
    // slot 4
    uint128 reservePrice;
    uint128 buyNowPrice;
    // slot 5
    uint128 highestBid;
}

/// @dev The ListingConfig struct contains the seller-provided parameters used to create or update a listing
/// @dev `recipient` is only used for private sales, where it is the address that will receive the nft
struct ListingConfig {
    address nftAddress;
    uint256 tokenId;
    ListingType type_;
    address payoutReceiver;
    address currencyAddress;
    uint256 openTime;
    uint256 reservePrice;
    uint256 auctionDuration;
    uint256 buyNowPrice;
    address recipient;
}

interface ITLAuctionHouseEvents {
    event PayoutGasLimitUpdated(uint256 previousGasLimit, uint256 newGasLimit);
    event MinRoyaltyLookupGasUpdated(uint256 previousMinGas, uint256 newMinGas);
    event ProtocolFeeUpdated(address indexed newProtocolFeeReceiver, uint256 indexed newProtocolFee);
    event ProtocolFeeRemoved(address indexed nftAddress, uint256 indexed tokenId);
    event CreatorLookupUpdated(address indexed prevCreatorLookup, address indexed newCreatorLookup);
    event RoyaltyLookupUpdated(address indexed prevRoyaltyLookup, address indexed newRoyaltyLookup);

    event ListingConfigured(
        address indexed sender, address indexed nftAddress, uint256 indexed tokenId, Listing listing
    );
    event ListingCanceled(address indexed sender, address indexed nftAddress, uint256 indexed tokenId, Listing listing);
    event ListingUpdated(address indexed sender, address indexed nftAddress, uint256 indexed tokenId, Listing listing);

    event AuctionBid(address indexed sender, address indexed nftAddress, uint256 indexed tokenId, Listing listing);
    event AuctionBidToppedUp(
        address indexed sender, address indexed nftAddress, uint256 indexed tokenId, uint256 amount, Listing listing
    );
    event AuctionSettled(address indexed sender, address indexed nftAddress, uint256 indexed tokenId, Listing listing);

    event BuyNowFulfilled(
        address indexed sender, address indexed nftAddress, uint256 indexed tokenId, address recipient, Listing listing
    );

    event FundsCredited(address indexed account, address indexed currencyAddress, uint256 amount);
    event FundsClaimed(address indexed account, address indexed currencyAddress, address to, uint256 amount);
    event NftClaimRetired(
        address indexed nftAddress, uint256 indexed tokenId, address indexed previousClaimant, address newSeller
    );
    event NftCredited(address indexed account, address indexed nftAddress, uint256 indexed tokenId);
    event NftClaimed(address indexed account, address indexed nftAddress, uint256 indexed tokenId, address to);
}
