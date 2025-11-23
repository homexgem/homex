// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.19;

import {AccessControlUpgradeable} from "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";
import {MerkleProof} from "@openzeppelin/contracts/utils/cryptography/MerkleProof.sol";
import {IGenesisNode} from "./interfaces/IGenesisNode.sol";

contract GenesisReward is AccessControlUpgradeable {

    bytes32 public constant ROC_POOL = keccak256("ROC_POOL");
    bytes32 public constant ROOT_MANAGER = keccak256("ROOT_MANAGER");
    uint256 private constant UID = 1;

    address public immutable GENESISNODE;

    mapping(address => mapping(uint256 => bool)) public userClaimedState;
    mapping(address => uint256) public merkleClaimedAmounts;

    MerkleData public merkleData;

    struct MerkleData {
        bytes32 merkleRoot;
        uint256 merkleVersion;
        uint256 merkleTotalReward;
        uint256 nextMerkleUpdateTime;
        uint256 merkleTotalClaimed;
    }

    uint256 public claimedTotalAmount;

    error ErrorCallerNotManager();
    error ErrorCallerNotRootManager();
    error ErrorPoolZeroAddress();
    error ErrorRewardType();
    error ErrorAlreadyClaimed();
    error ErrorClaimedEpoch();
    error ErrorInvalidProof();
    error ErrorMerkleRootEmpty();
    error ErrorTimeWindow();
    error ErrorRewardAmount();
    error ErrorVersionNumber();
    error ErrorCallerError();
    error ErrorClaimedUplimit();

    modifier onlyManager() {
        if (!hasRole(DEFAULT_ADMIN_ROLE, msg.sender)) revert ErrorCallerNotManager();
        _;
    }

    modifier onlyRootManager() {
        if (!hasRole(ROOT_MANAGER, msg.sender)) revert ErrorCallerNotRootManager();
        _;
    }

    /* ======== INITIALIZATION ======== */
    constructor( address GENESISNODE_ ) {
        if (GENESISNODE_ == address(0)) revert ErrorPoolZeroAddress();
        GENESISNODE = GENESISNODE_;
    }

    function initialize(address rootWallet_) public initializer {
        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(ROOT_MANAGER, rootWallet_);

        merkleData.nextMerkleUpdateTime = (block.timestamp / 86400 + 1) * 86400;
    }

    function claim(
        uint256 totalAmount_,
        bytes32[] calldata merkleProof_
    ) external {
        bytes32 root_ = merkleData.merkleRoot;
        if (root_ == "") revert ErrorRewardType();
        address account_ = msg.sender;
        uint256 claimedAmt_ = merkleClaimedAmounts[account_];
        if (claimedAmt_ >= totalAmount_) revert ErrorAlreadyClaimed();
        uint256 merkleVersion_ = merkleData.merkleVersion;
        if (userClaimedState[account_][merkleVersion_]) revert ErrorClaimedEpoch();

        {
            bytes32 leaf_ = keccak256(
                abi.encodePacked(account_, UID, totalAmount_)
            );
            bool isValidProof_ = MerkleProof.verifyCalldata(
                merkleProof_,
                root_,
                leaf_
            );
            if (!isValidProof_) revert ErrorInvalidProof();
        }
        uint256 reward_ = totalAmount_ - claimedAmt_;
        
        merkleClaimedAmounts[account_] = totalAmount_;
        merkleData.merkleTotalClaimed += reward_;
        userClaimedState[account_][merkleVersion_] = true;

        IGenesisNode(GENESISNODE).sendUTReward(account_, reward_);

        emit EventClaim(UID, account_, reward_, totalAmount_);
    }

    function updateMerkleRoot(bytes32 merkleRoot_, uint256 merkleVersion_, uint256 newTotalReward_) external onlyRootManager {
        if (merkleRoot_ == "") revert ErrorMerkleRootEmpty();
        uint256 nextMerkleUpdateTime_ = merkleData.nextMerkleUpdateTime;
        if (!(nextMerkleUpdateTime_ < block.timestamp && nextMerkleUpdateTime_ + 86400 > block.timestamp)) revert ErrorTimeWindow();


        if (newTotalReward_ < merkleData.merkleTotalReward) revert ErrorRewardAmount();
        if (merkleVersion_ <= merkleData.merkleVersion) revert ErrorVersionNumber();

        merkleData.merkleRoot = merkleRoot_;
        uint256 addTotalReward_ = newTotalReward_ - merkleData.merkleTotalReward;
        merkleData.merkleTotalReward = newTotalReward_;
        merkleData.merkleVersion = merkleVersion_;
        merkleData.nextMerkleUpdateTime += 86400;

        emit EventUpdateMerkleRoot(merkleRoot_, merkleVersion_, newTotalReward_, addTotalReward_);
    }

    function setNextMerkleUpdateTime(uint256 time_) external onlyManager {
        merkleData.nextMerkleUpdateTime = time_;
    }

    event EventClaim(uint256 uid, address user, uint256 reward, uint256 totalAmount);
    event EventUpdateMerkleRoot(bytes32 merkleRoot, uint256 merkleVersion, uint256 newTotalReward, uint256 addReward);
}
