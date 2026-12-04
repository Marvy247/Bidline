#!/usr/bin/env bash
# Drive the slash scenario on live testnets: the auction settles, but the solver
# vault cannot pay the reserve, so Base settlement reverts. After the auction's
# settlement timeout the coordinator slashes the bond, the market enables local
# fallback, and a local bot liquidates.
#
# The vault is emptied on purpose and restored at the end. Records evidence through
# scripts/record-run.py like the other run scripts.
set -euo pipefail

: "${BASE_SEPOLIA_RPC_URL:?}"
: "${UNICHAIN_SEPOLIA_RPC_URL:?}"
: "${LASNA_RPC_URL:?}"
: "${BASE_ORACLE:?}"
: "${BASE_MARKET:?}"
: "${BASE_USDC:?}"
: "${BASE_VAULT:?}"
: "${UNI_USDC:?}"
: "${AUCTION_ADDRESS:?}"
: "${DEPLOYER_PRIVATE_KEY:?}"
: "${SOLVER_PRIVATE_KEY:?}"
: "${BIDDER1_PRIVATE_KEY:?}"
: "${BIDDER2_PRIVATE_KEY:?}"
: "${BIDDER3_PRIVATE_KEY:?}"

POSITION_ID="${POSITION_ID:-1}"
RUN_ID="${RUN_ID:-$(date +%s)}"
VAULT_RESTORE="${VAULT_RESTORE:-10000000000}"
BOND_RESTORE="${BOND_RESTORE:-5000000000}"

rcall() {
  local attempt=0 out
  until out=$(cast call "$@" 2>/dev/null); do
    attempt=$((attempt + 1))
    if (( attempt >= 5 )); then return 1; fi
    sleep 2
  done
  printf '%s\n' "$out"
}

rblock() {
  local attempt=0 out
  until out=$(cast block-number --rpc-url "$1" 2>/dev/null); do
    attempt=$((attempt + 1))
    if (( attempt >= 5 )); then return 1; fi
    sleep 2
  done
  printf '%s\n' "$out"
}

auction_field() {
  rcall "$AUCTION_ADDRESS" \
    'getAuction(uint256)((uint256,uint256,address,address,address,address,address,address,uint256,uint256,uint256,uint256,uint256,uint256,uint256,address,address,uint256,uint256,uint64,uint64,uint64,uint8,uint8))' \
    "$1" --rpc-url "$UNICHAIN_SEPOLIA_RPC_URL" | sed 's/[()]//g' | tr ',' '\n' | sed -n "${2}p" | awk '{print $1}'
}

position_state() {
  rcall "$BASE_MARKET" \
    'getPosition(uint256)((address,address,uint256,uint256,uint256,uint256,uint256,uint256,uint256,uint256,uint8))' \
    "$1" --rpc-url "$BASE_SEPOLIA_RPC_URL" | sed 's/[()]//g' | tr ',' '\n' | sed -n '11p' | awk '{print $1}'
}

now_ms() { date +%s%3N; }

mkdir -p results/timings
FROM_BASE=$(rblock "$BASE_SEPOLIA_RPC_URL")
FROM_UNI=$(rblock "$UNICHAIN_SEPOLIA_RPC_URL")
FROM_LASNA=$(rblock "$LASNA_RPC_URL")

AUCTION_ID=$(rcall "$BASE_MARKET" 'auctionId(uint256)(uint256)' "$POSITION_ID" --rpc-url "$BASE_SEPOLIA_RPC_URL" | awk '{print $1}')
echo "runId=$RUN_ID positionId=$POSITION_ID auctionId=$AUCTION_ID"

# 1. Drop the price and flag the position.
cast send "$BASE_ORACLE" 'setPrice(uint256)' 2700000000 \
  --rpc-url "$BASE_SEPOLIA_RPC_URL" --private-key "$DEPLOYER_PRIVATE_KEY" >/dev/null
