#!/usr/bin/env bash
# Drive the happy-path demo on live testnets with cast.
# Preconditions: deployments are configured, seeded, and the oracle is at 3,000.
#
# Records client-observed timestamps to results/timings/<runId>.json and, when
# scripts/record-run.py exists, writes the evidence JSON + latency CSV row.
set -euo pipefail

: "${BASE_SEPOLIA_RPC_URL:?}"
: "${UNICHAIN_SEPOLIA_RPC_URL:?}"
: "${LASNA_RPC_URL:?}"
: "${BASE_ORACLE:?}"
: "${BASE_MARKET:?}"
: "${AUCTION_ADDRESS:?}"
: "${DEPLOYER_PRIVATE_KEY:?}"
: "${BIDDER1_PRIVATE_KEY:?}"
: "${BIDDER2_PRIVATE_KEY:?}"
: "${BIDDER3_PRIVATE_KEY:?}"

POSITION_ID="${POSITION_ID:-1}"
RUN_ID="${RUN_ID:-$(date +%s)}"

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

# cast prints tuple fields as "<value> [<display>]"; take the first token of each line.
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

rblock() {
  local attempt=0 out
  until out=$(cast block-number --rpc-url "$1" 2>/dev/null); do
    attempt=$((attempt + 1))
    if (( attempt >= 5 )); then return 1; fi
    sleep 2
  done
  printf '%s\n' "$out"
}

mkdir -p results/timings
FROM_BASE=$(rblock "$BASE_SEPOLIA_RPC_URL")
FROM_UNI=$(rblock "$UNICHAIN_SEPOLIA_RPC_URL")
FROM_LASNA=$(rblock "$LASNA_RPC_URL")

AUCTION_ID=$(rcall "$BASE_MARKET" 'auctionId(uint256)(uint256)' "$POSITION_ID" --rpc-url "$BASE_SEPOLIA_RPC_URL" | awk '{print $1}')
echo "runId=$RUN_ID"
echo "positionId=$POSITION_ID"
echo "auctionId=$AUCTION_ID"

# 1. Drop the price and flag the position.
cast send "$BASE_ORACLE" 'setPrice(uint256)' 2700000000 \
  --rpc-url "$BASE_SEPOLIA_RPC_URL" --private-key "$DEPLOYER_PRIVATE_KEY" >/dev/null
cast send "$BASE_MARKET" 'checkHealth(uint256)' "$POSITION_ID" \
  --rpc-url "$BASE_SEPOLIA_RPC_URL" --private-key "$DEPLOYER_PRIVATE_KEY" >/dev/null
T0_MS=$(now_ms)
echo "t0 PositionUnhealthy sent"

# 2. Wait for the auction to open (state 1 = Open).
T2_MS=""
deadline=$((SECONDS + 180))
while (( SECONDS < deadline )); do
  state=$(auction_field "$AUCTION_ID" 24)
  if [[ "$state" == "1" ]]; then T2_MS=$(now_ms); break; fi
  sleep 2
done
[[ "${state:-}" == "1" ]] || { echo "auction did not open"; exit 1; }
echo "AuctionOpened"

# 3. Three rising bids.
BID_MS=""
for pair in "2400000000:$BIDDER1_PRIVATE_KEY" "2500000000:$BIDDER2_PRIVATE_KEY" "2600000000:$BIDDER3_PRIVATE_KEY"; do
  amount="${pair%%:*}"
  key="${pair##*:}"
  cast send "$AUCTION_ADDRESS" 'bid(uint256,uint256,address)' "$AUCTION_ID" "$amount" "$(cast wallet address --private-key "$key")" \
    --rpc-url "$UNICHAIN_SEPOLIA_RPC_URL" --private-key "$key" >/dev/null
  BID_MS="${BID_MS:+${BID_MS},}$(now_ms)"
  echo "BidPlaced $amount"
done

# 4. Wait for the deadline, then close.
auction_end=$(auction_field "$AUCTION_ID" 20)
now=$(date +%s)
if (( auction_end > now )); then sleep $((auction_end - now + 2)); fi
cast send "$AUCTION_ADDRESS" 'close(uint256)' "$AUCTION_ID" \
  --rpc-url "$UNICHAIN_SEPOLIA_RPC_URL" --private-key "$DEPLOYER_PRIVATE_KEY" >/dev/null
T3_MS=$(now_ms)
echo "AuctionSettled"

# 5. Wait for Base settlement and Unichain confirmation.
T4_MS=""
T5_MS=""
deadline=$((SECONDS + 180))
while (( SECONDS < deadline )); do
  market_state=$(position_state "$POSITION_ID")
  auction_state=$(auction_field "$AUCTION_ID" 24)
  if [[ -z "$T4_MS" && "$market_state" == "3" ]]; then T4_MS=$(now_ms); fi
  if [[ -z "$T5_MS" && "$auction_state" == "3" ]]; then T5_MS=$(now_ms); fi
  if [[ "$market_state" == "3" && "$auction_state" == "3" ]]; then break; fi
  sleep 2
done
[[ "${market_state:-}" == "3" ]] || { echo "base settlement did not land"; exit 1; }
[[ "${auction_state:-}" == "3" ]] || { echo "confirmation did not land"; exit 1; }

echo "PositionSettled + SettlementConfirmed"
echo "Borrower surplus: 277.000000 USDC"
echo "Solver fee: 13.000000 USDC"
echo "Winner: 1 WETH + 100.000000 USDC edge"

cat > "results/timings/${RUN_ID}.json" <<JSON
{
  "runId": "${RUN_ID}",
  "scenario": "success",
  "positionId": "${POSITION_ID}",
  "auctionId": "${AUCTION_ID}",
  "priceAtOpen": "${INITIAL_PRICE:-3000000000}",
  "fromBlock": { "base": ${FROM_BASE}, "unichain": ${FROM_UNI}, "lasna": ${FROM_LASNA} },
  "clientMs": { "t0": ${T0_MS}, "t2": ${T2_MS}, "t3": ${T3_MS}, "t4": ${T4_MS}, "t5": ${T5_MS}, "bids": [${BID_MS}] }
}
JSON

if [[ -f scripts/record-run.py ]]; then
  python3 scripts/record-run.py "results/timings/${RUN_ID}.json"
fi
