// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.19;

interface ICommonAccessControl {
    function CONVERT() external view returns (bytes32);
    function BOND_DEPOSITORY() external view returns (bytes32);
    function grantRole(bytes32 role, address account) external;
    function revokeRole(bytes32 role, address account) external;
}