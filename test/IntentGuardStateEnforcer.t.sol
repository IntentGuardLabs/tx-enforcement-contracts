// SPDX-License-Identifier: MIT
pragma solidity 0.8.35;

import {IntentGuardStateEnforcer} from "../contracts/IntentGuardStateEnforcer.sol";

contract MockStateReader {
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

contract MockImplementationReader {
    address public implementation;

    function setImplementation(address nextImplementation) external {
        implementation = nextImplementation;
    }
}

contract IntentGuardStateEnforcerTest {
    IntentGuardStateEnforcer internal enforcer;
    MockStateReader internal reader;
    MockStateReader internal otherReader;
    MockImplementationReader internal implementationReader;

    function setUp() public {
        enforcer = new IntentGuardStateEnforcer();
        reader = new MockStateReader();
        otherReader = new MockStateReader();
        implementationReader = new MockImplementationReader();
    }

    function testFuzz_EnforcesWhenValueIsUnchanged(bytes32 value) public {
        reader.setValue(value);

        IntentGuardStateEnforcer.StateTarget[] memory stateTargets = _singleTarget(reader);
        IntentGuardStateEnforcer.StateConstraint[] memory constraints = _singleConstraint(reader, value);

        enforcer.snapshot(stateTargets);
        enforcer.enforce(constraints);
    }

    function testFuzz_HooksEnforceWhenValueIsUnchanged(bytes32 value) public {
        reader.setValue(value);

        IntentGuardStateEnforcer.StateTarget[] memory stateTargets = _singleTarget(reader);
        IntentGuardStateEnforcer.StateConstraint[] memory constraints = _singleConstraint(reader, value);

        enforcer.beforeHook(abi.encode(stateTargets));
        enforcer.afterHook(abi.encode(constraints));
    }

    function testFuzz_EnforcesWhenValueChangesToExpectedValue(bytes32 beforeValue, bytes32 afterSeed) public {
        bytes32 afterValue = afterSeed == beforeValue ? bytes32(uint256(afterSeed) + 1) : afterSeed;
        reader.setValue(beforeValue);

        IntentGuardStateEnforcer.StateTarget[] memory stateTargets = _singleTarget(reader);
        IntentGuardStateEnforcer.StateConstraint[] memory constraints = _singleConstraint(reader, afterValue);

        enforcer.snapshot(stateTargets);
        reader.setValue(afterValue);

        enforcer.enforce(constraints);
    }

    function testFuzz_EnforcesImplementationAddressRead(address beforeImplementation, address afterImplementation)
        public
    {
        implementationReader.setImplementation(beforeImplementation);

        IntentGuardStateEnforcer.StateTarget[] memory stateTargets = new IntentGuardStateEnforcer.StateTarget[](1);
        stateTargets[0] = IntentGuardStateEnforcer.StateTarget({
            account: address(implementationReader),
            readCallData: abi.encodeCall(implementationReader.implementation, ())
        });

        IntentGuardStateEnforcer.StateConstraint[] memory constraints =
            new IntentGuardStateEnforcer.StateConstraint[](1);
        constraints[0] = IntentGuardStateEnforcer.StateConstraint({
            account: address(implementationReader),
            readCallData: abi.encodeCall(implementationReader.implementation, ()),
            expectedValue: _addressToBytes32(afterImplementation)
        });

        enforcer.snapshot(stateTargets);
        implementationReader.setImplementation(afterImplementation);

        enforcer.enforce(constraints);
    }

    function testFuzz_RevertsWhenFinalValueDoesNotMatchExpected(bytes32 beforeValue, bytes32 afterSeed) public {
        bytes32 afterValue = afterSeed == beforeValue ? bytes32(uint256(afterSeed) + 1) : afterSeed;
        reader.setValue(beforeValue);

        IntentGuardStateEnforcer.StateTarget[] memory stateTargets = _singleTarget(reader);
        IntentGuardStateEnforcer.StateConstraint[] memory constraints = _singleConstraint(reader, beforeValue);

        enforcer.snapshot(stateTargets);
        reader.setValue(afterValue);

        try enforcer.enforce(constraints) {
            revert("expected value mismatch");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardStateEnforcer.StateValueMismatch.selector, "wrong error");
        }
    }

    function test_RevertsWhenEnforceWithoutSnapshot() public {
        IntentGuardStateEnforcer.StateConstraint[] memory constraints = _singleConstraint(reader, bytes32(0));

        try enforcer.enforce(constraints) {
            revert("expected missing snapshot");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardStateEnforcer.SnapshotNotTaken.selector, "wrong error");
        }
    }

    function test_RevertsWhenSecondEnforceReusesSnapshot(bytes32 value) public {
        reader.setValue(value);
        IntentGuardStateEnforcer.StateTarget[] memory stateTargets = _singleTarget(reader);
        IntentGuardStateEnforcer.StateConstraint[] memory constraints = _singleConstraint(reader, value);

        enforcer.snapshot(stateTargets);
        enforcer.enforce(constraints);

        try enforcer.enforce(constraints) {
            revert("expected missing snapshot");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardStateEnforcer.SnapshotNotTaken.selector, "wrong error");
        }
    }

    function test_RevertsWhenNoStateTargets() public {
        IntentGuardStateEnforcer.StateTarget[] memory stateTargets = new IntentGuardStateEnforcer.StateTarget[](0);

        try enforcer.snapshot(stateTargets) {
            revert("expected no state targets");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardStateEnforcer.NoStateTargets.selector, "wrong error");
        }
    }

    function test_RevertsAboveMaxStateTargets() public {
        IntentGuardStateEnforcer.StateTarget[] memory stateTargets = new IntentGuardStateEnforcer.StateTarget[](33);

        try enforcer.snapshot(stateTargets) {
            revert("expected too many state targets");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardStateEnforcer.TooManyStateTargets.selector, "wrong error");
        }
    }

    function test_RevertsWhenStateTargetAccountIsZero() public {
        IntentGuardStateEnforcer.StateTarget[] memory stateTargets = new IntentGuardStateEnforcer.StateTarget[](1);
        stateTargets[0] = IntentGuardStateEnforcer.StateTarget({account: address(0), readCallData: bytes("")});

        try enforcer.snapshot(stateTargets) {
            revert("expected invalid account");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardStateEnforcer.InvalidAccount.selector, "wrong error");
        }
    }

    function test_RevertsWhenStateTargetReadFails() public {
        IntentGuardStateEnforcer.StateTarget[] memory stateTargets = new IntentGuardStateEnforcer.StateTarget[](1);
        stateTargets[0] = IntentGuardStateEnforcer.StateTarget({
            account: address(reader), readCallData: abi.encodeCall(reader.revertRead, ())
        });

        try enforcer.snapshot(stateTargets) {
            revert("expected read failure");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardStateEnforcer.StateReadFailed.selector, "wrong error");
        }
    }

    function test_RevertsWhenStateTargetReturnsMoreThanBytes32() public {
        IntentGuardStateEnforcer.StateTarget[] memory stateTargets = new IntentGuardStateEnforcer.StateTarget[](1);
        stateTargets[0] = IntentGuardStateEnforcer.StateTarget({
            account: address(reader), readCallData: abi.encodeCall(reader.twoValues, ())
        });

        try enforcer.snapshot(stateTargets) {
            revert("expected invalid return data");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardStateEnforcer.InvalidStateReturnData.selector, "wrong error");
        }
    }

    function test_RevertsWhenStateTargetAccountDoesNotMatch(bytes32 value) public {
        reader.setValue(value);
        otherReader.setValue(value);
        IntentGuardStateEnforcer.StateTarget[] memory snapshotTargets = _singleTarget(reader);
        IntentGuardStateEnforcer.StateConstraint[] memory constraints = _singleConstraint(otherReader, value);

        enforcer.snapshot(snapshotTargets);

        try enforcer.enforce(constraints) {
            revert("expected state set mismatch");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardStateEnforcer.StateSetMismatch.selector, "wrong error");
        }
    }

    function test_RevertsWhenStateTargetReadCallDataDoesNotMatch(bytes32 value) public {
        reader.setValue(value);
        IntentGuardStateEnforcer.StateTarget[] memory snapshotTargets = _singleTarget(reader);

        IntentGuardStateEnforcer.StateConstraint[] memory constraints =
            new IntentGuardStateEnforcer.StateConstraint[](1);
        constraints[0] = IntentGuardStateEnforcer.StateConstraint({
            account: address(reader), readCallData: abi.encodeCall(reader.twoValues, ()), expectedValue: value
        });

        enforcer.snapshot(snapshotTargets);

        try enforcer.enforce(constraints) {
            revert("expected state set mismatch");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardStateEnforcer.StateSetMismatch.selector, "wrong error");
        }
    }

    function test_RevertsWhenStateTargetOrderDoesNotMatch(bytes32 firstValue, bytes32 secondValue) public {
        reader.setValue(firstValue);
        otherReader.setValue(secondValue);

        IntentGuardStateEnforcer.StateTarget[] memory snapshotTargets = _twoTargets(reader, otherReader);
        IntentGuardStateEnforcer.StateConstraint[] memory constraints =
            _twoConstraints(otherReader, secondValue, reader, firstValue);

        enforcer.snapshot(snapshotTargets);

        try enforcer.enforce(constraints) {
            revert("expected state set mismatch");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardStateEnforcer.StateSetMismatch.selector, "wrong error");
        }
    }

    function test_RevertsBeforeAccountValidationWhenStateTargetCountDoesNotMatch(bytes32 value) public {
        reader.setValue(value);

        IntentGuardStateEnforcer.StateTarget[] memory snapshotTargets = new IntentGuardStateEnforcer.StateTarget[](1);
        snapshotTargets[0] = IntentGuardStateEnforcer.StateTarget({
            account: address(reader), readCallData: abi.encodeCall(reader.value, ())
        });

        enforcer.snapshot(snapshotTargets);

        IntentGuardStateEnforcer.StateConstraint[] memory constraints =
            new IntentGuardStateEnforcer.StateConstraint[](2);
        constraints[0] = IntentGuardStateEnforcer.StateConstraint({
            account: address(reader), readCallData: abi.encodeCall(reader.value, ()), expectedValue: value
        });
        constraints[1] = IntentGuardStateEnforcer.StateConstraint({
            account: address(0), readCallData: bytes(""), expectedValue: bytes32(0)
        });

        try enforcer.enforce(constraints) {
            revert("expected state set mismatch");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardStateEnforcer.StateSetMismatch.selector, "wrong error");
        }
    }

    function _singleTarget(MockStateReader stateReader)
        internal
        view
        returns (IntentGuardStateEnforcer.StateTarget[] memory stateTargets)
    {
        stateTargets = new IntentGuardStateEnforcer.StateTarget[](1);
        stateTargets[0] = IntentGuardStateEnforcer.StateTarget({
            account: address(stateReader), readCallData: abi.encodeCall(stateReader.value, ())
        });
    }

    function _twoTargets(MockStateReader firstReader, MockStateReader secondReader)
        internal
        view
        returns (IntentGuardStateEnforcer.StateTarget[] memory stateTargets)
    {
        stateTargets = new IntentGuardStateEnforcer.StateTarget[](2);
        stateTargets[0] = IntentGuardStateEnforcer.StateTarget({
            account: address(firstReader), readCallData: abi.encodeCall(firstReader.value, ())
        });
        stateTargets[1] = IntentGuardStateEnforcer.StateTarget({
            account: address(secondReader), readCallData: abi.encodeCall(secondReader.value, ())
        });
    }

    function _singleConstraint(MockStateReader stateReader, bytes32 expectedValue)
        internal
        view
        returns (IntentGuardStateEnforcer.StateConstraint[] memory constraints)
    {
        constraints = new IntentGuardStateEnforcer.StateConstraint[](1);
        constraints[0] = IntentGuardStateEnforcer.StateConstraint({
            account: address(stateReader),
            readCallData: abi.encodeCall(stateReader.value, ()),
            expectedValue: expectedValue
        });
    }

    function _twoConstraints(
        MockStateReader firstReader,
        bytes32 firstExpectedValue,
        MockStateReader secondReader,
        bytes32 secondExpectedValue
    ) internal view returns (IntentGuardStateEnforcer.StateConstraint[] memory constraints) {
        constraints = new IntentGuardStateEnforcer.StateConstraint[](2);
        constraints[0] = IntentGuardStateEnforcer.StateConstraint({
            account: address(firstReader),
            readCallData: abi.encodeCall(firstReader.value, ()),
            expectedValue: firstExpectedValue
        });
        constraints[1] = IntentGuardStateEnforcer.StateConstraint({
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

    function _addressToBytes32(address account) internal pure returns (bytes32) {
        return bytes32(uint256(uint160(account)));
    }
}
