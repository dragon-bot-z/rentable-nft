// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import "@openzeppelin/contracts/token/ERC721/extensions/ERC721Enumerable.sol";
import "./IERC4907.sol";

/// @title ERC-4907 Rentable NFT
/// @notice ERC-721 extension with time-limited user rights (rental)
/// @dev Implements EIP-4907 for rentable NFTs
/// @author Dragon Bot Z
abstract contract ERC4907 is ERC721Enumerable, IERC4907 {
    struct UserInfo {
        address user;      // Address with usage rights
        uint64 expires;    // UNIX timestamp when rights expire
    }

    /// @notice Mapping from token ID to user info
    mapping(uint256 => UserInfo) internal _users;

    /// @notice Constructor
    /// @param name Token name
    /// @param symbol Token symbol
    constructor(string memory name, string memory symbol) ERC721(name, symbol) {}

    /// @notice Set the user and expiry for an NFT
    /// @dev Only owner or approved can set user
    /// @param tokenId Token to set user for
    /// @param user Address to grant usage rights
    /// @param expires UNIX timestamp when rights expire
    function setUser(uint256 tokenId, address user, uint64 expires) public virtual {
        require(_isAuthorized(_ownerOf(tokenId), msg.sender, tokenId), "ERC4907: caller not owner/approved");
        
        UserInfo storage info = _users[tokenId];
        info.user = user;
        info.expires = expires;
        
        emit UpdateUser(tokenId, user, expires);
    }

    /// @notice Get the current user of an NFT
    /// @dev Returns zero address if expired or no user set
    /// @param tokenId Token to query
    /// @return Current user address (zero if none/expired)
    function userOf(uint256 tokenId) public view virtual returns (address) {
        _requireOwned(tokenId);
        UserInfo storage info = _users[tokenId];
        
        if (info.expires >= block.timestamp) {
            return info.user;
        }
        return address(0);
    }

    /// @notice Get the expiry timestamp for a token's user
    /// @param tokenId Token to query
    /// @return Expiry timestamp
    function userExpires(uint256 tokenId) public view virtual returns (uint256) {
        return _users[tokenId].expires;
    }

    /// @notice Check if an address has usage rights to a token
    /// @param tokenId Token to check
    /// @param account Address to check
    /// @return True if account is the current valid user
    function isUser(uint256 tokenId, address account) public view returns (bool) {
        return userOf(tokenId) == account && account != address(0);
    }

    /// @notice Get remaining rental time for a token
    /// @param tokenId Token to query
    /// @return Seconds remaining (0 if expired)
    function userRemainingTime(uint256 tokenId) public view returns (uint256) {
        uint64 expires = _users[tokenId].expires;
        if (expires > block.timestamp) {
            return expires - block.timestamp;
        }
        return 0;
    }

    /// @notice Clear user on transfer
    /// @dev Overrides ERC721 to reset user info on transfer
    function _update(address to, uint256 tokenId, address auth) internal virtual override returns (address) {
        address previousOwner = super._update(to, tokenId, auth);
        
        // Clear user on transfer (if there was a previous owner, i.e., not minting)
        if (previousOwner != address(0) && previousOwner != to) {
            delete _users[tokenId];
            emit UpdateUser(tokenId, address(0), 0);
        }
        
        return previousOwner;
    }

    /// @notice ERC-165 interface support
    function supportsInterface(bytes4 interfaceId) public view virtual override returns (bool) {
        return interfaceId == type(IERC4907).interfaceId || super.supportsInterface(interfaceId);
    }
}
