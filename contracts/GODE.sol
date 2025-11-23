// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import "@openzeppelin/contracts/token/ERC20/extensions/ERC20Burnable.sol";
import '@openzeppelin/contracts/access/Ownable.sol';

contract GODE is ERC20Burnable, Ownable {
    address public keeper;
    mapping(address => bool) public checkAddress;
    bool public isLimit;

    constructor(string memory name_, string memory symbol_)
        ERC20(name_, symbol_)
    {
        keeper = msg.sender;
        isLimit = true;
    }

    modifier onlyKeeper() {
        require(keeper == msg.sender, "Keeper only");
        _;
    }

    function _transfer(
        address from_,
        address to_,
        uint256 amount_
    ) internal override {
        require(!isLimit || (checkAddress[to_]||checkAddress[from_]), "Limit") ;
        super._transfer(from_, to_, amount_);
    }

    function mint(address addr,uint256 amount) external onlyKeeper {
        _mint(addr, amount);
    }

    function setIsLimit() external onlyOwner {
        isLimit = !isLimit;
    }

    function setCheckAddress(address addr_, bool state_) external onlyOwner {
        checkAddress[addr_] = state_;
    }

    function burn(uint256 amount_) public override onlyKeeper {
        super.burn(amount_);
    }

    function burnFrom(address account_, uint256 amount_) public override onlyKeeper {
        super.burnFrom(account_, amount_);
    }

    function transferKeeper(address account_) external onlyKeeper {
        require(account_ != address(0), "Invalid zero address");
        keeper = account_;
    }

}
