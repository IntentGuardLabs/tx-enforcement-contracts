// SPDX-License-Identifier: MIT
pragma solidity 0.8.35;

/**
 * @title IIntentGuardEnforcer
 * @notice Common hook interface for composing IntentGuard enforcers.
 * @dev Each enforcer owns its own ABI decoding for `data`.
 */
interface IIntentGuardEnforcer {
    function beforeHook(bytes calldata data) external;
    function afterHook(bytes calldata data) external;
}
