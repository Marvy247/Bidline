#!/usr/bin/env python3
"""Build results/runs/<runId>.json and append a results/latency.csv row.

Reads a timings file written by scripts/run-success.sh or scripts/run-fallback.sh,
re-reads the events from the three chains, and derives every number from chain data.
The only local input is the wall-clock time at which the script first observed a
stage; the Lasna react hop is sourced from its block timestamp because the script
does not poll Lasna.

Usage: python3 scripts/record-run.py results/timings/<runId>.json
"""
import csv
import json
import os
import sys
import time
import urllib.request
from datetime import datetime, timezone

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

POSITION_UNHEALTHY = "0xc546bffc4efe2f5926fae0d7fc127843dff31ede8066c1baca64f3eed789ee78"
POSITION_SETTLED = "0xaeed7ad5f1e74b5b538adb0b52c0da8cf6278b4f460419a15cc3e4ea3274f123"
AUCTION_OPENED = "0x482eb93391fb8cd17353c01774965cf46e812fb3c78c4c7493b07f15556b766e"
BID_PLACED = "0x2e296671c28b83e813c76e2acf7481f5a2cc46aaeb9bcf33b3e048f50e9c33e9"
AUCTION_SETTLED = "0x65c5227ce1585b245eb615139bc6873e7233b58d78e6a71abe849de45a660e65"
AUCTION_FAILED = "0x7e4c617927cc275810272cf04953a3fc49b9bb158e0abe7462f0a7229fbc0fd7"
SETTLEMENT_CONFIRMED = "0x041a97a64dbe79cfe306a13c4c71bd9ff18c9d31389f99bb938c8358110148dc"
CALLBACK_REQUESTED = "0xc7e8b9eae703795f60070c50d6202803f77010e34dc61cf863249f1a03174e59"
REASON_LABELS = {0: "no bid", 1: "below reserve", 2: "solver timeout"}

CHAIN_META = {
    "base": {"chainId": 84532, "explorer": "https://sepolia.basescan.org", "range": 150},
    "unichain": {"chainId": 1301, "explorer": "https://sepolia.uniscan.xyz", "range": 900},
    "lasna": {"chainId": 5318007, "explorer": "https://lasna.reactscan.net", "range": 900},
}


def keccak_topic(signature):
    """Topic0 for an event signature, computed with `cast keccak`."""
    import subprocess

    return subprocess.check_output(["cast", "keccak", signature], text=True).strip()


# Computed rather than pasted so a signature change fails loudly instead of silently
# matching nothing.
FALLBACK_ENABLED = keccak_topic("FallbackEnabled(uint256,uint256)")
LIQUIDATED = keccak_topic("Liquidated(uint256,address,uint256,uint256,uint256)")
SOLVER_SLASHED = keccak_topic("SolverSlashed(uint256,uint256,address,uint256,uint256,uint256)")


def rpc(url, method, params):
    body = json.dumps({"jsonrpc": "2.0", "id": 1, "method": method, "params": params}).encode()
    last = None
    for attempt in range(6):
        try:
            request = urllib.request.Request(
                url,
                body,
                {"Content-Type": "application/json", "User-Agent": "bidline-evidence/1.0"},
            )
            with urllib.request.urlopen(request, timeout=30) as response:
                payload = json.load(response)
            if "error" in payload:
                raise RuntimeError(payload["error"])
            return payload["result"]
        except Exception as exc:  # noqa: BLE001 - retry transient RPC failures
            detail = ""
            if hasattr(exc, "read"):
                try:
                    detail = " " + exc.read().decode(errors="replace")[:300]
                except Exception:  # noqa: BLE001
                    detail = ""
            last = f"{exc}{detail} {params}"
            time.sleep(1.5 * (attempt + 1))
    raise RuntimeError(f"{method} failed: {last}")


def get_logs(url, address, start, end, chunk):
    logs = []
    cursor = start
    while cursor <= end:
        stop = min(cursor + chunk - 1, end)
        logs += rpc(url, "eth_getLogs", [{"address": address, "fromBlock": hex(cursor), "toBlock": hex(stop)}])
        cursor = stop + 1
    return logs


