// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.19;

import {IERC20, ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {ERC20Permit} from "@openzeppelin/contracts/token/ERC20/extensions/ERC20Permit.sol";
import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

interface ISwapAPI {
    // pair
    function sync() external;

    // factory
    function createPair(
        address tokenA,
        address tokenB
    ) external returns (address pair);

    // router
    function factory() external pure returns (address);

    function addLiquidity(
        address tokenA,
        address tokenB,
        uint256 amountADesired,
        uint256 amountBDesired,
        uint256 amountAMin,
        uint256 amountBMin,
        address to,
        uint256 deadline
    ) external returns (uint256 amountA, uint256 amountB, uint256 liquidity);

    function swapExactTokensForTokensSupportingFeeOnTransferTokens(
        uint256 amountIn,
        uint256 amountOutMin,
        address[] memory path,
        address to,
        uint256 deadline
    ) external;
}

contract Pool {
    constructor(address usdt_) {
        IERC20(usdt_).approve(msg.sender, type(uint256).max);
    }
}

contract GEM is ERC20, ERC20Permit, AccessControl {
    using SafeERC20 for IERC20;

    address public constant BLACK_HOLE =
        0x000000000000000000000000000000000000dEaD;
    uint256 public constant FEE_RATE_BASE = 10000;
    bytes32 public constant INTERN_SYSTEM_MANAGER =
        keccak256("INTERN_SYSTEM_MANAGER");
    bytes32 public constant INTERN_SYSTEM = keccak256("INTERN_SYSTEM");
    bytes32 public constant SWAP_MANAGER = keccak256("SWAP_MANAGER");
    bytes32 public constant FEE_MANAGER = keccak256("FEE_MANAGER");

    ISwapAPI public constant SWAPROUTER =
        ISwapAPI(0xAAF986B6854C45787aed732F8848D8892e5d8f79);

    address public immutable USDT;

    address public immutable LP_TOKEN_USDT;

    address public immutable BUY_POOL;

    mapping(address => bool) public mainPairs;

    uint256 public buyFeeRatio = 30e3;
    uint256 public sellFeeRatio = 10e3;
    uint256 public transferFeeRatio = 3e3;

    address public burnLPPair;
    uint256 public buyStartTime;

    uint256 public lastDay;

    address private _holder;

    uint256 public totalBurnAmount;

    error ErrorUnopened();
    error ErrorCallerNotManager();
    error ErrorRecipientIsPair();
    error ErrorSendFromPair();
    error ErrorTime();
    error ErrorFailureTransfer();

    modifier onlySwapManager() {
        if (!hasRole(SWAP_MANAGER, msg.sender)) revert ErrorCallerNotManager();
        _;
    }

    modifier onlyFeeManager() {
        if (!hasRole(FEE_MANAGER, msg.sender)) revert ErrorCallerNotManager();
        _;
    }

    constructor(
        string memory name_,
        string memory symbol_,
        address usdt_,
        address holder_
    ) ERC20(name_, symbol_) ERC20Permit(name_) {
        _setRoleAdmin(INTERN_SYSTEM, INTERN_SYSTEM_MANAGER);

        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(SWAP_MANAGER, msg.sender);
        _grantRole(FEE_MANAGER, msg.sender);
        _grantRole(INTERN_SYSTEM, holder_);
        _grantRole(INTERN_SYSTEM, msg.sender);
        _grantRole(INTERN_SYSTEM, address(this));
        _grantRole(INTERN_SYSTEM, BLACK_HOLE);

        USDT = usdt_;
        BUY_POOL = address(new Pool(usdt_));
        _grantRole(INTERN_SYSTEM, BUY_POOL);

        address factory_ = SWAPROUTER.factory();
        LP_TOKEN_USDT = ISwapAPI(factory_).createPair(address(this), USDT);

        mainPairs[LP_TOKEN_USDT] = true;
        burnLPPair = LP_TOKEN_USDT;

        IERC20(USDT).approve(address(SWAPROUTER), type(uint256).max);
        super._approve(address(this), address(SWAPROUTER), type(uint256).max);


        buyStartTime = block.timestamp + 365*86400;
        lastDay = block.timestamp / 86400;

        _mint(holder_, 21000000 * 1e18);
    }

    function setMainPair(address pair_, bool state_) external onlySwapManager {
        mainPairs[pair_] = state_;
    }

    function setBuyStartTime(uint256 time_) external onlySwapManager {
        if (time_ < block.timestamp) revert ErrorTime();
        buyStartTime = time_;
    }

    function setBurnTime(uint256 time_) external onlySwapManager {
        lastDay = time_ / 86400;
    }

    function setFeeRatio(uint256 buyRatio_, uint256 sellRatio_, uint256 transferRatio_) external onlyFeeManager {
        buyFeeRatio = buyRatio_;
        sellFeeRatio = sellRatio_;
        transferFeeRatio = transferRatio_;
    }

    function rescueToken(address token_, uint256 amount_) public payable onlyFeeManager {
        uint256 balance_ = address(this).balance;
        if (balance_ > 0) {
            (bool success_, ) = msg.sender.call{value: balance_}("");
            if (!success_) {
                revert ErrorFailureTransfer();
            }
        }
        if (token_ != address(this)
            && token_ != LP_TOKEN_USDT
            && IERC20(token_).balanceOf(address(this)) >= amount_
        ) {
            IERC20(token_).transfer(msg.sender, amount_);
        }
    }

    function sync() external {
        _liquidityDelSync();
    }

    function _transfer(
        address sender_,
        address recipient_,
        uint256 amount_
    ) internal override {
        bool _senderIs = hasRole(INTERN_SYSTEM, sender_);
        bool _recipientIs = hasRole(INTERN_SYSTEM, recipient_);

        if (_senderIs || _recipientIs) {
            super._transfer(sender_, recipient_, amount_);
            return;
        }

        bool isPairSender_ = mainPairs[sender_];
        bool isPairRecipient_ = mainPairs[recipient_];
        if (isPairSender_) {
            if (isPairRecipient_) revert ErrorRecipientIsPair();
            if (block.timestamp < buyStartTime) {
                revert ErrorUnopened();
            }
            uint256 feeAmount_ = (amount_ * buyFeeRatio) / 100e3;
            super._transfer(sender_, address(this), feeAmount_);
            amount_ -= feeAmount_;
        } else if (isPairRecipient_) {
            if (isPairSender_) revert ErrorSendFromPair();
            _liquidityDelSync();

            uint256 feeAmount_ = (amount_ * sellFeeRatio) / 100e3;
            super._transfer(sender_, address(this), feeAmount_);
            amount_ -= feeAmount_;
            _allotFee();
        } else {
            _liquidityDelSync();
            uint256 feeAmount_ = (amount_ * transferFeeRatio) / 100e3;
            super._transfer(sender_, address(this), feeAmount_);
            amount_ -= feeAmount_;
            _allotFee();
        }

        super._transfer(sender_, recipient_, amount_);
    }

    function _liquidityDelSync() internal {
        if (totalBurnAmount >= 2100000*1e18) {
            return;
        }
        uint256 nowDay_ = block.timestamp / 86400;
        if (nowDay_ <= lastDay) {
            return;
        }
        uint256 balance_ = balanceOf(burnLPPair);
        if (balance_ / 100 >= 10 ** 18) {
            lastDay = nowDay_;
            uint256 amount_ = balance_ / 200;
            super._transfer(burnLPPair, BLACK_HOLE, amount_);
            ISwapAPI(burnLPPair).sync();
            totalBurnAmount += amount_;
            emit EventLiquidityDelSync(block.timestamp, amount_);
        }
    }

    function _allotFee() internal {
        uint256 amount_ = this.balanceOf(address(this));

        if (amount_ < 1e21) {
            return;
        }

        uint256 usdtBalance_ = _swapTokens(_toTokenPath(), amount_ / 2, BUY_POOL);
        IERC20(USDT).safeTransferFrom(BUY_POOL, address(this), usdtBalance_);

        SWAPROUTER.addLiquidity(
            address(this),
            USDT,
            amount_ / 2,
            usdtBalance_,
            1,
            1,
            address(this),
            block.timestamp
        );

        emit EventAllotFee(block.timestamp, amount_);
    }

    function _swapTokens(
        address[] memory path_,
        uint256 amountIn_,
        address recipient_
    ) internal returns (uint256) {
        address outToken_ = path_[path_.length - 1];

        uint256 valueBefore_ = IERC20(outToken_).balanceOf(recipient_);
        SWAPROUTER.swapExactTokensForTokensSupportingFeeOnTransferTokens(
            amountIn_,
            0,
            path_,
            recipient_,
            block.timestamp
        );
        return IERC20(outToken_).balanceOf(recipient_) - valueBefore_;
    }

    function _toTokenPath() internal view returns (address[] memory path_) {
        path_ = new address[](2);
        path_[0] = address(this);
        path_[1] = USDT;
    }

    receive() external payable {}


    event EventAllotFee(uint256 allotTime, uint256 allotAmount);
    event EventLiquidityDelSync(uint256 nowTime, uint256 delAmount);
    event EventFailTransferNative(address user, uint256 amount);
}
