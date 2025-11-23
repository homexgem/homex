// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.19;

import {SafeERC20Upgradeable} from "@openzeppelin/contracts-upgradeable/token/ERC20/utils/SafeERC20Upgradeable.sol";
import {AccessControlUpgradeable} from "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";
import {ICommunity} from "./interfaces/ICommunity.sol";
import {IStakePool} from "./interfaces/IStakePool.sol";
import {IERC20Token} from "./interfaces/IERC20Token.sol";

contract NodePurchase is AccessControlUpgradeable {
    using SafeERC20Upgradeable for IERC20Token;

     uint256 public constant UID = 1;

    address public immutable USDT;
    ICommunity public immutable COMMUNITY;
    IStakePool public immutable STAKEPOOL;

    address public receiveWallet;
    mapping(address => PurchaseData) public purchaseList;
    struct PurchaseData {
        uint256 amount;
        uint256 payTime;
        uint256 upgradeTime;
        uint256 nodeId;
    }

    mapping(uint256 => NodeConfig) public nodeConfigs;
    struct NodeConfig {
        address payToken;
        uint256 payAmount;
        uint256 superior;
        uint256 maxLimit;
        uint256 curNum;
    }

    // ======= function params struct =======
    struct NodeConfigParam {
        uint256 nodeId;
        address payToken;
        uint256 payAmount;
        uint256 superior;
        uint256 maxLimit;
        uint256 curNum;
    }

    modifier onlyManager() {
        require(hasRole(DEFAULT_ADMIN_ROLE, msg.sender), "Manager only");
        _;
    }

    /* ======== INITIALIZATION ======== */
    constructor(
        address USDT_,
        address COMMUNITY_,
        address STAKEPOOL_
    ) {
        require(USDT_ != address(0), "USDT error");
        USDT = USDT_;
        require(COMMUNITY_ != address(0), "COMMUNITY error");
        COMMUNITY = ICommunity(COMMUNITY_);
        require(STAKEPOOL_ != address(0), "STAKEPOOL error");
        STAKEPOOL = IStakePool(STAKEPOOL_);
    }

    function initialize(address receiveWallet_) public initializer {
        _setupRole(DEFAULT_ADMIN_ROLE, msg.sender);

        require(receiveWallet_ != address(0), "Invalid zero address");
        receiveWallet = receiveWallet_;
    }

    function getPurchaseList(address[] calldata users_)
        external view
        returns (
            uint256[] memory amountList_,
            uint256[] memory nodeIds_
    ) {
        uint256 len_ = users_.length;
        amountList_ = new uint256[](len_);
        nodeIds_ = new uint256[](len_);
        for(uint256 i=0;i<len_;i++) {
            PurchaseData memory data_ = purchaseList[users_[i]];
            amountList_[i] = data_.amount;
            nodeIds_[i] = data_.nodeId;
        }
    }

    function getInfo(address user_) external view returns (
        bool isUpgradeable_,
        uint256 amount_,
        uint256 time_,
        uint256 nodeId_
    ) {
        PurchaseData memory data_ = purchaseList[user_];
        NodeConfig memory config_ = nodeConfigs[data_.nodeId];
        NodeConfig memory newConfig_ = nodeConfigs[config_.superior];
        isUpgradeable_ = newConfig_.payAmount > 0;
        amount_ = purchaseList[user_].amount;
        time_ = purchaseList[user_].payTime;
        nodeId_ = purchaseList[user_].nodeId;
    }

    function getNodeConfigs(uint256[] calldata nodeIds_) external view returns(NodeConfigParam[] memory nodeConfigs_){
        uint256 len_ = nodeIds_.length;
        nodeConfigs_ = new NodeConfigParam[](len_);
        for(uint256 i=0;i<len_;i++) {
            NodeConfig memory config_ = nodeConfigs[nodeIds_[i]];
            nodeConfigs_[i] = NodeConfigParam(
                nodeIds_[i],
                config_.payToken,
                config_.payAmount,
                config_.superior,
                config_.maxLimit,
                config_.curNum
            );
        }
    }

    function nodePurchase(uint256 nodeId_) external {
        require(COMMUNITY.referrerOf(UID, msg.sender) != address(0), "No referrer");
        require(purchaseList[msg.sender].amount == 0, "Purchased");
        NodeConfig memory config_ = nodeConfigs[nodeId_];
        require(config_.curNum < config_.maxLimit, "Limit");

        IERC20Token(config_.payToken).safeTransferFrom(msg.sender, receiveWallet, config_.payAmount);

        purchaseList[msg.sender] = PurchaseData(config_.payAmount, block.timestamp, block.timestamp, nodeId_);
        config_.curNum += 1;
        nodeConfigs[nodeId_].curNum = config_.curNum;

        if (config_.payToken == USDT) {
            STAKEPOOL.initStake(config_.payAmount, msg.sender);
        }

        emit EventNodePurchase(msg.sender, config_.payAmount, block.timestamp, config_.curNum, nodeId_);
    }

    function initNode(address[] calldata usersList_, uint256 nodeId_) external onlyManager {

        NodeConfig memory config_ = nodeConfigs[nodeId_];

        uint256 len_ = usersList_.length;
        for (uint256 i = 0; i < len_; i++) {
            address user_ = usersList_[i];
            require(purchaseList[user_].amount == 0, "Initialized");
            purchaseList[user_] = PurchaseData(config_.payAmount, block.timestamp, block.timestamp, nodeId_);
            config_.curNum += 1;

            emit EventNodePurchase(user_, config_.payAmount, block.timestamp, config_.curNum, nodeId_);
        }
        nodeConfigs[nodeId_].curNum = config_.curNum;
    }

    function replaceNode(address[2][] calldata usersList_) external onlyManager {

        uint256 len_ = usersList_.length;
        for (uint256 i = 0; i < len_; i++) {
            address oldUser_ = usersList_[i][0];
            address newUser_ = usersList_[i][1];
            require(purchaseList[oldUser_].amount > 0);
            purchaseList[newUser_] = purchaseList[oldUser_];
            delete purchaseList[oldUser_];

        }
    }

    function deleteNode(address[] calldata usersList_, uint256 nodeId_) external onlyManager {
        NodeConfig memory config_ = nodeConfigs[nodeId_];

        uint256 len_ = usersList_.length;
        for (uint256 i = 0; i < len_; i++) {
            address user_ = usersList_[i];
            require(purchaseList[user_].nodeId == nodeId_, "Not initialized");
            delete purchaseList[user_];
            config_.curNum -= 1;
        }
        nodeConfigs[nodeId_].curNum = config_.curNum;
    }

    function upgradeNode(address[] calldata usersList_, uint256 nodeId_, uint256 oldNodeId_) external onlyManager {
        NodeConfig memory config_ = nodeConfigs[nodeId_];
        uint256 nodeUpgrade_ = 0;

        uint256 len_ = usersList_.length;
        for (uint256 i = 0; i < len_; i++) {
            address user_ = usersList_[i];
            require(purchaseList[user_].nodeId == oldNodeId_, "Upgrade nodeId error");
            purchaseList[user_] = PurchaseData(config_.payAmount, block.timestamp, block.timestamp, nodeId_);
            nodeUpgrade_ += 1;

        }
        config_.curNum += nodeUpgrade_;
        nodeConfigs[nodeId_].curNum = config_.curNum;
        nodeConfigs[oldNodeId_].curNum -= nodeUpgrade_;
    }

    function setReceiveWallet(address receiveWallet_) external onlyManager {
        require(receiveWallet_ != address(0), "Invalid zero address");
        receiveWallet = receiveWallet_;
    }

    function setNodeConfig(NodeConfigParam[] calldata nodeConfigs_) external onlyManager {
        uint256 len_ = nodeConfigs_.length;
        for(uint256 i=0;i<len_;i++) {
            uint256 curNum_ = nodeConfigs[nodeConfigs_[i].nodeId].curNum;
            nodeConfigs[nodeConfigs_[i].nodeId] = NodeConfig(
                nodeConfigs_[i].payToken,
                nodeConfigs_[i].payAmount,
                nodeConfigs_[i].superior,
                nodeConfigs_[i].maxLimit,
                curNum_
            );
        }
    }

    function deleteNodeConfig(uint256[] calldata nodeIds_) external onlyManager {
        uint256 len_ = nodeIds_.length;
        for(uint256 i=0;i<len_;i++) {
            delete nodeConfigs[nodeIds_[i]];
        }
    }


    function fixNodeNum(uint256 nodeId_, uint256 num_, bool isAdd_) external onlyManager {
        if (isAdd_){
            nodeConfigs[nodeId_].curNum += num_;
        } else {
            nodeConfigs[nodeId_].curNum -= num_;
        }
    }

    function setNodeData(address user_, PurchaseData memory data_) external onlyManager {
        purchaseList[user_] = data_;
    }

    event EventNodePurchase(address indexed user, uint256 amount, uint256 time, uint256 num, uint256 nodeId);

}
