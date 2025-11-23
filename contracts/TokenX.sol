// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "@openzeppelin/contracts/token/ERC20/extensions/ERC20Permit.sol";
import '@openzeppelin/contracts/access/Ownable.sol';

interface ISwapPair {
    function sync() external;
}

interface ISwapFactory {
    function createPair(address tokenA, address tokenB) external returns (address pair);
}

contract TokenX is ERC20Permit, Ownable{
    uint256 public constant FEE_RATE_BASE = 10000;
    uint256 public constant FREE_TRADE_AMOUNT = 21000000*1e18;
    address public constant BLACK_HOLE = 0x000000000000000000000000000000000000dEaD;

    address public keeper;
    address public swapAddress;
    mapping(address => bool) public checkAddress;

    uint256 public burnFee = 5500;

    uint256 public burnTime;
    uint256 public burnAmount;
    uint256 public lpBurnFee = 5;

    constructor(
        string memory name_,
        string memory symbol_,
        address ownerAddress_
    ) ERC20Permit(name_) ERC20(name_, symbol_)
    {
        require(ownerAddress_ != address(0), "Invalid zero address");

        _mint(ownerAddress_, 2 * 1e8 * 1e18);
        checkAddress[ownerAddress_] = true;
        keeper = msg.sender;
        burnTime = (block.timestamp / 86400) * 86400 - 28800;
    }
 
    modifier onlyKeeper(){
        require(keeper == msg.sender, "Keeper only");
        _;
    }

    function _transfer(
        address from_,
        address to_,
        uint256 amount_
    ) internal override {
        require(from_ != address(0), "ERC20: transfer from the zero address");
        require(to_ != address(0), "ERC20: transfer to the zero address");
        if(from_ != swapAddress && to_ != swapAddress){
            _sync();
        } else {
            _tokenAttenuateInLP();
        }
        if (amount_ == 0) {
            super._transfer(from_, to_, 0);
            return;
        }

        if(totalSupply() >= FREE_TRADE_AMOUNT){
           require(checkAddress[to_]||checkAddress[from_],"ERC20: Free transfer will open after totalSupply is less than 21M") ;
        }

        if(to_ == swapAddress){
            burnAmount = amount_ * burnFee / FEE_RATE_BASE;
            emit EventPendingBurnAmount(from_, to_, amount_, burnAmount);
        }

        super._transfer(from_, to_, amount_);
    }

    function sync() external {
        _sync();
    }

    function _sync() internal {
        _tokenAttenuateInLP();
        if(burnAmount > 0 && balanceOf(swapAddress) > burnAmount){
            super._transfer(swapAddress, BLACK_HOLE, burnAmount);
            burnAmount = 0;
            ISwapPair(swapAddress).sync();
            emit EventToSync(swapAddress, burnAmount);
        }
    }

    function _tokenAttenuateInLP() internal {
        if(block.timestamp > burnTime + 86400) {
            uint256 balance_ = balanceOf(swapAddress);
            burnTime += 86400;
            if (balance_ > 0) {
                uint256 amount_ = balance_ * lpBurnFee / 10000;
                burnAmount += amount_;
                emit EventToAddBurnAmount(swapAddress, burnTime, burnAmount);
            }
        }
    }

    function setCheckAddress(address addr_, bool value_) external onlyKeeper {
        checkAddress[addr_] = value_;
        emit CheckAddressSet(addr_, value_);
    }

    function setSwapAddress(address addr_) external onlyKeeper {
        require(addr_ != address(0), "Invalid zero address");
        swapAddress = addr_;
        emit SwapAddressSet(addr_);
    }

    function setBurnTime(uint256 time_) external onlyKeeper {
        burnTime = time_;
    }

    function setBurnFee(uint256 fee_) external onlyKeeper {
        require(fee_ <= FEE_RATE_BASE, "Exceed limit");
        burnFee = fee_;
        emit BurnFeeSet(fee_);
    }

    function setLpBurnFee(uint256 fee_) external onlyKeeper {
        require(fee_ <= FEE_RATE_BASE, "Exceed limit");
        lpBurnFee = fee_;
        emit BurnLPFeeSet(fee_);
    }

    function transferKeeper(address account_) external onlyKeeper {
        require(account_ != address(0), "Invalid zero address");
        keeper = account_;
    }

    event CheckAddressSet(address addr, bool value);
    event SwapAddressSet(address addr);
    event BurnFeeSet(uint256 fee);
    event BurnLPFeeSet(uint256 fee);
    event EventToSync(address swapAddress, uint256 burnAmount);
    event EventPendingBurnAmount(address from, address to, uint256 amount, uint256 burnAmount);
    event EventToAddBurnAmount(address lp, uint256 burnTime, uint256 burnAmount);
}
