// SPDX-License-Identifier: GPL-3.0
pragma solidity >=0.8.0;

import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";

interface IERC721NFT is IERC721 {
    function mint(address to_, uint256 typeId_) external returns(uint256 tokenId_);
}
