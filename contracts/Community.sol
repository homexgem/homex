// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.19;

import {OwnableUpgradeable} from "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";

contract Community is OwnableUpgradeable {

    address public constant ROOT = address(0x01);

    // uid=>user=>referrer
    mapping(uint256 => mapping(address => address)) public referrer;
    address public referrerManager;

    mapping(uint256 => mapping(address => string)) public userBindIds;

    event EventUserBind(uint256 indexed uid, address indexed user, string bindId);
    event EventAddReferrer(uint256 indexed uid, address indexed user, address referrer);
    event EventReplaceReferrer(uint256 indexed uid, address indexed user, address newReferrer, address oldReferrer);

    modifier onlyReferrerManager() {
        require(owner() == msg.sender || msg.sender == referrerManager, "Caller is not the manager");
        _;
    }

    function initialize() public initializer {
        __Ownable_init();
    }

    function referrerOf(uint256 uid_, address account_) external view returns (address) {
        return referrer[uid_][account_];
    }

    function getReferrers(uint256 uid_, address[] calldata accountList_) external view returns (address[] memory referrerList_) {
        uint256 len_ = accountList_.length;
        referrerList_ = new address[](len_);
        for(uint256 i=0;i<len_;i++) {
            referrerList_[i] = referrer[uid_][accountList_[i]];
        }
    }

    function addReferrer(uint256 uid_, address referrer_) external {
        require(referrer_ != msg.sender, "Referrer is yourself");
        require(referrer[uid_][msg.sender] == address(0), "Referrer exists");
        require(referrer[uid_][referrer_] != address(0) || referrer_ == ROOT, "Referrer not invited");

        referrer[uid_][msg.sender] = referrer_;

        emit EventAddReferrer(uid_, msg.sender, referrer_);
    }

    function userBind(uint256 uid_, string memory bindId_) external {
        require(bytes(userBindIds[uid_][msg.sender]).length == 0, "Bound");

        userBindIds[uid_][msg.sender] = bindId_;

        emit EventUserBind(uid_, msg.sender, bindId_);
    }

    function updateReferrer(uint256 uid_, address[2][] calldata referrers_) external onlyReferrerManager {
        uint256 len_ = referrers_.length;
        for(uint256 i=0;i<len_;i++) {
            address user_ = referrers_[i][0];
            address referrer_ = referrers_[i][1];
            require(referrer_ != user_, "Referrer is yourself");
            require(referrer[uid_][user_] == address(0), "Referrer exists");

            referrer[uid_][user_] = referrer_;
            emit EventAddReferrer(uid_, user_, referrer_);
        }
    }

    /// replaceReferrers_ = [[user, new referrer, old referrer], ]
    function forceReplaceReferrer(uint256 uid_, address[3][] calldata replaceReferrers_) external onlyOwner {
        uint256 len_ = replaceReferrers_.length;
        for(uint256 i=0;i<len_;i++) {
            address user_ = replaceReferrers_[i][0];
            address referrer_ = replaceReferrers_[i][1];
            address oldReferrer_ = replaceReferrers_[i][2];
            require(referrer_ != user_, "Referrer is yourself");
            require(referrer_ != oldReferrer_, "Referrer is no change");
            require(referrer[uid_][user_] == oldReferrer_, "Old referrer error");

            referrer[uid_][user_] = referrer_;
            emit EventReplaceReferrer(uid_, user_, referrer_, oldReferrer_);
        }
    }

    function setReferrerManager(address manager_) external onlyOwner {
        require(manager_ != address(0), "Invalid zero address");
        referrerManager = manager_;
    }

}
