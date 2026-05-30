// SPDX-License-Identifier: MIT
pragma solidity 0.8.35;

import {IntentGuardStorageSlotEnforcement} from "../contracts/IntentGuardStorageSlotEnforcement.sol";

contract MockStorageReader {
    bytes32 public value;

    function setValue(bytes32 nextValue) external {
        value = nextValue;
    }

    function twoValues() external view returns (bytes32, bytes32) {
        return (value, value);
    }
}

contract IntentGuardStorageSlotEnforcementTest {
    IntentGuardStorageSlotEnforcement internal enforcer;
    MockStorageReader internal reader;

    function setUp() public {
        enforcer = new IntentGuardStorageSlotEnforcement();
        reader = new MockStorageReader();
    }

    function testFuzz_EnforcesWhenValueIsUnchanged(bytes32 value) public {
        reader.setValue(value);

        IntentGuardStorageSlotEnforcement.StorageCheck[] memory checks =
            new IntentGuardStorageSlotEnforcement.StorageCheck[](1);
        checks[0] = IntentGuardStorageSlotEnforcement.StorageCheck({
            account: address(reader), data: abi.encodeCall(reader.value, ())
        });

        enforcer.snapshot(checks);
        enforcer.enforce(checks);
    }

    function testFuzz_RevertsWhenValueChanges(bytes32 beforeValue, bytes32 afterSeed) public {
        bytes32 afterValue = afterSeed == beforeValue ? bytes32(uint256(afterSeed) + 1) : afterSeed;
        reader.setValue(beforeValue);

        IntentGuardStorageSlotEnforcement.StorageCheck[] memory checks =
            new IntentGuardStorageSlotEnforcement.StorageCheck[](1);
        checks[0] = IntentGuardStorageSlotEnforcement.StorageCheck({
            account: address(reader), data: abi.encodeCall(reader.value, ())
        });

        enforcer.snapshot(checks);
        reader.setValue(afterValue);

        try enforcer.enforce(checks) {
            revert("expected value change");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardStorageSlotEnforcement.StorageValueChanged.selector, "wrong error");
        }
    }

    function test_RevertsWhenCheckReturnsMoreThanBytes32() public {
        IntentGuardStorageSlotEnforcement.StorageCheck[] memory checks =
            new IntentGuardStorageSlotEnforcement.StorageCheck[](1);
        checks[0] = IntentGuardStorageSlotEnforcement.StorageCheck({
            account: address(reader), data: abi.encodeCall(reader.twoValues, ())
        });

        try enforcer.snapshot(checks) {
            revert("expected invalid return data");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardStorageSlotEnforcement.InvalidCheckReturnData.selector, "wrong error");
        }
    }

    function _selector(bytes memory err) internal pure returns (bytes4 selector) {
        require(err.length >= 4, "missing selector");
        assembly {
            selector := mload(add(err, 0x20))
        }
    }
}
