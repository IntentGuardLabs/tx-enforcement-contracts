// SPDX-License-Identifier: MIT
pragma solidity 0.8.35;

/**
 * @title IntentGuardDestinationEnforcement
 * @notice Verifies declared destinations against a trusted-destination
 *         Merkle root.
 */
contract IntentGuardDestinationEnforcement {
    // -------------------------------------------------------------------------
    // Constants
    // -------------------------------------------------------------------------

    uint8 public constant MAX_DESTINATIONS = 32;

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

        uint256 length = destinations.length;
        for (uint256 i = 0; i < length;) {
            address dst = destinations[i];
            if (dst == address(0)) revert InvalidDestination();

            bytes32 leaf = _leaf(dst);
            if (!_verifyProof(proofs[i], trustedRoot, leaf)) {
                revert InvalidProof(i, dst);
            }

            emit DestinationVerified(msg.sender, trustedRoot, i, dst);
            unchecked {
                ++i;
            }
        }

        emit DestinationsVerified(msg.sender, trustedRoot, length);
    }

    // -------------------------------------------------------------------------
    // Internals
    // -------------------------------------------------------------------------

    /// @dev Order-sorted pairwise hashing, matching StandardMerkleTree.
    function _verifyProof(bytes32[] calldata proof, bytes32 root, bytes32 leaf) internal pure returns (bool) {
        bytes32 computed = leaf;
        uint256 length = proof.length;
        for (uint256 i = 0; i < length;) {
            bytes32 sibling = proof[i];
            computed = _hashPair(computed, sibling);
            unchecked {
                ++i;
            }
        }
        return computed == root;
    }

    function _leaf(address destination) internal pure returns (bytes32 leaf) {
        bytes32 inner;
        assembly {
            mstore(0x00, destination)
            inner := keccak256(0x00, 0x20)
            mstore(0x00, inner)
            leaf := keccak256(0x00, 0x20)
        }
    }

    function _hashPair(bytes32 a, bytes32 b) internal pure returns (bytes32 value) {
        assembly {
            switch gt(a, b)
            case 0 {
                mstore(0x00, a)
                mstore(0x20, b)
            }
            default {
                mstore(0x00, b)
                mstore(0x20, a)
            }
            value := keccak256(0x00, 0x40)
        }
    }
}
