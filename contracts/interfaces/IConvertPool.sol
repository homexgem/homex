// SPDX-License-Identifier: GPL-2.0-or-later
pragma solidity >=0.8.0;

interface IConvertPool {
    function tokensPrice() external view returns ( uint256 );
    function swapOTHERToUSDT(uint256 amountIn_, address recipient_) external returns(uint256);
}