// SPDX-License-Identifier: MIT
pragma solidity 0.8.35;

import {IntentGuardDestinationEnforcer} from "../contracts/IntentGuardDestinationEnforcer.sol";

contract IntentGuardDestinationEnforcerTest {
    IntentGuardDestinationEnforcer internal enforcer;

    function setUp() public {
        enforcer = new IntentGuardDestinationEnforcer();
    }

    function test_VerifiesDestinationsIncludedInMerkleTree() public {
        TreeFixture memory tree = _fourLeafTree();

        address[] memory destinations = new address[](2);
        destinations[0] = tree.destinations[0];
        destinations[1] = tree.destinations[2];

        bytes32[][] memory proofs = new bytes32[][](2);
        proofs[0] = _proof(tree.leaves[1], tree.node23);
        proofs[1] = _proof(tree.leaves[3], tree.node01);

        enforcer.enforce(tree.root, destinations, proofs);
    }

    function test_HookVerifiesDestinationsIncludedInMerkleTree() public {
        TreeFixture memory tree = _fourLeafTree();

        address[] memory destinations = new address[](2);
        destinations[0] = tree.destinations[0];
        destinations[1] = tree.destinations[2];

        bytes32[][] memory proofs = new bytes32[][](2);
        proofs[0] = _proof(tree.leaves[1], tree.node23);
        proofs[1] = _proof(tree.leaves[3], tree.node01);

        enforcer.beforeHook(abi.encode(tree.root, destinations, proofs));
        enforcer.afterHook(bytes(""));
    }

    function test_RevertsWhenDestinationIsNotInMerkleTree() public {
        TreeFixture memory tree = _fourLeafTree();
        address outsider = address(0xBEEF);

        address[] memory destinations = new address[](2);
        destinations[0] = tree.destinations[0];
        destinations[1] = outsider;

        bytes32[][] memory proofs = new bytes32[][](2);
        proofs[0] = _proof(tree.leaves[1], tree.node23);
        proofs[1] = _proof(tree.leaves[3], tree.node01);

        try enforcer.enforce(tree.root, destinations, proofs) {
            revert("expected invalid proof");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardDestinationEnforcer.InvalidProof.selector, "wrong error");
        }
    }

    function test_RevertsWhenTrustedRootIsZero() public {
        address[] memory destinations = new address[](1);
        destinations[0] = address(0xA11CE);
        bytes32[][] memory proofs = new bytes32[][](1);
        proofs[0] = new bytes32[](0);

        try enforcer.enforce(bytes32(0), destinations, proofs) {
            revert("expected invalid root");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardDestinationEnforcer.InvalidRoot.selector, "wrong error");
        }
    }

    function test_RevertsWhenNoDestinations() public {
        address[] memory destinations = new address[](0);
        bytes32[][] memory proofs = new bytes32[][](0);

        try enforcer.enforce(bytes32(uint256(1)), destinations, proofs) {
            revert("expected no destinations");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardDestinationEnforcer.NoDestinations.selector, "wrong error");
        }
    }

    function test_RevertsAboveMaxDestinations() public {
        address[] memory destinations = new address[](33);
        bytes32[][] memory proofs = new bytes32[][](33);

        try enforcer.enforce(bytes32(uint256(1)), destinations, proofs) {
            revert("expected too many destinations");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardDestinationEnforcer.TooManyDestinations.selector, "wrong error");
        }
    }

    function test_RevertsWhenProofCountDoesNotMatchDestinationCount() public {
        TreeFixture memory tree = _fourLeafTree();

        address[] memory destinations = new address[](2);
        destinations[0] = tree.destinations[0];
        destinations[1] = tree.destinations[1];
        bytes32[][] memory proofs = new bytes32[][](1);
        proofs[0] = _proof(tree.leaves[1], tree.node23);

        try enforcer.enforce(tree.root, destinations, proofs) {
            revert("expected proofs count mismatch");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardDestinationEnforcer.ProofsCountMismatch.selector, "wrong error");
        }
    }

    function test_RevertsWhenDestinationIsZero() public {
        TreeFixture memory tree = _fourLeafTree();

        address[] memory destinations = new address[](1);
        destinations[0] = address(0);
        bytes32[][] memory proofs = new bytes32[][](1);
        proofs[0] = _proof(tree.leaves[1], tree.node23);

        try enforcer.enforce(tree.root, destinations, proofs) {
            revert("expected invalid destination");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardDestinationEnforcer.InvalidDestination.selector, "wrong error");
        }
    }

    struct TreeFixture {
        address[] destinations;
        bytes32[] leaves;
        bytes32 node01;
        bytes32 node23;
        bytes32 root;
    }

    function _fourLeafTree() internal pure returns (TreeFixture memory tree) {
        tree.destinations = new address[](4);
        tree.destinations[0] = address(0xA11CE);
        tree.destinations[1] = address(0xB0B);
        tree.destinations[2] = address(0xCAFE);
        tree.destinations[3] = address(0xD00D);

        tree.leaves = new bytes32[](4);
        for (uint256 i = 0; i < tree.destinations.length; i++) {
            tree.leaves[i] = _leaf(tree.destinations[i]);
        }

        tree.node01 = _hashPair(tree.leaves[0], tree.leaves[1]);
        tree.node23 = _hashPair(tree.leaves[2], tree.leaves[3]);
        tree.root = _hashPair(tree.node01, tree.node23);
    }

    function _proof(bytes32 sibling, bytes32 uncle) internal pure returns (bytes32[] memory proof) {
        proof = new bytes32[](2);
        proof[0] = sibling;
        proof[1] = uncle;
    }

    function _leaf(address destination) internal pure returns (bytes32) {
        return keccak256(bytes.concat(keccak256(abi.encode(destination))));
    }

    function _hashPair(bytes32 a, bytes32 b) internal pure returns (bytes32) {
        return a < b ? keccak256(abi.encode(a, b)) : keccak256(abi.encode(b, a));
    }

    function _selector(bytes memory err) internal pure returns (bytes4 selector) {
        require(err.length >= 4, "missing selector");
        assembly {
            selector := mload(add(err, 0x20))
        }
    }
}
