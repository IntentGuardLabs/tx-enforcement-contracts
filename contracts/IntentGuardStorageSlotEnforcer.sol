// SPDX-License-Identifier: MIT
pragma solidity 0.8.35;

/**
 * @title IntentGuardStorageSlotEnforcer
 * @notice Snapshots bytes32 values returned by staticcalls, then verifies
 *         they are unchanged later in the same transaction.
 */
contract IntentGuardStorageSlotEnforcer {
    // -------------------------------------------------------------------------
    // Constants
    // -------------------------------------------------------------------------

    uint8 public constant MAX_STORAGE_SLOTS = 32;

    bytes32 private constant STORAGE_SLOTS_HASH = keccak256("IntentGuard.storageSlotsHash.v1");
    bytes32 private constant STORAGE_SLOTS_COUNT = keccak256("IntentGuard.storageSlotsCount.v1");
    bytes32 private constant STORAGE_VALUES = keccak256("IntentGuard.storageValues.v1");

    // -------------------------------------------------------------------------
    // Data
    // -------------------------------------------------------------------------

    struct StorageSlot {
        address account;
        bytes readCallData;
    }

    // -------------------------------------------------------------------------
    // Events / Errors
    // -------------------------------------------------------------------------

    event Snapshotted(address indexed user, bytes32 indexed storageSlotsHash, uint256 storageSlotCount);
    event Enforced(address indexed user, bytes32 indexed storageSlotsHash, uint256 storageSlotCount);

    error InvalidAccount();
    error NoStorageSlots();
    error TooManyStorageSlots(uint256 provided, uint256 max);
    error SnapshotNotTaken(address user);
    error StorageSlotSetMismatch();
    error StorageSlotReadFailed(uint256 index, address account);
    error InvalidStorageSlotReturnData(uint256 index, address account, uint256 length);
    error StorageValueChanged(uint256 index, address account, bytes32 beforeValue, bytes32 afterValue);

    // -------------------------------------------------------------------------
    // External entry points
    // -------------------------------------------------------------------------

    /// @notice Record each bytes32 value. Pair with `enforce(storageSlots)`.
    function snapshot(StorageSlot[] calldata storageSlots) external {
        _validateStorageSlots(storageSlots);

        address user = msg.sender;
        bytes32 storageSlotsHashSlot = _storageSlotsHashSlot(user);
        bytes32 storageSlotsHash = _storageSlotsHash(storageSlots);
        _setTransient(storageSlotsHashSlot, uint256(storageSlotsHash));

        uint256 length = storageSlots.length;
        _setTransient(_storageSlotsCountSlot(user), length);

        for (uint256 i = 0; i < length;) {
            bytes32 value = _readValue(storageSlots[i], i);
            _setTransient(_storageValueSlot(user, i), uint256(value));
            unchecked {
                ++i;
            }
        }

        emit Snapshotted(user, storageSlotsHash, length);
    }

    /// @notice Re-read each storage slot and revert if any value changed.
    function enforce(StorageSlot[] calldata storageSlots) external {
        address user = msg.sender;
        bytes32 storageSlotsHashSlot = _storageSlotsHashSlot(user);

        bytes32 storageSlotsHash = bytes32(_getTransient(storageSlotsHashSlot));
        if (storageSlotsHash == bytes32(0)) revert SnapshotNotTaken(user);

        uint256 length = storageSlots.length;
        if (length != _getTransient(_storageSlotsCountSlot(user))) revert StorageSlotSetMismatch();

        _validateStorageSlots(storageSlots);

        if (_storageSlotsHash(storageSlots) != storageSlotsHash) revert StorageSlotSetMismatch();

        for (uint256 i = 0; i < length;) {
            bytes32 beforeValue = bytes32(_getTransient(_storageValueSlot(user, i)));
            bytes32 afterValue = _readValue(storageSlots[i], i);

            if (afterValue != beforeValue) {
                revert StorageValueChanged(i, storageSlots[i].account, beforeValue, afterValue);
            }

            unchecked {
                ++i;
            }
        }

        _setTransient(storageSlotsHashSlot, 0);
        _setTransient(_storageSlotsCountSlot(user), 0);

        emit Enforced(user, storageSlotsHash, length);
    }

    // -------------------------------------------------------------------------
    // Internals
    // -------------------------------------------------------------------------

    function _readValue(StorageSlot calldata storageSlot, uint256 index) internal view returns (bytes32) {
        (bool ok, bytes memory ret) = storageSlot.account.staticcall(storageSlot.readCallData);
        if (!ok) revert StorageSlotReadFailed(index, storageSlot.account);
        if (ret.length != 32) {
            revert InvalidStorageSlotReturnData(index, storageSlot.account, ret.length);
        }
        return abi.decode(ret, (bytes32));
    }

    function _validateStorageSlots(StorageSlot[] calldata storageSlots) internal pure {
        if (storageSlots.length == 0) revert NoStorageSlots();
        if (storageSlots.length > MAX_STORAGE_SLOTS) {
            revert TooManyStorageSlots(storageSlots.length, MAX_STORAGE_SLOTS);
        }
        uint256 length = storageSlots.length;
        for (uint256 i = 0; i < length;) {
            if (storageSlots[i].account == address(0)) revert InvalidAccount();
            unchecked {
                ++i;
            }
        }
    }

    function _storageSlotsHash(StorageSlot[] calldata storageSlots) internal pure returns (bytes32 hash) {
        uint256 length = storageSlots.length;
        hash = keccak256(abi.encode(length));
        for (uint256 i = 0; i < length;) {
            StorageSlot calldata storageSlot = storageSlots[i];
            hash = keccak256(abi.encode(hash, storageSlot.account, keccak256(storageSlot.readCallData)));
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

    function _storageSlotsHashSlot(address user) internal pure returns (bytes32) {
        return keccak256(abi.encode(STORAGE_SLOTS_HASH, user));
    }

    function _storageSlotsCountSlot(address user) internal pure returns (bytes32) {
        return keccak256(abi.encode(STORAGE_SLOTS_COUNT, user));
    }

    function _storageValueSlot(address user, uint256 index) internal pure returns (bytes32) {
        return keccak256(abi.encode(STORAGE_VALUES, user, index));
    }
}
