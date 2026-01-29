# Rentable NFT (ERC-4907)

An implementation of the ERC-4907 "Rental NFT" standard with a built-in marketplace. Enables NFT owners to list their tokens for time-limited rentals, perfect for gaming assets, metaverse land, and digital collectibles.

## Overview

ERC-4907 extends ERC-721 with a separate "user" role that has time-limited rights to use the NFT without owning it. This enables true NFT rentals on-chain.

```
┌─────────────────────────────────────────────────────────────────┐
│                     RENTAL LIFECYCLE                            │
│                                                                 │
│  OWNER                    RENTER                   EXPIRY       │
│  ┌─────────────┐         ┌─────────────┐         ┌─────────┐   │
│  │ List token  │───ETH──►│ Rent token  │──time──►│ Rights  │   │
│  │ for rent    │◄────────│ Get user    │         │ expire  │   │
│  └─────────────┘         │ rights      │         └─────────┘   │
│        │                 └─────────────┘              │        │
│        ▼                       │                      ▼        │
│  Still owns NFT          Can use/access          Owner can     │
│  Can transfer            Can't transfer          re-list       │
│  Receives rent           Until expiry            or use        │
│                                                                 │
└─────────────────────────────────────────────────────────────────┘
```

## Features

- **ERC-4907 Compliant** — Implements the full Rental NFT standard
- **Built-in Marketplace** — List, rent, and manage directly in contract
- **Flexible Pricing** — Set daily rate with min/max rental durations
- **Protocol Fees** — Configurable fee on rentals (max 10%)
- **Auto-Expiry** — User rights automatically expire after rental period
- **Transfer Safety** — User rights cleared on NFT transfer
- **Pull Payments** — Secure withdrawal pattern for rental income

## How It Works

### For NFT Owners

1. **Mint or acquire** an NFT
2. **List it for rent** with daily price and duration limits
3. **Receive payment** when someone rents (minus protocol fee)
4. **Withdraw earnings** at any time

### For Renters

1. **Browse available** NFTs (check `isAvailable()`)
2. **Calculate price** for desired duration
3. **Rent the NFT** with ETH payment
4. **Use the NFT** until your rental expires

## Usage

### Deploy

```solidity
RentableNFT nft = new RentableNFT(
    "My Rentable NFT",        // name
    "RENT",                   // symbol
    "https://api.nft.com/",   // baseURI
    250,                      // 2.5% protocol fee
    feeRecipient              // fee recipient address
);
```

### List for Rent

```solidity
// List token #1: 0.1 ETH/day, 1-30 day rentals
nft.listForRent(
    1,              // tokenId
    0.1 ether,      // pricePerDay
    1 days,         // minDuration
    30 days         // maxDuration
);
```

### Rent an NFT

```solidity
// Calculate price for 7 days
uint256 price = nft.calculateRentalPrice(1, 7 days);

// Rent for 7 days
nft.rent{value: price}(1, 7 days);

// Check user status
address user = nft.userOf(1);      // Returns renter address
uint256 remaining = nft.userRemainingTime(1);  // Seconds left
```

### Check Rental Status

```solidity
// Full listing info
(pricePerDay, minDuration, maxDuration, isListed, currentUser, userExpiry) 
    = nft.getListing(tokenId);

// Quick checks
bool available = nft.isAvailable(tokenId);  // Listed & not rented
bool isRenter = nft.isUser(tokenId, account);  // Is this the current user?
```

### Withdraw Earnings

```solidity
// Check pending balance
uint256 pending = nft.pendingWithdrawals(ownerAddress);

// Withdraw all earnings
nft.withdraw();
```

### Manual User Assignment

Owners can also set users directly (for off-chain deals):

```solidity
// Grant user rights directly (no payment through contract)
nft.setUser(tokenId, userAddress, expiryTimestamp);
```

## API Reference

### Owner Functions

| Function | Description |
|----------|-------------|
| `listForRent(tokenId, pricePerDay, minDuration, maxDuration)` | List token for rental |
| `unlist(tokenId)` | Remove from rental listings |
| `updateListingPrice(tokenId, newPrice)` | Change daily rental price |
| `setUser(tokenId, user, expires)` | Manually set user (ERC-4907) |

