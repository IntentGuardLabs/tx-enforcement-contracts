// SPDX-License-Identifier: MIT
pragma solidity 0.8.35;

import {IntentGuardDestinationEnforcement} from "../contracts/IntentGuardDestinationEnforcement.sol";

contract IntentGuardDestinationEnforcementTest {
    IntentGuardDestinationEnforcement internal enforcer;

    function setUp() public {
        enforcer = new IntentGuardDestinationEnforcement();
    }

    function testFuzz_VerifiesSingleDestination(uint160 destinationSeed) public {
        address destination = _nonZeroAddress(destinationSeed);
        address[] memory destinations = new address[](1);
        destinations[0] = destination;
        bytes32[][] memory proofs = new bytes32[][](1);
        proofs[0] = new bytes32[](0);

        enforcer.enforce(_leaf(destination), destinations, proofs);
    }

    function testFuzz_RevertsForInvalidProof(uint160 destinationSeed, bytes32 rootSeed) public {
        address destination = _nonZeroAddress(destinationSeed);
        bytes32 validRoot = _leaf(destination);
        bytes32 invalidRoot = rootSeed;
        if (invalidRoot == validRoot || invalidRoot == bytes32(0)) {
            invalidRoot = validRoot ^ bytes32(uint256(1));
            if (invalidRoot == bytes32(0)) invalidRoot = bytes32(uint256(2));
        }

        address[] memory destinations = new address[](1);
        destinations[0] = destination;
        bytes32[][] memory proofs = new bytes32[][](1);
        proofs[0] = new bytes32[](0);

        try enforcer.enforce(invalidRoot, destinations, proofs) {
            revert("expected invalid proof");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardDestinationEnforcement.InvalidProof.selector, "wrong error");
        }
    }

    function test_RevertsAboveMaxDestinations() public {
        address[] memory destinations = new address[](33);
        bytes32[][] memory proofs = new bytes32[][](33);

        try enforcer.enforce(bytes32(uint256(1)), destinations, proofs) {
            revert("expected too many destinations");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardDestinationEnforcement.TooManyDestinations.selector, "wrong error");
        }
    }

    function _nonZeroAddress(uint160 seed) internal pure returns (address) {
        if (seed == type(uint160).max) return address(1);
        return address(uint160(uint256(seed) + 1));
    }

    function _leaf(address destination) internal pure returns (bytes32) {
        return keccak256(bytes.concat(keccak256(abi.encode(destination))));
    }

    function _selector(bytes memory err) internal pure returns (bytes4 selector) {
        require(err.length >= 4, "missing selector");
        assembly {
            selector := mload(add(err, 0x20))
        }
    }
}
