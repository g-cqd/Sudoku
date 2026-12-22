#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
AL_BIN="${AL_BIN:-$HOME/.local/bin/al}"
if [ ! -x "$AL_BIN" ]; then
  AL_BIN="$ROOT_DIR/../../al/build/al"
fi
WASM_LD="${WASM_LD:-$(command -v wasm-ld || echo "$HOME/.swiftly/bin/wasm-ld")}"

if [ ! -x "$AL_BIN" ]; then
  echo "error: pure-al compiler binary not found at $AL_BIN" >&2
  exit 1
fi
if [ ! -x "$WASM_LD" ]; then
  echo "error: wasm-ld not found (install llvm/lld or set WASM_LD)" >&2
  exit 1
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

FILES=(
  "$ROOT_DIR/wasm/sudoku_board.al"
  "$ROOT_DIR/wasm/sudoku_grader.al"
  "$ROOT_DIR/wasm/sudoku_solver.al"
  "$ROOT_DIR/wasm/sudoku_gen.al"
)

echo "==> [1/4] Formatting & strict lint checks (0 violations)..."
"$AL_BIN" format --check "${FILES[@]}"
"$AL_BIN" lint "${FILES[@]}"

echo "==> [2/4] Type-checking & FormalSAT proof verification..."
"$AL_BIN" verify "${FILES[@]}"

echo "==> [3/4] Compiling 4 Sudoku modules -> wasm32 -O3 object (100% pure-al, ZERO Swift/C/clang)..."
"$AL_BIN" build-obj --target wasm32 -O3 "${FILES[@]}" -o "$TMP_DIR/sudoku.o"

echo "==> [4/4] Linking minimal standalone sudoku.wasm..."
"$WASM_LD" \
  --no-entry \
  --stack-first \
  -z stack-size=65536 \
  --initial-memory=131072 \
  --max-memory=262144 \
  --export=sudoku_generate \
  --export=sudoku_solve \
  --export=sudoku_count_solutions \
  --export=sudoku_grade \
  --export=sudoku_check_cell \
  --export=sudoku_conflict_mask \
  --export=sudoku_is_solved \
  --export-memory \
  --gc-sections \
  --strip-all \
  -O3 \
  "$TMP_DIR/sudoku.o" \
  -o "$ROOT_DIR/sudoku.wasm"

ls -lh "$ROOT_DIR/sudoku.wasm"
echo "Built $ROOT_DIR/sudoku.wasm successfully."