cast send "$BASE_MARKET" 'checkHealth(uint256)' "$POSITION_ID" \
  --rpc-url "$BASE_SEPOLIA_RPC_URL" --private-key "$DEPLOYER_PRIVATE_KEY" >/dev/null
T0_MS=$(now_ms)
echo "t0 PositionUnhealthy sent"

# 2. Wait for the auction to open.
T2_MS=""
deadline=$((SECONDS + 240))
while (( SECONDS < deadline )); do
  state=$(auction_field "$AUCTION_ID" 24)
  if [[ "$state" == "1" ]]; then T2_MS=$(now_ms); break; fi
  sleep 2
done
[[ "${state:-}" == "1" ]] || { echo "auction did not open"; exit 1; }
echo "AuctionOpened"

# 3. Three rising bids.
for pair in "2400000000:$BIDDER1_PRIVATE_KEY" "2500000000:$BIDDER2_PRIVATE_KEY" "2600000000:$BIDDER3_PRIVATE_KEY"; do
  amount="${pair%%:*}"
  key="${pair##*:}"
  cast send "$AUCTION_ADDRESS" 'bid(uint256,uint256,address)' "$AUCTION_ID" "$amount" "$(cast wallet address --private-key "$key")" \
    --rpc-url "$UNICHAIN_SEPOLIA_RPC_URL" --private-key "$key" >/dev/null
  echo "BidPlaced $amount"
done

# 4. Empty the solver vault so Base settlement cannot pay the reserve. This is the
#    induced failure: settleAuction reverts on vault.pay and the position stays Pending.
vault_balance=$(rcall "$BASE_USDC" 'balanceOf(address)(uint256)' "$BASE_VAULT" --rpc-url "$BASE_SEPOLIA_RPC_URL" | awk '{print $1}')
if (( vault_balance > 0 )); then
  cast send "$BASE_VAULT" 'withdraw(uint256)' "$vault_balance" \
    --rpc-url "$BASE_SEPOLIA_RPC_URL" --private-key "$SOLVER_PRIVATE_KEY" >/dev/null
fi
echo "Vault drained ($vault_balance) so settlement will time out"

# 5. Close at the deadline.
auction_end=$(auction_field "$AUCTION_ID" 20)
now=$(date +%s)
if (( auction_end > now )); then sleep $((auction_end - now + 2)); fi
cast send "$AUCTION_ADDRESS" 'close(uint256)' "$AUCTION_ID" \
  --rpc-url "$UNICHAIN_SEPOLIA_RPC_URL" --private-key "$DEPLOYER_PRIVATE_KEY" >/dev/null
T3_MS=$(now_ms)
echo "AuctionSettled (Base settlement will fail)"

# 6. Wait for the coordinator to slash after the settlement timeout.
T4_MS=""
T5_MS=""
deadline=$((SECONDS + 420))
while (( SECONDS < deadline )); do
  astate=$(auction_field "$AUCTION_ID" 24)
  if [[ -z "$T4_MS" && "$astate" == "5" ]]; then T4_MS=$(now_ms); echo "SolverSlashed"; fi
  pstate=$(position_state "$POSITION_ID")
  if [[ -z "$T5_MS" && "$pstate" == "4" ]]; then T5_MS=$(now_ms); echo "FallbackEnabled"; fi
  [[ "$astate" == "5" && "$pstate" == "4" ]] && break
  sleep 5
done
[[ "${astate:-}" == "5" ]] || { echo "slash did not land"; exit 1; }
[[ "${pstate:-}" == "4" ]] || { echo "fallback was not enabled"; exit 1; }

# 7. Local liquidation at debt + penalty.
ME=$(cast wallet address --private-key "$DEPLOYER_PRIVATE_KEY")
cost=$(rcall "$BASE_MARKET" \
  'getPosition(uint256)((address,address,uint256,uint256,uint256,uint256,uint256,uint256,uint256,uint256,uint8))' \
  "$POSITION_ID" --rpc-url "$BASE_SEPOLIA_RPC_URL" | sed 's/[()]//g' | tr ',' '\n' | sed -n '5p' | awk '{print $1}')
