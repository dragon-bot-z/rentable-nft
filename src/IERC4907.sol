// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title ERC-4907 Rentable NFT Standard
/// @notice Interface for rentable NFTs with time-limited user rights
/// @dev See https://eips.ethereum.org/EIPS/eip-4907
interface IERC4907 {
    /// @notice Emitted when the user of an NFT is changed
    /// @param tokenId The NFT to set user for
    /// @param user The new user of the NFT
    /// @param expires UNIX timestamp when user rights expire
    event UpdateUser(uint256 indexed tokenId, address indexed user, uint64 expires);

    /// @notice Set the user and expiry for an NFT
    /// @dev The zero address indicates no user
    ///      Throws if `tokenId` is not valid NFT
    /// @param user The new user of the NFT
    /// @param expires UNIX timestamp when user rights expire
    function setUser(uint256 tokenId, address user, uint64 expires) external;

    /// @notice Get the user address of an NFT
    /// @dev The zero address indicates no user or expired
    /// @param tokenId The NFT to get the user for
    /// @return The user address for this NFT
    function userOf(uint256 tokenId) external view returns (address);

    /// @notice Get the user expiry time of an NFT
    /// @param tokenId The NFT to get the expiry for
    /// @return The expiry timestamp of this NFT
    function userExpires(uint256 tokenId) external view returns (uint256);
}
