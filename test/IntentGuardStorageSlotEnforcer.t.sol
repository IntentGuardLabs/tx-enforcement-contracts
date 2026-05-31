// SPDX-License-Identifier: MIT
pragma solidity 0.8.35;

import {IntentGuardStorageSlotEnforcer} from "../contracts/IntentGuardStorageSlotEnforcer.sol";

contract MockStorageReader {
    bytes32 public value;

    function setValue(bytes32 nextValue) external {
        value = nextValue;
    }

    function twoValues() external view returns (bytes32, bytes32) {
        return (value, value);
    }

    function revertRead() external pure returns (bytes32) {
        revert("read failed");
    }
}

contract IntentGuardStorageSlotEnforcerTest {
    IntentGuardStorageSlotEnforcer internal enforcer;
    MockStorageReader internal reader;
    MockStorageReader internal otherReader;

    function setUp() public {
        enforcer = new IntentGuardStorageSlotEnforcer();
        reader = new MockStorageReader();
        otherReader = new MockStorageReader();
    }

    function testFuzz_EnforcesWhenValueIsUnchanged(bytes32 value) public {
        reader.setValue(value);

        IntentGuardStorageSlotEnforcer.StorageSlot[] memory storageSlots = _singleSlot(reader);
        IntentGuardStorageSlotEnforcer.StorageSlotConstraint[] memory constraints = _singleConstraint(reader, value);

        enforcer.snapshot(storageSlots);
        enforcer.enforce(constraints);
    }

    function testFuzz_EnforcesWhenValueChangesToExpectedValue(bytes32 beforeValue, bytes32 afterSeed) public {
        bytes32 afterValue = afterSeed == beforeValue ? bytes32(uint256(afterSeed) + 1) : afterSeed;
        reader.setValue(beforeValue);

        IntentGuardStorageSlotEnforcer.StorageSlot[] memory storageSlots = _singleSlot(reader);
        IntentGuardStorageSlotEnforcer.StorageSlotConstraint[] memory constraints =
            _singleConstraint(reader, afterValue);

        enforcer.snapshot(storageSlots);
        reader.setValue(afterValue);

        enforcer.enforce(constraints);
    }

    function testFuzz_RevertsWhenFinalValueDoesNotMatchExpected(bytes32 beforeValue, bytes32 afterSeed) public {
        bytes32 afterValue = afterSeed == beforeValue ? bytes32(uint256(afterSeed) + 1) : afterSeed;
        reader.setValue(beforeValue);

        IntentGuardStorageSlotEnforcer.StorageSlot[] memory storageSlots = _singleSlot(reader);
        IntentGuardStorageSlotEnforcer.StorageSlotConstraint[] memory constraints =
            _singleConstraint(reader, beforeValue);

        enforcer.snapshot(storageSlots);
        reader.setValue(afterValue);

        try enforcer.enforce(constraints) {
            revert("expected value mismatch");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardStorageSlotEnforcer.StorageValueMismatch.selector, "wrong error");
        }
    }

    function test_RevertsWhenEnforceWithoutSnapshot() public {
        IntentGuardStorageSlotEnforcer.StorageSlotConstraint[] memory constraints =
            _singleConstraint(reader, bytes32(0));

        try enforcer.enforce(constraints) {
            revert("expected missing snapshot");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardStorageSlotEnforcer.SnapshotNotTaken.selector, "wrong error");
        }
    }

    function test_RevertsWhenSecondEnforceReusesSnapshot(bytes32 value) public {
        reader.setValue(value);
        IntentGuardStorageSlotEnforcer.StorageSlot[] memory storageSlots = _singleSlot(reader);
        IntentGuardStorageSlotEnforcer.StorageSlotConstraint[] memory constraints = _singleConstraint(reader, value);

        enforcer.snapshot(storageSlots);
        enforcer.enforce(constraints);

        try enforcer.enforce(constraints) {
            revert("expected missing snapshot");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardStorageSlotEnforcer.SnapshotNotTaken.selector, "wrong error");
        }
    }

    function test_RevertsWhenNoStorageSlots() public {
        IntentGuardStorageSlotEnforcer.StorageSlot[] memory storageSlots =
            new IntentGuardStorageSlotEnforcer.StorageSlot[](0);

        try enforcer.snapshot(storageSlots) {
            revert("expected no storage slots");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardStorageSlotEnforcer.NoStorageSlots.selector, "wrong error");
        }
    }

    function test_RevertsAboveMaxStorageSlots() public {
        IntentGuardStorageSlotEnforcer.StorageSlot[] memory storageSlots =
            new IntentGuardStorageSlotEnforcer.StorageSlot[](33);

        try enforcer.snapshot(storageSlots) {
            revert("expected too many storage slots");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardStorageSlotEnforcer.TooManyStorageSlots.selector, "wrong error");
        }
    }

    function test_RevertsWhenStorageSlotAccountIsZero() public {
        IntentGuardStorageSlotEnforcer.StorageSlot[] memory storageSlots =
            new IntentGuardStorageSlotEnforcer.StorageSlot[](1);
        storageSlots[0] = IntentGuardStorageSlotEnforcer.StorageSlot({account: address(0), readCallData: bytes("")});

        try enforcer.snapshot(storageSlots) {
            revert("expected invalid account");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardStorageSlotEnforcer.InvalidAccount.selector, "wrong error");
        }
    }

    function test_RevertsWhenStorageSlotReadFails() public {
        IntentGuardStorageSlotEnforcer.StorageSlot[] memory storageSlots =
            new IntentGuardStorageSlotEnforcer.StorageSlot[](1);
        storageSlots[0] = IntentGuardStorageSlotEnforcer.StorageSlot({
            account: address(reader), readCallData: abi.encodeCall(reader.revertRead, ())
        });

        try enforcer.snapshot(storageSlots) {
            revert("expected read failure");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardStorageSlotEnforcer.StorageSlotReadFailed.selector, "wrong error");
        }
    }

    function test_RevertsWhenStorageSlotReturnsMoreThanBytes32() public {
        IntentGuardStorageSlotEnforcer.StorageSlot[] memory storageSlots =
            new IntentGuardStorageSlotEnforcer.StorageSlot[](1);
        storageSlots[0] = IntentGuardStorageSlotEnforcer.StorageSlot({
            account: address(reader), readCallData: abi.encodeCall(reader.twoValues, ())
        });

        try enforcer.snapshot(storageSlots) {
            revert("expected invalid return data");
        } catch (bytes memory err) {
            require(
                _selector(err) == IntentGuardStorageSlotEnforcer.InvalidStorageSlotReturnData.selector, "wrong error"
            );
        }
    }

    function test_RevertsWhenStorageSlotAccountDoesNotMatch(bytes32 value) public {
        reader.setValue(value);
        otherReader.setValue(value);
        IntentGuardStorageSlotEnforcer.StorageSlot[] memory snapshotSlots = _singleSlot(reader);
        IntentGuardStorageSlotEnforcer.StorageSlotConstraint[] memory constraints =
            _singleConstraint(otherReader, value);

        enforcer.snapshot(snapshotSlots);

        try enforcer.enforce(constraints) {
            revert("expected storage slot set mismatch");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardStorageSlotEnforcer.StorageSlotSetMismatch.selector, "wrong error");
        }
    }

    function test_RevertsWhenStorageSlotReadCallDataDoesNotMatch(bytes32 value) public {
        reader.setValue(value);
        IntentGuardStorageSlotEnforcer.StorageSlot[] memory snapshotSlots = _singleSlot(reader);

        IntentGuardStorageSlotEnforcer.StorageSlotConstraint[] memory constraints =
            new IntentGuardStorageSlotEnforcer.StorageSlotConstraint[](1);
        constraints[0] = IntentGuardStorageSlotEnforcer.StorageSlotConstraint({
            account: address(reader), readCallData: abi.encodeCall(reader.twoValues, ()), expectedValue: value
        });

        enforcer.snapshot(snapshotSlots);

        try enforcer.enforce(constraints) {
            revert("expected storage slot set mismatch");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardStorageSlotEnforcer.StorageSlotSetMismatch.selector, "wrong error");
        }
    }

    function test_RevertsWhenStorageSlotOrderDoesNotMatch(bytes32 firstValue, bytes32 secondValue) public {
        reader.setValue(firstValue);
        otherReader.setValue(secondValue);

        IntentGuardStorageSlotEnforcer.StorageSlot[] memory snapshotSlots = _twoSlots(reader, otherReader);
        IntentGuardStorageSlotEnforcer.StorageSlotConstraint[] memory constraints =
            _twoConstraints(otherReader, secondValue, reader, firstValue);

        enforcer.snapshot(snapshotSlots);

        try enforcer.enforce(constraints) {
            revert("expected storage slot set mismatch");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardStorageSlotEnforcer.StorageSlotSetMismatch.selector, "wrong error");
        }
    }

    function test_RevertsBeforeAccountValidationWhenStorageSlotCountDoesNotMatch(bytes32 value) public {
        reader.setValue(value);

        IntentGuardStorageSlotEnforcer.StorageSlot[] memory snapshotSlots =
            new IntentGuardStorageSlotEnforcer.StorageSlot[](1);
        snapshotSlots[0] = IntentGuardStorageSlotEnforcer.StorageSlot({
            account: address(reader), readCallData: abi.encodeCall(reader.value, ())
        });

        enforcer.snapshot(snapshotSlots);

        IntentGuardStorageSlotEnforcer.StorageSlotConstraint[] memory constraints =
            new IntentGuardStorageSlotEnforcer.StorageSlotConstraint[](2);
        constraints[0] = IntentGuardStorageSlotEnforcer.StorageSlotConstraint({
            account: address(reader), readCallData: abi.encodeCall(reader.value, ()), expectedValue: value
        });
        constraints[1] = IntentGuardStorageSlotEnforcer.StorageSlotConstraint({
            account: address(0), readCallData: bytes(""), expectedValue: bytes32(0)
        });

        try enforcer.enforce(constraints) {
            revert("expected storage slot set mismatch");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardStorageSlotEnforcer.StorageSlotSetMismatch.selector, "wrong error");
        }
    }

    function _singleSlot(MockStorageReader storageReader)
        internal
        view
        returns (IntentGuardStorageSlotEnforcer.StorageSlot[] memory storageSlots)
    {
        storageSlots = new IntentGuardStorageSlotEnforcer.StorageSlot[](1);
        storageSlots[0] = IntentGuardStorageSlotEnforcer.StorageSlot({
            account: address(storageReader), readCallData: abi.encodeCall(storageReader.value, ())
        });
    }

    function _twoSlots(MockStorageReader firstReader, MockStorageReader secondReader)
        internal
        view
        returns (IntentGuardStorageSlotEnforcer.StorageSlot[] memory storageSlots)
    {
        storageSlots = new IntentGuardStorageSlotEnforcer.StorageSlot[](2);
        storageSlots[0] = IntentGuardStorageSlotEnforcer.StorageSlot({
            account: address(firstReader), readCallData: abi.encodeCall(firstReader.value, ())
        });
        storageSlots[1] = IntentGuardStorageSlotEnforcer.StorageSlot({
            account: address(secondReader), readCallData: abi.encodeCall(secondReader.value, ())
        });
    }

    function _singleConstraint(MockStorageReader storageReader, bytes32 expectedValue)
        internal
        view
        returns (IntentGuardStorageSlotEnforcer.StorageSlotConstraint[] memory constraints)
    {
        constraints = new IntentGuardStorageSlotEnforcer.StorageSlotConstraint[](1);
        constraints[0] = IntentGuardStorageSlotEnforcer.StorageSlotConstraint({
            account: address(storageReader),
            readCallData: abi.encodeCall(storageReader.value, ()),
            expectedValue: expectedValue
        });
    }

    function _twoConstraints(
        MockStorageReader firstReader,
        bytes32 firstExpectedValue,
        MockStorageReader secondReader,
        bytes32 secondExpectedValue
    ) internal view returns (IntentGuardStorageSlotEnforcer.StorageSlotConstraint[] memory constraints) {
        constraints = new IntentGuardStorageSlotEnforcer.StorageSlotConstraint[](2);
        constraints[0] = IntentGuardStorageSlotEnforcer.StorageSlotConstraint({
            account: address(firstReader),
            readCallData: abi.encodeCall(firstReader.value, ()),
            expectedValue: firstExpectedValue
        });
        constraints[1] = IntentGuardStorageSlotEnforcer.StorageSlotConstraint({
            account: address(secondReader),
            readCallData: abi.encodeCall(secondReader.value, ()),
            expectedValue: secondExpectedValue
        });
    }

    function _selector(bytes memory err) internal pure returns (bytes4 selector) {
        require(err.length >= 4, "missing selector");
        assembly {
            selector := mload(add(err, 0x20))
        }
    }
}