penalty=$(rcall "$BASE_MARKET" \
  'getPosition(uint256)((address,address,uint256,uint256,uint256,uint256,uint256,uint256,uint256,uint256,uint8))' \
  "$POSITION_ID" --rpc-url "$BASE_SEPOLIA_RPC_URL" | sed 's/[()]//g' | tr ',' '\n' | sed -n '6p' | awk '{print $1}')
pay=$(( cost + penalty ))
cast send "$BASE_USDC" 'mint(address,uint256)' "$ME" "$pay" --rpc-url "$BASE_SEPOLIA_RPC_URL" --private-key "$DEPLOYER_PRIVATE_KEY" >/dev/null
cast send "$BASE_USDC" 'approve(address,uint256)' "$BASE_MARKET" "$pay" --rpc-url "$BASE_SEPOLIA_RPC_URL" --private-key "$DEPLOYER_PRIVATE_KEY" >/dev/null
cast send "$BASE_MARKET" 'liquidate(uint256)' "$POSITION_ID" \
  --rpc-url "$BASE_SEPOLIA_RPC_URL" --private-key "$DEPLOYER_PRIVATE_KEY" >/dev/null
T6_MS=$(now_ms)
echo "Liquidated ($pay USDC)"

# 8. Restore the solver so the next run can settle: bond plus vault inventory.
cast send "$UNI_USDC" 'mint(address,uint256)' "$(cast wallet address --private-key "$SOLVER_PRIVATE_KEY")" "$BOND_RESTORE" \
  --rpc-url "$UNICHAIN_SEPOLIA_RPC_URL" --private-key "$DEPLOYER_PRIVATE_KEY" >/dev/null
cast send "$UNI_USDC" 'approve(address,uint256)' "$AUCTION_ADDRESS" "$BOND_RESTORE" \
  --rpc-url "$UNICHAIN_SEPOLIA_RPC_URL" --private-key "$SOLVER_PRIVATE_KEY" >/dev/null
cast send "$AUCTION_ADDRESS" 'registerSolver(uint256)' "$BOND_RESTORE" \
  --rpc-url "$UNICHAIN_SEPOLIA_RPC_URL" --private-key "$SOLVER_PRIVATE_KEY" >/dev/null

cast send "$BASE_USDC" 'mint(address,uint256)' "$(cast wallet address --private-key "$SOLVER_PRIVATE_KEY")" "$VAULT_RESTORE" \
  --rpc-url "$BASE_SEPOLIA_RPC_URL" --private-key "$DEPLOYER_PRIVATE_KEY" >/dev/null
cast send "$BASE_USDC" 'approve(address,uint256)' "$BASE_VAULT" "$VAULT_RESTORE" \
  --rpc-url "$BASE_SEPOLIA_RPC_URL" --private-key "$SOLVER_PRIVATE_KEY" >/dev/null
cast send "$BASE_VAULT" 'deposit(uint256)' "$VAULT_RESTORE" \
  --rpc-url "$BASE_SEPOLIA_RPC_URL" --private-key "$SOLVER_PRIVATE_KEY" >/dev/null
echo "Solver re-bonded and vault restored"

cat > "results/timings/${RUN_ID}.json" <<JSON
{
  "runId": "${RUN_ID}",
  "scenario": "slash",
  "positionId": "${POSITION_ID}",
  "auctionId": "${AUCTION_ID}",
  "priceAtOpen": "${INITIAL_PRICE:-3000000000}",
  "fromBlock": { "base": ${FROM_BASE}, "unichain": ${FROM_UNI}, "lasna": ${FROM_LASNA} },
  "clientMs": {
    "t0": ${T0_MS}, "t2": ${T2_MS}, "t3": ${T3_MS},
    "t4": ${T4_MS}, "t5": ${T5_MS}, "t6": ${T6_MS}, "bids": []
  }
}
JSON

if [[ -f scripts/record-run.py ]]; then
  python3 scripts/record-run.py "results/timings/${RUN_ID}.json"
fi
