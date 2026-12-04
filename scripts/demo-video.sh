#!/usr/bin/env bash
# Guided recorder for the 2:45 Bidline demo.
#
# Walks the shot list from docs/07_DEMO_AND_EVIDENCE.md §7 one beat at a time,
# prints the voiceover line for each beat, and waits for the operator so the
# narration and the screen recording stay in sync. Every beat is backed by the
# recorded replay in the judge dashboard, so the take is deterministic and needs
# no wallet, no live chain writes, and no testnet gas.
#
# Usage:
#   bash scripts/demo-video.sh                 # guided take (default)
#   bash scripts/demo-video.sh --plan          # print the beat sheet, no checks
#   bash scripts/demo-video.sh --no-pause      # rehearse straight through
#   bash scripts/demo-video.sh --serve --open  # build+serve, open each beat URL
#
# Options:
#   --serve          build and start the dashboard on --port, stop it on exit
#   --port <n>       dashboard port (default 3113)
#   --url <url>      use an already-deployed dashboard instead of localhost
#   --open           open the matching page/tx in the browser at each beat
#   --plan           print the beat sheet only
#   --no-pause       do not wait for Enter between beats
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT=$(pwd)

PORT=3113
URL=""
SERVE=0
OPEN=0
PAUSE=1
PLAN=0
SERVER_PID=""

usage() { sed -n '2,22p' "$0" | sed 's/^# \{0,1\}//'; }

while (( $# )); do
  case "$1" in
    --serve) SERVE=1 ;;
    --open) OPEN=1 ;;
    --plan) PLAN=1; PAUSE=0 ;;
    --no-pause) PAUSE=0 ;;
    --port) PORT="${2:?--port needs a number}"; shift ;;
    --url) URL="${2:?--url needs a value}"; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
  shift
done

DEMO_URL="${URL:-http://localhost:$PORT/judge}"
STAMP=$(date +%Y%m%d-%H%M%S)
mkdir -p results
LOG="results/demo-video-$STAMP.log"

say() { printf '%s\n' "$*" | tee -a "$LOG"; }
beat() { printf '\n\033[1m%s\033[0m\n' "$*" | tee -a "$LOG"; }

# ---------------------------------------------------------------- beat sheet
# Fields: label | target | narration. Keep the narration identical to docs §7;
# a take whose numbers disagree with docs/RESULTS.md has to be re-recorded.
beat_sheet() {
  cat <<'EOF'
The villain|judge|When your loan is liquidated, you lose the upside. A local bot repays your debt, takes your collateral, and keeps the difference. If your capital is on another chain, you cannot even compete. That is not a market. It is a race. (point at the borrower surplus: $0)
The idea|judge|Bidline turns liquidation into a global auction. Reactive opens it in about two seconds, bidders compete from another chain, and the borrower keeps the surplus. (trace the three chain nodes: Base, Lasna, Unichain)
The position|judge|Here is a real position on Base: one WETH, 2,200 USDC of debt. The oracle drops. Health factor 0.98.
Base emits the event|judge|Watch the timeline. Base emits the unhealthy event, and the position flips to pending so no local bot can front-run the auction.
Reactive reacts|judge|Reactive on Lasna sees that event and requests the auction on Unichain. No keeper, no hot key, no bridge.
The auction opens|judge|The auction opens on Unichain with a reserve of 2,321 dollars. Capital on Unichain can bid without ever touching Base.
Three bids|judge|Three bidders compete: 2,400, 2,500, 2,600. The borrower surplus preview climbs with every bid.
Close and settle|judge|The auction closes. The solver repays the debt on Base and the winner receives the collateral.
The surplus|judge|The borrower receives 277 dollars, the surplus a local bot would have taken.
The scoreboard|judge|The winner still makes 100 dollars. The solver earns 13. The protocol gets the same 110-dollar penalty. The borrower keeps 277. Local liquidation would have paid the borrower zero.
The proof|judge|Every hop is a real transaction: Base origin, Lasna react, Unichain open, Unichain close, Base settlement, Unichain confirmation. Each hash links to its explorer below.
The latency|judge|The auction opened in 2.0 seconds. Full coordination took 5.0 seconds, excluding the 60-second bidding window. These are block timestamps, not marketing numbers. Thirteen confirmed runs feed these percentiles.
The fallback|judge|If no bid clears the reserve, the auction fails and the market falls back to local liquidation. The borrower is never worse off.
The slash|judge|And if the solver cannot settle, the 90-second timeout fires for real. Here is the transaction. The bond is slashed: the winner is refunded, the borrower is compensated, and the rest goes to the treasury. Then the market falls back to local liquidation.
The call to action|judge|Try judge mode. Replay a run, place a bid, check the hashes. Bidline: liquidations become global auctions.
EOF
}

