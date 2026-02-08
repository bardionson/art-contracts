// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/token/common/ERC2981.sol";

contract InstallationDeed is ERC721, ERC2981, Ownable {

    uint256 public constant MAX_SUPPLY = 1;
    uint256 public totalSupply = 0;
    
    // Storage for the Metadata Link
    string public baseURI;

    constructor() 
        ERC721("Balloons In The Sky Installation Deed", "DEED") 
        Ownable(msg.sender) 
    {
        // Default: 5% Royalty to the Deployer (You)
        // 500 basis points = 5%
        _setDefaultRoyalty(msg.sender, 500); 
    }

    // --- MINTING ---
    function mint() external onlyOwner {
        require(totalSupply < MAX_SUPPLY, "Deed already minted");
        totalSupply++;
        _safeMint(msg.sender, 1);
    }
    
    // --- 1. UPDATE METADATA (The "setTokenUri" equivalent) ---
    // Example: "ipfs://QmYourMetadataFolder/"
    function setBaseURI(string memory _newBaseURI) external onlyOwner {
        baseURI = _newBaseURI;
    }

    function _baseURI() internal view override returns (string memory) {
        return baseURI;
    }

    // --- 2. UPDATE ROYALTY & RECIPIENT ---
    // Example: receiver = 0xGalleryAddress, feeNumerator = 1000 (10%)
    function setRoyaltyInfo(address receiver, uint96 feeNumerator) external onlyOwner {
        _setDefaultRoyalty(receiver, feeNumerator);
    }

    // --- BOILERPLATE (Required) ---
    function supportsInterface(bytes4 interfaceId)
        public
        view
        override(ERC721, ERC2981)
        returns (bool)
    {
        return super.supportsInterface(interfaceId);
    }
}