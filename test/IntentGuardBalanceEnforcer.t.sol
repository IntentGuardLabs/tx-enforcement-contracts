// SPDX-License-Identifier: MIT
pragma solidity 0.8.35;

import {IntentGuardBalanceEnforcer} from "../contracts/IntentGuardBalanceEnforcer.sol";

contract MockERC20 {
    mapping(address => uint256) public balanceOf;

    function setBalance(address account, uint256 balance) external {
        balanceOf[account] = balance;
    }
}

contract IntentGuardBalanceEnforcerTest {
    IntentGuardBalanceEnforcer internal enforcer;
    MockERC20 internal token;

    function setUp() public {
        enforcer = new IntentGuardBalanceEnforcer();
        token = new MockERC20();
    }

    function testFuzz_EnforcesWhenBalanceDeltaMatchesConstraint(
        uint160 accountSeed,
        uint128 beforeBalance,
        uint128 afterBalance
    ) public {
        address account = _nonZeroAddress(accountSeed);
        token.setBalance(account, beforeBalance);

        IntentGuardBalanceEnforcer.BalanceTarget[] memory targets = new IntentGuardBalanceEnforcer.BalanceTarget[](1);
        targets[0] = IntentGuardBalanceEnforcer.BalanceTarget({account: account, token: address(token)});
        enforcer.snapshot(targets);

        token.setBalance(account, afterBalance);

        uint256 gain = afterBalance > beforeBalance ? uint256(afterBalance) - beforeBalance : 0;
        uint256 loss = beforeBalance > afterBalance ? uint256(beforeBalance) - afterBalance : 0;

        IntentGuardBalanceEnforcer.BalanceConstraint[] memory constraints =
            new IntentGuardBalanceEnforcer.BalanceConstraint[](1);
        constraints[0] = IntentGuardBalanceEnforcer.BalanceConstraint({
            account: account, token: address(token), maxOutflow: loss, minInflow: gain
        });

        enforcer.enforce(constraints);
    }

    function testFuzz_HooksEnforceWhenBalanceDeltaMatchesConstraint(
        uint160 accountSeed,
        uint128 beforeBalance,
        uint128 afterBalance
    ) public {
        address account = _nonZeroAddress(accountSeed);
        token.setBalance(account, beforeBalance);

        IntentGuardBalanceEnforcer.BalanceTarget[] memory targets = new IntentGuardBalanceEnforcer.BalanceTarget[](1);
        targets[0] = IntentGuardBalanceEnforcer.BalanceTarget({account: account, token: address(token)});
        enforcer.beforeHook(abi.encode(targets));

        token.setBalance(account, afterBalance);

        uint256 gain = afterBalance > beforeBalance ? uint256(afterBalance) - beforeBalance : 0;
        uint256 loss = beforeBalance > afterBalance ? uint256(beforeBalance) - afterBalance : 0;

        IntentGuardBalanceEnforcer.BalanceConstraint[] memory constraints =
            new IntentGuardBalanceEnforcer.BalanceConstraint[](1);
        constraints[0] = IntentGuardBalanceEnforcer.BalanceConstraint({
            account: account, token: address(token), maxOutflow: loss, minInflow: gain
        });

        enforcer.afterHook(abi.encode(constraints));
    }

    function testFuzz_RevertsWhenOutflowExceedsConstraint(uint160 accountSeed, uint128 beforeSeed, uint128 lossSeed)
        public
    {
        address account = _nonZeroAddress(accountSeed);
        uint256 beforeBalance = uint256(beforeSeed) + 1;
        uint256 loss = (uint256(lossSeed) % beforeBalance) + 1;

        token.setBalance(account, beforeBalance);

        IntentGuardBalanceEnforcer.BalanceTarget[] memory targets = new IntentGuardBalanceEnforcer.BalanceTarget[](1);
        targets[0] = IntentGuardBalanceEnforcer.BalanceTarget({account: account, token: address(token)});
        enforcer.snapshot(targets);

        token.setBalance(account, beforeBalance - loss);

        IntentGuardBalanceEnforcer.BalanceConstraint[] memory constraints =
            new IntentGuardBalanceEnforcer.BalanceConstraint[](1);
        constraints[0] = IntentGuardBalanceEnforcer.BalanceConstraint({
            account: account, token: address(token), maxOutflow: loss - 1, minInflow: 0
        });

        try enforcer.enforce(constraints) {
            revert("expected outflow violation");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardBalanceEnforcer.ConstraintViolation.selector, "wrong error");
        }
    }

    function testFuzz_AllowsLossEqualToMaxOutflow(uint160 accountSeed, uint128 beforeSeed, uint128 lossSeed) public {
        address account = _nonZeroAddress(accountSeed);
        uint256 beforeBalance = uint256(beforeSeed) + 1;
        uint256 loss = (uint256(lossSeed) % beforeBalance) + 1;

        token.setBalance(account, beforeBalance);

        IntentGuardBalanceEnforcer.BalanceTarget[] memory targets = new IntentGuardBalanceEnforcer.BalanceTarget[](1);
        targets[0] = IntentGuardBalanceEnforcer.BalanceTarget({account: account, token: address(token)});
        enforcer.snapshot(targets);

        token.setBalance(account, beforeBalance - loss);

        IntentGuardBalanceEnforcer.BalanceConstraint[] memory constraints =
            new IntentGuardBalanceEnforcer.BalanceConstraint[](1);
        constraints[0] = IntentGuardBalanceEnforcer.BalanceConstraint({
            account: account, token: address(token), maxOutflow: loss, minInflow: 0
        });

        enforcer.enforce(constraints);
    }

    function testFuzz_AllowsGainEqualToMinInflow(uint160 accountSeed, uint128 beforeBalance, uint128 gainSeed) public {
        address account = _nonZeroAddress(accountSeed);
        uint256 gain = uint256(gainSeed) + 1;

        token.setBalance(account, beforeBalance);

        IntentGuardBalanceEnforcer.BalanceTarget[] memory targets = new IntentGuardBalanceEnforcer.BalanceTarget[](1);
        targets[0] = IntentGuardBalanceEnforcer.BalanceTarget({account: account, token: address(token)});
        enforcer.snapshot(targets);

        token.setBalance(account, uint256(beforeBalance) + gain);

        IntentGuardBalanceEnforcer.BalanceConstraint[] memory constraints =
            new IntentGuardBalanceEnforcer.BalanceConstraint[](1);
        constraints[0] = IntentGuardBalanceEnforcer.BalanceConstraint({
            account: account, token: address(token), maxOutflow: 0, minInflow: gain
        });

        enforcer.enforce(constraints);
    }

    function testFuzz_RevertsWhenInflowBelowConstraint(uint160 accountSeed, uint128 beforeBalance, uint128 gainSeed)
        public
    {
        address account = _nonZeroAddress(accountSeed);
        uint256 gain = uint256(gainSeed) + 1;

        token.setBalance(account, beforeBalance);

        IntentGuardBalanceEnforcer.BalanceTarget[] memory targets = new IntentGuardBalanceEnforcer.BalanceTarget[](1);
        targets[0] = IntentGuardBalanceEnforcer.BalanceTarget({account: account, token: address(token)});
        enforcer.snapshot(targets);

        token.setBalance(account, uint256(beforeBalance) + gain - 1);

        IntentGuardBalanceEnforcer.BalanceConstraint[] memory constraints =
            new IntentGuardBalanceEnforcer.BalanceConstraint[](1);
        constraints[0] = IntentGuardBalanceEnforcer.BalanceConstraint({
            account: account, token: address(token), maxOutflow: 0, minInflow: gain
        });

        try enforcer.enforce(constraints) {
            revert("expected inflow violation");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardBalanceEnforcer.ConstraintViolation.selector, "wrong error");
        }
    }

    function testFuzz_RevertsWhenConstraintSetDoesNotMatch(uint160 accountSeed, uint160 otherSeed, uint128 balance)
        public
    {
        address account = _nonZeroAddress(accountSeed);
        address other = _differentAddress(account, otherSeed);
        token.setBalance(account, balance);
        token.setBalance(other, balance);

        IntentGuardBalanceEnforcer.BalanceTarget[] memory targets = new IntentGuardBalanceEnforcer.BalanceTarget[](1);
        targets[0] = IntentGuardBalanceEnforcer.BalanceTarget({account: account, token: address(token)});
        enforcer.snapshot(targets);

        IntentGuardBalanceEnforcer.BalanceConstraint[] memory constraints =
            new IntentGuardBalanceEnforcer.BalanceConstraint[](1);
        constraints[0] = IntentGuardBalanceEnforcer.BalanceConstraint({
            account: other, token: address(token), maxOutflow: 0, minInflow: 0
        });

        try enforcer.enforce(constraints) {
            revert("expected set mismatch");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardBalanceEnforcer.ConstraintSetMismatch.selector, "wrong error");
        }
    }

    function testFuzz_RevertsWhenConstraintOrderDoesNotMatch(
        uint160 firstSeed,
        uint160 secondSeed,
        uint128 firstBalance,
        uint128 secondBalance
    ) public {
        address first = _nonZeroAddress(firstSeed);
        address second = _differentAddress(first, secondSeed);
        token.setBalance(first, firstBalance);
        token.setBalance(second, secondBalance);

        IntentGuardBalanceEnforcer.BalanceTarget[] memory targets = new IntentGuardBalanceEnforcer.BalanceTarget[](2);
        targets[0] = IntentGuardBalanceEnforcer.BalanceTarget({account: first, token: address(token)});
        targets[1] = IntentGuardBalanceEnforcer.BalanceTarget({account: second, token: address(token)});
        enforcer.snapshot(targets);

        IntentGuardBalanceEnforcer.BalanceConstraint[] memory constraints =
            new IntentGuardBalanceEnforcer.BalanceConstraint[](2);
        constraints[0] = IntentGuardBalanceEnforcer.BalanceConstraint({
            account: second, token: address(token), maxOutflow: 0, minInflow: 0
        });
        constraints[1] = IntentGuardBalanceEnforcer.BalanceConstraint({
            account: first, token: address(token), maxOutflow: 0, minInflow: 0
        });

        _expectConstraintSetMismatch(constraints);
    }

    function testFuzz_RevertsWhenConstraintTokenDoesNotMatch(uint160 accountSeed, uint128 balance) public {
        address account = _nonZeroAddress(accountSeed);
        MockERC20 otherToken = new MockERC20();
        token.setBalance(account, balance);
        otherToken.setBalance(account, balance);

        IntentGuardBalanceEnforcer.BalanceTarget[] memory targets = new IntentGuardBalanceEnforcer.BalanceTarget[](1);
        targets[0] = IntentGuardBalanceEnforcer.BalanceTarget({account: account, token: address(token)});
        enforcer.snapshot(targets);

        IntentGuardBalanceEnforcer.BalanceConstraint[] memory constraints =
            new IntentGuardBalanceEnforcer.BalanceConstraint[](1);
        constraints[0] = IntentGuardBalanceEnforcer.BalanceConstraint({
            account: account, token: address(otherToken), maxOutflow: 0, minInflow: 0
        });

        _expectConstraintSetMismatch(constraints);
    }

    function testFuzz_RevertsWhenSnapshotHasZeroToken(uint160 accountSeed) public {
        IntentGuardBalanceEnforcer.BalanceTarget[] memory targets = new IntentGuardBalanceEnforcer.BalanceTarget[](1);
        targets[0] =
            IntentGuardBalanceEnforcer.BalanceTarget({account: _nonZeroAddress(accountSeed), token: address(0)});

        try enforcer.snapshot(targets) {
            revert("expected invalid token");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardBalanceEnforcer.InvalidToken.selector, "wrong error");
        }
    }

    function testFuzz_RevertsWhenConstraintHasZeroToken(uint160 accountSeed, uint128 balance) public {
        address account = _nonZeroAddress(accountSeed);
        token.setBalance(account, balance);

        IntentGuardBalanceEnforcer.BalanceTarget[] memory targets = new IntentGuardBalanceEnforcer.BalanceTarget[](1);
        targets[0] = IntentGuardBalanceEnforcer.BalanceTarget({account: account, token: address(token)});
        enforcer.snapshot(targets);

        IntentGuardBalanceEnforcer.BalanceConstraint[] memory constraints =
            new IntentGuardBalanceEnforcer.BalanceConstraint[](1);
        constraints[0] = IntentGuardBalanceEnforcer.BalanceConstraint({
            account: account, token: address(0), maxOutflow: 0, minInflow: 0
        });

        try enforcer.enforce(constraints) {
            revert("expected invalid token");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardBalanceEnforcer.InvalidToken.selector, "wrong error");
        }
    }

    function testFuzz_RevertsBeforeTokenValidationWhenConstraintCountDoesNotMatch(uint160 accountSeed, uint128 balance)
        public
    {
        address account = _nonZeroAddress(accountSeed);
        token.setBalance(account, balance);

        IntentGuardBalanceEnforcer.BalanceTarget[] memory targets = new IntentGuardBalanceEnforcer.BalanceTarget[](1);
        targets[0] = IntentGuardBalanceEnforcer.BalanceTarget({account: account, token: address(token)});
        enforcer.snapshot(targets);

        IntentGuardBalanceEnforcer.BalanceConstraint[] memory constraints =
            new IntentGuardBalanceEnforcer.BalanceConstraint[](2);
        constraints[0] = IntentGuardBalanceEnforcer.BalanceConstraint({
            account: account, token: address(token), maxOutflow: 0, minInflow: 0
        });
        constraints[1] = IntentGuardBalanceEnforcer.BalanceConstraint({
            account: account, token: address(0), maxOutflow: 0, minInflow: 0
        });

        try enforcer.enforce(constraints) {
            revert("expected count mismatch");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardBalanceEnforcer.ConstraintSetMismatch.selector, "wrong error");
        }
    }

    function testFuzz_RevertsWhenConstraintsAreShorterThanTargets(
        uint160 firstSeed,
        uint160 secondSeed,
        uint128 firstBalance,
        uint128 secondBalance
    ) public {
        address first = _nonZeroAddress(firstSeed);
        address second = _differentAddress(first, secondSeed);
        token.setBalance(first, firstBalance);
        token.setBalance(second, secondBalance);

        IntentGuardBalanceEnforcer.BalanceTarget[] memory targets = new IntentGuardBalanceEnforcer.BalanceTarget[](2);
        targets[0] = IntentGuardBalanceEnforcer.BalanceTarget({account: first, token: address(token)});
        targets[1] = IntentGuardBalanceEnforcer.BalanceTarget({account: second, token: address(token)});
        enforcer.snapshot(targets);

        IntentGuardBalanceEnforcer.BalanceConstraint[] memory constraints =
            new IntentGuardBalanceEnforcer.BalanceConstraint[](1);
        constraints[0] = IntentGuardBalanceEnforcer.BalanceConstraint({
            account: first, token: address(token), maxOutflow: 0, minInflow: 0
        });

        _expectConstraintSetMismatch(constraints);
    }

    function testFuzz_RevertsWhenSecondEnforceReusesSnapshot(uint160 accountSeed, uint128 balance) public {
        address account = _nonZeroAddress(accountSeed);
        token.setBalance(account, balance);

        IntentGuardBalanceEnforcer.BalanceTarget[] memory targets = new IntentGuardBalanceEnforcer.BalanceTarget[](1);
        targets[0] = IntentGuardBalanceEnforcer.BalanceTarget({account: account, token: address(token)});
        enforcer.snapshot(targets);

        IntentGuardBalanceEnforcer.BalanceConstraint[] memory constraints =
            new IntentGuardBalanceEnforcer.BalanceConstraint[](1);
        constraints[0] = IntentGuardBalanceEnforcer.BalanceConstraint({
            account: account, token: address(token), maxOutflow: 0, minInflow: 0
        });

        enforcer.enforce(constraints);

        try enforcer.enforce(constraints) {
            revert("expected snapshot not taken");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardBalanceEnforcer.SnapshotNotTaken.selector, "wrong error");
        }
    }

    function testFuzz_RevertsWhenEnforceWithoutSnapshot(uint160 accountSeed) public {
        IntentGuardBalanceEnforcer.BalanceConstraint[] memory constraints =
            new IntentGuardBalanceEnforcer.BalanceConstraint[](1);
        constraints[0] = IntentGuardBalanceEnforcer.BalanceConstraint({
            account: _nonZeroAddress(accountSeed), token: address(token), maxOutflow: 0, minInflow: 0
        });

        try enforcer.enforce(constraints) {
            revert("expected snapshot not taken");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardBalanceEnforcer.SnapshotNotTaken.selector, "wrong error");
        }
    }

    function testFuzz_AllowsZeroAccountForBurnAddress(uint128 beforeBalance, uint128 afterBalance) public {
        token.setBalance(address(0), beforeBalance);

        IntentGuardBalanceEnforcer.BalanceTarget[] memory targets = new IntentGuardBalanceEnforcer.BalanceTarget[](1);
        targets[0] = IntentGuardBalanceEnforcer.BalanceTarget({account: address(0), token: address(token)});
        enforcer.snapshot(targets);

        token.setBalance(address(0), afterBalance);

        uint256 gain = afterBalance > beforeBalance ? uint256(afterBalance) - beforeBalance : 0;
        uint256 loss = beforeBalance > afterBalance ? uint256(beforeBalance) - afterBalance : 0;

        IntentGuardBalanceEnforcer.BalanceConstraint[] memory constraints =
            new IntentGuardBalanceEnforcer.BalanceConstraint[](1);
        constraints[0] = IntentGuardBalanceEnforcer.BalanceConstraint({
            account: address(0), token: address(token), maxOutflow: loss, minInflow: gain
        });

        enforcer.enforce(constraints);
    }

    function _nonZeroAddress(uint160 seed) internal pure returns (address) {
        if (seed == type(uint160).max) return address(1);
        return address(uint160(uint256(seed) + 1));
    }

    function _differentAddress(address account, uint160 seed) internal pure returns (address other) {
        other = _nonZeroAddress(seed);
        if (other == account) other = account == address(1) ? address(2) : address(1);
    }

    function _expectConstraintSetMismatch(IntentGuardBalanceEnforcer.BalanceConstraint[] memory constraints) internal {
        try enforcer.enforce(constraints) {
            revert("expected set mismatch");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardBalanceEnforcer.ConstraintSetMismatch.selector, "wrong error");
        }
    }

    function _selector(bytes memory err) internal pure returns (bytes4 selector) {
        require(err.length >= 4, "missing selector");
        assembly {
            selector := mload(add(err, 0x20))
        }
    }
}