def words(data):
    raw = data[2:] if data.startswith("0x") else data
    return [int(raw[i : i + 64], 16) for i in range(0, len(raw), 64)]


def as_address(word):
    return "0x" + format(word, "040x")


def checksum(address):
    """Lasna's RPC rejects lowercase log filters, so query with EIP-55 addresses."""
    import subprocess

    return subprocess.check_output(["cast", "to-check-sum-address", address], text=True).strip()


class Timestamps:
    def __init__(self):
        self.cache = {}

    def at(self, url, block):
        if (url, block) not in self.cache:
            self.cache[(url, block)] = int(rpc(url, "eth_getBlockByNumber", [hex(block), False])["timestamp"], 16)
        return self.cache[(url, block)]


def main():
    if len(sys.argv) != 2:
        sys.exit("usage: record-run.py results/timings/<runId>.json")
    timings = json.load(open(sys.argv[1]))

    deployments = json.load(open(os.path.join(ROOT, "deployments.json")))
    base_rpc = os.environ.get("BASE_SEPOLIA_RPC_URL", "https://sepolia.base.org")
    uni_rpc = os.environ.get("UNICHAIN_SEPOLIA_RPC_URL", "https://sepolia.unichain.org")
    lasna_rpc = os.environ.get("LASNA_RPC_URL", "https://lasna-rpc.rnk.dev/")

    market = deployments["base"]["market"]
    auction = deployments["unichain"]["auction"]
    reactive = deployments["reactive"]["coordinator"]
    usdc_base = deployments["base"]["usdc"]
    weth = deployments["base"]["weth"]
    oracle = deployments["base"]["oracle"]
    vault = deployments["base"]["vault"]
    usdc_uni = deployments["unichain"]["usdc"]

    position_id = int(timings["positionId"])
    auction_id = int(timings["auctionId"])
    run_id = str(timings["runId"])
    scenario = timings.get("scenario", "success")
    client = timings.get("clientMs", {})
    start = timings["fromBlock"]

    from_base = start["base"]
    from_uni = start["unichain"]
    from_lasna = start["lasna"]
    # A run completes within a few minutes; bounding the window keeps re-recording cheap
    # (Base in particular costs one request per 150 blocks).
    SPAN = {"base": 600, "unichain": 2000, "lasna": 2000, **timings.get("span", {})}
    head_base = min(int(rpc(base_rpc, "eth_blockNumber", []), 16), from_base + SPAN["base"])
    head_uni = min(int(rpc(uni_rpc, "eth_blockNumber", []), 16), from_uni + SPAN["unichain"])
    head_lasna = min(int(rpc(lasna_rpc, "eth_blockNumber", []), 16), from_lasna + SPAN["lasna"])

    base_logs = get_logs(
        base_rpc, checksum(market), from_base, head_base, CHAIN_META["base"]["range"]
    )
    uni_logs = get_logs(
        uni_rpc, checksum(auction), from_uni, head_uni, CHAIN_META["unichain"]["range"]
    )
    lasna_logs = get_logs(
        lasna_rpc, checksum(reactive), from_lasna, head_lasna, CHAIN_META["lasna"]["range"]
    )

    ts = Timestamps()
    aid_topic = "0x" + format(auction_id, "064x")
    pid_topic = "0x" + format(position_id, "064x")

    def base_events(topic0):
        return [log for log in base_logs if log["topics"][0] == topic0 and log["topics"][1] == pid_topic]

    def uni_events(topic0):
        return [log for log in uni_logs if log["topics"][0] == topic0 and log["topics"][1] == aid_topic]

    def event(id_, chain, name, contract, log, args, observed_ms):
        block = int(log["blockNumber"], 16)
        return {
            "id": id_,
            "chain": chain,
            "chainId": CHAIN_META[chain]["chainId"],
            "name": name,
            "contract": contract,
            "txHash": log["transactionHash"],
            "blockNumber": block,
            "blockTimestamp": ts.at(
                {"base": base_rpc, "unichain": uni_rpc, "lasna": lasna_rpc}[chain], block
            ),
            "clientObservedAtMs": observed_ms,
            "explorerUrl": f"{CHAIN_META[chain]['explorer']}/tx/{log['transactionHash']}",
            "args": args,
        }

    def require(items, label):
        if not items:
            sys.exit(f"missing {label}; is the run window correct?")
        return items[0]

    unhealthy = require(base_events(POSITION_UNHEALTHY), "PositionUnhealthy")
    opened = require(uni_events(AUCTION_OPENED), "AuctionOpened")
    react = [log for log in lasna_logs if log["topics"][0] == CALLBACK_REQUESTED and log["topics"][1] == aid_topic]
    react_open = [log for log in react if int(log["topics"][2], 16) == 1]
    bids = sorted(uni_events(BID_PLACED), key=lambda log: int(log["blockNumber"], 16))

    u_words = words(unhealthy["data"])
    o_words = words(opened["data"])
    opened_block = int(opened["blockNumber"], 16)
    t0 = ts.at(base_rpc, int(unhealthy["blockNumber"], 16))
    t2 = ts.at(uni_rpc, opened_block)

    collateral_value = u_words[3]
    debt = u_words[0]
    penalty = u_words[1]

    client_ms = {
        "t0": client.get("t0"),
        "t2": client.get("t2"),
        "t3": client.get("t3"),
        "t4": client.get("t4"),
        "t5": client.get("t5"),
        "bids": client.get("bids", []),
    }

    def delta(a, b):
        return None if a is None or b is None else int(b) - int(a)

    events = [
        event(
            "base-unhealthy", "base", "PositionUnhealthy", market, unhealthy,
            {
                "positionId": str(position_id),
                "borrower": as_address(int(unhealthy["topics"][2], 16)),
                "debtAmount": str(debt),
                "penaltyAmount": str(penalty),
                "collateralAmount": str(u_words[2]),
                "collateralValue": str(collateral_value),
            },
            client_ms["t0"] if client_ms["t0"] else t0 * 1000,
        )
    ]
    if react_open:
        events.append(
            event(
                "lasna-react", "lasna", "CallbackRequested", reactive, react_open[0],
                {"auctionId": aid_topic, "kind": "open", "destinationChainId": "1301"},
                ts.at(lasna_rpc, int(react_open[0]["blockNumber"], 16)) * 1000,
            )
        )
    events.append(
        event(
            "uni-open", "unichain", "AuctionOpened", auction, opened,
            {
                "reservePrice": str(o_words[0]),
                "deadline": str(o_words[8]),
                "solver": deployments["actors"]["solver"],
            },
            client_ms["t2"] if client_ms["t2"] else t2 * 1000,
        )
    )

    bid_rows = []
    for index, log in enumerate(bids):
        w = words(log["data"])
        block = int(log["blockNumber"], 16)
        observed = client_ms["bids"][index] if index < len(client_ms["bids"]) else ts.at(uni_rpc, block) * 1000
        events.append(
            event(
                f"uni-bid-{index + 1}", "unichain", "BidPlaced", auction, log,
                {"bidder": as_address(int(log["topics"][2], 16)), "amount": str(w[0])}, observed,
            )
        )
        bid_rows.append(
            {
                "bidder": as_address(int(log["topics"][2], 16)),
                "amount": str(w[0]),
                "recipient": as_address(w[1]),
                "txHash": log["transactionHash"],
                "blockNumber": block,
                "blockTimestamp": ts.at(uni_rpc, block),
            }
        )

    position = {
        "id": str(position_id),
        "borrower": as_address(int(unhealthy["topics"][2], 16)),
        "borrowerRecipient": as_address(u_words[6]),
        "collateralAmount": str(u_words[2]),
        "debtAmount": str(debt),
        "priceAtOpen": str(timings.get("priceAtOpen", 3000000000)),
        "collateralValue": str(collateral_value),
        "healthFactor": str(collateral_value * 8000 * 10**18 // (debt * 10000)),
        "penalty": str(penalty),
        "reserve": str(o_words[0]),
    }

    common = {
        "runId": run_id,
        "scenario": scenario,
        "mode": "live",
        "createdAt": datetime.fromtimestamp(t2, tz=timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.000Z"),
        "chainIds": {key: meta["chainId"] for key, meta in CHAIN_META.items()},
        "contracts": {
            "market": market,
            "oracle": oracle,
            "weth": weth,
            "usdcBase": usdc_base,
            "vault": vault,
            "auction": auction,
            "usdcUni": usdc_uni,
            "reactive": reactive,
        },
        "position": position,
        "slash": None,
        "note": (
            "Live run on the deployed testnet stack. Event and latency timestamps are block "
            "timestamps; clientObservedAtMs is the wall clock when the run script first observed "
            "the stage. The Lasna react hop uses its block timestamp because the script does not poll Lasna."
        ),
    }

    dashboard_dir = os.path.join(ROOT, "dashboard", "data", "runs")
    os.makedirs(os.path.join(ROOT, "results", "runs"), exist_ok=True)

    slash_ms = None
    liquidated_ms = None

    if scenario == "slash":
        settled = require(uni_events(AUCTION_SETTLED), "AuctionSettled")
        slashed = require(uni_events(SOLVER_SLASHED), "SolverSlashed")
        failed = require(uni_events(AUCTION_FAILED), "AuctionFailed")
        fallback = require(base_events(FALLBACK_ENABLED), "FallbackEnabled")
        liquidated = require(base_events(LIQUIDATED), "Liquidated")

        s_words = words(settled["data"])
        sl_words = words(slashed["data"])
        liq = words(liquidated["data"])
        t3 = ts.at(uni_rpc, int(settled["blockNumber"], 16))
        t4 = ts.at(uni_rpc, int(slashed["blockNumber"], 16))
        t5 = ts.at(base_rpc, int(fallback["blockNumber"], 16))
        t6 = ts.at(base_rpc, int(liquidated["blockNumber"], 16))

        winner = as_address(int(settled["topics"][3], 16))
        solver = as_address(int(slashed["topics"][3], 16))
        bond, winner_refund, compensation = sl_words[0], sl_words[1], sl_words[2]

        events += [
            event(
                "uni-settled", "unichain", "AuctionSettled", auction, settled,
                {
                    "winner": winner,
                    "amount": str(s_words[0]),
                    "solverFee": str(s_words[2]),
                    "borrowerSurplus": str(s_words[3]),
                },
                client_ms["t3"] if client_ms.get("t3") else t3 * 1000,
            ),
            event(
                "uni-slashed", "unichain", "SolverSlashed", auction, slashed,
                {
                    "solver": solver,
                    "bondSlashed": str(bond),
                    "winnerRefund": str(winner_refund),
                    "borrowerCompensation": str(compensation),
                },
                client_ms["t4"] if client_ms.get("t4") else t4 * 1000,
            ),
            event(
                "uni-failed", "unichain", "AuctionFailed", auction, failed,
                {"reason": 2, "reasonLabel": REASON_LABELS[2]},
                client_ms["t4"] if client_ms.get("t4") else t4 * 1000,
            ),
            event(
                "base-fallback", "base", "FallbackEnabled", market, fallback,
                {"positionId": str(position_id), "auctionId": aid_topic},
                client_ms["t5"] if client_ms.get("t5") else t5 * 1000,
            ),
            event(
                "base-liquidated", "base", "Liquidated", market, liquidated,
                {
                    "positionId": str(position_id),
                    "liquidator": as_address(int(liquidated["topics"][2], 16)),
                    "debtRepaid": str(liq[0]),
                    "penaltyPaid": str(liq[1]),
                    "collateralSeized": str(liq[2]),
                },
                client_ms["t6"] if client_ms.get("t6") else t6 * 1000,
            ),
        ]

        client_open = delta(client_ms.get("t0"), client_ms.get("t2"))
        run = {
            **common,
            "status": "slashed",
            "auction": {
                "id": aid_topic,
                "durationSeconds": o_words[8] - t2,
                "deadline": o_words[8],
                "winner": winner,
                "winningBid": str(s_words[0]),
                "solverFee": str(s_words[2]),
                "borrowerSurplus": str(s_words[3]),
                "winnerProfit": "0",
                "bidCount": len(bid_rows),
                "bids": bid_rows,
            },
            "events": events,
            "latencies": {
                "openMs": (t2 - t0) * 1000,
                "settleMs": None,
                "confirmMs": None,
                "coordinationMs": (t2 - t0) * 1000,
                "auctionDurationMs": (t3 - t2) * 1000,
                "clientOpenMs": client_open,
                "clientSettleMs": None,
                "clientConfirmMs": None,
                "clientCoordinationMs": client_open,
            },
            "valueSplit": {
                "collateralValue": str(collateral_value),
                "debt": str(debt),
                "penalty": str(penalty),
                "solverFee": str(s_words[2]),
                "borrowerSurplus": str(compensation),
                "winnerProfit": "0",
            },
            "fallback": None,
            "slash": {
                "reason": 2,
                "settlementTimedOut": True,
                "winnerRefund": str(winner_refund),
                "borrowerCompensation": str(compensation),
                "treasuryRemainder": str(bond - compensation),
                "slashTx": slashed["transactionHash"],
                "fallbackEnabledTx": fallback["transactionHash"],
            },
        }

        # Only run 003 feeds the dashboard's slash replay.
        if run_id == "003":
            with open(os.path.join(dashboard_dir, "003.json"), "w") as handle:
                handle.write(json.dumps(run, indent=2) + "\n")
        status = "slashed"
        winning_bid = f"{s_words[0] / 1e6:.6f}"
        surplus = f"{compensation / 1e6:.6f}"
        profit = "0.000000"
        slash_ms = (t4 - t3) * 1000
        liquidated_ms = (t6 - t5) * 1000
    elif scenario == "fallback":
        failed = require(uni_events(AUCTION_FAILED), "AuctionFailed")
        fallback = require(base_events(FALLBACK_ENABLED), "FallbackEnabled")
        liquidated = require(base_events(LIQUIDATED), "Liquidated")

        f_block = int(failed["blockNumber"], 16)
        t3 = ts.at(uni_rpc, f_block)
        reason = words(failed["data"])[0]
        liq = words(liquidated["data"])
        liquidator = as_address(int(liquidated["topics"][2], 16))
        local_profit = collateral_value - liq[0] - liq[1]

        events += [
            event(
                "uni-failed", "unichain", "AuctionFailed", auction, failed,
                {"reason": reason, "reasonLabel": REASON_LABELS.get(reason, "unknown")},
                client_ms["t3"] if client_ms["t3"] else t3 * 1000,
            ),
            event(
                "base-fallback", "base", "FallbackEnabled", market, fallback,
                {"positionId": str(position_id), "auctionId": aid_topic},
                ts.at(base_rpc, int(fallback["blockNumber"], 16)) * 1000,
            ),
            event(
                "base-liquidated", "base", "Liquidated", market, liquidated,
                {
                    "positionId": str(position_id),
                    "liquidator": liquidator,
                    "debtRepaid": str(liq[0]),
                    "penaltyPaid": str(liq[1]),
                    "collateralSeized": str(liq[2]),
                },
                client_ms["t4"] if client_ms["t4"] else ts.at(base_rpc, int(liquidated["blockNumber"], 16)) * 1000,
            ),
        ]

        client_open = delta(client_ms["t0"], client_ms["t2"])
        run = {
            **common,
            "status": "fallback",
            "auction": {
                "id": aid_topic,
                "durationSeconds": o_words[8] - t2,
                "deadline": o_words[8],
                "winner": None,
                "winningBid": None,
                "solverFee": None,
                "borrowerSurplus": None,
                "winnerProfit": None,
                "bidCount": len(bid_rows),
                "bids": bid_rows,
            },
            "events": events,
            "latencies": {
                "openMs": (t2 - t0) * 1000,
                "settleMs": None,
                "confirmMs": None,
                "coordinationMs": (t2 - t0) * 1000,
                "auctionDurationMs": (t3 - t2) * 1000,
                "clientOpenMs": client_open,
                "clientSettleMs": None,
                "clientConfirmMs": None,
                "clientCoordinationMs": client_open,
            },
            "valueSplit": {
                "collateralValue": str(collateral_value),
                "debt": str(debt),
                "penalty": str(penalty),
                "solverFee": "0",
                "borrowerSurplus": "0",
                "winnerProfit": str(local_profit),
            },
            "fallback": {
                "reason": reason,
                "reasonLabel": REASON_LABELS.get(reason, "unknown"),
                "auctionFailedTx": failed["transactionHash"],
                "fallbackEnabledTx": fallback["transactionHash"],
                "liquidatedTx": liquidated["transactionHash"],
                "liquidator": liquidator,
                "localProfit": str(local_profit),
                "borrowerSurplus": "0",
            },
        }
        # Only run 002 feeds the dashboard's fallback replay.
        if run_id == "002":
            with open(os.path.join(dashboard_dir, "002.json"), "w") as handle:
                handle.write(json.dumps(run, indent=2) + "\n")
        status = "fallback"
        winning_bid = "0"
        surplus = "0"
        profit = str(local_profit)
    else:
        settled = require(uni_events(AUCTION_SETTLED), "AuctionSettled")
        position_settled = require(base_events(POSITION_SETTLED), "PositionSettled")
        confirmed = require(uni_events(SETTLEMENT_CONFIRMED), "SettlementConfirmed")

        s_words = words(settled["data"])
        p_words = words(position_settled["data"])
        c_words = words(confirmed["data"])
        t3 = ts.at(uni_rpc, int(settled["blockNumber"], 16))
        t4 = ts.at(base_rpc, int(position_settled["blockNumber"], 16))
        t5 = ts.at(uni_rpc, int(confirmed["blockNumber"], 16))
        winner = as_address(int(settled["topics"][3], 16))

        events += [
            event(
                "uni-settled", "unichain", "AuctionSettled", auction, settled,
                {
                    "winner": winner,
                    "amount": str(s_words[0]),
                    "solverFee": str(s_words[2]),
                    "borrowerSurplus": str(s_words[3]),
                },
                client_ms["t3"] if client_ms["t3"] else t3 * 1000,
            ),
            event(
                "base-settled", "base", "PositionSettled", market, position_settled,
                {
                    "positionId": str(position_id),
                    "winner": as_address(int(position_settled["topics"][3], 16)),
                    "bidAmount": str(p_words[0]),
                    "repaidAmount": str(p_words[1]),
                    "solverFee": str(p_words[2]),
                    "borrowerSurplus": str(p_words[3]),
                },
                client_ms["t4"] if client_ms["t4"] else t4 * 1000,
            ),
            event(
                "uni-confirmed", "unichain", "SettlementConfirmed", auction, confirmed,
                {"solverPayment": str(c_words[0]), "borrowerSurplus": str(c_words[1])},
                client_ms["t5"] if client_ms["t5"] else t5 * 1000,
            ),
        ]

        client_open = delta(client_ms["t0"], client_ms["t2"])
        client_settle = delta(client_ms["t3"], client_ms["t4"])
        client_confirm = delta(client_ms["t4"], client_ms["t5"])
        client_coordination = (
            None
            if None in (client_open, client_settle, client_confirm)
            else client_open + client_settle + client_confirm
        )
        run = {
            **common,
            "status": "confirmed",
            "auction": {
                "id": aid_topic,
                "durationSeconds": o_words[8] - t2,
                "deadline": o_words[8],
                "winner": winner,
                "winningBid": str(s_words[0]),
                "solverFee": str(s_words[2]),
                "borrowerSurplus": str(s_words[3]),
                "winnerProfit": str(collateral_value - s_words[0]),
                "bidCount": len(bid_rows),
                "bids": bid_rows,
            },
            "events": events,
            "latencies": {
                "openMs": (t2 - t0) * 1000,
                "settleMs": (t4 - t3) * 1000,
                "confirmMs": (t5 - t4) * 1000,
                "coordinationMs": (t2 - t0 + t4 - t3 + t5 - t4) * 1000,
                "auctionDurationMs": (t3 - t2) * 1000,
                "clientOpenMs": client_open,
                "clientSettleMs": client_settle,
                "clientConfirmMs": client_confirm,
                "clientCoordinationMs": client_coordination,
            },
            "valueSplit": {
                "collateralValue": str(collateral_value),
                "debt": str(debt),
                "penalty": str(penalty),
                "solverFee": str(s_words[2]),
                "borrowerSurplus": str(s_words[3]),
                "winnerProfit": str(collateral_value - s_words[0]),
            },
            "fallback": None,
        }
        # Only run 001 feeds the dashboard's success replay; campaign runs stay in results/.
        if run_id == "001":
            with open(os.path.join(dashboard_dir, "001.json"), "w") as handle:
                handle.write(json.dumps(run, indent=2) + "\n")
        status = "confirmed"
        winning_bid = f"{s_words[0] / 1e6:.6f}"
        surplus = f"{s_words[3] / 1e6:.6f}"
        profit = f"{(collateral_value - s_words[0]) / 1e6:.6f}"

    with open(os.path.join(ROOT, "results", "runs", f"{run_id}.json"), "w") as handle:
        handle.write(json.dumps(run, indent=2) + "\n")

    csv_path = os.path.join(ROOT, "results", "latency.csv")
    header = [
        "run_id", "scenario", "position_id", "auction_id",
        "t0_base_unhealthy", "t1_lasna_react", "t2_uni_open", "t3_uni_settled",
        "t4_base_settled", "t5_uni_confirmed",         "open_ms", "settle_ms", "confirm_ms",
        "coordination_ms", "auction_duration_ms", "bid_count", "winning_bid_usdc",
        "borrower_surplus_usdc", "winner_profit_usdc", "status",
        "client_open_ms", "client_settle_ms", "client_confirm_ms", "client_coordination_ms",
        "slash_ms", "liquidated_ms",
    ]
    rows = []
    if os.path.exists(csv_path):
        with open(csv_path, newline="") as handle:
            rows = list(csv.DictReader(handle))
    rows = [row for row in rows if row.get("run_id") != run_id]

    react_block = react_open[0] if react_open else None
    lat = run["latencies"]
    rows.append(
        {
            "run_id": run_id,
            "scenario": scenario,
            "position_id": str(position_id),
            "auction_id": aid_topic,
            "t0_base_unhealthy": t0,
            "t1_lasna_react": ts.at(lasna_rpc, int(react_block["blockNumber"], 16)) if react_block else "",
            "t2_uni_open": t2,
            "t3_uni_settled": t3,
            "t4_base_settled": t4 if scenario == "success" else "",
            "t5_uni_confirmed": t5 if scenario == "success" else "",
            "open_ms": lat["openMs"],
            "settle_ms": lat["settleMs"] or "",
            "confirm_ms": lat["confirmMs"] or "",
            "coordination_ms": lat["coordinationMs"],
            "auction_duration_ms": lat["auctionDurationMs"],
            "bid_count": run["auction"]["bidCount"],
            "winning_bid_usdc": winning_bid,
            "borrower_surplus_usdc": surplus,
            "winner_profit_usdc": profit,
            "status": status,
            "client_open_ms": lat["clientOpenMs"] if lat["clientOpenMs"] is not None else "",
            "client_settle_ms": lat["clientSettleMs"] if lat["clientSettleMs"] is not None else "",
            "client_confirm_ms": lat["clientConfirmMs"] if lat["clientConfirmMs"] is not None else "",
            "client_coordination_ms": (
                lat["clientCoordinationMs"] if lat["clientCoordinationMs"] is not None else ""
            ),
            "slash_ms": slash_ms if slash_ms is not None else "",
            "liquidated_ms": liquidated_ms if liquidated_ms is not None else "",
        }
    )
    rows.sort(key=lambda row: row["run_id"])
    with open(csv_path, "w", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=header)
        writer.writeheader()
        writer.writerows(rows)

    # Keep the dashboard percentile card in sync with the CSV.
    import subprocess

    subprocess.run(
        [sys.executable, os.path.join(ROOT, "scripts", "latency-summary.py")], check=False
    )

    print(f"recorded run {run_id} ({scenario}): {os.path.relpath(csv_path, ROOT)}")
    print(json.dumps(run["latencies"]))


if __name__ == "__main__":
    main()
