# IntentGuard Outcome Enforcers

IntentGuard provides secure and optimized outcome enforcers for web3
transactions across EOAs, smart accounts, and smart contract wallets.

The goal is simple: a transaction should either settle with the expected
outcome, or revert before its effects are committed on-chain.

## Why Outcome Enforcement Matters

Access-control enforcement is an important first layer of transaction security:

- who is allowed to act
- which account, module, or delegate may execute
- which target, selector, or calldata shape is allowed
- which time, nonce, or usage limits apply

However, a transaction can follow different execution paths once it is actually
executed on-chain. The final execution can differ from the wallet preview,
simulation, or decoded calldata assumptions.

IntentGuard builds specialized enforcers for advanced transaction security
threats, including:

- phishing flows
- address poisoning
- transaction simulation spoofing
- malicious or unsafe smart wallet upgrades
- technical security checks for Safe-style smart accounts, smart contract
  wallets, and custom wallet systems

The enforcers can also be adapted to custom security needs. Access controls
restrict the first layer of what can be attempted. IntentGuard verifies the
selected balances, destinations, and state values that must be true for the
transaction to settle safely.

## Enforcers

All enforcers expose a common hook interface:

```solidity
function beforeHook(bytes calldata data) external;
function afterHook(bytes calldata data) external;
```

Each enforcer decodes its own `data`. This lets an integration layer call the
same hooks for every configured protection while preserving enforcer-specific
terms internally.

The tradeoff is readability: hook payloads are opaque `bytes` at the interface
level. Integrations should build the enforcer-specific typed data structures
first, then ABI-encode them before calling the hooks. Off-chain SDK helpers can
make this explicit and reduce encoding mistakes.

### IntentGuardBalanceEnforcer

Verifies balance outcomes for native ETH and ERC20 assets.

For each `(account, token)` pair, the enforcer snapshots the balance before
execution and later checks:

- `maxOutflow`: maximum allowed decrease
- `minInflow`: minimum required increase

This is useful for DeFi transactions where the user wants an enforceable result:
receive at least a minimum amount, lose no more than an approved amount, or
ensure selected assets are not drained.

### IntentGuardDestinationEnforcer

Verifies that declared destination addresses belong to a trusted Merkle root.

This is most suitable for direct transfers and stable execution paths where the
recipient or top-level destination is explicit and should not change between
preview and execution.

The destination set can represent:

- known user contacts
- previous counterparties
- approved treasury addresses
- protocol-specific recipients
- destinations extracted by a wallet, security service, or transaction builder

This supports protections against address poisoning and misdirected fund flows,
while keeping large allowlists compact on-chain.

Destination checks should not be treated as full outcome verification for
dynamic execution paths. If a transaction calls upgradeable contracts, routers,
aggregators, hooks, callbacks, or contracts that can route funds based on
mutable state, the previewed destination may not capture every real execution
effect. In those cases, combine destination checks with `BalanceEnforcer` and
`StateEnforcer` constraints.

### IntentGuardStateEnforcer

Verifies final one-word state values returned by `staticcall`.

Examples:

- `implementation() == expectedImplementation`
- `owner() == expectedOwner`
- `paused() == false`
- protocol-specific health or configuration values

This is useful for technical verification after execution. For example, after an
upgrade transaction, the user can require the final implementation address to be
the expected one.

This type of check is relevant to incidents such as the Bybit Safe wallet hack,
where the malicious transaction upgraded the Safe proxy contract implementation.
An implementation-state check can make the expected final implementation an
enforceable condition of settlement.

The enforcer does not read raw storage slots from other contracts. The target
contract must expose the checked value through a view/static-callable function
that returns exactly one 32-byte word.

## Transaction Outcome Guarantees

IntentGuard does not rely on a transaction preview being correct. The checks run
inside the transaction itself.

This helps protect against advanced phishing and wallet-risk scenarios such as:

- transaction simulation spoofing
- wallet draining
- unexpected downstream router, hook, or callback behavior
- unsafe smart contract wallet or proxy upgrades

If any configured outcome check fails, the protected transaction reverts.

## Financial Overhead

Outcome verification adds gas cost because the checks run inside the protected
transaction. This overhead should be measured against the value and risk of the
transaction being protected.

## Data Retrieval Pattern

IntentGuard uses EIP-1153 transient storage for temporary before/after data.
This keeps verification data available during execution without writing
temporary security scratch data into persistent blockchain storage.

This is important because transaction verification data can be as large as, or
larger than, the business execution itself. Avoiding persistent storage keeps the
protected transaction more optimized and reduces unnecessary blockchain storage
growth.

This does not prevent later auditing. The transaction outcome can still be
evaluated from execution traces, emitted events, and post-transaction state.

## Protection API

The IntentGuard Protection API can help configure transaction protections
properly. It can identify relevant balances, destinations, and state values, then
prepare the constraints needed by the on-chain enforcers.
