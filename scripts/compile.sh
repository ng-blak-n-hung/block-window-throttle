#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR=$(cd "$(dirname "$0")/.." && pwd)
SOLC_BIN=${SOLC_BIN:-solc}
OUT_DIR=${OUT_DIR:-$ROOT_DIR/build}

mkdir -p "$OUT_DIR"
"$SOLC_BIN" --bin --abi "$ROOT_DIR/src/BlockWindowRateLimit.sol" -o "$OUT_DIR" --overwrite
echo "wrote artifacts to $OUT_DIR"
