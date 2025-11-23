// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.19;

import {OwnableUpgradeable} from "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";
import {IERC20Role} from "./interfaces/IERC20Role.sol";

contract TokenRoleHelper is OwnableUpgradeable {
    bytes32 public constant INTERN_SYSTEM = keccak256("INTERN_SYSTEM");
    bytes32 public constant COOLING_PROTECTOR = keccak256("COOLING_PROTECTOR");

    constructor() {}

    function initialize() public initializer {
        __Ownable_init();
    }

    function batchSetCoolingProtector(
        address token_,
        address[] calldata usersList_
    ) external onlyOwner {
        uint256 len_ = usersList_.length;
        for (uint256 i = 0; i < len_; i++) {
            IERC20Role(token_).grantRole(COOLING_PROTECTOR, usersList_[i]);
        }
    }

    function batchSetInternSystem(
        address token_,
        address[] calldata usersList_
    ) external onlyOwner {
        uint256 len_ = usersList_.length;
        for (uint256 i = 0; i < len_; i++) {
            IERC20Role(token_).grantRole(INTERN_SYSTEM, usersList_[i]);
        }
    }

    function batchSetInternRole(
        address token_,
        bytes32 role_,
        address[] calldata usersList_
    ) external onlyOwner {
        uint256 len_ = usersList_.length;
        for (uint256 i = 0; i < len_; i++) {
            IERC20Role(token_).grantRole(role_, usersList_[i]);
        }
    }

    function batchUnsetInternRole(
        address token_,
        bytes32 role_,
        address[] calldata usersList_
    ) external onlyOwner {
        uint256 len_ = usersList_.length;
        for (uint256 i = 0; i < len_; i++) {
            IERC20Role(token_).revokeRole(role_, usersList_[i]);
        }
    }
}
