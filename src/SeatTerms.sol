// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

/// @dev Both contracts use the same lifetime quotas and the same Sepolia allocation.
abstract contract SeatTerms {
    uint256 public constant MAX_INDIVIDUALS = 1470;
    uint256 public constant MAX_ZEROTH = 60;
    uint256 public constant MAX_ORGS = 1470;
    uint256 public constant MAX_SEATS = MAX_INDIVIDUALS + MAX_ZEROTH + MAX_ORGS;

    address public immutable zerothHolder;

    error WrongZerothHolder();

    constructor(address holder) {
        if (holder != 0x293a101C65A367263141E0F354f1c6fCD190CEf3) revert WrongZerothHolder();
        zerothHolder = holder;
    }
}
