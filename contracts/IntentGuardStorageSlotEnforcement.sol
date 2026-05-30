// SPDX-License-Identifier: MIT
pragma solidity 0.8.35;

/**
 * @title IntentGuardStorageSlotEnforcement
 * @notice Snapshots bytes32 values returned by staticcalls, then verifies
 *         they are unchanged later in the same transaction.
 */
contract IntentGuardStorageSlotEnforcement {
    // -------------------------------------------------------------------------
    // Constants
    // -------------------------------------------------------------------------

    uint8 public constant MAX_CHECKS = 10;

    bytes32 private constant COMMITMENT_DOMAIN = keccak256("IntentGuardStorageSlotEnforcement.commitment.v1");
    bytes32 private constant VALUE_DOMAIN = keccak256("IntentGuardStorageSlotEnforcement.value.v1");

    // -------------------------------------------------------------------------
    // Data
    // -------------------------------------------------------------------------

    struct StorageCheck {
        address account;
        bytes data;
    }

    // -------------------------------------------------------------------------
    // Events / Errors
    // -------------------------------------------------------------------------

    event Snapshotted(address indexed user, bytes32 indexed checkSetHash, uint256 checkCount);
    event StorageValueChecked(
        address indexed user,
        uint256 indexed index,
        address indexed account,
        bytes32 dataHash,
        bytes32 beforeValue,
        bytes32 afterValue
    );
    event Enforced(address indexed user, bytes32 indexed checkSetHash, uint256 checkCount);

    error InvalidAccount();
    error NoChecks();
    error TooManyChecks(uint256 provided, uint256 max);
    error SnapshotNotTaken(address user);
    error CheckSetMismatch();
    error CheckCallFailed(uint256 index, address account);
    error InvalidCheckReturnData(uint256 index, address account, uint256 length);
    error StorageValueChanged(uint256 index, address account, bytes32 beforeValue, bytes32 afterValue);

    // -------------------------------------------------------------------------
    // External entry points
    // -------------------------------------------------------------------------

    /// @notice Record each bytes32 value. Pair with `enforce(checks)`.
    function snapshot(StorageCheck[] calldata checks) external {
        _validateChecks(checks);

        address user = msg.sender;
        bytes32 commitmentSlot = _commitmentSlot(user);
        bytes32 checkSetHash = _checkSetHash(checks);
        _setTransient(commitmentSlot, uint256(checkSetHash));

        uint256 length = checks.length;
        for (uint256 i = 0; i < length;) {
            bytes32 value = _readValue(checks[i], i);
            _setTransient(_valueSlot(user, i), uint256(value));
            unchecked {
                ++i;
            }
        }

        emit Snapshotted(user, checkSetHash, length);
    }

    /// @notice Re-read each check and revert if any value changed.
    function enforce(StorageCheck[] calldata checks) external {
        address user = msg.sender;
        bytes32 commitmentSlot = _commitmentSlot(user);

        bytes32 checkSetHash = bytes32(_getTransient(commitmentSlot));
        if (checkSetHash == bytes32(0)) revert SnapshotNotTaken(user);

        _validateChecks(checks);

        if (_checkSetHash(checks) != checkSetHash) revert CheckSetMismatch();

        uint256 length = checks.length;
        for (uint256 i = 0; i < length;) {
            bytes32 beforeValue = bytes32(_getTransient(_valueSlot(user, i)));
            bytes32 afterValue = _readValue(checks[i], i);

            if (afterValue != beforeValue) {
                revert StorageValueChanged(i, checks[i].account, beforeValue, afterValue);
            }

            emit StorageValueChecked(user, i, checks[i].account, keccak256(checks[i].data), beforeValue, afterValue);
            unchecked {
                ++i;
            }
        }

        _setTransient(commitmentSlot, 0);

        emit Enforced(user, checkSetHash, length);
    }

    // -------------------------------------------------------------------------
    // Internals
    // -------------------------------------------------------------------------

    function _readValue(StorageCheck calldata check, uint256 index) internal view returns (bytes32) {
        (bool ok, bytes memory ret) = check.account.staticcall(check.data);
        if (!ok) revert CheckCallFailed(index, check.account);
        if (ret.length != 32) {
            revert InvalidCheckReturnData(index, check.account, ret.length);
        }
        return abi.decode(ret, (bytes32));
    }

    function _validateChecks(StorageCheck[] calldata checks) internal pure {
        if (checks.length == 0) revert NoChecks();
        if (checks.length > MAX_CHECKS) {
            revert TooManyChecks(checks.length, MAX_CHECKS);
        }
        uint256 length = checks.length;
        for (uint256 i = 0; i < length;) {
            if (checks[i].account == address(0)) revert InvalidAccount();
            unchecked {
                ++i;
            }
        }
    }

    function _checkSetHash(StorageCheck[] calldata checks) internal pure returns (bytes32 hash) {
        uint256 length = checks.length;
        hash = keccak256(abi.encode(length));
        for (uint256 i = 0; i < length;) {
            StorageCheck calldata check = checks[i];
            hash = keccak256(abi.encode(hash, check.account, keccak256(check.data)));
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

    function _valueSlot(address user, uint256 index) internal pure returns (bytes32) {
        return keccak256(abi.encode(VALUE_DOMAIN, user, index));
    }
}
