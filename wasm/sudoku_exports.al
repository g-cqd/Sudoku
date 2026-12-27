// style:disable:file lint naming_convention -- C-ABI WASM export names match sudoku-app.js
/// Standalone WebAssembly C-ABI entrypoints for `sudoku.wasm` (preserving exact `sudoku-app.js` ABI).
proven mod wasm.sudoku_exports

use wasm.sudoku_board
use wasm.sudoku_gen
use wasm.sudoku_solver

/// WASM export: checks whether cell `pos` has no conflicting peers.
pub fun sudoku_check_cell(_ grid: Span<u8>, pos: CellIndex) -> bool
spec {
    effects no_alloc, no_recursion
    requires grid.count >= 81
} {
    SudokuBoard.checkCell(grid, pos: pos)
}

/// WASM export: writes per-cell conflict flags (`0`/`1`) and returns total conflicts.
pub fun sudoku_conflict_mask(_ grid: Span<u8>, flags: inout Span<u8>) -> u32
spec {
    effects no_alloc, no_recursion
    requires grid.count >= 81 && flags.count >= 81
} {
    SudokuBoard.conflictMask(grid, &flags)
}

/// WASM export: checks whether all 81 cells form a complete valid Sudoku solution.
pub fun sudoku_is_solved(_ grid: Span<u8>) -> bool
spec {
    effects no_alloc, no_recursion
    requires grid.count >= 81
} {
    SudokuBoard.isSolved(grid)
}

/// WASM export: counts solutions up to `limit` (pass `limit: 2` for uniqueness proof).
pub fun sudoku_count_solutions(grid: inout Span<u8>, limit: u32, scratch: inout Span<u16>, trail: inout Span<u8>) -> u32
spec {
    effects no_alloc
    requires grid.count >= 81 && scratch.count >= 222 && trail.count >= 81
} {
    SudokuSolver.countSolutions(&grid, limit: limit, &scratch, &trail)
}

/// WASM export: solves `grid` in-place (`1` = solved, `0` = unsolvable).
pub fun sudoku_solve(grid: inout Span<u8>, scratch: inout Span<u16>) -> u32
spec {
    effects no_alloc
    requires grid.count >= 81 && scratch.count >= 27
} {
    SudokuSolver.solve(&grid, &scratch)
}

/// WASM export: grades `puzzle` across Tiers 1..6 and returns `(tier << 16) | score`.
pub fun sudoku_grade(_ puzzle: Span<u8>, workGrid: inout Span<u8>, trail: inout Span<u8>, scratch: inout Span<u16>) -> u32
spec {
    effects no_alloc
    requires puzzle.count >= 81 && workGrid.count >= 81 && trail.count >= 81 && scratch.count >= 222
} {
    SudokuSolver.gradeFull(puzzle, &workGrid, &trail, &scratch)
}

/// WASM export: generates a calibrated, strictly unique-solution Sudoku for `level` (`1..10`).
pub fun sudoku_generate(
    level: u32,
    seed: u64,
    puzzle: inout Span<u8>,
    solution: inout Span<u8>,
    work: inout Span<u8>,
    scratch: inout Span<u16>,
    rngState: inout Span<u64>,
) -> u32
spec {
    effects no_alloc
    requires puzzle.count >= 81 && solution.count >= 81 && scratch.count >= 222 && rngState.count >= 1
} {
    SudokuGenerator.generate(level: level, seed: seed, &puzzle, &solution, &work, &scratch, &rngState)
}

test "WASM export shims forward cleanly to verified Sudoku engine" {
    var puzzle = Span<u8>(stack: 81)
    var solution = Span<u8>(stack: 81)
    var flags = Span<u8>(stack: 81)
    var work = Span<u8>(stack: 81)
    var scratch = Span<u16>(stack: 222)
    var rng = Span<u64>(stack: 1)
    let meta: u32 = sudoku_generate(level: 2, seed: 777, &puzzle, &solution, &work, &scratch, &rng)
    expect((meta >> 24) >= 17 && sudoku_is_solved(solution) && sudoku_conflict_mask(solution, &flags) == 0)
    expect(sudoku_check_cell(solution, pos: 0))
    for i in 0..81 { work[i] = puzzle[i] }
    expect(sudoku_count_solutions(&work, limit: 2, &scratch, &flags) == 1)
    for i in 0..81 { work[i] = puzzle[i] }
    expect(sudoku_solve(&work, &scratch) == 1 && sudoku_is_solved(work))
    expect(sudoku_grade(puzzle, &work, &flags, &scratch) == (meta & 0x00FF_FFFF))
}
