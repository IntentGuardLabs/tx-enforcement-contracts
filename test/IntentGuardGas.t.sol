// SPDX-License-Identifier: MIT
pragma solidity 0.8.35;

import {IntentGuardBalanceEnforcer} from "../contracts/IntentGuardBalanceEnforcer.sol";
import {IntentGuardDestinationEnforcer} from "../contracts/IntentGuardDestinationEnforcer.sol";
import {IntentGuardStateEnforcer} from "../contracts/IntentGuardStateEnforcer.sol";

contract GasMockERC20 {
    mapping(address => uint256) public balanceOf;

    function setBalance(address account, uint256 balance) external {
        balanceOf[account] = balance;
    }
}

contract GasMockStateReader {
    bytes32 public value = bytes32(uint256(1));
}

contract IntentGuardGasReport {
    event log_named_uint(string key, uint256 value);

    IntentGuardBalanceEnforcer internal balanceEnforcer;
    IntentGuardDestinationEnforcer internal destinationEnforcer;
    IntentGuardStateEnforcer internal stateEnforcer;
    GasMockERC20 internal token;
    GasMockStateReader internal reader;

    function setUp() public {
        balanceEnforcer = new IntentGuardBalanceEnforcer();
        destinationEnforcer = new IntentGuardDestinationEnforcer();
        stateEnforcer = new IntentGuardStateEnforcer();
        token = new GasMockERC20();
        reader = new GasMockStateReader();
    }

    function testReport_BalanceRoundTripThirtyTwoConstraints() public {
        uint256 length = balanceEnforcer.MAX_CONSTRAINTS();
        IntentGuardBalanceEnforcer.BalanceTarget[] memory targets =
            new IntentGuardBalanceEnforcer.BalanceTarget[](length);
        IntentGuardBalanceEnforcer.BalanceConstraint[] memory constraints =
            new IntentGuardBalanceEnforcer.BalanceConstraint[](length);

        for (uint256 i = 0; i < length; i++) {
            address account = address(uint160(i + 1));
            token.setBalance(account, i + 1);
            targets[i] = IntentGuardBalanceEnforcer.BalanceTarget({account: account, token: address(token)});
            constraints[i] = IntentGuardBalanceEnforcer.BalanceConstraint({
                account: account, token: address(token), maxOutflow: 0, minInflow: 0
            });
        }

        uint256 gasUsed = _measureBalanceRoundTrip(targets, constraints);
        _logCost("balance 32 constraints", gasUsed);
    }

    function testReport_DestinationThirtyTwoWithDepthFiveProofs() public {
        uint256 length = destinationEnforcer.MAX_DESTINATIONS();
        (bytes32 root, address[] memory destinations, bytes32[][] memory proofs) = _destinationTree(length);

        uint256 startGas = gasleft();
        destinationEnforcer.enforce(root, destinations, proofs);
        uint256 gasUsed = startGas - gasleft();

        _logCost("destination 32 proofs", gasUsed);
    }

    function testReport_StateRoundTripThirtyTwoValues() public {
        uint256 length = stateEnforcer.MAX_STATE_VALUES();
        IntentGuardStateEnforcer.StateTarget[] memory stateTargets = new IntentGuardStateEnforcer.StateTarget[](length);
        IntentGuardStateEnforcer.StateConstraint[] memory constraints =
            new IntentGuardStateEnforcer.StateConstraint[](length);
        for (uint256 i = 0; i < length; i++) {
            stateTargets[i] = IntentGuardStateEnforcer.StateTarget({
                account: address(reader), readCallData: abi.encodeCall(reader.value, ())
            });
            constraints[i] = IntentGuardStateEnforcer.StateConstraint({
                account: address(reader), readCallData: abi.encodeCall(reader.value, ()), expectedValue: reader.value()
            });
        }

        uint256 startGas = gasleft();
        stateEnforcer.snapshot(stateTargets);
        stateEnforcer.enforce(constraints);
        uint256 gasUsed = startGas - gasleft();

        _logCost("state 32 values", gasUsed);
    }

    function _measureBalanceRoundTrip(
        IntentGuardBalanceEnforcer.BalanceTarget[] memory targets,
        IntentGuardBalanceEnforcer.BalanceConstraint[] memory constraints
    ) internal returns (uint256 gasUsed) {
        uint256 startGas = gasleft();
        balanceEnforcer.snapshot(targets);
        balanceEnforcer.enforce(constraints);
        gasUsed = startGas - gasleft();
    }

    function _logCost(string memory label, uint256 gasUsed) internal {
        emit log_named_uint(string.concat(label, " gas"), gasUsed);
        emit log_named_uint(string.concat(label, " gas price wei"), tx.gasprice);
        emit log_named_uint(string.concat(label, " cost wei"), gasUsed * tx.gasprice);
    }

    function _destinationTree(uint256 length)
        internal
        pure
        returns (bytes32 root, address[] memory destinations, bytes32[][] memory proofs)
    {
        destinations = new address[](length);
        bytes32[] memory level0 = new bytes32[](length);
        for (uint256 i = 0; i < length; i++) {
            destinations[i] = address(uint160(i + 1));
            level0[i] = _leaf(destinations[i]);
        }

        bytes32[] memory level1 = _nextLevel(level0);
        bytes32[] memory level2 = _nextLevel(level1);
        bytes32[] memory level3 = _nextLevel(level2);
        bytes32[] memory level4 = _nextLevel(level3);
        bytes32[] memory level5 = _nextLevel(level4);
        root = level5[0];

        proofs = new bytes32[][](length);
        for (uint256 i = 0; i < length; i++) {
            proofs[i] = new bytes32[](5);
            uint256 index = i;
            proofs[i][0] = level0[index ^ 1];
            index >>= 1;
            proofs[i][1] = level1[index ^ 1];
            index >>= 1;
            proofs[i][2] = level2[index ^ 1];
            index >>= 1;
            proofs[i][3] = level3[index ^ 1];
            index >>= 1;
            proofs[i][4] = level4[index ^ 1];
        }
    }

    function _nextLevel(bytes32[] memory current) internal pure returns (bytes32[] memory next) {
        next = new bytes32[](current.length / 2);
        for (uint256 i = 0; i < next.length; i++) {
            next[i] = _hashPair(current[i * 2], current[i * 2 + 1]);
        }
    }

    function _leaf(address destination) internal pure returns (bytes32) {
        return keccak256(bytes.concat(keccak256(abi.encode(destination))));
    }

    function _hashPair(bytes32 a, bytes32 b) internal pure returns (bytes32) {
        return a <= b ? keccak256(abi.encodePacked(a, b)) : keccak256(abi.encodePacked(b, a));
    }
}
