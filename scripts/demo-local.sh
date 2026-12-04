#!/usr/bin/env bash
# Run the full local three-chain rehearsal and capture evidence.
set -euo pipefail

cd "$(dirname "$0")/.."
mkdir -p results

echo "Bidline local rehearsal"
echo "======================="
echo

forge test --match-contract IntegrationTest -vv | tee results/local-rehearsal.log

echo
echo "Full suite"
echo "=========="
forge test | tee results/test-summary.log

echo
echo "Evidence written to results/local-rehearsal.log and results/test-summary.log"
