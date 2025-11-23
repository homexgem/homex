// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import {AccessControlUpgradeable} from "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";
import {SafeERC20Upgradeable} from "@openzeppelin/contracts-upgradeable/token/ERC20/utils/SafeERC20Upgradeable.sol";
import {IUniswapV2Router} from "./interfaces/uniswap/IUniswapV2Router.sol";
import {IUniswapV2Pair} from "./interfaces/uniswap/IUniswapV2Pair.sol";
import {IERC20Token} from "./interfaces/IERC20Token.sol";
import {MerkleProof} from "@openzeppelin/contracts/utils/cryptography/MerkleProof.sol";
import {EnumerableSet} from "@openzeppelin/contracts/utils/structs/EnumerableSet.sol";
import {INodePurchase} from "./interfaces/INodePurchase.sol";
import {ICommunity} from "./interfaces/ICommunity.sol";
import {IConvertPool} from "./interfaces/IConvertPool.sol";

contract StakePool is AccessControlUpgradeable {
    using SafeERC20Upgradeable for IERC20Token;
    using EnumerableSet for EnumerableSet.AddressSet;

    address public constant BLACK_HOLE = 0x000000000000000000000000000000000000dEaD;
    uint256 public constant POWER_GROWTH=101;
    bytes32 public constant ROOT_MANAGER = keccak256("ROOT_MANAGER");
    uint256 private constant FEE_RATE_BASE = 10000;
    uint256 private constant UID = 1;
    address public immutable SYSTEM_WALLET;
    address public immutable NODEPURCHASE;
    ICommunity public immutable COMMUNITY;
    address public immutable SWAP_ROUTER;
    address public immutable INSURANCE_POOL;
    address public immutable CONVERTPOOL;

    address public immutable USDT;
    address public immutable OTHER; // ch
    address public immutable XTOKEN;
    address public immutable GODE;
    address public immutable LP_OTHER_X;
    address public immutable GEM;
    address public immutable LP_GEM_USDT;

    bytes32 public merkleRoot;
    uint256 public merkleVersion;
    uint256 public merkleTotalReward;
    mapping(address => uint256) public merkleClaimedAmounts;

    uint256 public startTime;
    uint256 public checkTime;
    uint256 public dayId;
    uint256 public dayPower;
    uint256 public dayUSDTAmount;
    uint256 public dayOTHERAmount;

    uint256 private _unlocked;

    mapping(address => UserInfo) public usersInfo;
    struct UserInfo {
        uint256 hashPower;
        uint256 insurance;
        uint256 toClaimValue;
        uint256 claimedValue;
    }

    mapping(address => address) public delegateAddress;
    mapping(address => EnumerableSet.AddressSet) private delegateList;
    mapping(address => uint256) public stakeTime;

    uint256 public dayClaimUplimit;
    uint256 public nextMerkleUpdateTime;
    mapping(address => mapping(uint256 => bool)) public userClaimedState;

    mapping(address => bool) public blackList;

    MerkleData public usdtMerkleData;
    mapping(address => mapping(uint256 => bool)) public userUSDTClaimedState;
    mapping(address => uint256) public usdtMerkleClaimedAmounts;

    struct MerkleData {
        bytes32 merkleRoot;
        uint256 merkleVersion;
        uint256 merkleTotalReward;
        uint256 nextMerkleUpdateTime;
        uint256 merkleTotalClaimed;
    }

    uint256 public feeRate;

    error ErrorAccountError();
    
    modifier onlyManager() {
        _onlyManager();
        _;
    }

    modifier lock() {
        require(_unlocked == 1, 'Pool: LOCKED');
        _toLock();
        _;
        _toUnlock();
    }

    modifier onlyRootManager() {
        _onlyRootManager();
        _;
    }

    modifier onlyNodePurchase() {
        require(msg.sender == NODEPURCHASE || hasRole(DEFAULT_ADMIN_ROLE, msg.sender), 'NodePurchase only');
        _;
    }

    modifier checkDayId() {
        _checkDayId();
        _;
    }

    constructor(
        address SYSTEM_WALLET_,
        address NODEPURCHASE_,
        address COMMUNITY_,
        address SWAP_ROUTER_,
        address INSURANCE_POOL_,
        address CONVERTPOOL_,
        address[] memory tokens_
    ) {
        require(SYSTEM_WALLET_ != address(0), "SYSTEM_WALLET");
        SYSTEM_WALLET = SYSTEM_WALLET_;
        require(NODEPURCHASE_ != address(0), "NODEPURCHASE");
        NODEPURCHASE = NODEPURCHASE_;
        require(COMMUNITY_ != address(0), "COMMUNITY");
        COMMUNITY = ICommunity(COMMUNITY_);
        require(SWAP_ROUTER_ != address(0), "SWAP_ROUTER");
        SWAP_ROUTER = SWAP_ROUTER_;
        require(INSURANCE_POOL_ != address(0), "INSURANCE_POOL");
        INSURANCE_POOL = INSURANCE_POOL_;
        require(CONVERTPOOL_ != address(0), "CONVERTPOOL");
        CONVERTPOOL = CONVERTPOOL_;

        require(tokens_[0] != address(0), "USDT");
        USDT = tokens_[0];
        require(tokens_[1] != address(0), "OTHER");
        OTHER = tokens_[1];
        require(tokens_[2] != address(0), "GODE");
        GODE = tokens_[2];
        require(tokens_[3] != address(0), "XTOKEN");
        XTOKEN = tokens_[3];
        require(tokens_[4] != address(0), "LP_OTHER_X");
        LP_OTHER_X = tokens_[4];
        require(tokens_[5] != address(0), "GEM");
        GEM = tokens_[5];
        require(tokens_[6] != address(0), "LP_GEM_USDT");
        LP_GEM_USDT = tokens_[6];
    }

   function initialize(
       uint256 startTime_,
       address rootManager_
   ) public initializer {
       _setupRole(DEFAULT_ADMIN_ROLE, msg.sender);
       _setupRole(ROOT_MANAGER, rootManager_);
       require(startTime_ > block.timestamp, "Time error");

       startTime = startTime_;
       checkTime = startTime_;
       nextMerkleUpdateTime = startTime_ + 86400;

       dayId = 1;
       dayPower = 1e18;

       _unlocked = 1;

       IERC20Token( OTHER ).approve( SWAP_ROUTER, type(uint256).max );
       IERC20Token( XTOKEN ).approve( SWAP_ROUTER, type(uint256).max );
       IERC20Token( USDT ).approve( SWAP_ROUTER, type(uint256).max );
   }

    function transferTokenOut(address token_, address to_, uint256 amount_) external onlyManager{
        IERC20Token(token_).safeTransfer(to_, amount_);
    }

    function setApprove() external {
        IERC20Token( USDT ).approve( SWAP_ROUTER, type(uint256).max );
        IERC20Token( OTHER ).approve( CONVERTPOOL, type(uint256).max );
        IERC20Token( XTOKEN ).approve( SWAP_ROUTER, type(uint256).max );
    }

    function getXPrice() external view returns(uint256) {
        return _getXTOKENPriceWithUnitUSDT(1e18);
    }

    function getOTHERPrice() external view returns(uint256) {
        return IConvertPool(CONVERTPOOL).tokensPrice();
    }

    function getGEMPrice() external view returns(uint256) {
        return _getTokenPrice(LP_GEM_USDT, GEM, 1e18);
    }

    function getUsersInfo(address[] calldata usersList_) external view returns(UserInfo[] memory infoList_) {
        uint256 len_ = usersList_.length;
        infoList_ = new UserInfo[](len_);
        for(uint256 i=0;i<len_;i++) {
            infoList_[i] = usersInfo[usersList_[i]];
        }
    }

    function getUsersPower(address[] calldata usersList_) external view returns(uint256[] memory amountList_) {
        uint256 len_ = usersList_.length;
        amountList_ = new uint256[](len_);
        for(uint256 i=0;i<len_;i++) {
            amountList_[i] = usersInfo[usersList_[i]].hashPower;
        }
    }

    function getDelegateList(address user_) external view returns(address[] memory) {
        return delegateList[user_].values();
    }

    function getDelegateListLength(address user_) external view returns(uint256) {
        return delegateList[user_].length();
    }

    function stake(address user_, uint256 amount_, bool isDelegate_) external checkDayId lock {

        _checkUser(user_, isDelegate_);

        IERC20Token(OTHER).safeTransferFrom(msg.sender, address(this), amount_);

        uint256 newXAmount_ = _swapOTHERToX(amount_ / 2, address(this));
        uint256 insuranceValue_ = _swapOTHERToUSDT(amount_ / 2, INSURANCE_POOL);
        uint256 uAmount_ = insuranceValue_ * 2;

        require(uAmount_ >= 100e18, "Less than 100");

        uint256 power_ = uAmount_ * dayPower / 10**18;
        usersInfo[user_].hashPower += power_;
        usersInfo[user_].insurance += insuranceValue_;
        usersInfo[user_].toClaimValue += uAmount_*3;
        IERC20Token(GODE).mint(user_, uAmount_*3);
        stakeTime[user_] = block.timestamp;

        emit EventStake(user_, amount_, OTHER, isDelegate_, power_, insuranceValue_, uAmount_, newXAmount_, block.timestamp);
        emit EventUpdateUserInfo(user_, usersInfo[user_]);
    }


    function redeemXSpecified(
        address user_,
        bool isDelegate_,
        uint256 specifiedAmount_,
        uint256 claimTotalAmount_,
        bytes32[] calldata merkleProof_
    ) external checkDayId lock {
        if (blackList[user_]) revert ErrorAccountError();
        _checkUser(user_, isDelegate_);
        require(block.timestamp > startTime, "Time error");

//        require(!userClaimedState[user_][merkleVersion], "Claimed");
        uint256 claimedAmount_ = merkleClaimedAmounts[user_];
        require(specifiedAmount_ > 0
            && claimedAmount_ + specifiedAmount_ <= claimTotalAmount_
            , "Claimed");

        _verifyProof(user_, claimTotalAmount_, merkleRoot, merkleProof_);

        uint256 claimAmount_ = specifiedAmount_;
        uint256 claimValue_ = _getXTOKENPriceWithUnitUSDT(claimAmount_);
        uint256 newClaimedValue_ = usersInfo[user_].claimedValue + claimValue_;
        require(newClaimedValue_ <= usersInfo[user_].toClaimValue, "Not Enough ToClaimValue");
        require(dayClaimUplimit >= claimAmount_, "Error");

        dayClaimUplimit -= claimAmount_;

        claimedAmount_ += claimAmount_;
        usersInfo[user_].claimedValue = newClaimedValue_;
        merkleClaimedAmounts[user_] = claimedAmount_;
        if (claimedAmount_ >= claimTotalAmount_) {
            userClaimedState[user_][merkleVersion] = true;
        }
        IERC20Token(XTOKEN).safeTransfer(user_, claimAmount_);
        _chargeGEMFee(claimValue_);

        emit EventRedeemX(user_, claimAmount_, claimValue_, claimedAmount_, newClaimedValue_);

        _recycleInsurance(user_, newClaimedValue_);
    }

    function redeemXToken(
        address user_,
        bool isDelegate_,
        uint256 claimTotalAmount_,
        bytes32[] calldata merkleProof_
    ) external checkDayId lock {
        if (blackList[user_]) revert ErrorAccountError();
        _checkUser(user_, isDelegate_);
        require(block.timestamp > startTime, "Time error");

        require(!userClaimedState[user_][merkleVersion], "Claimed");
        uint256 claimedAmount_ = merkleClaimedAmounts[user_];
        require(claimedAmount_ < claimTotalAmount_, "Claimed");

        _verifyProof(user_, claimTotalAmount_, merkleRoot, merkleProof_);

        uint256 claimAmount_ = claimTotalAmount_ - claimedAmount_;
        uint256 claimValue_ = _getXTOKENPriceWithUnitUSDT(claimAmount_);
        uint256 newClaimedValue_ = usersInfo[user_].claimedValue + claimValue_;
        require(newClaimedValue_ <= usersInfo[user_].toClaimValue, "Not Enough ToClaimValue");
        require(dayClaimUplimit >= claimAmount_, "Error");

        dayClaimUplimit -= claimAmount_;

        usersInfo[user_].claimedValue = newClaimedValue_;
        merkleClaimedAmounts[user_] = claimTotalAmount_;
        userClaimedState[user_][merkleVersion] = true;
        IERC20Token(XTOKEN).safeTransfer(user_, claimAmount_);
        _chargeGEMFee(claimValue_);

        emit EventRedeemX(user_, claimAmount_, claimValue_, claimTotalAmount_, newClaimedValue_);

        _recycleInsurance(user_, newClaimedValue_);
    }

    function redeemUSDT(
        address user_,
        bool isDelegate_,
        uint256 claimTotalAmount_,
        bytes32[] calldata merkleProof_
    ) external checkDayId lock {
        if (blackList[user_]) revert ErrorAccountError();
        _checkUser(user_, isDelegate_);
        require(block.timestamp > startTime, "Time error");

        uint256 merkleVersion_ = usdtMerkleData.merkleVersion;
        require(!userUSDTClaimedState[user_][merkleVersion_], "Claimed");
        uint256 claimedAmount_ = usdtMerkleClaimedAmounts[user_];
        require(claimedAmount_ < claimTotalAmount_, "Claimed");

        _verifyProof(user_, claimTotalAmount_, usdtMerkleData.merkleRoot, merkleProof_);

        uint256 claimAmount_ = claimTotalAmount_ - claimedAmount_;
        uint256 claimValue_ = claimAmount_;
        uint256 newClaimedValue_ = usersInfo[user_].claimedValue + claimValue_;
        require(newClaimedValue_ <= usersInfo[user_].toClaimValue, "Not Enough ToClaimValue");
        require(dayClaimUplimit >= claimAmount_, "Error");

        dayClaimUplimit -= claimAmount_;

        usersInfo[user_].claimedValue = newClaimedValue_;
        usdtMerkleClaimedAmounts[user_] = claimTotalAmount_;
        userUSDTClaimedState[user_][merkleVersion_] = true;
        IERC20Token(USDT).safeTransfer(user_, claimAmount_);

        emit EventRedeemUSDT(user_, claimAmount_, claimValue_, claimTotalAmount_, newClaimedValue_);

        _recycleInsurance(user_, newClaimedValue_);
    }

    function sellToken(uint256 amount_, address outToken_) external checkDayId lock {
         require(COMMUNITY.referrerOf(UID, msg.sender) != address(0), "No referrer");

        uint256 nvtAmount_ = _getXTOKENPriceWithUnitUSDT(amount_);
        require(IERC20Token(GODE).balanceOf(msg.sender) >= nvtAmount_, "Not Enough GODE");
        IERC20Token(XTOKEN).safeTransferFrom(msg.sender, address(this), amount_);
        IERC20Token(GODE).safeTransferFrom(msg.sender, address(this), nvtAmount_);

        uint256 newAmount_ = 0;
        if (outToken_ == OTHER) {
            newAmount_ = _swapXTOKENToOTHER(amount_, msg.sender);
        } else {
            revert("Token error");
        }
        IERC20Token(XTOKEN).sync();
        emit EventSellXTOKEN(msg.sender, amount_, nvtAmount_, newAmount_);
    }

    function insure(address user_, bool isDelegate_, uint256 insureId_) external checkDayId lock {
        _checkUser(user_, isDelegate_);
        require(bytes(ICommunity(COMMUNITY).userBindIds(UID, user_)).length > 0, "BindId error");
        require(stakeTime[user_] + 60*86400 < block.timestamp, "Time error");
        uint256 insurance_ = usersInfo[user_].insurance;
        uint256 claimedValue_ = usersInfo[user_].claimedValue;
        require(claimedValue_ < insurance_, "Not In the Condition");

        uint256 claimU_ = insurance_ - claimedValue_;
        IERC20Token(USDT).safeTransferFrom(INSURANCE_POOL, user_, claimU_);
        IERC20Token(GODE).safeTransferFrom(user_, address(this), usersInfo[user_].toClaimValue - claimedValue_);

        _reset(user_);

        emit EventInsure(user_, isDelegate_, claimU_, insurance_, insureId_);
    }

    function delegate(address user_) external {
        require(delegateAddress[msg.sender] == address(0), "Delegated Already");
        delegateAddress[msg.sender] = user_;
        delegateList[user_].add(msg.sender);
        emit EventDelegated(user_, msg.sender);
    }

    function cancelDelegate(address user_) external {
        require(delegateAddress[msg.sender] == user_, "Wrong Delegated Address");
        delegateAddress[msg.sender] = address(0);
        delegateList[user_].remove(msg.sender);
        emit EventUnDelegated(user_, msg.sender);
    }

    function initStake(uint256 amount_, address user_) external onlyNodePurchase checkDayId {
        uint256 power_ = _updateUserStakeData(user_, amount_);

        emit EventStake(user_, amount_, USDT, false, power_, 0, amount_, 0, block.timestamp);
    }

    function initNodeStake(address[] calldata usersList_, uint256 amount_) external onlyManager {
        uint256 len_ = usersList_.length;
        for (uint256 i = 0; i < len_; i++) {
            uint256 power_ = _updateUserStakeData(usersList_[i], amount_);

            emit EventStake(usersList_[i], amount_, USDT, false, power_, 0, amount_, 0, block.timestamp);
        }
    }

    function addNodeStake(address[] calldata usersList_, uint256 amount_) external onlyManager {
        uint256 len_ = usersList_.length;
        uint256 dayPower_ = dayPower;
        if (block.timestamp < startTime) {
            dayPower_ = 1e18;
        }
        for (uint256 i = 0; i < len_; i++) {
            address user_ = usersList_[i];
            uint256 power_ = amount_ * dayPower_ / 10**18;
            usersInfo[user_].hashPower += power_;

            usersInfo[user_].toClaimValue += amount_*3;
            IERC20Token(GODE).mint(user_, amount_*3);

        }
    }

    function deleteNodeStake(address[] calldata usersList_, uint256 amount_, uint256 dayPower_) external onlyManager {
        uint256 len_ = usersList_.length;
        for (uint256 i = 0; i < len_; i++) {
            address user_ = usersList_[i];
            uint256 power_ = amount_ * dayPower_ / 10**18;
            usersInfo[user_].hashPower -= power_;
            usersInfo[user_].toClaimValue -= amount_*3;
        }
    }

    function replaceNodeStake(address[2][] calldata usersList_) external onlyManager {
        uint256 len_ = usersList_.length;
        for (uint256 i = 0; i < len_; i++) {
            address oldUser_ = usersList_[i][0];
            address newUser_ = usersList_[i][1];
            require(usersInfo[oldUser_].hashPower > 0, "Old power error");
            require(usersInfo[newUser_].hashPower == 0, "New power error");
            usersInfo[newUser_] = usersInfo[oldUser_];

            uint256 newBal_ =  IERC20Token(GODE).balanceOf(newUser_);
            uint256 oldBal_ =  IERC20Token(GODE).balanceOf(oldUser_);
            IERC20Token(GODE).mint(newUser_, oldBal_ - newBal_);

            stakeTime[newUser_] = stakeTime[oldUser_];

            delete usersInfo[oldUser_];
        }
    }

    function updateMerkleRootXTOKEN(bytes32 merkleRoot_, uint256 merkleVersion_, uint256 newTotalReward_) external onlyRootManager {
        require(merkleRoot_ != "", "Merkle root error");
        require(newTotalReward_ >= merkleTotalReward, "New reward too less");
        require(merkleVersion_ > merkleVersion, "Version error");
        _checkNextMerkleUpdateTimes_();

        merkleRoot = merkleRoot_;
        uint256 addTotalReward_ = newTotalReward_ - merkleTotalReward;
        merkleTotalReward = newTotalReward_;
        merkleVersion = merkleVersion_;

        emit EventUpdateMerkleRootXTOKEN(merkleRoot_, merkleVersion_, newTotalReward_, addTotalReward_);
    }

    function updateMerkleRootUSDT(bytes32 merkleRoot_, uint256 merkleVersion_, uint256 newTotalReward_) external onlyRootManager {
        require(merkleRoot_ != "", "Merkle root error");


        require(newTotalReward_ >= usdtMerkleData.merkleTotalReward, "New reward too less");
        require(merkleVersion_ > usdtMerkleData.merkleVersion, "Version error");

        usdtMerkleData.merkleRoot = merkleRoot_;
        uint256 addTotalReward_ = newTotalReward_ - usdtMerkleData.merkleTotalReward;
        usdtMerkleData.merkleTotalReward = newTotalReward_;
        usdtMerkleData.merkleVersion = merkleVersion_;
        usdtMerkleData.nextMerkleUpdateTime += 86400;

        emit EventUpdateMerkleRootUSDT(merkleRoot_, merkleVersion_, newTotalReward_, addTotalReward_);
    }


    function setStartTime(uint256 time_) public onlyManager {
        startTime = time_;
    }

    function setCheckTime(uint256 time_) public onlyManager {
        checkTime = time_;
    }

    function setFeeRate(uint256 feeRate_) external onlyManager {
        require(feeRate_ <= FEE_RATE_BASE, "Value invalid");
        feeRate = feeRate_;
    }

    function refreshDayClaimUplimit() public onlyManager {
        dayClaimUplimit = IERC20Token(XTOKEN).balanceOf(address(this)) * 2 / 100;
    }

    function setNextMerkleUpdateTime(uint256 nextTimes_) external onlyManager {
        nextMerkleUpdateTime = nextTimes_;
    }

    function setUSDTNextMerkleUpdateTime(uint256 time_) external onlyManager {
        usdtMerkleData.nextMerkleUpdateTime = time_;
    }

    struct UserInfoResetParam {
        uint256 hashPower;
        uint256 toClaimValue;
        uint256 claimedValue;
        uint256 GODEBalance;
    }
    function resetUserInfo(address user_, UserInfoResetParam calldata oldInfo_, UserInfoResetParam calldata newInfo_) external onlyManager {
        require(newInfo_.GODEBalance >= oldInfo_.GODEBalance
            , "Param error");
        UserInfo memory info_ = usersInfo[user_];
        require(info_.hashPower == oldInfo_.hashPower
            && info_.toClaimValue == oldInfo_.toClaimValue
            && info_.claimedValue == oldInfo_.claimedValue
            , "");
        usersInfo[user_].hashPower = newInfo_.hashPower;
        usersInfo[user_].toClaimValue = newInfo_.toClaimValue;
        usersInfo[user_].claimedValue = newInfo_.claimedValue;
        uint256 bal_ = newInfo_.GODEBalance - oldInfo_.GODEBalance;
        if (bal_ > 0) {
            IERC20Token(GODE).mint(user_, bal_);
        }
    }

    function setBlackList(address[] calldata users_, bool state_) external onlyManager {
        uint256 len_ = users_.length;
        for(uint256 i=0;i<len_;i++) {
            blackList[users_[i]] = state_;
        }
    }

    function _checkNextMerkleUpdateTimes_() internal {
         uint256 nextMerkleUpdateTimes_ = nextMerkleUpdateTime;
         require(nextMerkleUpdateTimes_ < block.timestamp && nextMerkleUpdateTimes_ + 86400 > block.timestamp, "Time error");
         nextMerkleUpdateTime += 86400;
    }

    function _recycleInsurance(address user_, uint256 newClaimedValue_) internal {
        uint256 insurance_ = usersInfo[user_].insurance;

        if (insurance_ > 0 && newClaimedValue_ >= insurance_) {
            uint256 newXTOKENAmount_ = 0;
            uint256 power_ = insurance_ * dayPower / 10**18;
            uint256 systemPower_ = usersInfo[SYSTEM_WALLET].hashPower + power_;
            usersInfo[SYSTEM_WALLET].hashPower = systemPower_;
            usersInfo[user_].insurance = 0;

            emit EventInsuranceOver(user_, newClaimedValue_, insurance_, newXTOKENAmount_, power_, systemPower_);
        }
    }

    function _toLock() internal {
        _unlocked = 0;
    }

    function _toUnlock() internal {
        _unlocked = 1;
    }

    function _verifyProof(
        address user_,
        uint256 amount_,
        bytes32 root_,
        bytes32[] calldata merkleProof_
    ) internal pure {
        require(root_ != "", 'Root error');

        bytes32 leaf_ = keccak256(
            abi.encodePacked(user_, UID, amount_)
        );
        bool isValidProof_ = MerkleProof.verifyCalldata(
            merkleProof_,
            root_,
            leaf_
        );
        require(isValidProof_, 'Invalid proof');
    }

    function _updateUserStakeData(address user_, uint256 amount_) internal returns(uint256) {
        uint256 dayPower_ = dayPower;
        if (block.timestamp < startTime) {
            dayPower_ = 1e18;
        }
        uint256 power_ = amount_ * dayPower_ / 10**18;
        usersInfo[user_].hashPower += power_;

        usersInfo[user_].toClaimValue += amount_*3;
        IERC20Token(GODE).mint(user_, amount_*3);

        return power_;
    }

    function _checkUser(address user_, bool isDelegate_) internal view {
        if (!isDelegate_) {
            require(user_ == msg.sender, "Wrong Address");
        } else {
            require(delegateAddress[user_] == msg.sender, "Wrong Delegate Address");
        }
        require(COMMUNITY.referrerOf(UID, user_) != address(0), "No referrer");
    }

    function _swapOTHERToX(uint256 amount_, address recipient_) internal returns (uint256){
        address[] memory path_ = new address[](2);
        path_[0] = OTHER;
        path_[1] = XTOKEN;
        uint256 beforeBal_ = IERC20Token(XTOKEN).balanceOf(recipient_);
        uint256 minAmount_ = _getTokenPrice(LP_OTHER_X, OTHER, amount_) * 95 / 100;
        IUniswapV2Router(SWAP_ROUTER).swapExactTokensForTokensSupportingFeeOnTransferTokens(amount_, minAmount_, path_, recipient_, block.timestamp);
        return IERC20Token(XTOKEN).balanceOf(recipient_) - beforeBal_;
    }

    function _swapOTHERToUSDT(uint256 amount_, address recipient_) internal returns (uint256) {
        return IConvertPool(CONVERTPOOL).swapOTHERToUSDT(amount_, recipient_);
    }

    function _swapXTOKENToOTHER(uint256 amount_, address recipient_) internal returns (uint256) {
        address[] memory path_ = new address[](2);
        path_[0] = XTOKEN;
        path_[1] = OTHER;
        uint256 beforeBal_ = IERC20Token(OTHER).balanceOf(recipient_);
        uint256 minAmount_ = _getTokenPrice(LP_OTHER_X, XTOKEN, amount_) * 98 / 100;
        IUniswapV2Router(SWAP_ROUTER).swapExactTokensForTokensSupportingFeeOnTransferTokens(
            amount_, minAmount_, path_, recipient_, block.timestamp
        );
        return IERC20Token(OTHER).balanceOf(recipient_) - beforeBal_;
    }

    function _getXTOKENPriceWithUnitUSDT(uint256 amount_) internal view returns (uint256) {
        uint256 xPrice_ = _getTokenPrice(LP_OTHER_X, XTOKEN, amount_);
        return IConvertPool(CONVERTPOOL).tokensPrice() * xPrice_ / 1e18;

    }


    function _reset(address user_) internal {
        uint256 power_ = usersInfo[user_].hashPower;
        uint256 systemPower_ = usersInfo[SYSTEM_WALLET].hashPower + power_;
        usersInfo[SYSTEM_WALLET].hashPower = systemPower_;
        delete usersInfo[user_];
        emit EventReset(user_, power_, systemPower_);
    }

    function _chargeGEMFee(uint256 amount_) internal returns (uint256 feeAmount_) {
        feeAmount_ = (amount_ * feeRate) / FEE_RATE_BASE;
        if (feeAmount_ > 0) {
            feeAmount_ = _getTokenPrice(LP_GEM_USDT, USDT, feeAmount_);
            IERC20Token(GEM).safeTransferFrom(msg.sender, BLACK_HOLE, feeAmount_);
        }
        emit EventChargeGEMFee(msg.sender, feeAmount_, amount_);
    }

    function _getTokenPrice(address lp_, address tokenIn_, uint256 amount_) internal view returns (uint256) {
        address token0 = IUniswapV2Pair(lp_).token0();
        (uint256 reserveA, uint256 reserveB, ) = IUniswapV2Pair(lp_).getReserves();
        return tokenIn_ == token0 ? amount_ * reserveB / reserveA : amount_ * reserveA / reserveB;
    }

    function _checkDayId() internal {
        if (block.timestamp >= checkTime + 86400) {
            dayId++;
            dayPower = dayPower * POWER_GROWTH/100;
            checkTime += 86400;
            emit EventDayPowerUpdate(dayPower, dayId, block.timestamp, dayUSDTAmount, dayOTHERAmount, _getXTOKENPriceWithUnitUSDT(1e18));
            dayUSDTAmount = 0;
            dayOTHERAmount = 0;
            dayClaimUplimit = IERC20Token(XTOKEN).balanceOf(address(this)) * 2 / 100;
        }
    }

    function _onlyManager() internal view {
        require(hasRole(DEFAULT_ADMIN_ROLE, msg.sender), "Manager only");
    }

    function _onlyRootManager() internal view {
        require(hasRole(ROOT_MANAGER, msg.sender), "Manager only");
    }

    event EventUpdateMerkleRootXTOKEN(bytes32 merkleRoot, uint256 merkleVersion, uint256 newTotalReward, uint256 addReward);
    event EventDayPowerUpdate(uint256 DayPower,uint256 DayId, uint256 timestamp, uint256 dayUSDTAmount, uint256 dayOTHERAmount, uint256 prPrice);
    event EventUpdateUserInfo(address indexed user, UserInfo userInfo);

    event EventStake(
        address indexed user,
        uint256 amount,
        address token,
        bool isDelegate,
        uint256 addPower,
        uint256 addInsurance,
        uint256 usdtAmount,
        uint256 newXToken,
        uint256 curTime
    );
    event EventInsure(address indexed user, bool isDelegate, uint256 claimU, uint256 insuranceValue, uint256 insureId);
    event EventReset(address indexed user, uint256 addSystemPower, uint256 systemPower);
    event EventRedeemX(
        address indexed user,
        uint256 claimXAmount,
        uint256 addClaimUValue,
        uint256 merkleClaimedXTokenAmount,
        uint256 claimedUValue
    );
    event EventRedeemUSDT(
        address indexed user,
        uint256 claimUAmount,
        uint256 addClaimUValue,
        uint256 merkleClaimedUSDTAmount,
        uint256 claimedUValue
    );
    event EventSellXTOKEN(address user, uint256 XTOKENAmount, uint256 GODEAmount, uint256 OTHERAmount);
    event EventInsuranceOver(address indexed user, uint256 newClaimedValue, uint256 recycleInsuranceAmount, uint256 addXToken, uint256 systemAddPower, uint256 systemPower);
    event EventDelegated(address delegateAccount, address user);
    event EventUnDelegated(address delegateAccount, address user);
    event EventUpdateMerkleRootUSDT(bytes32 merkleRoot, uint256 merkleVersion, uint256 newTotalReward, uint256 addReward);
    event EventChargeGEMFee(address indexed user, uint256 feeAmount, uint256 amount);
}