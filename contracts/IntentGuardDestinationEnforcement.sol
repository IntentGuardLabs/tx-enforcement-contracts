// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/**
 * @title IntentGuardDestinationEnforcement
 * @notice Verifies declared destinations against a trusted-destination
 *         Merkle root.
 */
contract IntentGuardDestinationEnforcement {
    // -------------------------------------------------------------------------
    // Constants
    // -------------------------------------------------------------------------

    uint256 public constant MAX_DESTINATIONS = 32;

    // -------------------------------------------------------------------------
    // Events / Errors
    // -------------------------------------------------------------------------

    event DestinationsVerified(address indexed user, bytes32 indexed trustedRoot, uint256 destinationCount);
    event DestinationVerified(
        address indexed user, bytes32 indexed trustedRoot, uint256 indexed index, address destination
    );

    error InvalidRoot();
    error InvalidDestination();
    error NoDestinations();
    error TooManyDestinations(uint256 provided, uint256 max);
    error ProofsCountMismatch(uint256 destinations, uint256 proofs);
    error InvalidProof(uint256 index, address destination);

    // -------------------------------------------------------------------------
    // External entry point
    // -------------------------------------------------------------------------

    /// @notice Verify every destination against `trustedRoot`.
    function enforce(bytes32 trustedRoot, address[] calldata destinations, bytes32[][] calldata proofs) external {
        if (trustedRoot == bytes32(0)) revert InvalidRoot();
        if (destinations.length == 0) revert NoDestinations();
        if (destinations.length > MAX_DESTINATIONS) {
            revert TooManyDestinations(destinations.length, MAX_DESTINATIONS);
        }
        if (proofs.length != destinations.length) {
            revert ProofsCountMismatch(destinations.length, proofs.length);
        }

        for (uint256 i = 0; i < destinations.length; i++) {
            address dst = destinations[i];
            if (dst == address(0)) revert InvalidDestination();

            bytes32 leaf = keccak256(bytes.concat(keccak256(abi.encode(dst))));
            if (!_verifyProof(proofs[i], trustedRoot, leaf)) {
                revert InvalidProof(i, dst);
            }

            emit DestinationVerified(msg.sender, trustedRoot, i, dst);
        }

        emit DestinationsVerified(msg.sender, trustedRoot, destinations.length);
    }

    // -------------------------------------------------------------------------
    // Internals
    // -------------------------------------------------------------------------

    /// @dev Order-sorted pairwise hashing, matching StandardMerkleTree.
    function _verifyProof(bytes32[] calldata proof, bytes32 root, bytes32 leaf) internal pure returns (bool) {
        bytes32 computed = leaf;
        for (uint256 i = 0; i < proof.length; i++) {
            bytes32 sibling = proof[i];
            computed = computed <= sibling
                ? keccak256(abi.encodePacked(computed, sibling))
                : keccak256(abi.encodePacked(sibling, computed));
        }
        return computed == root;
    }
}
