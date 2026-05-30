#!/usr/bin/env bash
set -euo pipefail

if [[ -n "${GAS_PRICE_GWEI:-}" ]]; then
  GAS_PRICE_WEI="$(awk "BEGIN { printf \"%.0f\", ${GAS_PRICE_GWEI} * 1000000000 }")"
elif [[ -n "${RPC_URL:-}" ]]; then
  GAS_PRICE_WEI="$(cast gas-price --rpc-url "$RPC_URL")"
else
  echo "Set GAS_PRICE_GWEI=... or RPC_URL=... ." >&2
  echo "Example: GAS_PRICE_GWEI=5 bash script/gas-cost-report.sh" >&2
  echo "Example: RPC_URL=https://... bash script/gas-cost-report.sh" >&2
  exit 1
fi

GAS_PRICE_GWEI_DISPLAY="$(awk "BEGIN { printf \"%.6f\", ${GAS_PRICE_WEI} / 1000000000 }")"

echo "Gas price: ${GAS_PRICE_WEI} wei (${GAS_PRICE_GWEI_DISPLAY} gwei)"
forge test --offline --match-contract IntentGuardGasReport -vv --gas-price "$GAS_PRICE_WEI"
