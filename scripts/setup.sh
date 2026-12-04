#!/usr/bin/env bash
# Verify wiring and balances before a live demo. Reads addresses from the environment.
set -euo pipefail

: "${BASE_SEPOLIA_RPC_URL:?}"
: "${UNICHAIN_SEPOLIA_RPC_URL:?}"
: "${LASNA_RPC_URL:?}"
: "${BASE_MARKET:?}"
: "${BASE_VAULT:?}"
: "${BASE_WETH:?}"
: "${BASE_USDC:?}"
: "${BASE_ORACLE:?}"
: "${UNI_USDC:?}"
: "${AUCTION_ADDRESS:?}"
: "${REACTIVE_ADDRESS:?}"
: "${SOLVER_ADDRESS:?}"
: "${BIDDER1_ADDRESS:?}"
: "${BIDDER2_ADDRESS:?}"
: "${BIDDER3_ADDRESS:?}"

pass=0
fail=0

check() {
  local label="$1" actual="$2" expected="$3"
  if [[ "$actual" == "$expected" ]]; then
    echo "  ok   $label"
    pass=$((pass + 1))
  else
    echo "  FAIL $label: got $actual, expected $expected"
    fail=$((fail + 1))
  fi
}

echo "Bidline wiring check"
echo "===================="

check "market callback sender" \
  "$(cast call "$BASE_MARKET" '_CALLBACK_SENDER()(address)' --rpc-url "$BASE_SEPOLIA_RPC_URL" | tr '[:upper:]' '[:lower:]')" \
  "$(echo "$REACTIVE_ADDRESS" | tr '[:upper:]' '[:lower:]')"
check "auction callback sender" \
  "$(cast call "$AUCTION_ADDRESS" '_CALLBACK_SENDER()(address)' --rpc-url "$UNICHAIN_SEPOLIA_RPC_URL" | tr '[:upper:]' '[:lower:]')" \
  "$(echo "$REACTIVE_ADDRESS" | tr '[:upper:]' '[:lower:]')"
check "vault market" \
  "$(cast call "$BASE_VAULT" 'market()(address)' --rpc-url "$BASE_SEPOLIA_RPC_URL" | tr '[:upper:]' '[:lower:]')" \
  "$(echo "$BASE_MARKET" | tr '[:upper:]' '[:lower:]')"
check "reactive configured" \
  "$(cast call "$REACTIVE_ADDRESS" 'configured()(bool)' --rpc-url "$LASNA_RPC_URL")" \
  "true"

echo
echo "Balances"
echo "--------"
echo "  base market USDC     $(cast call "$BASE_USDC" 'balanceOf(address)(uint256)' "$BASE_MARKET" --rpc-url "$BASE_SEPOLIA_RPC_URL")"
echo "  base vault USDC      $(cast call "$BASE_USDC" 'balanceOf(address)(uint256)' "$BASE_VAULT" --rpc-url "$BASE_SEPOLIA_RPC_URL")"
echo "  base market WETH     $(cast call "$BASE_WETH" 'balanceOf(address)(uint256)' "$BASE_MARKET" --rpc-url "$BASE_SEPOLIA_RPC_URL")"
echo "  solver bond USDC     $(cast call "$AUCTION_ADDRESS" 'solverBond(address)(uint256)' "$SOLVER_ADDRESS" --rpc-url "$UNICHAIN_SEPOLIA_RPC_URL")"
echo "  uni auction USDC     $(cast call "$UNI_USDC" 'balanceOf(address)(uint256)' "$AUCTION_ADDRESS" --rpc-url "$UNICHAIN_SEPOLIA_RPC_URL")"
echo "  bidder1 USDC         $(cast call "$UNI_USDC" 'balanceOf(address)(uint256)' "$BIDDER1_ADDRESS" --rpc-url "$UNICHAIN_SEPOLIA_RPC_URL")"
echo "  bidder2 USDC         $(cast call "$UNI_USDC" 'balanceOf(address)(uint256)' "$BIDDER2_ADDRESS" --rpc-url "$UNICHAIN_SEPOLIA_RPC_URL")"
echo "  bidder3 USDC         $(cast call "$UNI_USDC" 'balanceOf(address)(uint256)' "$BIDDER3_ADDRESS" --rpc-url "$UNICHAIN_SEPOLIA_RPC_URL")"
echo "  reactive debt        $(cast call 0x8888888888888888888888888888888888888888 'debt(address)(uint256)' "$REACTIVE_ADDRESS" --rpc-url "$LASNA_RPC_URL")"
echo

if (( fail > 0 )); then
  echo "$fail check(s) failed."
  exit 1
fi
echo "All $pass wiring checks passed."
