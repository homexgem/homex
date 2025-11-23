// SPDX-License-Identifier: GPL-2.0-or-later
pragma solidity >=0.8.0;

interface INodePurchase {
    function getPurchaseList(address[] calldata users_)
    external view
    returns (
        uint256[] memory amountList_,
        uint256[] memory nodeIds_
    );

    function purchaseList(address user_) external view returns (
        uint256 amount,
        uint256 payTime,
        uint256 upgradeTime,
        uint256 nodeId
    );
    function getNodeMinActiveAmount(address user_) external view returns(uint256);
}