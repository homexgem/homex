// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.19;

interface IGenesisNode {
    function sendUTReward(address user_, uint256 amount_) external returns (uint256 utBalance_);
}
