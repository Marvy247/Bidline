#!/usr/bin/env bash
# Prepare the next demo run: fresh oracle price, a new borrowable position,
# refunds withdrawn, and bidder/vault liquidity topped up.
#
# Prints `positionId=<n>` on the last line so callers can pass it to run-success.sh.
set -euo pipefail

: "${BASE_SEPOLIA_RPC_URL:?}"
: "${UNICHAIN_SEPOLIA_RPC_URL:?}"
: "${BASE_MARKET:?}"
: "${BASE_ORACLE:?}"
: "${BASE_WETH:?}"
: "${BASE_USDC:?}"
: "${BASE_VAULT:?}"
: "${UNI_USDC:?}"
: "${AUCTION_ADDRESS:?}"
: "${DEPLOYER_PRIVATE_KEY:?}"
: "${BORROWER_PRIVATE_KEY:?}"
: "${BORROWER_ADDRESS:?}"
: "${SOLVER_PRIVATE_KEY:?}"
: "${SOLVER_ADDRESS:?}"
: "${BIDDER1_PRIVATE_KEY:?}"
: "${BIDDER2_PRIVATE_KEY:?}"
: "${BIDDER3_PRIVATE_KEY:?}"
: "${BIDDER1_ADDRESS:?}"
: "${BIDDER2_ADDRESS:?}"
: "${BIDDER3_ADDRESS:?}"

COLLATERAL="${COLLATERAL_AMOUNT:-1000000000000000000}"
DEBT="${DEBT_AMOUNT:-2200000000}"
PRICE="${INITIAL_PRICE:-3000000000}"
BIDDER_TARGET="${BIDDER_FUNDS:-3000000000}"
VAULT_TARGET="${VAULT_TARGET:-5000000000}"
VAULT_TOPUP="${VAULT_TOPUP:-10000000000}"

# Public testnet RPCs drop requests occasionally; retry reads only (never sends).
rcall() {
  local attempt=0 out
  until out=$(cast call "$@" 2>/dev/null); do
    attempt=$((attempt + 1))
    if (( attempt >= 5 )); then return 1; fi
    sleep 2
  done
  printf '%s\n' "$out"
}

balance_of() {
  rcall "$1" 'balanceOf(address)(uint256)' "$2" --rpc-url "$3" | awk '{print $1}'
}

# 1. Fresh price so the position opens healthy and the oracle stays usable.
cast send "$BASE_ORACLE" 'setPrice(uint256)' "$PRICE" \
  --rpc-url "$BASE_SEPOLIA_RPC_URL" --private-key "$DEPLOYER_PRIVATE_KEY" >/dev/null

# 2. Open the next position for the borrower.
cast send "$BASE_WETH" 'mint(address,uint256)' "$BORROWER_ADDRESS" "$COLLATERAL" \
  --rpc-url "$BASE_SEPOLIA_RPC_URL" --private-key "$DEPLOYER_PRIVATE_KEY" >/dev/null
cast send "$BASE_WETH" 'approve(address,uint256)' "$BASE_MARKET" "$COLLATERAL" \
  --rpc-url "$BASE_SEPOLIA_RPC_URL" --private-key "$BORROWER_PRIVATE_KEY" >/dev/null
cast send "$BASE_MARKET" 'openPosition(uint256,uint256,address)' "$COLLATERAL" "$DEBT" "$BORROWER_ADDRESS" \
  --rpc-url "$BASE_SEPOLIA_RPC_URL" --private-key "$BORROWER_PRIVATE_KEY" >/dev/null

POSITION_ID=$(( $(rcall "$BASE_MARKET" 'nextPositionId()(uint256)' --rpc-url "$BASE_SEPOLIA_RPC_URL" | awk '{print $1}') - 1 ))

# 3. Return outbid escrow to the bidders.
for key in "$BIDDER1_PRIVATE_KEY" "$BIDDER2_PRIVATE_KEY" "$BIDDER3_PRIVATE_KEY"; do
  refund=$(rcall "$AUCTION_ADDRESS" 'refundable(address)(uint256)' "$(cast wallet address --private-key "$key")" --rpc-url "$UNICHAIN_SEPOLIA_RPC_URL" | awk '{print $1}')
  if [[ "$refund" != "0" ]]; then
    cast send "$AUCTION_ADDRESS" 'withdrawRefund()' \
      --rpc-url "$UNICHAIN_SEPOLIA_RPC_URL" --private-key "$key" >/dev/null
  fi
done

# 4. Keep enough USDC on every bidder for one more auction.
for pair in "$BIDDER1_ADDRESS:$BIDDER1_PRIVATE_KEY" "$BIDDER2_ADDRESS:$BIDDER2_PRIVATE_KEY" "$BIDDER3_ADDRESS:$BIDDER3_PRIVATE_KEY"; do
  addr="${pair%%:*}"
  bal=$(balance_of "$UNI_USDC" "$addr" "$UNICHAIN_SEPOLIA_RPC_URL")
  if (( bal < BIDDER_TARGET )); then
    cast send "$UNI_USDC" 'mint(address,uint256)' "$addr" $(( BIDDER_TARGET - bal )) \
      --rpc-url "$UNICHAIN_SEPOLIA_RPC_URL" --private-key "$DEPLOYER_PRIVATE_KEY" >/dev/null
  fi
done

# 5. Keep the solver vault funded; it pays the reserve on every settlement.
vault_bal=$(balance_of "$BASE_USDC" "$BASE_VAULT" "$BASE_SEPOLIA_RPC_URL")
if (( vault_bal < VAULT_TARGET )); then
  topup=$(( VAULT_TOPUP - vault_bal ))
  cast send "$BASE_USDC" 'mint(address,uint256)' "$SOLVER_ADDRESS" "$topup" \
    --rpc-url "$BASE_SEPOLIA_RPC_URL" --private-key "$DEPLOYER_PRIVATE_KEY" >/dev/null
  cast send "$BASE_USDC" 'approve(address,uint256)' "$BASE_VAULT" "$topup" \
    --rpc-url "$BASE_SEPOLIA_RPC_URL" --private-key "$SOLVER_PRIVATE_KEY" >/dev/null
  cast send "$BASE_VAULT" 'deposit(uint256)' "$topup" \
    --rpc-url "$BASE_SEPOLIA_RPC_URL" --private-key "$SOLVER_PRIVATE_KEY" >/dev/null
fi

# 6. Keep the coordinator able to pay for react() and callback delivery; a starved
#    coordinator drops events silently and leaves positions Pending.
if [[ -n "${REACTIVE_ADDRESS:-}" ]]; then
  SYSTEM=0x8888888888888888888888888888888888888888
  debt=$(rcall "$SYSTEM" 'debt(address)(uint256)' "$REACTIVE_ADDRESS" --rpc-url "$LASNA_RPC_URL" | awk '{print $1}')
  if [[ "$debt" != "0" ]]; then
    cast send "$REACTIVE_ADDRESS" 'coverDebt()' \
      --rpc-url "$LASNA_RPC_URL" --gas-price 112000000000 --private-key "$DEPLOYER_PRIVATE_KEY" >/dev/null
  fi
  reactive_bal=$(cast balance "$REACTIVE_ADDRESS" --rpc-url "$LASNA_RPC_URL")
  if (( reactive_bal < 500000000000000000 )); then
    cast send "$REACTIVE_ADDRESS" --value 1ether \
      --rpc-url "$LASNA_RPC_URL" --gas-price 112000000000 --private-key "$DEPLOYER_PRIVATE_KEY" >/dev/null
  fi
fi

echo "priceAtOpen=$PRICE"
echo "positionId=$POSITION_ID"
