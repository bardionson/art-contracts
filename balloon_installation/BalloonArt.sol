// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/utils/Base64.sol";
import "@openzeppelin/contracts/utils/Strings.sol";
import "@openzeppelin/contracts/interfaces/IERC2981.sol";

contract BalloonsArt is ERC721, Ownable, IERC2981 {
    using Strings for uint256;

    // Counter
    uint256 public totalSupply;

    // The Manager Contract (The only one allowed to mint)
    address public managerContract;

    // Royalty Configuration
    address public royaltyRecipient;
    uint96 public royaltyPercentage; // In basis points (e.g., 500 = 5%)

    // Storage
    mapping(uint256 => string) private _tokenURIs;

    // Preservation: Store FULL JSON strings if desired
    mapping(uint256 => string) private _onChainJson;
    mapping(uint256 => bool) public isOnChain;

    // --- EVENTS ---
    event RoyaltySet(address indexed recipient, uint96 percentage);
    event TokenURIUpdated(uint256 indexed tokenId, string newUri);
    event TokenOnChainJsonUpdated(uint256 indexed tokenId, string newJson);

    constructor() ERC721("Balloons In The Sky", "BITS") Ownable(msg.sender) {
        // Default royalty: 5% (500 basis points)
        royaltyPercentage = 500;
    }

    function setManager(address _manager) external onlyOwner {
        managerContract = _manager;
    }

    modifier onlyManager() {
        require(msg.sender == managerContract, "Caller is not the Manager");
        _;
    }

    // --- ROYALTY FUNCTIONS ---

    /**
    * @notice Set royalty information for all tokens
    * @param _recipient Address to receive royalties
    * @param _percentage Royalty percentage in basis points (e.g., 500 = 5%)
    */
    function setRoyalty(address _recipient, uint96 _percentage) external onlyOwner {
        require(_recipient != address(0), "Invalid recipient");
        require(_percentage <= 10000, "Royalty cannot exceed 100%"); // Max 100%

        royaltyRecipient = _recipient;
        royaltyPercentage = _percentage;

        emit RoyaltySet(_recipient, _percentage);
    }

    /**
    * @notice ERC2981 royalty standard implementation
    * Called by marketplaces to determine royalty amounts
    */
    function royaltyInfo(uint256 _tokenId, uint256 _salePrice)
        external
        view
        override
        returns (address receiver, uint256 royaltyAmount)
    {
        _requireOwned(_tokenId);

        uint256 royalty = (_salePrice * royaltyPercentage) / 10000;
        return (royaltyRecipient, royalty);
    }

    /**
    * @notice Check if contract supports ERC2981
    */
    function supportsInterface(bytes4 interfaceId)
        public
        view
        override(ERC721, IERC165)
        returns (bool)
    {
        return interfaceId == type(IERC2981).interfaceId || super.supportsInterface(interfaceId);
    }

    // --- MINTING FUNCTIONS ---

    // Option A: Standard IPFS Mint
    function mint(address to, string memory uri) external onlyManager {
        totalSupply++;
        uint256 tokenId = totalSupply;
        _safeMint(to, tokenId);
        _tokenURIs[tokenId] = uri;
        isOnChain[tokenId] = false;
    }

    // Option B: Full On-Chain JSON Mint (Preservation Mode)
    // The 'jsonString' is the full {"name": "...", "image": "..."} string
    function mintOnChain(address to, string memory jsonString) external onlyManager {
        totalSupply++;
        uint256 tokenId = totalSupply;
        _safeMint(to, tokenId);
        _onChainJson[tokenId] = jsonString;
        isOnChain[tokenId] = true;
    }

    // --- UPDATE URI FUNCTIONS ---

    /**
    * @notice Update IPFS URI for an existing token
    * Only owner can update
    */
    function updateTokenURI(uint256 tokenId, string memory newUri) external onlyOwner {
        _requireOwned(tokenId);
        require(!isOnChain[tokenId], "Cannot update on-chain JSON via this function");

        _tokenURIs[tokenId] = newUri;
        emit TokenURIUpdated(tokenId, newUri);
    }

    /**
    * @notice Update on-chain JSON for an existing token
    * Only owner can update
    */
    function updateTokenOnChainJson(uint256 tokenId, string memory newJson) external onlyOwner {
        _requireOwned(tokenId);
        require(isOnChain[tokenId], "Token is not on-chain, use updateTokenURI instead");

        _onChainJson[tokenId] = newJson;
        emit TokenOnChainJsonUpdated(tokenId, newJson);
    }

    /**
    * @notice Convert IPFS token to on-chain JSON
    * Only owner can do this
    */
    function convertToOnChain(uint256 tokenId, string memory jsonString) external onlyOwner {
        _requireOwned(tokenId);
        require(!isOnChain[tokenId], "Token already on-chain");

        isOnChain[tokenId] = true;
        _onChainJson[tokenId] = jsonString;
        delete _tokenURIs[tokenId];

        emit TokenOnChainJsonUpdated(tokenId, jsonString);
    }

    /**
    * @notice Convert on-chain JSON token to IPFS
    * Only owner can do this
    */
    function convertToIPFS(uint256 tokenId, string memory ipfsUri) external onlyOwner {
        _requireOwned(tokenId);
        require(isOnChain[tokenId], "Token is already IPFS");

        isOnChain[tokenId] = false;
        _tokenURIs[tokenId] = ipfsUri;
        delete _onChainJson[tokenId];

        emit TokenURIUpdated(tokenId, ipfsUri);
    }

    // --- METADATA LOGIC ---

    function tokenURI(uint256 tokenId) public view override returns (string memory) {
        _requireOwned(tokenId);

        if (isOnChain[tokenId]) {
            // Construct Base64 Data URI
            return string(
                abi.encodePacked(
                    "data:application/json;base64,",
                    Base64.encode(bytes(_onChainJson[tokenId]))
                )
            );
        } else {
            // Return standard IPFS link
            return _tokenURIs[tokenId];
        }
    }
}