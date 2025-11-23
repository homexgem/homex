// SPDX-License-Identifier: GPL-2.0-or-later
pragma solidity >=0.8.0;

interface IERC20Role {
    function grantRole(bytes32 role, address account) external;

    function revokeRole(bytes32 role, address account) external;
}