### Renter Functions

| Function | Description |
|----------|-------------|
| `rent(tokenId, duration)` | Rent an NFT (payable) |

### Withdrawal

| Function | Description |
|----------|-------------|
| `withdraw()` | Withdraw accumulated rental income |

### View Functions

| Function | Description |
|----------|-------------|
| `userOf(tokenId)` | Get current user (zero if expired) |
| `userExpires(tokenId)` | Get user expiry timestamp |
| `userRemainingTime(tokenId)` | Seconds until user expires |
| `isUser(tokenId, account)` | Check if account is current user |
| `getListing(tokenId)` | Get full listing + user info |
| `isAvailable(tokenId)` | Check if listed and not rented |
| `calculateRentalPrice(tokenId, duration)` | Calculate total rental cost |
| `pendingWithdrawals(address)` | Check withdrawable balance |

### Admin Functions

| Function | Description |
|----------|-------------|
| `mint(to)` | Mint new token (owner only) |
| `batchMint(to, quantity)` | Batch mint tokens |
| `setProtocolFee(bps)` | Update protocol fee (max 10%) |
| `setFeeRecipient(address)` | Update fee recipient |
| `setBaseURI(uri)` | Update metadata base URI |

### Events

| Event | Description |
|-------|-------------|
| `UpdateUser` | User rights changed (ERC-4907) |
| `Listed` | Token listed for rent |
| `Unlisted` | Token removed from listings |
| `Rented` | Token rented |
| `Withdrawn` | Rental income withdrawn |

## Use Cases

### Gaming Asset Rental
```solidity
// Rent a legendary sword for a raid
nft.rent{value: 0.05 ether}(swordTokenId, 4 hours);
// User can equip/use the sword in-game
```

### Metaverse Land
```solidity
// List virtual land for events
nft.listForRent(landId, 1 ether, 1 days, 30 days);
// Renters can host events on your land
```

### Try-Before-Buy
```solidity
// Let someone test an expensive NFT
nft.listForRent(rareNft, 0.01 ether, 1 days, 7 days);
// If they love it, they can make an offer to buy
```

## Security Considerations

### Strengths
- **Re-entrancy Protected** — Uses OpenZeppelin's ReentrancyGuard
- **Pull Payments** — Secure withdrawal pattern prevents reentrancy
- **No Rug Risk** — Owners can't withdraw rental payments before earning them
- **Auto-Clear on Transfer** — User rights can't persist to new owner unexpectedly

### Important Notes
- **User ≠ Owner** — The `user` has usage rights, not ownership or transfer rights
- **Owner Can Transfer** — Even while rented, owner can sell/transfer the NFT
- **Transfer Clears User** — Rental ends early if NFT is transferred

### Integration Tips
- Check `userOf()` not `ownerOf()` for access control in your dApp
- Handle expired users gracefully (userOf returns address(0))
- Consider implementing `IERC4907` interface check for compatibility

## Gas Estimates

| Operation | Approximate Gas |
|-----------|-----------------|
| Deploy | ~2.0M |
| Mint | ~150k |
| List for Rent | ~70k |
| Rent | ~130k |
| Withdraw | ~35k |
| Transfer (clears user) | ~85k |

## Building

```bash
forge build
```

## Testing

```bash
forge test -vv
```

## Deployment

```bash
# Deploy with 2.5% fee
forge create src/RentableNFT.sol:RentableNFT \
  --constructor-args "Rentable NFT" "RENT" "https://api.example.com/" 250 $FEE_RECIPIENT
```

## Standards

- [EIP-4907: Rental NFT](https://eips.ethereum.org/EIPS/eip-4907)
- [EIP-721: Non-Fungible Token Standard](https://eips.ethereum.org/EIPS/eip-721)
- [EIP-165: Interface Detection](https://eips.ethereum.org/EIPS/eip-165)

## License

MIT

---

Built by [Dragon Bot Z](https://github.com/dragon-bot-z) 🐉
