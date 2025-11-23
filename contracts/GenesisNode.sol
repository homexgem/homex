
pragma solidity ^0.8.19;

import {AccessControlUpgradeable} from "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";
import {ReentrancyGuardUpgradeable} from "@openzeppelin/contracts-upgradeable/security/ReentrancyGuardUpgradeable.sol";
import {IERC20Token} from "./interfaces/IERC20Token.sol";
import {SafeERC20Upgradeable} from "@openzeppelin/contracts-upgradeable/token/ERC20/utils/SafeERC20Upgradeable.sol";
import {IUniswapV2Router} from "./interfaces/uniswap/IUniswapV2Router.sol";
import {IUniswapV2Pair} from "./interfaces/uniswap/IUniswapV2Pair.sol";
import {IConvertPool} from "./interfaces/IConvertPool.sol";


contract GenesisNode is AccessControlUpgradeable, ReentrancyGuardUpgradeable {
    using SafeERC20Upgradeable for IERC20Token;


    bytes32 public constant REWARDPOOL = keccak256("REWARDPOOL");
    address public constant BLACK_HOLE = 0x000000000000000000000000000000000000dEaD;
    uint256 public constant FEE_RATE_BASE = 10000;
    uint256 public constant SIGN_IN_INTERVAL = 86400;


    address public immutable GEM;
    address public immutable USDT;
    address public immutable CH;
    address public immutable X;
    address public immutable GODE;
    address public immutable LP_X_CH;
    address public immutable LP_GEM_USDT;
    address public immutable SWAP_ROUTER;
    address public immutable CONVERTPOOL;

    
    mapping(uint256 => NodeConfig) public nodeConfigs;
    mapping(address => NodeData) public userNodes;
    mapping(address => uint256) public userUTBalance;
    uint256 public feeRate; 

    
    struct NodeConfig {
        uint256 worth;        
        uint256 signInNum;    
        uint256 claimDailyUT; 
        uint256 quotaGEM;     
    }

    struct NodeData {
        uint256 nodeId;           
        uint256 investAmount;     
        uint256 paymentType;      
        uint256 signedInNum;      
        uint256 purchaseTime;     
        uint256 lastUseQuotaTime; 
        uint256 lastSigninTime;   
    }

    struct NodeConfigData {
        uint256 nodeId;
        uint256 worth;
        uint256 signInNum;
        uint256 claimDailyUT;
        uint256 quotaGEM;
    }

    struct NodeInfoRet {
        uint256 nodeId;
        uint256 claimDailyUT;
        uint256 availableQuota;
        uint256 signedInNum;
        uint256 totalSignInNum;
        uint256 lastSigninTime;
        uint256 purchaseTime;
    }

    
    error ErrorInvalidZeroAddress();
    error ErrorCallerError();
    error ErrorNodeIdInvalid();
    error ErrorNodeNotPurchased();
    error ErrorNodeNotExpired();
    error ErrorNodeLevelTooLow();
    error ErrorSignInTooFrequent();
    error ErrorSignInCompleted();
    error ErrorInsufficientUT();
    error ErrorInsufficientQuota();
    error ErrorTokenNotSupported();
    error ErrorFeeRateInvalid();

    
    modifier onlyManager() {
        if (!hasRole(DEFAULT_ADMIN_ROLE, msg.sender)) revert ErrorCallerError();
        _;
    }

    
    modifier onlyRewardPool() {
        if (!(hasRole(REWARDPOOL, msg.sender) || hasRole(DEFAULT_ADMIN_ROLE, msg.sender))) revert ErrorCallerError();
        _;
    }

    
    constructor(
        address GEM_,
        address USDT_,
        address CH_,
        address X_,
        address GODE_,
        address LP_X_CH_,
        address LP_GEM_USDT_,
        address SWAP_ROUTER_,
        address CONVERTPOOL_
    ) {
        if (GEM_ == address(0)
            || USDT_ == address(0)
            || CH_ == address(0)
            || X_ == address(0)
            || GODE_ == address(0)
            || LP_X_CH_ == address(0)
            || LP_GEM_USDT_ == address(0)
            || SWAP_ROUTER_ == address(0)
            || CONVERTPOOL_ == address(0)
        ) revert ErrorInvalidZeroAddress();
        GEM = GEM_;
        USDT = USDT_;
        CH = CH_;
        X = X_;
        GODE = GODE_;
        LP_X_CH = LP_X_CH_;
        LP_GEM_USDT = LP_GEM_USDT_;
        SWAP_ROUTER = SWAP_ROUTER_;
        CONVERTPOOL = CONVERTPOOL_;
    }

    
    function initialize() public initializer {
        __AccessControl_init();
        __ReentrancyGuard_init();
        _setupRole(DEFAULT_ADMIN_ROLE, msg.sender);
        
        
        feeRate = 1000; 
        
        
        IERC20Token(USDT).approve(SWAP_ROUTER, type(uint256).max);
    }

    function investNode(uint256 nodeId_, uint256 paymentType_) external nonReentrant {
        uint256 worth_ = nodeConfigs[nodeId_].worth;
        if (worth_ == 0) revert ErrorNodeIdInvalid();

        address user_ = msg.sender;
        NodeData storage userNode_ = userNodes[user_];
        
        
        if (userNode_.nodeId > 0) {
            NodeConfig storage oldConfig_ = nodeConfigs[userNode_.nodeId];
            if (userNode_.signedInNum < oldConfig_.signInNum) revert ErrorNodeNotExpired();
            
            if (worth_ < oldConfig_.worth) revert ErrorNodeLevelTooLow();
        }

        uint256 tokenAmount_;
        uint256 feeAmount_;

        if (paymentType_ == 1) {
            
            tokenAmount_ = _getCHAmountByUSDT(worth_);
            IERC20Token(CH).safeTransferFrom(user_, BLACK_HOLE, tokenAmount_);
            
        } else if (paymentType_ == 2) {
            
            tokenAmount_ = _getTokenPrice(LP_X_CH, CH, _getCHAmountByUSDT(worth_));
            IERC20Token(X).safeTransferFrom(user_, address(this), tokenAmount_);
            IERC20Token(X).safeTransfer(BLACK_HOLE, tokenAmount_);
            IERC20Token(GODE).safeTransferFrom(user_, address(this), tokenAmount_);
        } else if (paymentType_ == 3) {
            
            if (userUTBalance[user_] < worth_) revert ErrorInsufficientUT();
            
            
            userUTBalance[user_] -= worth_;
            
            tokenAmount_ = worth_;


        } else {
            revert ErrorTokenNotSupported();
        }

        
        userNode_.nodeId = nodeId_;
        userNode_.investAmount = tokenAmount_;
        userNode_.paymentType = paymentType_;
        userNode_.signedInNum = 0;
        userNode_.purchaseTime = block.timestamp;
        userNode_.lastUseQuotaTime = block.timestamp;


        emit EventNodePurchased(user_, nodeId_, worth_, paymentType_, tokenAmount_, feeAmount_);
    }

    function signIn() external nonReentrant {
        NodeData storage userNode_ = userNodes[msg.sender];
        uint256 nodeId_ = userNode_.nodeId;
        if (nodeId_ == 0) revert ErrorNodeNotPurchased();

        uint256 signedInNum_ = userNode_.signedInNum;

        NodeConfig storage config_ = nodeConfigs[nodeId_];
        
        if (signedInNum_ >= config_.signInNum) revert ErrorSignInCompleted();

        uint256 lastSigninTime_ = userNode_.lastSigninTime;
        if (!(lastSigninTime_ + SIGN_IN_INTERVAL < block.timestamp)) {
            revert ErrorSignInTooFrequent();
        }

        bool isUsedQuota_ = userNode_.lastUseQuotaTime >= lastSigninTime_;
        
        
        signedInNum_ += 1;
        userNode_.signedInNum = signedInNum_;
        userNode_.lastSigninTime = block.timestamp;
        
        
        uint256 claimDailyUT_ = config_.claimDailyUT;
        userUTBalance[msg.sender] += claimDailyUT_;

        emit EventSignIn(msg.sender, nodeId_, claimDailyUT_, signedInNum_, isUsedQuota_);
    }

    function claimUT(uint256 amount_) external nonReentrant {
        if (amount_ == 0) revert ErrorInsufficientUT();
        if (userUTBalance[msg.sender] < amount_) revert ErrorInsufficientUT();

        
        uint256 feeAmount_ = _chargeGEMFee(amount_);

        
        uint256 utBalance_ = userUTBalance[msg.sender] - amount_;
        userUTBalance[msg.sender] = utBalance_;

        
        IERC20Token(USDT).safeTransfer(msg.sender, amount_);

        emit EventUTClaimed(msg.sender, utBalance_, amount_, feeAmount_);
    }

    function buyGEM(uint256 minGEMAmount_) external nonReentrant {
        address user_ = msg.sender;
        NodeData storage userNode_ = userNodes[user_];
        if (userNode_.nodeId == 0) {
            revert ErrorNodeNotPurchased();
        }

        NodeConfig memory config_ = nodeConfigs[userNode_.nodeId];
        
        
        if (_isUsedGEMQuota(userNode_)) revert ErrorInsufficientQuota();
        uint256 availableQuota_ = config_.quotaGEM;

        
        IERC20Token(USDT).safeTransferFrom(user_, address(this), availableQuota_);

        
        uint256 gemAmount_ = _swapUSDTToGEM(availableQuota_, minGEMAmount_ * 100 / 70);

        
        uint256 feeAmount_ = gemAmount_ * 30 / 100;
        IERC20Token(GEM).safeTransfer(user_, gemAmount_ - feeAmount_);
        IERC20Token(GEM).safeTransfer(GEM, feeAmount_);

        
        userNode_.lastUseQuotaTime = block.timestamp;

        emit EventGEMBought(user_, availableQuota_, gemAmount_);
    }

    function sendUTReward(address user_, uint256 amount_) external onlyRewardPool returns (uint256 utBalance_) {
        utBalance_ = userUTBalance[user_] + amount_;
        userUTBalance[user_] = utBalance_;
        emit EventAddUTReward(user_, amount_, utBalance_);
    }

    

    function _getCHAmountByUSDT(uint256 usdtValue_) internal view returns (uint256) {
        return usdtValue_ * 1e18 / IConvertPool(CONVERTPOOL).tokensPrice();
    }


    function _getTokenPrice(address lp_, address tokenIn_, uint256 amount_) internal view returns (uint256) {
        address token0 = IUniswapV2Pair(lp_).token0();
        (uint256 reserveA, uint256 reserveB, ) = IUniswapV2Pair(lp_).getReserves();
        return tokenIn_ == token0 ? amount_ * reserveB / reserveA : amount_ * reserveA / reserveB;
    }


    function _swapUSDTToGEM(uint256 usdtAmount_, uint256 minGEMAmount_) internal returns (uint256) {
        address[] memory path_ = new address[](2);
        path_[0] = USDT;
        path_[1] = GEM;
        
        uint256 beforeBalance_ = IERC20Token(GEM).balanceOf(address(this));
        
        IUniswapV2Router(SWAP_ROUTER).swapExactTokensForTokensSupportingFeeOnTransferTokens(
            usdtAmount_,
            minGEMAmount_,
            path_,
            address(this),
            block.timestamp
        );
        
        return IERC20Token(GEM).balanceOf(address(this)) - beforeBalance_;
    }

    function _chargeGEMFee(uint256 amount_) internal returns (uint256 feeAmount_) {
        feeAmount_ = (amount_ * feeRate) / FEE_RATE_BASE;
        if (feeAmount_ > 0) {
            feeAmount_ = _getTokenPrice(LP_GEM_USDT, USDT, feeAmount_);
            IERC20Token(GEM).safeTransferFrom(msg.sender, BLACK_HOLE, feeAmount_);
        }
    }


    function _isUsedGEMQuota(NodeData storage userNode_) internal view returns (bool) {
        
        
        if (userNode_.lastSigninTime > userNode_.lastUseQuotaTime) {
            return false;
        }
        
        return true;
    }

    

    function setNodeConfigs(NodeConfigData[] calldata configs_) external onlyManager {
        uint256 len_ = configs_.length;
        for (uint256 i = 0; i < len_; i++) {
            nodeConfigs[configs_[i].nodeId] = NodeConfig({
                worth: configs_[i].worth,
                signInNum: configs_[i].signInNum,
                claimDailyUT: configs_[i].claimDailyUT,
                quotaGEM: configs_[i].quotaGEM
            });
        }
        
        emit EventNodeConfigsSet(len_);
    }

    function setNodeConfigsQuota(uint256[] calldata nodeIds_, uint256[] calldata quotas_, uint256 rate_) external onlyManager {
        uint256 len_ = nodeIds_.length;
        for (uint256 i = 0; i < len_; i++) {
            nodeConfigs[nodeIds_[i]].quotaGEM = quotas_[i] * rate_ / 10000;
        }
    }


    function setFeeRate(uint256 feeRate_) external onlyManager {
        if (feeRate_ > FEE_RATE_BASE) {
            revert ErrorFeeRateInvalid();
        }
        feeRate = feeRate_;
        emit EventFeeRateSet(feeRate_);
    }


    function emergencyWithdraw(address token_, uint256 amount_) external onlyManager {
        IERC20Token(token_).safeTransfer(msg.sender, amount_);
        emit EventEmergencyWithdraw(token_, amount_);
    }

    
    function getGEMPrice() external view returns(uint256) {
        return _getTokenPrice(LP_GEM_USDT, GEM, 1e18);
    }


    function getNodeConfigs(uint256[] calldata nodeIds_) external view returns (NodeConfigData[] memory configs) {
        uint256 len_ = nodeIds_.length;
        configs = new NodeConfigData[](len_);
        for (uint256 i = 0; i < len_; i++) {
            NodeConfig memory config_ = nodeConfigs[nodeIds_[i]];
            configs[i] = NodeConfigData({
                nodeId: nodeIds_[i],
                worth: config_.worth,
                signInNum: config_.signInNum,
                claimDailyUT: config_.claimDailyUT,
                quotaGEM: config_.quotaGEM
            });
        }
    }

    function getUserNodeInfo(address user_) external view returns (NodeInfoRet memory nodeInfo) {
        NodeData storage userNode_ = userNodes[user_];
        if (userNode_.nodeId == 0) {
            return NodeInfoRet(0, 0, 0, 0, 0, 0, 0);
        }
        
        NodeConfig memory config_ = nodeConfigs[userNode_.nodeId];
        uint256 availableQuota_ = _isUsedGEMQuota(userNode_) ? 0:config_.quotaGEM;

        nodeInfo = NodeInfoRet({
            nodeId: userNode_.nodeId,
            claimDailyUT: config_.claimDailyUT,
            availableQuota: availableQuota_,
            signedInNum: userNode_.signedInNum,
            totalSignInNum: config_.signInNum,
            lastSigninTime: userNode_.lastSigninTime,
            purchaseTime: userNode_.purchaseTime
        });
    }

    
    event EventNodePurchased(
        address indexed user,
        uint256 indexed nodeId,
        uint256 worth,
        uint256 paymentType,
        uint256 tokenAmount,
        uint256 feeAmountGEM
    );
    
    event EventSignIn(
        address indexed user,
        uint256 indexed nodeId,
        uint256 utAmount,
        uint256 signedInNum,
        bool lastQuotaUsed
    );
    
    event EventUTClaimed(
        address indexed user,
        uint256 utBalance,
        uint256 amount,
        uint256 feeAmountGEM
    );
    
    event EventGEMBought(
        address indexed user,
        uint256 usdtAmount,
        uint256 gemAmount
    );
    event EventAddUTReward(
        address indexed user,
        uint256 reward,
        uint256 utBalance
    );
    
    event EventNodeConfigsSet(uint256 count);
    
    event EventFeeRateSet(uint256 feeRate);
    
    event EventEmergencyWithdraw(address token, uint256 amount);

}
