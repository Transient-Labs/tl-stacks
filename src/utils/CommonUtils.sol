// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

/// @dev Enum to encapsulate drop phases
enum DropPhase {
    NOT_CONFIGURED,
    NOT_STARTED,
    PRESALE,
    PUBLIC_SALE,
    ENDED
}

/// @dev Enum to encapsulate drop types
enum DropType {
    NOT_CONFIGURED,
    REGULAR,
    VELOCITY,
    SELECTABLE
}

/// @dev Errors for Drops
interface DropErrors {
    error NotDropAdmin();
    error NotApprovedMintContract();
    error TokenDoesntExist();
    error InvalidPayoutReceiver();
    error InvalidRecipient();
    error OwnershipRenunciationDisabled();
    error InvalidDropSupply();
    error InvalidDropDuration();
    error InvalidDecayRate();
    error DropAlreadyConfigured();
    error DropUpdateNotAllowed();
    error InvalidDropType();
    error NotAllowedForVelocityDrops();
    error MintZeroTokens();
    error NotOnAllowlist();
    error YouShallNotMint();
    error AlreadyReachedMintAllowance();
    error CannotMintMoreThanAllowed();
    error IncorrectFunds();
    error ProtocolFeeSplitsTooLarge();
    error CurrencyMismatch();
    error PriceTooHigh();
    error DropRoundChanged();
    error InvalidProtocolFeeReceiver();
    error InvalidSellerFeeBps();
    error NotAllowedForSelectableDrops();
    error NotSelectableDrop();
    error IndexOutOfRange();
    error IndexAlreadyMinted();
    error SupplyTooLarge(); // drop supplies are stored as uint64
    error CostTooLarge(); // drop prices are stored as uint128
}
