// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.19;

import {IERC20Token} from "./interfaces/IERC20Token.sol";
import {AccessControlUpgradeable} from "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";
import {SafeERC20Upgradeable} from "@openzeppelin/contracts-upgradeable/token/ERC20/utils/SafeERC20Upgradeable.sol";

contract InsurancePool is AccessControlUpgradeable {
    using SafeERC20Upgradeable for IERC20Token;

    modifier onlyManager() {
        require(
            hasRole(DEFAULT_ADMIN_ROLE, msg.sender),
            "Manager only"
        );
        _;
    }

    function initialize() public initializer {
        _setupRole(DEFAULT_ADMIN_ROLE, msg.sender);
    }

    function transferTokenOut(address token_, address addr_, uint256 amount) external onlyManager {
        IERC20Token(token_).safeTransfer(addr_, amount);
    }

    function setApprove(address token_, address spender_, uint256 amount) external onlyManager {
        IERC20Token(token_).approve(spender_, amount);
    }
}
