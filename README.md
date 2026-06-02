# IntentGuard Transaction Enforcement Contracts

IntentGuard enforcers are Solidity contracts that add onchain execution checks
to Web3 transactions across EOAs, smart accounts, dApps, and smart contract
wallets.

A blockchain transaction authorizes execution, but it does not guarantee
outcome quality. IntentGuard addresses this by verifying critical transaction
outcomes at execution time. If a configured condition fails, the transaction
reverts onchain.

This repository contains the Beta version of the IntentGuard enforcer package.
Other custom enforcers will be developed for wallet and dApp use cases.

If you want to avoid onchain reverts and wasted gas, use the
[IntentGuard RPC](https://intentguard.xyz. These contracts provide the complementary, trustless
onchain layer.

## Added Value

- **Execution Control:** Verifies user intent onchain through configured
  transaction invariants.
- **Financial Protection:** Limits maximum outflow and enforces minimum inflow
  for native ETH and ERC20 balances.
- **Recipient Validation:** Restricts declared transaction destinations to
  trusted allowlists and helps ensure funds go to the correct destinations.
- **Technical State Verification:** Helps ensure relevant contract state is not
  unintentionally or maliciously modified during the transaction, such as an
  unsafe Safe proxy implementation upgrade.
- **Defense-in-Depth:** Helps protect against address poisoning, wallet
  draining, unsafe smart wallet upgrades, and malicious execution paths.

## Protection Model

IntentGuard acts as a final enforcement layer inside the transaction lifecycle.
It is complementary to wallet permissions, allowlists, policy engines, and
off-chain risk checks.

| Enforcer | Helps Protect Against | Coverage Boundary |
| :--- | :--- | :--- |
| `IntentGuardBalanceEnforcer` | Unexpected asset loss, missing expected inflow, wallet draining | Covers only configured assets and accounts |
| `IntentGuardDestinationEnforcer` | Address poisoning, misdirected transfers, untrusted declared recipients | Best for direct transfers and stable execution paths |
| `IntentGuardStateEnforcer` | Unsafe final state, unexpected owners, allowances, pause flags, or wallet/proxy implementations | Targets view/static-callable functions returning one 32-byte word |

## How It Works

All enforcers share a unified hook interface:

```solidity
function beforeHook(bytes calldata data) external;
function afterHook(bytes calldata data) external;
```

Some enforcers use only the pre-execution hook, some use only the post-execution
hook, and some use both. An integration can call both hooks for each selected
enforcer and rely on the contract to snapshot, enforce, or no-op as
appropriate.

```text
+----------------------------------+
| Transaction call list            |
+----------------------------------+
| 1. beforeHook                    |
|                                  |
| 2. Business logic call 1         |
| 3. ...                           |
| 4. Business logic call N         |
|                                  |
| 5. afterHook                     |
+----------------------------------+
```

Hook payloads are ABI-encoded from the typed structs used by each enforcer.
Typed functions remain available for direct integrations.

## Integration Shape

A wallet or dApp composes the selected enforcer calls into the same transaction
as the business logic:

| Order | Target | Call | Purpose |
| :--- | :--- | :--- | :--- |
| 1 | `IntentGuardBalanceEnforcer` | `beforeHook(abi.encode(BalanceTarget[]))` | Snapshot the balances that define the user's intent |
| 2..N | dApp, wallet, or protocol contracts | Business logic calls | Execute the intended transaction |
| N+1 | `IntentGuardBalanceEnforcer` | `afterHook(abi.encode(BalanceConstraint[]))` | Enforce `maxOutflow` and `minInflow` before settlement |

See [docs/outcome-enforcers.md](docs/outcome-enforcers.md) for detailed
enforcer behavior and payload structures.

## Cost And Storage

Enforcer checks run inside the protected transaction, so they add gas overhead.
That overhead should be evaluated against the value at risk and the security
properties required for the transaction.

IntentGuard uses EIP-1153 transient storage for temporary evaluation data. This
keeps before/after verification data available during the transaction without
writing IntentGuard enforcement data to contract storage.

If an enforced condition fails, the transaction reverts and the protected
transaction's state changes are not committed. Transient storage is scoped to a
single transaction and does not persist after the transaction ends. Because this
temporary enforcement data is not stored in the contract, there is no persistent
IntentGuard enforcement state to modify later.

Transient storage does not prevent later auditing. Transaction outcomes can
still be evaluated from execution traces, emitted events, and post-transaction
state.

To estimate financial overhead for your target environment:

```bash
GAS_PRICE_GWEI=5 bash script/gas-cost-report.sh
```

## Integration Responsibilities

These contracts provide onchain enforcement primitives. The IntentGuard
service, wallet, dApp, transaction builder, or integration layer is responsible
for choosing the relevant balances, destinations, and state values for each
transaction.

Correct configuration is part of the security model:

- Balance checks should cover the assets and accounts that define acceptable
  financial exposure.
- Destination checks should be used when declared recipients are meaningful for
  the execution path.
- State checks should target view/static-callable functions that return exactly
  one 32-byte value.

`IntentGuardStateEnforcer` does not read raw storage slots from other contracts.

## Development

- **Requirements:** Foundry, Solidity `0.8.35`, and a Cancun-compatible EVM.
- **Install:** `forge install`
- **Test:** `forge test --offline`
- **Format:** `forge fmt`

## Status

**Beta. Under active evaluation. Not audited.**

IntentGuard uses transient storage for temporary enforcement data. No
IntentGuard enforcement data is stored in contract storage, so there is no
persistent enforcement state to modify after execution. Integrations should
still perform their own security review, configure constraints carefully, and
validate gas cost for their target execution environment. Do not treat this
repository as audited production infrastructure.
