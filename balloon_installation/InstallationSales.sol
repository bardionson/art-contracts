// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

contract InstallationSales is ReentrancyGuard {

    address public immutable artistAddress;
    address public immutable galleryAddress;
    IERC721 public immutable installationDeed;
    uint256 public immutable deedId;
    uint256 public immutable price;

    bool public sold;

    constructor(
        address _artist,
        address _gallery,
        address _deedContract,
        uint256 _deedId,
        uint256 _price
    ) {
        require(_artist != address(0) && _gallery != address(0), "Invalid address");
        artistAddress = _artist;
        galleryAddress = _gallery;
        installationDeed = IERC721(_deedContract);
        deedId = _deedId;
        price = _price;
    }

    // Trustless Sale: 90% Artist, 10% Gallery, 0% Manager
    function buyInstallation() external payable nonReentrant {
        require(msg.value == price, "Incorrect ETH amount");
        require(!sold, "Already sold");

        sold = true;

        // 1. Calculate Immutable Splits
        uint256 galleryShare = (msg.value * 10) / 100; // 10%
        uint256 artistShare = msg.value - galleryShare; // 90%

        // 2. Transfer Funds (Push pattern acceptable for atomic sales contracts)
        (bool successG, ) = payable(galleryAddress).call{value: galleryShare}("");
        require(successG, "Gallery transfer failed");

        (bool successA, ) = payable(artistAddress).call{value: artistShare}("");
        require(successA, "Artist transfer failed");

        // 3. Transfer Deed to Buyer
        // Note: Artist must approve this contract on the Deed NFT first!
        installationDeed.safeTransferFrom(artistAddress, msg.sender, deedId);
    }
}