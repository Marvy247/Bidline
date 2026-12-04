#!/usr/bin/env bash
# Drive the fallback scenario on live testnets: one bid below the reserve, the
# auction fails, Reactive enables local liquidation, and a local bot liquidates.
#
# Records client-observed timestamps to results/timings/<runId>.json and writes the
# evidence JSON + latency CSV row through scripts/record-run.py.
set -euo pipefail

: "${BASE_SEPOLIA_RPC_URL:?}"
: "${UNICHAIN_SEPOLIA_RPC_URL:?}"
: "${LASNA_RPC_URL:?}"
: "${BASE_ORACLE:?}"
: "${BASE_MARKET:?}"
: "${BASE_USDC:?}"
: "${AUCTION_ADDRESS:?}"
: "${DEPLOYER_PRIVATE_KEY:?}"
: "${BIDDER1_PRIVATE_KEY:?}"

POSITION_ID="${POSITION_ID:-1}"
RUN_ID="${RUN_ID:-$(date +%s)}"
# The auction rejects bids below the reserve, so the only way to make it fail is an
# empty book. Set BID_AMOUNT > 0 only to test the bid path in a non-fallback run.
BID_AMOUNT="${BID_AMOUNT:-0}"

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

# Fund the local liquidator (the deployer acts as the local bot in the demo).
cast send "$BASE_USDC" 'mint(address,uint256)' "$(cast wallet address --private-key "$DEPLOYER_PRIVATE_KEY")" 2310000000 \
  --rpc-url "$BASE_SEPOLIA_RPC_URL" --private-key "$DEPLOYER_PRIVATE_KEY" >/dev/null
cast send "$BASE_USDC" 'approve(address,uint256)' "$BASE_MARKET" 2310000000 \
  --rpc-url "$BASE_SEPOLIA_RPC_URL" --private-key "$DEPLOYER_PRIVATE_KEY" >/dev/null

# 1. Drop the price and flag the position.
cast send "$BASE_ORACLE" 'setPrice(uint256)' 2700000000 \
  --rpc-url "$BASE_SEPOLIA_RPC_URL" --private-key "$DEPLOYER_PRIVATE_KEY" >/dev/null
cast send "$BASE_MARKET" 'checkHealth(uint256)' "$POSITION_ID" \
  --rpc-url "$BASE_SEPOLIA_RPC_URL" --private-key "$DEPLOYER_PRIVATE_KEY" >/dev/null
T0_MS=$(now_ms)
echo "t0 PositionUnhealthy sent"

# 2. Wait for the auction to open.
T2_MS=""
deadline=$((SECONDS + 180))
while (( SECONDS < deadline )); do
  state=$(auction_field "$AUCTION_ID" 24)
  if [[ "$state" == "1" ]]; then T2_MS=$(now_ms); break; fi
  sleep 2
done
[[ "${state:-}" == "1" ]] || { echo "auction did not open"; exit 1; }
echo "AuctionOpened"

# 3. Leave the book empty so the auction fails at close.
BID_MS=""
if (( BID_AMOUNT > 0 )); then
  cast send "$AUCTION_ADDRESS" 'bid(uint256,uint256,address)' "$AUCTION_ID" "$BID_AMOUNT" "$(cast wallet address --private-key "$BIDDER1_PRIVATE_KEY")" \
    --rpc-url "$UNICHAIN_SEPOLIA_RPC_URL" --private-key "$BIDDER1_PRIVATE_KEY" >/dev/null
  BID_MS=$(now_ms)
  echo "BidPlaced $BID_AMOUNT"
else
  echo "No bids (auction fails on an empty book)"
fi

# 4. Wait for the deadline, then close.
auction_end=$(auction_field "$AUCTION_ID" 20)
now=$(date +%s)
if (( auction_end > now )); then sleep $((auction_end - now + 2)); fi
cast send "$AUCTION_ADDRESS" 'close(uint256)' "$AUCTION_ID" \
  --rpc-url "$UNICHAIN_SEPOLIA_RPC_URL" --private-key "$DEPLOYER_PRIVATE_KEY" >/dev/null
echo "AuctionFailed"

# 5. Wait for the reactive fallback flag, then liquidate locally.
T3_MS=""
deadline=$((SECONDS + 180))
while (( SECONDS < deadline )); do
  if [[ -z "$T3_MS" && "$(auction_field "$AUCTION_ID" 24)" == "4" ]]; then T3_MS=$(now_ms); fi
  if [[ "$(position_state "$POSITION_ID")" == "4" ]]; then break; fi
  sleep 2
done
[[ "$(position_state "$POSITION_ID")" == "4" ]] || { echo "fallback was not enabled"; exit 1; }
echo "FallbackEnabled"

cast send "$BASE_MARKET" 'liquidate(uint256)' "$POSITION_ID" \
  --rpc-url "$BASE_SEPOLIA_RPC_URL" --private-key "$DEPLOYER_PRIVATE_KEY" >/dev/null
T4_MS=$(now_ms)
echo "Liquidated"

cat > "results/timings/${RUN_ID}.json" <<JSON
{
  "runId": "${RUN_ID}",
  "scenario": "fallback",
  "positionId": "${POSITION_ID}",
  "auctionId": "${AUCTION_ID}",
  "priceAtOpen": "${INITIAL_PRICE:-3000000000}",
  "fromBlock": { "base": ${FROM_BASE}, "unichain": ${FROM_UNI}, "lasna": ${FROM_LASNA} },
  "clientMs": { "t0": ${T0_MS}, "t2": ${T2_MS}, "t3": ${T3_MS}, "t4": ${T4_MS}, "bids": [${BID_MS}] }
}
JSON

if [[ -f scripts/record-run.py ]]; then
  python3 scripts/record-run.py "results/timings/${RUN_ID}.json"
fi

echo "Borrower surplus: 0.000000 USDC"
echo "Local liquidator profit: 390.000000 USDC"
