// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/**
 * @title GalleryAuction
 * @dev Ascending auction for the installation deed NFT
 * Runs independently from BalloonsManager (individual balloon sales)
 * Winner receives the deed; funds split 90% Artist, 10% Gallery
 */
contract GalleryAuction is ReentrancyGuard {

    // --- AUCTION STATE ---
    IERC721 public immutable installationDeed;
    uint256 public immutable deedId;

    address public highestBidder;
    uint256 public highestBid;
    uint256 public auctionEndTime;
    bool public auctionEnded;

    address public immutable artistAddress;
    address public immutable galleryAddress;

    // Refund mapping for outbid bidders
    mapping(address => uint256) public pendingReturns;

    // --- EVENTS ---
    event HighestBidIncreased(address indexed bidder, uint256 amount);
    event AuctionEnded(address indexed winner, uint256 amount);
    event RefundProcessed(address indexed bidder, uint256 amount);

    /**
     * @notice Initialize the auction
     * @param _deedContract Address of the ERC721 deed contract
     * @param _deedId Token ID of the installation deed
     * @param _artistAddress Recipient of 90% of proceeds
     * @param _galleryAddress Recipient of 10% of proceeds
     * @param _biddingTime Duration in seconds (e.g., 604800 = 7 days)
     */
    constructor(
        address _deedContract,
        uint256 _deedId,
        address _artistAddress,
        address _galleryAddress,
        uint256 _biddingTime
    ) {
        require(_artistAddress != address(0) && _galleryAddress != address(0), "Invalid address");
        require(_biddingTime > 0, "Bidding time must be positive");

        installationDeed = IERC721(_deedContract);
        deedId = _deedId;
        artistAddress = _artistAddress;
        galleryAddress = _galleryAddress;
        auctionEndTime = block.timestamp + _biddingTime;
    }

    // --- BIDDING ---

    /**
     * @notice Place a bid on the installation
     * Must be higher than the current highest bid
     */
    function bid() external payable nonReentrant {
        require(block.timestamp < auctionEndTime, "Auction has ended");
        require(msg.value > highestBid, "Bid must be higher than current highest");

        // Refund previous highest bidder
        if (highestBidder != address(0)) {
            pendingReturns[highestBidder] += highestBid;
        }

        highestBidder = msg.sender;
        highestBid = msg.value;

        emit HighestBidIncreased(msg.sender, msg.value);
    }

    /**
     * @notice Withdraw outbid amount
     * Called by bidders who were outbid
     */
    function withdraw() external nonReentrant {
        uint256 amount = pendingReturns[msg.sender];
        require(amount > 0, "No funds to withdraw");

        pendingReturns[msg.sender] = 0;

        (bool success, ) = payable(msg.sender).call{value: amount}("");
        require(success, "Withdrawal failed");

        emit RefundProcessed(msg.sender, amount);
    }

    // --- AUCTION SETTLEMENT ---

    /**
     * @notice End auction and transfer deed to winner
     * Can only be called after auction time expires
     * Splits funds: 90% Artist, 10% Gallery
     */
    function endAuction() external nonReentrant {
        require(block.timestamp >= auctionEndTime, "Auction not yet ended");
        require(!auctionEnded, "Auction already ended");

        auctionEnded = true;

        if (highestBidder == address(0)) {
            // No bids received — deed stays with artist
            emit AuctionEnded(address(0), 0);
            return;
        }

        // 1. Calculate Splits (90% Artist, 10% Gallery)
        uint256 galleryShare = (highestBid * 10) / 100;
        uint256 artistShare = highestBid - galleryShare;

        // 2. Transfer Funds
        (bool successG, ) = payable(galleryAddress).call{value: galleryShare}("");
        require(successG, "Gallery transfer failed");

        (bool successA, ) = payable(artistAddress).call{value: artistShare}("");
        require(successA, "Artist transfer failed");

        // 3. Transfer Deed to Winner
        // Artist must have approved this contract first!
        installationDeed.safeTransferFrom(artistAddress, highestBidder, deedId);

        emit AuctionEnded(highestBidder, highestBid);
    }

    // --- VIEW FUNCTIONS ---

    /**
     * @notice Check if auction is still active
     */
    function isAuctionActive() external view returns (bool) {
        return block.timestamp < auctionEndTime && !auctionEnded;
    }

    /**
     * @notice Get remaining time in auction (0 if ended)
     */
    function getTimeRemaining() external view returns (uint256) {
        if (block.timestamp >= auctionEndTime) return 0;
        return auctionEndTime - block.timestamp;
    }

    /**
     * @notice Get current highest bid amount
     */
    function getCurrentBid() external view returns (uint256) {
        return highestBid;
    }

    /**
     * @notice Get current highest bidder
     */
    function getCurrentBidder() external view returns (address) {
        return highestBidder;
    }
}