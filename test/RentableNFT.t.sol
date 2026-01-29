// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "../src/RentableNFT.sol";

contract RentableNFTTest is Test {
    RentableNFT public nft;
    
    address owner = address(this);
    address alice = makeAddr("alice");
    address bob = makeAddr("bob");
    address carol = makeAddr("carol");
    address feeRecipient = makeAddr("feeRecipient");

    uint256 constant PRICE_PER_DAY = 0.1 ether;
    uint64 constant MIN_DURATION = 1 days;
    uint64 constant MAX_DURATION = 30 days;
    uint256 constant PROTOCOL_FEE_BPS = 250; // 2.5%

    event Listed(uint256 indexed tokenId, uint256 pricePerDay, uint64 minDuration, uint64 maxDuration);
    event Unlisted(uint256 indexed tokenId);
    event Rented(uint256 indexed tokenId, address indexed renter, uint64 expires, uint256 totalPrice);
    event UpdateUser(uint256 indexed tokenId, address indexed user, uint64 expires);
    event Withdrawn(address indexed owner, uint256 amount);

    function setUp() public {
        nft = new RentableNFT(
            "Rentable NFT",
            "RENT",
            "https://api.example.com/token/",
            PROTOCOL_FEE_BPS,
            feeRecipient
        );
        
        // Fund test accounts
        vm.deal(alice, 100 ether);
        vm.deal(bob, 100 ether);
        vm.deal(carol, 100 ether);
    }

    /*//////////////////////////////////////////////////////////////
                              MINTING TESTS
    //////////////////////////////////////////////////////////////*/

    function test_Mint() public {
        uint256 tokenId = nft.mint(alice);
        
        assertEq(tokenId, 1);
        assertEq(nft.ownerOf(1), alice);
        assertEq(nft.totalMinted(), 1);
    }

    function test_BatchMint() public {
        uint256 startId = nft.batchMint(alice, 5);
        
        assertEq(startId, 1);
        assertEq(nft.balanceOf(alice), 5);
        assertEq(nft.totalMinted(), 5);
        
        for (uint256 i = 1; i <= 5; i++) {
            assertEq(nft.ownerOf(i), alice);
        }
    }

    function test_MintOnlyOwner() public {
        vm.prank(alice);
        vm.expectRevert();
        nft.mint(alice);
    }

    function test_BatchMintZeroQuantity() public {
        vm.expectRevert("Zero quantity");
        nft.batchMint(alice, 0);
    }

    /*//////////////////////////////////////////////////////////////
                             LISTING TESTS
    //////////////////////////////////////////////////////////////*/

    function test_ListForRent() public {
        nft.mint(alice);
        
        vm.prank(alice);
        vm.expectEmit(true, false, false, true);
        emit Listed(1, PRICE_PER_DAY, MIN_DURATION, MAX_DURATION);
        nft.listForRent(1, PRICE_PER_DAY, MIN_DURATION, MAX_DURATION);

        (uint256 price, uint64 minD, uint64 maxD, bool listed,,) = nft.getListing(1);
        assertEq(price, PRICE_PER_DAY);
        assertEq(minD, MIN_DURATION);
        assertEq(maxD, MAX_DURATION);
        assertTrue(listed);
    }

    function test_ListNotOwner() public {
        nft.mint(alice);
        
        vm.prank(bob);
        vm.expectRevert("Not owner");
        nft.listForRent(1, PRICE_PER_DAY, MIN_DURATION, MAX_DURATION);
    }

    function test_ListZeroPrice() public {
        nft.mint(alice);
        
        vm.prank(alice);
        vm.expectRevert("Price must be > 0");
        nft.listForRent(1, 0, MIN_DURATION, MAX_DURATION);
    }

    function test_ListInvalidDurationRange() public {
        nft.mint(alice);
        
        vm.prank(alice);
        vm.expectRevert("Invalid duration range");
        nft.listForRent(1, PRICE_PER_DAY, 30 days, 1 days); // min > max
    }

    function test_Unlist() public {
        nft.mint(alice);
        
        vm.startPrank(alice);
        nft.listForRent(1, PRICE_PER_DAY, MIN_DURATION, MAX_DURATION);
        
        vm.expectEmit(true, false, false, false);
        emit Unlisted(1);
        nft.unlist(1);
        vm.stopPrank();

        (,,, bool listed,,) = nft.getListing(1);
        assertFalse(listed);
    }

    function test_UpdateListingPrice() public {
        nft.mint(alice);
        
        vm.startPrank(alice);
        nft.listForRent(1, PRICE_PER_DAY, MIN_DURATION, MAX_DURATION);
        nft.updateListingPrice(1, 0.2 ether);
        vm.stopPrank();

        (uint256 price,,,,,) = nft.getListing(1);
        assertEq(price, 0.2 ether);
    }

    /*//////////////////////////////////////////////////////////////
                              RENTING TESTS
    //////////////////////////////////////////////////////////////*/

    function test_Rent() public {
        nft.mint(alice);
        
        vm.prank(alice);
        nft.listForRent(1, PRICE_PER_DAY, MIN_DURATION, MAX_DURATION);

        uint64 duration = 7 days;
        uint256 price = nft.calculateRentalPrice(1, duration);
        uint256 expectedPrice = (PRICE_PER_DAY * duration) / 1 days;
        assertEq(price, expectedPrice);

        vm.prank(bob);
        nft.rent{value: price}(1, duration);

        assertEq(nft.userOf(1), bob);
        assertEq(nft.userExpires(1), block.timestamp + duration);
        assertTrue(nft.isUser(1, bob));
    }

    function test_RentWithFees() public {
        nft.mint(alice);
        
        vm.prank(alice);
        nft.listForRent(1, PRICE_PER_DAY, MIN_DURATION, MAX_DURATION);

        uint64 duration = 10 days;
        uint256 price = nft.calculateRentalPrice(1, duration);
        uint256 expectedFee = (price * PROTOCOL_FEE_BPS) / 10000;
        uint256 expectedOwnerPayment = price - expectedFee;

        vm.prank(bob);
        nft.rent{value: price}(1, duration);

        assertEq(nft.pendingWithdrawals(alice), expectedOwnerPayment);
        assertEq(nft.pendingWithdrawals(feeRecipient), expectedFee);
    }

    function test_RentInsufficientPayment() public {
        nft.mint(alice);
        
        vm.prank(alice);
        nft.listForRent(1, PRICE_PER_DAY, MIN_DURATION, MAX_DURATION);

        uint64 duration = 7 days;
        uint256 price = nft.calculateRentalPrice(1, duration);

        vm.prank(bob);
        vm.expectRevert("Insufficient payment");
        nft.rent{value: price - 1}(1, duration);
    }

    function test_RentDurationTooShort() public {
        nft.mint(alice);
        
        vm.prank(alice);
        nft.listForRent(1, PRICE_PER_DAY, MIN_DURATION, MAX_DURATION);

        vm.prank(bob);
        vm.expectRevert("Duration too short");
        nft.rent{value: 1 ether}(1, MIN_DURATION - 1);
    }

    function test_RentDurationTooLong() public {
        nft.mint(alice);
        
        vm.prank(alice);
        nft.listForRent(1, PRICE_PER_DAY, MIN_DURATION, MAX_DURATION);

        vm.prank(bob);
        vm.expectRevert("Duration too long");
        nft.rent{value: 100 ether}(1, MAX_DURATION + 1);
    }

    function test_RentAlreadyRented() public {
        nft.mint(alice);
        
        vm.prank(alice);
        nft.listForRent(1, PRICE_PER_DAY, MIN_DURATION, MAX_DURATION);

        uint64 duration = 7 days;
        uint256 price = nft.calculateRentalPrice(1, duration);

        vm.prank(bob);
        nft.rent{value: price}(1, duration);

        vm.prank(carol);
        vm.expectRevert("Already rented");
        nft.rent{value: price}(1, duration);
    }

    function test_RentExcessRefund() public {
        nft.mint(alice);
        
        vm.prank(alice);
        nft.listForRent(1, PRICE_PER_DAY, MIN_DURATION, MAX_DURATION);

        uint64 duration = 1 days;
        uint256 price = nft.calculateRentalPrice(1, duration);
        uint256 excess = 1 ether;
        uint256 bobBalanceBefore = bob.balance;

        vm.prank(bob);
        nft.rent{value: price + excess}(1, duration);

        // Bob should have been refunded the excess
        assertEq(bob.balance, bobBalanceBefore - price);
    }

    /*//////////////////////////////////////////////////////////////
                           USER EXPIRY TESTS
    //////////////////////////////////////////////////////////////*/

    function test_UserExpires() public {
        nft.mint(alice);
        
        vm.prank(alice);
        nft.listForRent(1, PRICE_PER_DAY, MIN_DURATION, MAX_DURATION);

        uint64 duration = 7 days;
        uint256 price = nft.calculateRentalPrice(1, duration);

        vm.prank(bob);
        nft.rent{value: price}(1, duration);

        // User is valid
        assertEq(nft.userOf(1), bob);
        assertTrue(nft.isUser(1, bob));
        assertGt(nft.userRemainingTime(1), 0);

        // Fast forward past expiry
        vm.warp(block.timestamp + duration + 1);

        // User should be expired
        assertEq(nft.userOf(1), address(0));
        assertFalse(nft.isUser(1, bob));
        assertEq(nft.userRemainingTime(1), 0);
    }

    function test_RentAfterExpiry() public {
        nft.mint(alice);
        
        vm.prank(alice);
        nft.listForRent(1, PRICE_PER_DAY, MIN_DURATION, MAX_DURATION);

        uint64 duration = 1 days;
        uint256 price = nft.calculateRentalPrice(1, duration);

        // Bob rents
        vm.prank(bob);
        nft.rent{value: price}(1, duration);

        // Fast forward past expiry
        vm.warp(block.timestamp + duration + 1);

        // Carol can now rent
        vm.prank(carol);
        nft.rent{value: price}(1, duration);

        assertEq(nft.userOf(1), carol);
    }

    /*//////////////////////////////////////////////////////////////
                          WITHDRAWAL TESTS
    //////////////////////////////////////////////////////////////*/

    function test_Withdraw() public {
        nft.mint(alice);
        
        vm.prank(alice);
        nft.listForRent(1, PRICE_PER_DAY, MIN_DURATION, MAX_DURATION);

        uint64 duration = 10 days;
        uint256 price = nft.calculateRentalPrice(1, duration);

        vm.prank(bob);
        nft.rent{value: price}(1, duration);

        uint256 expectedFee = (price * PROTOCOL_FEE_BPS) / 10000;
        uint256 expectedOwnerPayment = price - expectedFee;
        
        uint256 aliceBalanceBefore = alice.balance;

        vm.prank(alice);
        vm.expectEmit(true, false, false, true);
        emit Withdrawn(alice, expectedOwnerPayment);
        nft.withdraw();

        assertEq(alice.balance, aliceBalanceBefore + expectedOwnerPayment);
        assertEq(nft.pendingWithdrawals(alice), 0);
    }

    function test_WithdrawNothing() public {
        vm.prank(alice);
        vm.expectRevert("Nothing to withdraw");
        nft.withdraw();
    }

    function test_FeeRecipientWithdraw() public {
        nft.mint(alice);
        
        vm.prank(alice);
        nft.listForRent(1, PRICE_PER_DAY, MIN_DURATION, MAX_DURATION);

        uint64 duration = 10 days;
        uint256 price = nft.calculateRentalPrice(1, duration);

        vm.prank(bob);
        nft.rent{value: price}(1, duration);

        uint256 expectedFee = (price * PROTOCOL_FEE_BPS) / 10000;
        uint256 feeRecipientBalanceBefore = feeRecipient.balance;

        vm.prank(feeRecipient);
        nft.withdraw();

        assertEq(feeRecipient.balance, feeRecipientBalanceBefore + expectedFee);
    }

    /*//////////////////////////////////////////////////////////////
                           TRANSFER TESTS
    //////////////////////////////////////////////////////////////*/

    function test_TransferClearsUser() public {
        nft.mint(alice);
        
        vm.prank(alice);
        nft.listForRent(1, PRICE_PER_DAY, MIN_DURATION, MAX_DURATION);

        uint64 duration = 7 days;
        uint256 price = nft.calculateRentalPrice(1, duration);

        vm.prank(bob);
        nft.rent{value: price}(1, duration);

        assertEq(nft.userOf(1), bob);

        // Alice transfers to Carol
        vm.prank(alice);
        nft.transferFrom(alice, carol, 1);

        // User should be cleared
        assertEq(nft.userOf(1), address(0));
        assertEq(nft.ownerOf(1), carol);
    }

    function test_TransferClearsListing() public {
        nft.mint(alice);
        
        vm.prank(alice);
        nft.listForRent(1, PRICE_PER_DAY, MIN_DURATION, MAX_DURATION);

        vm.prank(alice);
        nft.transferFrom(alice, carol, 1);

        // Listing should be cleared
        (,,, bool listed,,) = nft.getListing(1);
        assertFalse(listed);
    }

    /*//////////////////////////////////////////////////////////////
                        MANUAL USER SETTING TESTS
    //////////////////////////////////////////////////////////////*/

    function test_SetUserDirectly() public {
        nft.mint(alice);

        vm.prank(alice);
        nft.setUser(1, bob, uint64(block.timestamp + 7 days));

        assertEq(nft.userOf(1), bob);
    }

    function test_SetUserNotAuthorized() public {
        nft.mint(alice);

        vm.prank(bob);
        vm.expectRevert("ERC4907: caller not owner/approved");
        nft.setUser(1, carol, uint64(block.timestamp + 7 days));
    }

    function test_SetUserApproved() public {
        nft.mint(alice);

        vm.prank(alice);
        nft.approve(bob, 1);

        vm.prank(bob);
        nft.setUser(1, carol, uint64(block.timestamp + 7 days));

        assertEq(nft.userOf(1), carol);
    }

    /*//////////////////////////////////////////////////////////////
                              ADMIN TESTS
    //////////////////////////////////////////////////////////////*/

    function test_SetProtocolFee() public {
        nft.setProtocolFee(500);
        assertEq(nft.protocolFeeBps(), 500);
    }

    function test_SetProtocolFeeTooHigh() public {
        vm.expectRevert("Fee too high");
        nft.setProtocolFee(1001);
    }

    function test_SetFeeRecipient() public {
        nft.setFeeRecipient(carol);
        assertEq(nft.feeRecipient(), carol);
    }

    function test_SetFeeRecipientZero() public {
        vm.expectRevert("Zero address");
        nft.setFeeRecipient(address(0));
    }

    function test_SetBaseURI() public {
        nft.mint(alice);
        nft.setBaseURI("https://new.uri/");
        assertEq(nft.tokenURI(1), "https://new.uri/1");
    }

    /*//////////////////////////////////////////////////////////////
                          INTERFACE TESTS
    //////////////////////////////////////////////////////////////*/

    function test_SupportsERC4907() public view {
        assertTrue(nft.supportsInterface(type(IERC4907).interfaceId));
    }

    function test_SupportsERC721() public view {
        assertTrue(nft.supportsInterface(type(IERC721).interfaceId));
    }

    function test_SupportsERC721Enumerable() public view {
        assertTrue(nft.supportsInterface(type(IERC721Enumerable).interfaceId));
    }

    /*//////////////////////////////////////////////////////////////
                           VIEW FUNCTION TESTS
    //////////////////////////////////////////////////////////////*/

    function test_IsAvailable() public {
        nft.mint(alice);
        
        // Not listed
        assertFalse(nft.isAvailable(1));

        vm.prank(alice);
        nft.listForRent(1, PRICE_PER_DAY, MIN_DURATION, MAX_DURATION);

        // Listed and available
        assertTrue(nft.isAvailable(1));

        uint64 duration = 7 days;
        uint256 price = nft.calculateRentalPrice(1, duration);

        vm.prank(bob);
        nft.rent{value: price}(1, duration);

        // Rented, not available
        assertFalse(nft.isAvailable(1));
    }

    function test_GetListingFull() public {
        nft.mint(alice);
        
        vm.prank(alice);
        nft.listForRent(1, PRICE_PER_DAY, MIN_DURATION, MAX_DURATION);

        uint64 duration = 7 days;
        uint256 price = nft.calculateRentalPrice(1, duration);

        vm.prank(bob);
        nft.rent{value: price}(1, duration);

        (
            uint256 pricePerDay,
            uint64 minDuration,
            uint64 maxDuration,
            bool isListed,
            address currentUser,
            uint64 userExpiry
        ) = nft.getListing(1);

        assertEq(pricePerDay, PRICE_PER_DAY);
        assertEq(minDuration, MIN_DURATION);
        assertEq(maxDuration, MAX_DURATION);
        assertTrue(isListed);
        assertEq(currentUser, bob);
        assertEq(userExpiry, block.timestamp + duration);
    }

    /*//////////////////////////////////////////////////////////////
                              FUZZ TESTS
    //////////////////////////////////////////////////////////////*/

    function testFuzz_Rent(uint64 duration) public {
        vm.assume(duration >= MIN_DURATION && duration <= MAX_DURATION);
        
        nft.mint(alice);
        
        vm.prank(alice);
        nft.listForRent(1, PRICE_PER_DAY, MIN_DURATION, MAX_DURATION);

        uint256 price = nft.calculateRentalPrice(1, duration);
        vm.assume(price > 0);

        vm.prank(bob);
        nft.rent{value: price}(1, duration);

        assertEq(nft.userOf(1), bob);
    }

    function testFuzz_CalculatePrice(uint256 pricePerDay, uint64 duration) public {
        vm.assume(pricePerDay > 0 && pricePerDay < 1000 ether);
        vm.assume(duration >= 1 hours && duration <= 365 days);
        
        nft.mint(alice);
        
        vm.prank(alice);
        nft.listForRent(1, pricePerDay, 1 hours, 365 days);

        uint256 calculatedPrice = nft.calculateRentalPrice(1, duration);
        uint256 expectedPrice = (pricePerDay * duration) / 1 days;
        
        assertEq(calculatedPrice, expectedPrice);
    }
}
