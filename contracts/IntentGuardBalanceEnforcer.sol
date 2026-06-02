// SPDX-License-Identifier: MIT
pragma solidity 0.8.35;

import {IIntentGuardEnforcer} from "./interfaces/IIntentGuardEnforcer.sol";

interface IERC20 {
    function balanceOf(address account) external view returns (uint256);
}

/**
 * @title IntentGuardBalanceEnforcer
 * @notice Snapshots balances, then enforces max outflow / min inflow limits
 *         later in the same transaction.
 */
contract IntentGuardBalanceEnforcer is IIntentGuardEnforcer {
    // -------------------------------------------------------------------------
    // Constants
    // -------------------------------------------------------------------------

    uint8 public constant MAX_CONSTRAINTS = 32;

    /// @dev Sentinel address for native ETH constraints (EIP-7528 convention).
    address public constant NATIVE_ETH = 0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE;

    bytes32 private constant TARGETS_HASH = keccak256("IntentGuard.targetsHash.v1");
    bytes32 private constant TARGETS_COUNT = keccak256("IntentGuard.targetsCount.v1");
    bytes32 private constant BALANCES = keccak256("IntentGuard.balances.v1");

    // -------------------------------------------------------------------------
    // Data
    // -------------------------------------------------------------------------

    struct BalanceConstraint {
        address account;
        address token;
        uint256 maxOutflow;
        uint256 minInflow;
    }

    struct BalanceTarget {
        address account;
        address token;
    }

    // -------------------------------------------------------------------------
    // Events / Errors
    // -------------------------------------------------------------------------

    event Snapshotted(address indexed user, bytes32 indexed targetsHash, uint256 targetCount);
    event Enforced(address indexed user, bytes32 indexed targetsHash, uint256 constraintCount);

    error InvalidToken();
    error NoConstraints();
    error TooManyConstraints(uint256 provided, uint256 max);
    error SnapshotNotTaken(address user);

    /// @dev Constraints do not match the snapshotted `(account, token)` list.
    error ConstraintSetMismatch();

    error ConstraintViolation(
        address account,
        address token,
        uint256 beforeBalance,
        uint256 afterBalance,
        uint256 gain,
        uint256 loss,
        uint256 minInflow,
        uint256 maxOutflow
    );

    // -------------------------------------------------------------------------
    // External entry points
    // -------------------------------------------------------------------------

    /// @notice Snapshot current balances. Use {NATIVE_ETH} for ETH.
    function snapshot(BalanceTarget[] calldata targets) external {
        _snapshot(targets);
    }

    /// @notice Decode `BalanceTarget[]` and snapshot current balances.
    function beforeHook(bytes calldata data) external override {
        _snapshot(abi.decode(data, (BalanceTarget[])));
    }

    /// @notice Enforce constraints against the earlier snapshot, in the same order.
    function enforce(BalanceConstraint[] calldata constraints) external {
        _enforce(constraints);
    }

    /// @notice Decode `BalanceConstraint[]` and enforce against the earlier snapshot.
    function afterHook(bytes calldata data) external override {
        _enforce(abi.decode(data, (BalanceConstraint[])));
    }

    // -------------------------------------------------------------------------
    // Internals
    // -------------------------------------------------------------------------

    function _snapshot(BalanceTarget[] memory targets) internal {
        _validateTargetsInput(targets);

        address user = msg.sender;
        bytes32 targetsHashSlot = _targetsHashSlot(user);
        bytes32 targetsHash = _targetsHash(targets);
        _setTransient(targetsHashSlot, uint256(targetsHash));

        uint256 length = targets.length;
        _setTransient(_targetsCountSlot(user), length);

        for (uint256 i = 0; i < length;) {
            BalanceTarget memory t = targets[i];
            _setTransient(_balanceSlot(user, t.account, t.token), _getBalance(t.account, t.token));
            unchecked {
                ++i;
            }
        }

        emit Snapshotted(user, targetsHash, length);
    }

    function _enforce(BalanceConstraint[] memory constraints) internal {
        address user = msg.sender;
        bytes32 targetsHashSlot = _targetsHashSlot(user);

        bytes32 targetsHash = bytes32(_getTransient(targetsHashSlot));
        if (targetsHash == bytes32(0)) revert SnapshotNotTaken(user);

        uint256 length = constraints.length;
        if (length != _getTransient(_targetsCountSlot(user))) revert ConstraintSetMismatch();

        _validateConstraintsInput(constraints);

        // Same `(account, token)` sequence as snapshot; constraints add policy.
        if (_constraintTargetsHash(constraints) != targetsHash) revert ConstraintSetMismatch();

        for (uint256 i = 0; i < length;) {
            BalanceConstraint memory c = constraints[i];

            uint256 beforeBal = _getTransient(_balanceSlot(user, c.account, c.token));
            uint256 afterBal = _getBalance(c.account, c.token);

            uint256 gain = afterBal > beforeBal ? afterBal - beforeBal : 0;
            uint256 loss = beforeBal > afterBal ? beforeBal - afterBal : 0;

            if (gain < c.minInflow || loss > c.maxOutflow) {
                revert ConstraintViolation(
                    c.account, c.token, beforeBal, afterBal, gain, loss, c.minInflow, c.maxOutflow
                );
            }

            unchecked {
                ++i;
            }
        }

        _setTransient(targetsHashSlot, 0);
        _setTransient(_targetsCountSlot(user), 0);

        emit Enforced(user, targetsHash, length);
    }

    // -------------------------------------------------------------------------
    // Validation
    // -------------------------------------------------------------------------

    function _validateConstraintsInput(BalanceConstraint[] memory constraints) internal pure {
        if (constraints.length == 0) revert NoConstraints();
        if (constraints.length > MAX_CONSTRAINTS) {
            revert TooManyConstraints(constraints.length, MAX_CONSTRAINTS);
        }
        uint256 length = constraints.length;
        for (uint256 i = 0; i < length;) {
            if (constraints[i].token == address(0)) revert InvalidToken();
            unchecked {
                ++i;
            }
        }
    }

    function _validateTargetsInput(BalanceTarget[] memory targets) internal pure {
        if (targets.length == 0) revert NoConstraints();
        if (targets.length > MAX_CONSTRAINTS) {
            revert TooManyConstraints(targets.length, MAX_CONSTRAINTS);
        }
        uint256 length = targets.length;
        for (uint256 i = 0; i < length;) {
            if (targets[i].token == address(0)) revert InvalidToken();
            unchecked {
                ++i;
            }
        }
    }

    // -------------------------------------------------------------------------
    // Balance lookup
    // -------------------------------------------------------------------------

    function _getBalance(address account, address token) internal view returns (uint256) {
        if (token == NATIVE_ETH) {
            return account.balance;
        }
        return IERC20(token).balanceOf(account);
    }

    function _targetsHash(BalanceTarget[] memory targets) internal pure returns (bytes32 hash) {
        uint256 length = targets.length;
        // Seed with the length so the fingerprint is explicitly array-sized.
        hash = keccak256(abi.encode(length));
        for (uint256 i = 0; i < length;) {
            BalanceTarget memory target = targets[i];
            hash = keccak256(abi.encode(hash, target.account, target.token));
            unchecked {
                ++i;
            }
        }
    }

    function _constraintTargetsHash(BalanceConstraint[] memory constraints) internal pure returns (bytes32 hash) {
        uint256 length = constraints.length;
        // Same seed as _targetsHash; policy fields are intentionally excluded.
        hash = keccak256(abi.encode(length));
        for (uint256 i = 0; i < length;) {
            BalanceConstraint memory constraint = constraints[i];
            hash = keccak256(abi.encode(hash, constraint.account, constraint.token));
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

    function _targetsHashSlot(address user) internal pure returns (bytes32) {
        return keccak256(abi.encode(TARGETS_HASH, user));
    }

    function _targetsCountSlot(address user) internal pure returns (bytes32) {
        return keccak256(abi.encode(TARGETS_COUNT, user));
    }

    function _balanceSlot(address user, address account, address token) internal pure returns (bytes32) {
        return keccak256(abi.encode(BALANCES, user, account, token));
    }
}
