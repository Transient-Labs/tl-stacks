// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {DropType} from "./CommonUtils.sol";

/// @dev stacks drop struct
/// @param initialSupply The initial supply of the drop
/// @param supply The current supply left in the drop
/// @param allowance The number of tokens each wallet can mint during the public phase. This is separate from
///        presale mints, which are capped per wallet by the presale merkle leaf.
/// @param currencyAddress The currency address
/// @param payoutReceiver The address that receives the payout of the mint
/// @param startTime The time at which the drop opens
/// @param presaleDuration The duration for the presale phase of the drop
/// @param presaleCost The cost for each token in the presale phase
/// @param presaleMerkleRoot The merkle root for the presale phase of the drop
/// @param publicDuration The duration of the public sale phase
/// @param publicCost The cost of each token during the public sale phase
struct Drop {
    DropType dropType;
    address payoutReceiver;
    uint256 initialSupply;
    uint256 supply;
    uint256 allowance;
    address currencyAddress;
    uint256 startTime;
    uint256 presaleDuration;
    uint256 presaleCost;
    bytes32 presaleMerkleRoot;
    uint256 publicDuration;
    uint256 publicCost;
    int256 decayRate;
}

/// @dev Storage-only layout for a drop: 7 slots instead of 13. Never exposed externally; it is expanded back to the
///      unpacked `Drop` for every getter and event so the ABI is unchanged. Schedule fields use uint64 (the range
///      `_validateDropDuration` already enforced), supplies uint64, prices uint128. `allowance` and `decayRate` keep
///      full width so no existing value (e.g. an "unlimited" allowance of type(uint256).max) is rejected.
struct PackedDrop {
    // slot 0
    address payoutReceiver;
    DropType dropType;
    uint64 startTime;
    // slot 1
    address currencyAddress;
    uint64 presaleDuration;
    // slot 2
    uint64 publicDuration;
    uint64 initialSupply;
    uint64 supply;
    // slot 3
    uint256 allowance;
    // slot 4
    uint128 presaleCost;
    uint128 publicCost;
    // slot 5
    bytes32 presaleMerkleRoot;
    // slot 6 (zero, so free to write, unless the drop is a velocity drop)
    int256 decayRate;
}

interface ITLStacks1155Events {
    event ProtocolFeeUpdated(
        address indexed newProtocolFeeReceiver,
        uint256 newProtocolFee,
        uint256 newEthSellerFeeBps,
        uint256 newErc20SellerFeeBps
    );
    event SellerFeeWaived(address indexed nftAddress, uint256 indexed tokenId, uint256 indexed round);
    event ProtocolFeeSplitsUpdated(uint256 indexed freeMintFeeSplit, uint256 indexed referralFeeSplit);
    event DropConfigured(address indexed nftAddress, uint256 indexed tokenId, Drop drop);
    event DropUpdated(address indexed nftAddress, uint256 indexed tokenId, Drop drop);
    event DropClosed(address indexed nftAddress, uint256 indexed tokenId);
    event Purchase(
        address indexed nftAddress,
        uint256 indexed tokenId,
        address nftReceiver,
        address currencyAddress,
        uint256 amount,
        uint256 price,
        int256 decayRate,
        bool isPresale
    );
}
