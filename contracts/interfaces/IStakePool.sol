// SPDX-License-Identifier: GPL-2.0-or-later
pragma solidity >=0.8.0;

interface IStakePool {
    function initStake(uint256 amount_, address user_) external;
    function stakeWithCUSD(address user_, uint256 uAmount_, bool isDelegate_) external;
    function claimReleasePFX(address user_, uint256 amount_) external;
    function receiveReleaseFee(address token_, address user_, uint256 amount_) external;
}