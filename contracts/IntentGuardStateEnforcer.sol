// SPDX-License-Identifier: MIT
pragma solidity 0.8.35;

import {IIntentGuardEnforcer} from "./interfaces/IIntentGuardEnforcer.sol";

/**
 * @title IntentGuardStateEnforcer
 * @notice Snapshots bytes32 values returned by staticcalls, then verifies
 *         their final value later in the same transaction.
 */
contract IntentGuardStateEnforcer is IIntentGuardEnforcer {
    // -------------------------------------------------------------------------
    // Constants
    // -------------------------------------------------------------------------

    uint8 public constant MAX_STATE_VALUES = 32;

    bytes32 private constant STATE_TARGETS_HASH = keccak256("IntentGuard.stateTargetsHash.v1");
    bytes32 private constant STATE_TARGETS_COUNT = keccak256("IntentGuard.stateTargetsCount.v1");
    bytes32 private constant STATE_VALUES = keccak256("IntentGuard.stateValues.v1");

    // -------------------------------------------------------------------------
    // Data
    // -------------------------------------------------------------------------

    struct StateTarget {
        address account;
        bytes readCallData;
    }

    struct StateConstraint {
        address account;
        bytes readCallData;
        bytes32 expectedValue;
    }

    // -------------------------------------------------------------------------
    // Events / Errors
    // -------------------------------------------------------------------------

    event Snapshotted(address indexed user, bytes32 indexed stateTargetsHash, uint256 stateTargetCount);
    event Enforced(address indexed user, bytes32 indexed stateTargetsHash, uint256 stateTargetCount);

    error InvalidAccount();
    error NoStateTargets();
    error TooManyStateTargets(uint256 provided, uint256 max);
    error SnapshotNotTaken(address user);
    error StateSetMismatch();
    error StateReadFailed(uint256 index, address account);
    error InvalidStateReturnData(uint256 index, address account, uint256 length);
    error StateValueMismatch(
        uint256 index, address account, bytes32 beforeValue, bytes32 afterValue, bytes32 expectedValue
    );

    // -------------------------------------------------------------------------
    // External entry points
    // -------------------------------------------------------------------------

    /// @notice Record each bytes32 value. Pair with `enforce(constraints)`.
    function snapshot(StateTarget[] calldata targets) external {
        _snapshot(targets);
    }

    /// @notice Decode `StateTarget[]` and record each bytes32 value.
    function beforeHook(bytes calldata data) external override {
        _snapshot(abi.decode(data, (StateTarget[])));
    }

    /// @notice Re-read each state value and revert if any value is not expected.
    function enforce(StateConstraint[] calldata constraints) external {
        _enforce(constraints);
    }

    /// @notice Decode `StateConstraint[]` and enforce final state values.
    function afterHook(bytes calldata data) external override {
        _enforce(abi.decode(data, (StateConstraint[])));
    }

    // -------------------------------------------------------------------------
    // Internals
    // -------------------------------------------------------------------------

    function _snapshot(StateTarget[] memory targets) internal {
        _validateStateTargets(targets);

        address user = msg.sender;
        bytes32 stateTargetsHashSlot = _stateTargetsHashSlot(user);
        bytes32 stateTargetsHash = _stateTargetsHash(targets);
        _setTransient(stateTargetsHashSlot, uint256(stateTargetsHash));

        uint256 length = targets.length;
        _setTransient(_stateTargetsCountSlot(user), length);

        for (uint256 i = 0; i < length;) {
            bytes32 value = _readValue(targets[i], i);
            _setTransient(_stateValueSlot(user, i), uint256(value));
            unchecked {
                ++i;
            }
        }

        emit Snapshotted(user, stateTargetsHash, length);
    }

    function _enforce(StateConstraint[] memory constraints) internal {
        address user = msg.sender;
        bytes32 stateTargetsHashSlot = _stateTargetsHashSlot(user);

        bytes32 stateTargetsHash = bytes32(_getTransient(stateTargetsHashSlot));
        if (stateTargetsHash == bytes32(0)) revert SnapshotNotTaken(user);

        uint256 length = constraints.length;
        if (length != _getTransient(_stateTargetsCountSlot(user))) revert StateSetMismatch();

        _validateStateConstraints(constraints);

        if (_constraintStateTargetsHash(constraints) != stateTargetsHash) revert StateSetMismatch();

        for (uint256 i = 0; i < length;) {
            bytes32 beforeValue = bytes32(_getTransient(_stateValueSlot(user, i)));
            bytes32 afterValue = _readValue(constraints[i].account, constraints[i].readCallData, i);

            if (afterValue != constraints[i].expectedValue) {
                revert StateValueMismatch(
                    i, constraints[i].account, beforeValue, afterValue, constraints[i].expectedValue
                );
            }

            unchecked {
                ++i;
            }
        }

        _setTransient(stateTargetsHashSlot, 0);
        _setTransient(_stateTargetsCountSlot(user), 0);

        emit Enforced(user, stateTargetsHash, length);
    }

    function _readValue(StateTarget memory target, uint256 index) internal view returns (bytes32) {
        return _readValue(target.account, target.readCallData, index);
    }

    function _readValue(address account, bytes memory readCallData, uint256 index) internal view returns (bytes32) {
        (bool ok, bytes memory ret) = account.staticcall(readCallData);
        if (!ok) revert StateReadFailed(index, account);
        if (ret.length != 32) {
            revert InvalidStateReturnData(index, account, ret.length);
        }
        return abi.decode(ret, (bytes32));
    }

    function _validateStateTargets(StateTarget[] memory targets) internal pure {
        if (targets.length == 0) revert NoStateTargets();
        if (targets.length > MAX_STATE_VALUES) {
            revert TooManyStateTargets(targets.length, MAX_STATE_VALUES);
        }
        uint256 length = targets.length;
        for (uint256 i = 0; i < length;) {
            if (targets[i].account == address(0)) revert InvalidAccount();
            unchecked {
                ++i;
            }
        }
    }

    function _validateStateConstraints(StateConstraint[] memory constraints) internal pure {
        if (constraints.length == 0) revert NoStateTargets();
        if (constraints.length > MAX_STATE_VALUES) {
            revert TooManyStateTargets(constraints.length, MAX_STATE_VALUES);
        }
        uint256 length = constraints.length;
        for (uint256 i = 0; i < length;) {
            if (constraints[i].account == address(0)) revert InvalidAccount();
            unchecked {
                ++i;
            }
        }
    }

    function _stateTargetsHash(StateTarget[] memory targets) internal pure returns (bytes32 hash) {
        uint256 length = targets.length;
        hash = keccak256(abi.encode(length));
        for (uint256 i = 0; i < length;) {
            StateTarget memory target = targets[i];
            hash = keccak256(abi.encode(hash, target.account, keccak256(target.readCallData)));
            unchecked {
                ++i;
            }
        }
    }

    function _constraintStateTargetsHash(StateConstraint[] memory constraints) internal pure returns (bytes32 hash) {
        uint256 length = constraints.length;
        hash = keccak256(abi.encode(length));
        for (uint256 i = 0; i < length;) {
            StateConstraint memory constraint = constraints[i];
            hash = keccak256(abi.encode(hash, constraint.account, keccak256(constraint.readCallData)));
            unchecked {
                ++i;
            }
        }
    }

    // -------------------------------------------------------------------------
    // Transient storage (EIP-1153)
    // -------------------------------------------------------------------------

    function _setTransient(bytes32 slot, uint256 value) internal {
        assembly { tstore(slot, value) }
    }

    function _getTransient(bytes32 slot) internal view returns (uint256 value) {
        assembly { value := tload(slot) }
    }

    function _stateTargetsHashSlot(address user) internal pure returns (bytes32) {
        return keccak256(abi.encode(STATE_TARGETS_HASH, user));
    }

    function _stateTargetsCountSlot(address user) internal pure returns (bytes32) {
        return keccak256(abi.encode(STATE_TARGETS_COUNT, user));
    }

    function _stateValueSlot(address user, uint256 index) internal pure returns (bytes32) {
        return keccak256(abi.encode(STATE_VALUES, user, index));
    }
}