open_target() {
  (( OPEN )) || return 0
  case "$1" in
    tx:*) "${BROWSER:-xdg-open}" "${1#tx:}" >/dev/null 2>&1 || true ;;
    *) "${BROWSER:-xdg-open}" "$DEMO_URL" >/dev/null 2>&1 || true ;;
  esac
}

# ------------------------------------------------------------------ preflight
preflight() {
  beat "Preflight"

  if [[ -f .env ]]; then
    set -a; # shellcheck disable=SC1091
    source .env; set +a
    say "  env        .env loaded"
  else
    say "  env        no .env (fine: judge mode needs no RPC or wallet)"
  fi

  for bin in cast curl node; do
    if command -v "$bin" >/dev/null 2>&1; then
      say "  tool       $bin ok"
    else
      say "  tool       $bin MISSING"
    fi
  done

  if curl -fsS -o /dev/null --max-time 8 "$DEMO_URL"; then
    say "  dashboard  $DEMO_URL reachable"
  else
    say "  dashboard  $DEMO_URL NOT reachable"
    if (( SERVE )); then
      say "  dashboard  building and starting it on port $PORT"
      ( cd "$ROOT/dashboard" && npm run build >/dev/null 2>&1 \
        && exec npm run start -- --port "$PORT" >>"$ROOT/results/demo-server.log" 2>&1 ) &
      SERVER_PID=$!
      for _ in $(seq 1 40); do
        sleep 2
        curl -fsS -o /dev/null --max-time 4 "$DEMO_URL" && break
      done
      if curl -fsS -o /dev/null --max-time 8 "$DEMO_URL"; then
        say "  dashboard  served on $DEMO_URL"
      else
        say "  dashboard  failed to start; see results/demo-server.log"
      fi
    else
      say "  dashboard  start it with: bash scripts/demo-video.sh --serve"
    fi
  fi

  if [[ -n "${LASNA_RPC_URL:-}" ]] && command -v cast >/dev/null 2>&1; then
    local coord="${REACTIVE_ADDRESS:-0xc6dFd5ad02d877582A4c81840Ab4E944c608021a}"
    local bal
    bal=$(cast balance "$coord" --rpc-url "$LASNA_RPC_URL" --ether 2>/dev/null || echo "?")
    say "  lREACT     coordinator $bal (only needed for a fresh live run)"
  fi

  say ""
  say "  Record 1080p / 30fps with system audio, then trim to under 3:00."
  say "  Beat log: $LOG"
  say "  Rehearse once with --no-pause before the real take."
}

# ------------------------------------------------------------------- playback
play() {
  local label target narration n=0
  while IFS='|' read -r label target narration; do
    [[ -z "$label" ]] && continue
    n=$((n + 1))
    beat "$(printf 'BEAT %02d · %s' "$n" "$label")"
    say "  say: \"$narration\""
    open_target "$target"
    if (( PAUSE )); then
      printf '  [Enter] next · [s] skip note · [q] quit: ' | tee -a "$LOG"
      local reply=""
      read -r reply || reply="q"
      [[ "$reply" == "q" ]] && { say ""; say "Stopped at beat $n."; exit 0; }
      [[ "$reply" == "s" ]] && say "  (skipped)"
    fi
  done < <(beat_sheet)
  say ""
  say "Take finished at $(date -u +%H:%M:%SZ). Remember the four checklist items:"
  say "  [ ] surplus $277 visible   [ ] fallback + slash shown"
  say "  [ ] limitations stated     [ ] hashes legible on screen"
}

kill_tree() {
  local pid=$1 child
  for child in $(pgrep -P "$pid" 2>/dev/null); do kill_tree "$child"; done
  kill "$pid" 2>/dev/null || true
}

cleanup() {
  if [[ -n "$SERVER_PID" ]] && kill -0 "$SERVER_PID" 2>/dev/null; then
    kill_tree "$SERVER_PID"
    wait "$SERVER_PID" 2>/dev/null || true
  fi
}
trap cleanup EXIT
step_trap() { cleanup; exit 130; }
trap step_trap INT TERM

if (( PLAN )); then
  play
else
  preflight
  if (( ! PAUSE )); then
    say ""
    say "Running the beat sheet without pauses (rehearsal)."
  fi
  play
fi
