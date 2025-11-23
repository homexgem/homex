// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.19;

import {AccessControlUpgradeable} from "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";
import {IERC20Token} from "./interfaces/IERC20Token.sol";
import {SafeERC20Upgradeable} from "@openzeppelin/contracts-upgradeable/token/ERC20/utils/SafeERC20Upgradeable.sol";

contract Oracle is AccessControlUpgradeable {
    using SafeERC20Upgradeable for IERC20Token;

    bytes32 public constant PRICE_MANAGER = keccak256("PRICE_MANAGER");
    address public immutable OTHER;
    address public immutable USDT;
    address public immutable STAKEPOOL;
    /// @notice token => price (18)
    mapping(address => uint256) public tokensPrice;

    struct PriceLimit {
        uint256 priceMin;
        uint256 priceMax;
    }
    PriceLimit public otherPriceLimit; // min, max

    modifier onlyManager() {
        require(hasRole(DEFAULT_ADMIN_ROLE, msg.sender), "Manager only");
        _;
    }

    modifier onlyPriceManager() {
        require(hasRole(PRICE_MANAGER, msg.sender), "Price manager only");
        _;
    }

    modifier onlyStakePool() {
        require(msg.sender == STAKEPOOL, "StakePool only");
        _;
    }

    constructor (address OTHER_, address USDT_, address STAKEPOOL_) {
        require(OTHER_ != address(0), "OTHER ERROR");
        OTHER = OTHER_;
        require(USDT_ != address(0), "USDT ERROR");
        USDT = USDT_;
        require(STAKEPOOL_ != address(0), "STAKEPOOL ERROR");
        STAKEPOOL = STAKEPOOL_;
    }

    function initialize() public initializer {
        _setupRole(DEFAULT_ADMIN_ROLE, msg.sender);
    }

    function updatePrice(uint256 price_) external onlyPriceManager {
        require(price_ >= otherPriceLimit.priceMin && price_ <= otherPriceLimit.priceMax, "Price abnormal");
        tokensPrice[OTHER] = price_;

        emit EventUpdateTokenPrice(OTHER, price_);
    }

    function updateTokenPrice(address token_, uint256 price_) external onlyPriceManager {
        require(token_ != OTHER, "Token error");
        tokensPrice[token_] = price_;

        emit EventUpdateTokenPrice(token_, price_);
    }

    function setOTHERPriceLimit(uint256 priceMin_, uint256 priceMax_) external onlyManager {
        otherPriceLimit = PriceLimit(priceMin_, priceMax_);
    }

    function swapOTHERToUSDT(uint256 amountIn_, address recipient_) external onlyStakePool returns(uint256) {
        uint256 price_ = tokensPrice[OTHER];
        IERC20Token(OTHER).safeTransferFrom(msg.sender, address(this), amountIn_);
        uint256 amountOut_ = amountIn_ * price_ / 1e18;
        IERC20Token(USDT).safeTransfer(recipient_, amountOut_);
        emit EventSwapOTHERToUSDT(recipient_, amountIn_, amountOut_);
        return amountOut_;
    }

    event EventUpdateTokenPrice(address indexed token, uint256 price);
    event EventSwapOTHERToUSDT(address indexed recipient_, uint256 amountIn, uint256 amountOut);

}
