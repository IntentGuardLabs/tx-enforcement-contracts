// SPDX-License-Identifier: MIT
pragma solidity 0.8.35;

import {IntentGuardBalanceEnforcement} from "../contracts/IntentGuardBalanceEnforcement.sol";

contract MockERC20 {
    mapping(address => uint256) public balanceOf;

    function setBalance(address account, uint256 balance) external {
        balanceOf[account] = balance;
    }
}

contract IntentGuardBalanceEnforcementTest {
    IntentGuardBalanceEnforcement internal enforcer;
    MockERC20 internal token;

    function setUp() public {
        enforcer = new IntentGuardBalanceEnforcement();
        token = new MockERC20();
    }

    function testFuzz_EnforcesWhenBalanceDeltaMatchesConstraint(
        uint160 accountSeed,
        uint128 beforeBalance,
        uint128 afterBalance
    ) public {
        address account = _nonZeroAddress(accountSeed);
        token.setBalance(account, beforeBalance);

        IntentGuardBalanceEnforcement.BalanceTarget[] memory targets =
            new IntentGuardBalanceEnforcement.BalanceTarget[](1);
        targets[0] = IntentGuardBalanceEnforcement.BalanceTarget({account: account, token: address(token)});
        enforcer.snapshot(targets);

        token.setBalance(account, afterBalance);

        uint256 gain = afterBalance > beforeBalance ? uint256(afterBalance) - beforeBalance : 0;
        uint256 loss = beforeBalance > afterBalance ? uint256(beforeBalance) - afterBalance : 0;

        IntentGuardBalanceEnforcement.BalanceConstraint[] memory constraints =
            new IntentGuardBalanceEnforcement.BalanceConstraint[](1);
        constraints[0] = IntentGuardBalanceEnforcement.BalanceConstraint({
            account: account, token: address(token), maxOutflow: loss, minInflow: gain
        });

        enforcer.enforce(constraints);
    }

    function testFuzz_RevertsWhenOutflowExceedsConstraint(uint160 accountSeed, uint128 beforeSeed, uint128 lossSeed)
        public
    {
        address account = _nonZeroAddress(accountSeed);
        uint256 beforeBalance = uint256(beforeSeed) + 1;
        uint256 loss = (uint256(lossSeed) % beforeBalance) + 1;

        token.setBalance(account, beforeBalance);

        IntentGuardBalanceEnforcement.BalanceTarget[] memory targets =
            new IntentGuardBalanceEnforcement.BalanceTarget[](1);
        targets[0] = IntentGuardBalanceEnforcement.BalanceTarget({account: account, token: address(token)});
        enforcer.snapshot(targets);

        token.setBalance(account, beforeBalance - loss);

        IntentGuardBalanceEnforcement.BalanceConstraint[] memory constraints =
            new IntentGuardBalanceEnforcement.BalanceConstraint[](1);
        constraints[0] = IntentGuardBalanceEnforcement.BalanceConstraint({
            account: account, token: address(token), maxOutflow: loss - 1, minInflow: 0
        });

        try enforcer.enforce(constraints) {
            revert("expected outflow violation");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardBalanceEnforcement.ConstraintViolation.selector, "wrong error");
        }
    }

    function testFuzz_RevertsWhenConstraintSetDoesNotMatch(uint160 accountSeed, uint160 otherSeed, uint128 balance)
        public
    {
        address account = _nonZeroAddress(accountSeed);
        address other = _differentAddress(account, otherSeed);
        token.setBalance(account, balance);
        token.setBalance(other, balance);

        IntentGuardBalanceEnforcement.BalanceTarget[] memory targets =
            new IntentGuardBalanceEnforcement.BalanceTarget[](1);
        targets[0] = IntentGuardBalanceEnforcement.BalanceTarget({account: account, token: address(token)});
        enforcer.snapshot(targets);

        IntentGuardBalanceEnforcement.BalanceConstraint[] memory constraints =
            new IntentGuardBalanceEnforcement.BalanceConstraint[](1);
        constraints[0] = IntentGuardBalanceEnforcement.BalanceConstraint({
            account: other, token: address(token), maxOutflow: 0, minInflow: 0
        });

        try enforcer.enforce(constraints) {
            revert("expected set mismatch");
        } catch (bytes memory err) {
            require(_selector(err) == IntentGuardBalanceEnforcement.ConstraintSetMismatch.selector, "wrong error");
        }
    }

    function _nonZeroAddress(uint160 seed) internal pure returns (address) {
        if (seed == type(uint160).max) return address(1);
        return address(uint160(uint256(seed) + 1));
    }

    function _differentAddress(address account, uint160 seed) internal pure returns (address other) {
        other = _nonZeroAddress(seed);
        if (other == account) other = account == address(1) ? address(2) : address(1);
    }

    function _selector(bytes memory err) internal pure returns (bytes4 selector) {
        require(err.length >= 4, "missing selector");
        assembly {
            selector := mload(add(err, 0x20))
        }
    }
}
