// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/utils/Address.sol";
import "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";
import "@openzeppelin/contracts/utils/cryptography/MessageHashUtils.sol";
import "@openzeppelin/contracts/token/ERC721/IERC721.sol";

// --- INTERFACE ---
// We need this to talk to the Art Contract
interface IBalloonsArt {
    function mint(address to, string memory uri) external;
}

contract BalloonsManager is ReentrancyGuard, Ownable { 
    using Address for address payable;
    using ECDSA for bytes32;
    using MessageHashUtils for bytes32;

    // --- ROLES & CONFIGURATION ---
    address public immutable ARTIST_WALLET;
    address public machineSigner;
    IBalloonsArt public artContract;
    address public galleryAddress;

    // --- DEED TRACKING ---
    IERC721 public deedContract;
    uint256 public deedId;
    bool public deedSold;

    // --- STORAGE ---
    // Maps signature -> used status (Prevents replay attacks)
    mapping(bytes => bool) public usedSignatures;

    // Collector balance tracking
    mapping(address => uint256) public collectorBalance;

    // Financial Cuts (Percentages)
    uint256 public artistCut;
    uint256 public galleryCut;
    uint256 public collectorCut;
    uint256 public bundleDiscount;

    // --- STRUCTS & EVENTS ---
    struct ProposedTerms {
        uint256 artistCut;
        uint256 galleryCut;
        uint256 collectorCut;
        uint256 bundleDiscount;
        uint256 proposedAt;
    }

    ProposedTerms public latestProposedTerms;
    uint256 public constant TERMS_ACCEPT_DELAY = 24 hours;

    event TermsProposed(uint256 artistCut, uint256 galleryCut, uint256 collectorCut, uint256 bundleDiscount);
    event TermsAccepted(uint256 artistCut, uint256 galleryCut, uint256 collectorCut, uint256 bundleDiscount);
    event Purchase(address indexed buyer, string uri, uint256 price);
    event PurchaseBundle(address indexed buyer, string[] uris, uint256 totalPrice);
    event Refund(address indexed buyer, uint256 amount);
    event DeedSoldStatusUpdated(bool sold);
    event CollectorWithdrawal(address indexed collector, uint256 amount);

    constructor(
        address _artistWallet,
        address _machineSigner,
        address _artContract,
        address _galleryAddress,
        address _initialOwner,
        address _deedContract,
        uint256 _deedId
    ) Ownable(_initialOwner) {
        require(_artistWallet != address(0), "Zero address");
        require(_machineSigner != address(0), "Zero address");
        require(_artContract != address(0), "Zero address");
        require(_galleryAddress != address(0), "Zero address");
        require(_deedContract != address(0), "Zero address");

        ARTIST_WALLET = _artistWallet;
        machineSigner = _machineSigner;
        artContract = IBalloonsArt(_artContract);
        galleryAddress = _galleryAddress;
        deedContract = IERC721(_deedContract);
        deedId = _deedId;
        deedSold = false;

        // Initialize with default splits
        // Before deed sale: 70% Artist, 10% Gallery, 20% Collector
        artistCut = 70;
        galleryCut = 10;
        collectorCut = 20;
        bundleDiscount = 10; // 10% discount for bundles
    }

    // --- DEED MANAGEMENT ---

    /**
    * @notice Update deed sold status
    * Called after the installation is sold via auction
    * Changes splits to: 50% Artist, 0% Gallery, 50% Collector
    */
    function markDeedAsSold() external onlyOwner {
        require(!deedSold, "Deed already marked as sold");
        deedSold = true;

        // Update splits to post-sale percentages
        // Gallery gets 0%, Artist and Collector split 50/50
        artistCut = 50;
        galleryCut = 0;
        collectorCut = 50;

        emit DeedSoldStatusUpdated(true);
    }

    /**
    * @notice Get current deed owner (the collector)
    */
    function getCurrentCollector() public view returns (address) {
        try deedContract.ownerOf(deedId) returns (address owner) {
            return owner;
        } catch {
            return address(0);
        }
    }

    // --- GOVERNANCE ---

    function proposeTerms(
        uint256 _artistCut,
        uint256 _galleryCut,
        uint256 _collectorCut,
        uint256 _bundleDiscount
    ) external onlyOwner {
        require(_artistCut + _galleryCut + _collectorCut == 100, "Cuts must sum to 100");
        require(_bundleDiscount <= 100, "Discount cannot exceed 100%");

        latestProposedTerms = ProposedTerms({
            artistCut: _artistCut,
            galleryCut: _galleryCut,
            collectorCut: _collectorCut,
            bundleDiscount: _bundleDiscount,
            proposedAt: block.timestamp
        });

        emit TermsProposed(_artistCut, _galleryCut, _collectorCut, _bundleDiscount);
    }

    function acceptTerms() external onlyOwner {
        require(
            block.timestamp >= latestProposedTerms.proposedAt + TERMS_ACCEPT_DELAY,
            "Terms delay not elapsed"
        );

        artistCut = latestProposedTerms.artistCut;
        galleryCut = latestProposedTerms.galleryCut;
        collectorCut = latestProposedTerms.collectorCut;
        bundleDiscount = latestProposedTerms.bundleDiscount;

        emit TermsAccepted(artistCut, galleryCut, collectorCut, bundleDiscount);
    }

    // --- PURCHASING FUNCTIONS ---

    /**
    * @notice Buy a single balloon.
    * @param uri The IPFS link (e.g., "ipfs://Qm...")
    * @param price The price in Wei
    * @param signature ECDSA signature from the machine authorizing this specific mint
    */
    function purchase(
        string memory uri,
        uint256 price,
        bytes memory signature
    ) external payable nonReentrant {
        require(msg.value >= price, "Insufficient payment");
        require(!usedSignatures[signature], "Signature already used");

        // 1. VERIFY SIGNATURE (Security Fix)
        // We hash (Buyer + URI + Price) to ensure this voucher is locked to this user
        bytes32 hash = keccak256(abi.encodePacked(msg.sender, uri, price));
        bytes32 ethSignedMessageHash = hash.toEthSignedMessageHash();

        address signer = ethSignedMessageHash.recover(signature);
        require(signer == machineSigner, "Invalid Machine Signature");

        // 2. MARK AS USED
        usedSignatures[signature] = true;

        // 3. MINT NFT (Functionality Fix)
        artContract.mint(msg.sender, uri);

        // 4. DISTRIBUTE FUNDS
        _distributeRevenue(price);
        _refundExcess(price);

        emit Purchase(msg.sender, uri, price);
    }

    /**
    * @notice Buy a bundle (3 images + 1 video).
    * @param uris Array of 4 IPFS links
    * @param totalPrice The total discounted price
    * @param signature Single signature authorizing the whole batch
    */
    function purchaseBundle(
        string[] memory uris,
        uint256 totalPrice,
        bytes memory signature
    ) external payable nonReentrant {
        require(msg.value >= totalPrice, "Insufficient payment");
        require(!usedSignatures[signature], "Signature already used");

        // 1. VERIFY SIGNATURE
        // Note: We use abi.encode() for arrays, not encodePacked, to avoid collisions
        bytes32 hash = keccak256(abi.encode(msg.sender, uris, totalPrice));
        bytes32 ethSignedMessageHash = hash.toEthSignedMessageHash();

        address signer = ethSignedMessageHash.recover(signature);
        require(signer == machineSigner, "Invalid Machine Signature");

        // 2. MARK AS USED
        usedSignatures[signature] = true;

        // 3. BATCH MINT
        for (uint256 i = 0; i < uris.length; i++) {
            artContract.mint(msg.sender, uris[i]);
        }

        // 4. DISTRIBUTE FUNDS
        _distributeRevenue(totalPrice);
        _refundExcess(totalPrice);

        emit PurchaseBundle(msg.sender, uris, totalPrice);
    }

    // --- FINANCIAL INTERNALS ---

    function _distributeRevenue(uint256 amount) internal {
        if (amount == 0) return;

        uint256 artistAmount = (amount * artistCut) / 100;
        uint256 galleryAmount = (amount * galleryCut) / 100;
        uint256 collectorAmount = (amount * collectorCut) / 100;

        // Push payments to artist and gallery
        if (artistAmount > 0) {
            payable(ARTIST_WALLET).sendValue(artistAmount);
        }
        if (galleryAmount > 0) {
            payable(galleryAddress).sendValue(galleryAmount);
        }

        // Accumulate collector balance (they withdraw later)
        if (collectorAmount > 0) {
            address currentCollector = getCurrentCollector();
            if (currentCollector != address(0)) {
                collectorBalance[currentCollector] += collectorAmount;
            }
        }
    }

    function _refundExcess(uint256 price) internal {
        if (msg.value > price) {
            uint256 refund = msg.value - price;
            payable(msg.sender).sendValue(refund);
            emit Refund(msg.sender, refund);
        }
    }

    // --- COLLECTOR WITHDRAWALS ---

    /**
    * @notice Collector withdraws their accumulated balance
    * Only the current deed owner can withdraw
    */
    function collectorWithdraw() external nonReentrant {
        address collector = msg.sender;
        uint256 balance = collectorBalance[collector];

        require(balance > 0, "No balance to withdraw");
        require(collector == getCurrentCollector(), "Only current deed owner can withdraw");

        collectorBalance[collector] = 0;
        payable(collector).sendValue(balance);

        emit CollectorWithdrawal(collector, balance);
    }

    /**
    * @notice Get collector's pending balance
    */
    function getCollectorBalance(address _collector) external view returns (uint256) {
        return collectorBalance[_collector];
    }

    // --- OWNER FUNCTIONS ---

    // Withdraw any remaining contract balance (machine operating capital)
    function withdrawContractBalance() external onlyOwner nonReentrant {
        uint256 balance = address(this).balance;
        require(balance > 0, "No funds to withdraw");
        payable(owner()).sendValue(balance);
    }

    // Allow contract to receive ETH
    receive() external payable {}
}