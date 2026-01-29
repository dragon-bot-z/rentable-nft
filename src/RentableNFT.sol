// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "./ERC4907.sol";

/// @title Rentable NFT with Built-in Marketplace
/// @notice ERC-4907 NFT with integrated rental listings and payments
/// @dev Combines rentable NFT standard with marketplace functionality
/// @author Dragon Bot Z
contract RentableNFT is ERC4907, Ownable, ReentrancyGuard {
    
    /*//////////////////////////////////////////////////////////////
                                 STRUCTS
    //////////////////////////////////////////////////////////////*/

    struct RentalListing {
        uint256 pricePerDay;      // Price in wei per day
        uint64 minDuration;       // Minimum rental in seconds
        uint64 maxDuration;       // Maximum rental in seconds
        bool isListed;            // Active listing flag
    }

    /*//////////////////////////////////////////////////////////////
                                 STATE
    //////////////////////////////////////////////////////////////*/

    /// @notice Protocol fee in basis points (100 = 1%)
    uint256 public protocolFeeBps;

    /// @notice Fee recipient
    address public feeRecipient;

    /// @notice Total supply counter
    uint256 private _tokenIdCounter;

    /// @notice Base URI for metadata
    string private _baseTokenURI;

    /// @notice Rental listings by token ID
    mapping(uint256 => RentalListing) public listings;

    /// @notice Accumulated rental fees per owner
    mapping(address => uint256) public pendingWithdrawals;

    /*//////////////////////////////////////////////////////////////
                                 EVENTS
    //////////////////////////////////////////////////////////////*/

    event Listed(uint256 indexed tokenId, uint256 pricePerDay, uint64 minDuration, uint64 maxDuration);
    event Unlisted(uint256 indexed tokenId);
    event Rented(uint256 indexed tokenId, address indexed renter, uint64 expires, uint256 totalPrice);
    event Withdrawn(address indexed owner, uint256 amount);
    event ProtocolFeeUpdated(uint256 newFeeBps);
    event FeeRecipientUpdated(address newRecipient);

    /*//////////////////////////////////////////////////////////////
                               CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    /// @notice Deploy the rentable NFT contract
    /// @param name Token name
    /// @param symbol Token symbol
    /// @param baseURI Base metadata URI
    /// @param feeBps Protocol fee in basis points
    /// @param _feeRecipient Address to receive protocol fees
    constructor(
        string memory name,
        string memory symbol,
        string memory baseURI,
        uint256 feeBps,
        address _feeRecipient
    ) ERC4907(name, symbol) Ownable(msg.sender) {
        require(feeBps <= 1000, "Fee too high"); // Max 10%
        _baseTokenURI = baseURI;
        protocolFeeBps = feeBps;
        feeRecipient = _feeRecipient == address(0) ? msg.sender : _feeRecipient;
    }

    /*//////////////////////////////////////////////////////////////
                              MINTING
    //////////////////////////////////////////////////////////////*/

    /// @notice Mint a new NFT
    /// @param to Recipient address
    /// @return tokenId The newly minted token ID
    function mint(address to) external onlyOwner returns (uint256 tokenId) {
        tokenId = ++_tokenIdCounter;
        _safeMint(to, tokenId);
    }

    /// @notice Batch mint multiple NFTs
    /// @param to Recipient address
    /// @param quantity Number of tokens to mint
    /// @return startTokenId First token ID minted
    function batchMint(address to, uint256 quantity) external onlyOwner returns (uint256 startTokenId) {
        require(quantity > 0, "Zero quantity");
        startTokenId = _tokenIdCounter + 1;
        for (uint256 i = 0; i < quantity; i++) {
            _safeMint(to, ++_tokenIdCounter);
        }
    }

    /*//////////////////////////////////////////////////////////////
                           RENTAL LISTINGS
    //////////////////////////////////////////////////////////////*/

    /// @notice List a token for rental
    /// @param tokenId Token to list
    /// @param pricePerDay Daily rental price in wei
    /// @param minDuration Minimum rental duration in seconds
    /// @param maxDuration Maximum rental duration in seconds
    function listForRent(
        uint256 tokenId,
        uint256 pricePerDay,
        uint64 minDuration,
        uint64 maxDuration
    ) external {
        require(ownerOf(tokenId) == msg.sender, "Not owner");
        require(pricePerDay > 0, "Price must be > 0");
        require(maxDuration >= minDuration, "Invalid duration range");
        require(userOf(tokenId) == address(0), "Currently rented");

        listings[tokenId] = RentalListing({
            pricePerDay: pricePerDay,
            minDuration: minDuration,
            maxDuration: maxDuration,
            isListed: true
        });

        emit Listed(tokenId, pricePerDay, minDuration, maxDuration);
    }

    /// @notice Remove a token from rental listings
    /// @param tokenId Token to unlist
    function unlist(uint256 tokenId) external {
        require(ownerOf(tokenId) == msg.sender, "Not owner");
        require(listings[tokenId].isListed, "Not listed");
        
        delete listings[tokenId];
        emit Unlisted(tokenId);
    }

    /// @notice Update listing price
    /// @param tokenId Token to update
    /// @param pricePerDay New daily price
    function updateListingPrice(uint256 tokenId, uint256 pricePerDay) external {
        require(ownerOf(tokenId) == msg.sender, "Not owner");
        require(listings[tokenId].isListed, "Not listed");
        require(pricePerDay > 0, "Price must be > 0");
        
        listings[tokenId].pricePerDay = pricePerDay;
        emit Listed(tokenId, pricePerDay, listings[tokenId].minDuration, listings[tokenId].maxDuration);
    }

    /*//////////////////////////////////////////////////////////////
                              RENTING
    //////////////////////////////////////////////////////////////*/

    /// @notice Rent an NFT
    /// @param tokenId Token to rent
    /// @param duration Rental duration in seconds
    function rent(uint256 tokenId, uint64 duration) external payable nonReentrant {
        RentalListing storage listing = listings[tokenId];
        
        require(listing.isListed, "Not listed");
        require(userOf(tokenId) == address(0), "Already rented");
        require(duration >= listing.minDuration, "Duration too short");
        require(duration <= listing.maxDuration, "Duration too long");

        uint256 totalPrice = calculateRentalPrice(tokenId, duration);
        require(msg.value >= totalPrice, "Insufficient payment");

        // Calculate fees
        uint256 protocolFee = (totalPrice * protocolFeeBps) / 10000;
        uint256 ownerPayment = totalPrice - protocolFee;

        // Set user
        uint64 expires = uint64(block.timestamp + duration);
        _users[tokenId] = UserInfo({user: msg.sender, expires: expires});

        // Credit payments
        address tokenOwner = ownerOf(tokenId);
        pendingWithdrawals[tokenOwner] += ownerPayment;
        if (protocolFee > 0) {
            pendingWithdrawals[feeRecipient] += protocolFee;
        }

        // Refund excess
        if (msg.value > totalPrice) {
            (bool success, ) = msg.sender.call{value: msg.value - totalPrice}("");
            require(success, "Refund failed");
        }

        emit UpdateUser(tokenId, msg.sender, expires);
        emit Rented(tokenId, msg.sender, expires, totalPrice);
    }

    /// @notice Calculate rental price for a duration
    /// @param tokenId Token to rent
    /// @param duration Duration in seconds
    /// @return Total price in wei
    function calculateRentalPrice(uint256 tokenId, uint64 duration) public view returns (uint256) {
        RentalListing storage listing = listings[tokenId];
        require(listing.isListed, "Not listed");
        
        // Price = (pricePerDay * duration) / 1 day
        return (listing.pricePerDay * duration) / 1 days;
    }

    /*//////////////////////////////////////////////////////////////
                             WITHDRAWALS
    //////////////////////////////////////////////////////////////*/

    /// @notice Withdraw accumulated rental payments
    function withdraw() external nonReentrant {
        uint256 amount = pendingWithdrawals[msg.sender];
        require(amount > 0, "Nothing to withdraw");

        pendingWithdrawals[msg.sender] = 0;
        
        (bool success, ) = msg.sender.call{value: amount}("");
        require(success, "Withdraw failed");

        emit Withdrawn(msg.sender, amount);
    }

    /*//////////////////////////////////////////////////////////////
                              ADMIN
    //////////////////////////////////////////////////////////////*/

    /// @notice Update protocol fee
    /// @param newFeeBps New fee in basis points
    function setProtocolFee(uint256 newFeeBps) external onlyOwner {
        require(newFeeBps <= 1000, "Fee too high");
        protocolFeeBps = newFeeBps;
        emit ProtocolFeeUpdated(newFeeBps);
    }

    /// @notice Update fee recipient
    /// @param newRecipient New fee recipient address
    function setFeeRecipient(address newRecipient) external onlyOwner {
        require(newRecipient != address(0), "Zero address");
        feeRecipient = newRecipient;
        emit FeeRecipientUpdated(newRecipient);
    }

    /// @notice Update base URI
    /// @param newBaseURI New base URI
    function setBaseURI(string calldata newBaseURI) external onlyOwner {
        _baseTokenURI = newBaseURI;
    }

    /*//////////////////////////////////////////////////////////////
                              VIEW FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /// @notice Get full rental listing info
    /// @param tokenId Token to query
    function getListing(uint256 tokenId) external view returns (
        uint256 pricePerDay,
        uint64 minDuration,
        uint64 maxDuration,
        bool isListed,
        address currentUser,
        uint64 userExpiry
    ) {
        RentalListing storage listing = listings[tokenId];
        UserInfo storage user = _users[tokenId];
        
        return (
            listing.pricePerDay,
            listing.minDuration,
            listing.maxDuration,
            listing.isListed,
            user.expires >= block.timestamp ? user.user : address(0),
            user.expires
        );
    }

    /// @notice Check if a token is available for rent
    /// @param tokenId Token to check
    function isAvailable(uint256 tokenId) public view returns (bool) {
        return listings[tokenId].isListed && userOf(tokenId) == address(0);
    }

    /// @notice Get total supply
    function totalMinted() external view returns (uint256) {
        return _tokenIdCounter;
    }

    /// @notice Base URI override
    function _baseURI() internal view override returns (string memory) {
        return _baseTokenURI;
    }

    /*//////////////////////////////////////////////////////////////
                           OVERRIDE CLEARING
    //////////////////////////////////////////////////////////////*/

    /// @notice Clear user and listing on transfer
    function _update(address to, uint256 tokenId, address auth) internal override returns (address) {
        address previousOwner = super._update(to, tokenId, auth);
        
        // Clear listing on transfer (not on mint/burn)
        if (previousOwner != address(0) && to != address(0) && previousOwner != to) {
            delete listings[tokenId];
            emit Unlisted(tokenId);
        }
        
        return previousOwner;
    }
}
