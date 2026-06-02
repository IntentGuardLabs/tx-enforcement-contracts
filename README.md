# IntentGuard Transaction Enforcement Contracts

Secure and optimized contracts for protecting web3 transactions across EOAs,
smart accounts, and smart contract wallets.

IntentGuard provides outcome enforcers: contracts that verify a transaction
settles with the expected result. If the expected outcome is not met, the
transaction reverts and does not settle on-chain.

Contract-level behavior is documented directly in the Solidity code and tests.

## Functional Value

- Ensure DeFi transactions settle with the expected final balances and state.
- Add enforceable outcome checks to transactions from EOAs, smart accounts, and
  smart contract wallets.
- Protect advanced wallet flows against transaction simulation spoofing, address
  poisoning, and malicious smart contract wallet upgrades.
- Perform technical verification after execution, such as checking final proxy
  implementation, owner, module, allowance, paused state, or protocol state.
- Provide a compact on-chain enforcement layer that can be composed with
  wallets, transaction builders, security services, smart account modules, or
  other execution systems.

## Contracts

- `IntentGuardBalanceEnforcer`: snapshots native ETH or ERC20 balances and
  enforces `maxOutflow` / `minInflow` constraints.
- `IntentGuardDestinationEnforcer`: verifies declared destination addresses
  against a list of addresses, primarily for direct transfers and stable
  execution paths.
- `IntentGuardStateEnforcer`: enforces final one-word state values returned by
  `staticcall`, such as `implementation()`, `owner()`, `allowance(...)`, or
  `paused()`.

See [docs/outcome-enforcers.md](docs/outcome-enforcers.md) for a concise
technical overview of the enforcers.

## Hook Interface

Some enforcers must run before the protected transaction, some after it, and
some on both sides. To simplify integrations, all enforcers expose the same
`beforeHook(bytes)` and `afterHook(bytes)` entry points.

An integration can call both hooks for every configured enforcer and let each
contract decide whether to snapshot, enforce, or no-op. The typed functions
remain available for direct integrations, while hook payloads can be built by
encoding the same typed structs off-chain.

## Cost Model

These verifications run inside the protected transaction, so they increase the
transaction's gas cost. The security overhead should be measured against the
business logic it protects.

IntentGuard uses EIP-1153 transient storage to reduce this cost and avoid
writing temporary verification data into persistent blockchain storage. This is
important because transaction verification data can be as large as, or larger
than, the business execution itself.

Transient storage does not prevent later auditing. The relevant transaction
outcome can still be evaluated from execution traces, emitted events, and
post-transaction state.

## Calculate Financial Overhead

Run the gas cost report with a chosen gas price:

```bash
GAS_PRICE_GWEI=5 bash script/gas-cost-report.sh
```

The script reports gas usage, gas price, and estimated wei cost for the current
enforcer test scenarios.

## Development

Requirements:

- Foundry
- Solidity `0.8.35`
- Cancun-compatible EVM, for transient storage support

Install dependencies:

```bash
forge install
```

Run tests:

```bash
forge test --offline
```

`--offline` keeps the test run fully local and reproducible. The tests do not
need an RPC provider or live network. Running `forge test` without `--offline`
may allow Foundry to perform optional network-backed lookups depending on local
configuration.

Format:

```bash
forge fmt
```

## Security Setup

These contracts enable an on-chain security solution, but they must be set up
with the correct targets and constraints.

The IntentGuard service, wallet, transaction builder, or integration layer is
responsible for choosing the protections for each transaction: which balances to
snapshot, which destinations to prove, and which state values must be checked
after execution.

The contracts enforce the configured protections atomically. If a configured
balance, destination, or state constraint fails, the transaction reverts.

`IntentGuardStateEnforcer` does not read raw storage slots from other contracts.
It calls view/static-callable functions and requires exactly one 32-byte return
value.

## Status

Experimental. Not audited.
