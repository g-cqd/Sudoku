#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
AL="${AL_BIN:-$(command -v al || echo "$HOME/Developer/al/.build/out/Products/Debug/al")}"
if [[ ! -x "$AL" ]]; then
  AL="$HOME/Developer/al/.build/debug/al"
fi
LLVM_BIN="${LLVM_BIN:-/opt/homebrew/opt/llvm@23/bin}"
if [[ ! -x "$LLVM_BIN/llvm-link" ]]; then
  LLVM_BIN="/opt/homebrew/opt/llvm/bin"
fi
WASM_LD="${WASM_LD:-$(command -v wasm-ld || echo "$LLVM_BIN/wasm-ld")}"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Format, Lint, FormalSAT Verify & Native Test al sources ==="
"$AL" format --check "$ROOT/wasm/"
for src in sudoku_board.al sudoku_grader.al sudoku_solver.al sudoku_gen.al; do
  "$AL" lint "$ROOT/wasm/$src"
done
"$AL" verify "$ROOT/wasm/sudoku_board.al" >/dev/null
"$AL" test "$ROOT/wasm/sudoku_board.al" >/dev/null
echo "FormalSAT verify & native tests: sudoku_board.al proven"

echo "=== 2. Emit Lane-2 LLVM IR from al ==="
"$AL" build "$ROOT/wasm/sudoku_board.al"  --target llvm -o "$TMP/board.ll"  >/dev/null
"$AL" build "$ROOT/wasm/sudoku_grader.al" --target llvm -o "$TMP/grader.ll" >/dev/null
"$AL" build "$ROOT/wasm/sudoku_solver.al" --target llvm -o "$TMP/solver.ll" >/dev/null
"$AL" build "$ROOT/wasm/sudoku_gen.al"    --target llvm -o "$TMP/gen.ll"    >/dev/null

for f in board grader solver gen; do
  sed '/^target datalayout/d' "$TMP/${f}.ll" > "$TMP/${f}_w32.ll"
done

echo "=== 3. Link, optimize (-O3 wasm32) & emit sudoku.wasm ==="
"$LLVM_BIN/llvm-link" "$TMP/board_w32.ll" "$TMP/grader_w32.ll" "$TMP/solver_w32.ll" "$TMP/gen_w32.ll" -o "$TMP/merged.bc"
"$LLVM_BIN/opt" -mtriple=wasm32-unknown-unknown -O3 "$TMP/merged.bc" -o "$TMP/opt.bc"
"$LLVM_BIN/llc" -mtriple=wasm32-unknown-unknown -O3 -filetype=obj "$TMP/opt.bc" -o "$TMP/sudoku.o"

# 128 KiB initial linear memory (2 x 64 KiB pages):
#   [0 .. 65536)      : 64 KiB WASM call stack
#   [65536 .. 65632)  : puzzle[81] (u8)
#   [65664 .. 65760)  : solution[81] (u8)
#   [65792 .. 65888)  : flags[81] (u8 conflict mask)
#   [65920 .. 66432)  : work[512] (u8: cand, sol, grader_grid, hill_best, prop_trail)
#   [66496 .. 67008)  : scratch[256] (u16: bitmasks, shuffle, grader cands, guess count)
#   [67040 .. 67056)  : rng_state[2] (u64)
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
  -O3 \
  "$TMP/sudoku.o" -o "$ROOT/sudoku.wasm"
chmod 644 "$ROOT/sudoku.wasm"

ls -lh "$ROOT/sudoku.wasm"
