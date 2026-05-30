// SPDX-License-Identifier: MIT
pragma solidity 0.8.35;

interface IERC20 {
    function balanceOf(address account) external view returns (uint256);
}

/**
 * @title IntentGuardBalanceEnforcement
 * @notice Snapshots balances, then enforces max outflow / min inflow limits
 *         later in the same transaction.
 */
contract IntentGuardBalanceEnforcement {
    // -------------------------------------------------------------------------
    // Constants
    // -------------------------------------------------------------------------

    uint8 public constant MAX_CONSTRAINTS = 10;

    /// @dev Sentinel address for native ETH constraints (EIP-7528 convention).
    address public constant NATIVE_ETH = 0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE;

    /// @dev Distinct domains separate the transient-storage namespaces.
    ///      Balance slots only ever hold balance values; the commitment slot
    ///      only ever holds a keccak256 output. Each slot has one job.
    bytes32 private constant COMMITMENT_DOMAIN = keccak256("IntentGuardBalanceEnforcement.commitment.v1");
    bytes32 private constant BALANCE_DOMAIN = keccak256("IntentGuardBalanceEnforcement.balance.v1");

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

    event Snapshotted(address indexed user, bytes32 indexed targetSetHash, uint256 targetCount);
    event BalanceChecked(
        address indexed user,
        address indexed account,
        address indexed token,
        uint256 beforeBalance,
        uint256 afterBalance,
        uint256 gain,
        uint256 loss,
        uint256 minInflow,
        uint256 maxOutflow
    );
    event Enforced(address indexed user, bytes32 indexed targetSetHash, uint256 constraintCount);

    error InvalidAccount();
    error InvalidToken();
    error NoConstraints();
    error TooManyConstraints(uint256 provided, uint256 max);
    error SnapshotNotTaken(address user);

    /// @dev `constraints` does not match the `targets` that were snapshotted —
    ///      different count, different `(account, token)` pairs, or different
    ///      order. The on-chain check is a single hash comparison; for granular
    ///      diagnostics, the SDK should compare arrays client-side before
    ///      submission.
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
        _validateTargetsInput(targets);

        address user = msg.sender;
        bytes32 commitmentSlot = _commitmentSlot(user);
        bytes32 targetSetHash = _targetSetHash(targets);
        _setTransient(commitmentSlot, uint256(targetSetHash));

        uint256 length = targets.length;
        for (uint256 i = 0; i < length;) {
            BalanceTarget calldata t = targets[i];
            _setTransient(_balanceSlot(user, t.account, t.token), _getBalance(t.account, t.token));
            unchecked {
                ++i;
            }
        }

        emit Snapshotted(user, targetSetHash, length);
    }

    /// @notice Enforce constraints against the earlier snapshot.
    function enforce(BalanceConstraint[] calldata constraints) external {
        address user = msg.sender;
        bytes32 commitmentSlot = _commitmentSlot(user);

        bytes32 targetSetHash = bytes32(_getTransient(commitmentSlot));
        if (targetSetHash == bytes32(0)) revert SnapshotNotTaken(user);

        _validateConstraintsInput(constraints);

        if (_constraintTargetSetHash(constraints) != targetSetHash) revert ConstraintSetMismatch();

        uint256 length = constraints.length;
        for (uint256 i = 0; i < length;) {
            BalanceConstraint calldata c = constraints[i];

            uint256 beforeBal = _getTransient(_balanceSlot(user, c.account, c.token));
            uint256 afterBal = _getBalance(c.account, c.token);

            uint256 gain = afterBal > beforeBal ? afterBal - beforeBal : 0;
            uint256 loss = beforeBal > afterBal ? beforeBal - afterBal : 0;

            if (gain < c.minInflow || loss > c.maxOutflow) {
                revert ConstraintViolation(
                    c.account, c.token, beforeBal, afterBal, gain, loss, c.minInflow, c.maxOutflow
                );
            }

            emit BalanceChecked(user, c.account, c.token, beforeBal, afterBal, gain, loss, c.minInflow, c.maxOutflow);
            unchecked {
                ++i;
            }
        }

        _setTransient(commitmentSlot, 0);

        emit Enforced(user, targetSetHash, length);
    }

    // -------------------------------------------------------------------------
    // Validation
    // -------------------------------------------------------------------------

    function _validateConstraintsInput(BalanceConstraint[] calldata constraints) internal pure {
        if (constraints.length == 0) revert NoConstraints();
        if (constraints.length > MAX_CONSTRAINTS) {
            revert TooManyConstraints(constraints.length, MAX_CONSTRAINTS);
        }
        uint256 length = constraints.length;
        for (uint256 i = 0; i < length;) {
            if (constraints[i].account == address(0)) revert InvalidAccount();
            if (constraints[i].token == address(0)) revert InvalidToken();
            unchecked {
                ++i;
            }
        }
    }

    function _validateTargetsInput(BalanceTarget[] calldata targets) internal pure {
        if (targets.length == 0) revert NoConstraints();
        if (targets.length > MAX_CONSTRAINTS) {
            revert TooManyConstraints(targets.length, MAX_CONSTRAINTS);
        }
        uint256 length = targets.length;
        for (uint256 i = 0; i < length;) {
            if (targets[i].account == address(0)) revert InvalidAccount();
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

    function _targetSetHash(BalanceTarget[] calldata targets) internal pure returns (bytes32 hash) {
        uint256 length = targets.length;
        hash = keccak256(abi.encode(length));
        for (uint256 i = 0; i < length;) {
            BalanceTarget calldata target = targets[i];
            hash = keccak256(abi.encode(hash, target.account, target.token));
            unchecked {
                ++i;
            }
        }
    }

    function _constraintTargetSetHash(BalanceConstraint[] calldata constraints) internal pure returns (bytes32 hash) {
        uint256 length = constraints.length;
        hash = keccak256(abi.encode(length));
        for (uint256 i = 0; i < length;) {
            BalanceConstraint calldata constraint = constraints[i];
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

    function _commitmentSlot(address user) internal pure returns (bytes32) {
        return keccak256(abi.encode(COMMITMENT_DOMAIN, user));
    }

    function _balanceSlot(address user, address account, address token) internal pure returns (bytes32) {
        return keccak256(abi.encode(BALANCE_DOMAIN, user, account, token));
    }
}
