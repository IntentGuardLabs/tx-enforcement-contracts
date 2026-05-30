// SPDX-License-Identifier: MIT
pragma solidity 0.8.35;

import {MerkleProof} from "openzeppelin-contracts/contracts/utils/cryptography/MerkleProof.sol";

/**
 * @title IntentGuardDestinationEnforcer
 * @notice Verifies declared destinations against a trusted-destination
 *         Merkle root.
 */
contract IntentGuardDestinationEnforcer {
    // -------------------------------------------------------------------------
    // Constants
    // -------------------------------------------------------------------------

    uint8 public constant MAX_DESTINATIONS = 32;

    // -------------------------------------------------------------------------
    // Events / Errors
    // -------------------------------------------------------------------------

    event Enforced(address indexed user, bytes32 indexed trustedRoot, uint256 destinationCount);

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
            if (!MerkleProof.verifyCalldata(proofs[i], trustedRoot, leaf)) {
                revert InvalidProof(i, dst);
            }

            unchecked {
                ++i;
            }
        }

        emit Enforced(msg.sender, trustedRoot, length);
    }

    // -------------------------------------------------------------------------
    // Internals
    // -------------------------------------------------------------------------

    /// @dev Matches OpenZeppelin StandardMerkleTree leaf hashing for ["address"].
    function _leaf(address destination) internal pure returns (bytes32 leaf) {
        bytes32 inner;
        assembly {
            mstore(0x00, destination)
            inner := keccak256(0x00, 0x20)
            mstore(0x00, inner)
            leaf := keccak256(0x00, 0x20)
        }
    }
}
