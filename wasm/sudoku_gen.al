// style:disable:file lint naming_convention, file_length -- C-ABI WASM exports & calibrated 1-10 generator
safe mod aemi.sudoku.gen

native "al" fun SplitMix64__step(_ state: u64) -> u64
native "al" fun SplitMix64__mix(_ state: u64) -> u64
native "al" fun SudokuGrader__grade_logic(_ puzzle: Span<u8>, work_grid: inout Span<u8>, cands: inout Span<u16>) -> u32
native "al" fun SudokuSolver__fill_random(grid: inout Span<u8>, scratch: inout Span<u16>, rng_state: inout Span<u64>) -> bool
native "al" fun SudokuSolver__count_solutions(grid: inout Span<u8>, limit: u32, scratch: inout Span<u16>, trail: inout Span<u8>) -> u32
native "al" fun SudokuSolver__grade_full(_ puzzle: Span<u8>, work_grid: inout Span<u8>, trail: inout Span<u8>, scratch: inout Span<u16>) -> u32

struct GenRng {
    var state: u64

    init(_ seed: u64) {
        Self(state: seed)
    }

    private mutating fun next_bounded(_ limit: u64) -> usize
    spec {
        effects div
        requires limit > 0
    } {
        var m: u64 = 0
        for true {
            self.state = SplitMix64__step(self.state)
            let r: u64 = SplitMix64__mix(self.state) & 0xFFFFFFFF
            m = r *% limit
            let lo: u64 = m & 0xFFFFFFFF
            if lo >= limit || lo >= ((0x100000000 -% limit) % limit) {
                break
            }
        }
        (m >> 32) as usize
    }
}

/// SOTA 1..10 Difficulty-Calibrated Unique-Solution Sudoku Generator with
/// Minimal-Space Vicinity Search (Stochastic Hill-Climbing for Levels 9–10).
/// Uses disjoint `Span<T>(stack: 81)` buffers (zero exclusivity aliasing!).
pub struct SudokuGenerator {
    private static fun shuffle_order(scratch: inout Span<u16>, rng_state: inout Span<u64>)
    spec {
        effects div
        requires scratch.count >= 117 && rng_state.count >= 1
    } {
        for i in 0..81 {
            scratch[36 + i] = i as u16
        }
        var rng = GenRng(rng_state[0])
        var rem: usize = 80
        for rem > 0 invariant rem <= 80 {
            let j: usize = rng.next_bounded((rem +% 1) as u64)
            if j <= 80 {
                let tmp: u16 = scratch[36 + rem]
                scratch[36 + rem] = scratch[36 + j]
                scratch[36 + j] = tmp
            }
            rem = rem -% 1
        }
        rng_state[0] = rng.state
    }

    private static fun count_clues(_ grid: Span<u8>) -> u32
    spec {
        requires grid.count >= 81
    } {
        var c: u32 = 0
        for i in 0..81 {
            if grid[i] != 0 {
                c = c +% 1
            }
        }
        c
    }

    /// Digs clues from `cand_puzzle` down to `target_clues` while proving strict uniqueness (`sols == 1`).
    private static fun dig_existing(
        target_clues: u32,
        naked_only: bool,
        cand_puzzle: inout Span<u8>,
        work_grid: inout Span<u8>,
        trail: inout Span<u8>,
        scratch: inout Span<u16>,
        rng_state: inout Span<u64>,
    ) -> u32
    spec {
        effects div
        requires cand_puzzle.count >= 81 && work_grid.count >= 81 && trail.count >= 81 && scratch.count >= 222 && rng_state.count >= 1
    } {
        SudokuGenerator.shuffle_order(&scratch, &rng_state)
        var cands = Span<u16>(stack: 81)
        var clues: u32 = SudokuGenerator.count_clues(cand_puzzle)
        for k in 0..81 {
            if clues <= target_clues {
                break
            }
            let pos: usize = scratch[36 + k] as usize
            if pos >= 81 {
                continue
            }
            let backup: u8 = cand_puzzle[pos]
            if backup == 0 {
                continue
            }
            cand_puzzle[pos] = 0
            let sols: u32 = SudokuSolver__count_solutions(&cand_puzzle, limit: 2, &scratch, &trail)
            if sols == 1 {
                if naked_only {
                    let g: u32 = SudokuGrader__grade_logic(cand_puzzle, &work_grid, &cands)
                    if (g >> 16) == 1 {
                        clues = clues -% 1
                    } else {
                        cand_puzzle[pos] = backup
                    }
                } else {
                    clues = clues -% 1
                }
            } else {
                cand_puzzle[pos] = backup
            }
        }
        clues
    }

    private static fun dig_fresh(
        target_clues: u32,
        naked_only: bool,
        cand_puzzle: inout Span<u8>,
        sol_grid: inout Span<u8>,
        work_grid: inout Span<u8>,
        trail: inout Span<u8>,
        scratch: inout Span<u16>,
        rng_state: inout Span<u64>,
    ) -> u32
    spec {
        effects div
        requires cand_puzzle.count >= 81 && sol_grid.count >= 81 && work_grid.count >= 81 && trail.count >= 81 && scratch.count >= 222 && rng_state.count >= 1
    } {
        for i in 0..81 {
            sol_grid[i] = 0
        }
        for i in 0..27 {
            scratch[i] = 0
        }
        let _ = SudokuSolver__fill_random(&sol_grid, &scratch, &rng_state)
        for i in 0..81 {
            cand_puzzle[i] = sol_grid[i]
        }
        SudokuGenerator.dig_existing(
            target_clues: target_clues,
            naked_only: naked_only,
            &cand_puzzle,
            &work_grid,
            &trail,
            &scratch,
            &rng_state,
        )
    }

    /// SOTA Vicinity Search / Hill-Climbing in minimal-Sudoku space.
    private static fun hill_climb_minimal(
        steps: usize,
        cand_puzzle: inout Span<u8>,
        _ sol_grid: Span<u8>,
        work_grid: inout Span<u8>,
        trail: inout Span<u8>,
        scratch: inout Span<u16>,
        rng_state: inout Span<u64>,
        cur_grade: u32,
    ) -> u32
    spec {
        effects div
        requires cand_puzzle.count >= 81 && sol_grid.count >= 81 && work_grid.count >= 81 && trail.count >= 81 && scratch.count >= 222 && rng_state.count >= 1
    } {
        var best_g: u32 = cur_grade
        var best_grid = Span<u8>(stack: 81)
        for i in 0..81 {
            best_grid[i] = cand_puzzle[i]
        }
        for _ in 0..steps {
            for i in 0..81 {
                cand_puzzle[i] = best_grid[i]
            }
            var rng = GenRng(rng_state[0])
            for _ in 0..2 {
                let p: usize = rng.next_bounded(81)
                if p < 81 {
                    cand_puzzle[p] = sol_grid[p]
                }
            }
            rng_state[0] = rng.state
            let _ = SudokuGenerator.dig_existing(
                target_clues: 17,
                naked_only: false,
                &cand_puzzle,
                &work_grid,
                &trail,
                &scratch,
                &rng_state,
            )
            let g: u32 = SudokuSolver__grade_full(cand_puzzle, &work_grid, &trail, &scratch)
            if g > best_g {
                best_g = g
                for i in 0..81 {
                    best_grid[i] = cand_puzzle[i]
                }
            }
        }
        for i in 0..81 {
            cand_puzzle[i] = best_grid[i]
        }
        best_g
    }

    static fun target_clues_for(_ level: u32) -> u32 {
        switch level {
            case 1 { 48 }
            case 2 { 43 }
            case 3 { 38 }
            case 4 { 34 }
            case 5 { 31 }
            case 6 { 29 }
            case 7 { 27 }
            case 8 { 24 }
            case 9 { 17 }
            default { 17 }
        }
    }

    static fun target_score_for(_ level: u32) -> u32 {
        switch level {
            case 1 { 33 }
            case 2 { 46 }
            case 3 { 62 }
            case 4 { 82 }
            case 5 { 112 }
            case 6 { 155 }
            case 7 { 225 }
            case 8 { 330 }
            case 9 { 600 }
            default { 5000 }
        }
    }

    static fun min_tier_for(_ level: u32) -> u32 {
        switch level {
            case 1 { 1 }
            case 2 { 2 }
            case 3 { 2 }
            case 4 { 2 }
            case 5 { 3 }
            case 6 { 3 }
            case 7 { 4 }
            case 8 { 5 }
            case 9 { 6 }
            default { 6 }
        }
    }

    static fun attempts_for(_ level: u32) -> usize {
        switch level {
            case 1 { 1 }
            case 2 { 3 }
            case 3 { 4 }
            case 4 { 6 }
            case 5 { 10 }
            case 6 { 12 }
            case 7 { 14 }
            case 8 { 12 }
            case 9 { 5 }
            default { 6 }
        }
    }

    static fun climb_steps_for(_ level: u32) -> usize {
        switch level {
            case 9 { 6 }
            case 10 { 10 }
            default { 0 }
        }
    }

    static fun max_tier_for(_ level: u32) -> u32 {
        switch level {
            case 1 { 1 }
            case 2 { 2 }
            case 3 { 2 }
            case 4 { 2 }
            case 5 { 3 }
            case 6 { 4 }
            case 7 { 5 }
            default { 6 }
        }
    }

    static fun match_loss(level: u32, grade: u32) -> u32 {
        let tier: u32 = grade >> 16
        let score: u32 = grade & 0xFFFF
        if level == 10 {
            let bonus: u32 = tier == 6 ? 20000 : (tier *% 800)
            let val: u32 = bonus +% score
            return val >= 100000 ? 0 : (100000 - val)
        }
        let want_min: u32 = SudokuGenerator.min_tier_for(level)
        let want_max: u32 = SudokuGenerator.max_tier_for(level)
        let want_s: u32 = SudokuGenerator.target_score_for(level)
        var penalty: u32 = 0
        if tier < want_min {
            penalty = penalty +% (want_min - tier) *% 450
        }
        if tier > want_max {
            penalty = penalty +% (tier - want_max) *% 700
        }
        let ds: u32 = score >= want_s ? (score - want_s) : (want_s - score)
        penalty +% ds
    }

    /// Generates a calibrated, strictly unique-solution Sudoku for `level` (`1..10`).
    /// Returns packed `(clues << 24) | (tier << 16) | score`.
    pub static fun generate(
        level: u32,
        seed: u64,
        puzzle: inout Span<u8>,
        solution: inout Span<u8>,
        work: inout Span<u8>,
        scratch: inout Span<u16>,
        rng_state: inout Span<u64>,
    ) -> u32
    spec {
        effects div
        requires puzzle.count >= 81 && solution.count >= 81 && scratch.count >= 222 && rng_state.count >= 1
    } {
        let _keep_work: usize = work.count
        let lv: u32 = level < 1 ? 1 : (level > 10 ? 10 : level)
        let target_clues: u32 = SudokuGenerator.target_clues_for(lv)
        let naked_only: bool = lv == 1
        let max_tries: usize = SudokuGenerator.attempts_for(lv)
        let climb: usize = SudokuGenerator.climb_steps_for(lv)
        rng_state[0] = seed == 0 ? 0x9E3779B97F4A7C15 : seed

        var cand_puzzle = Span<u8>(stack: 81)
        var sol_grid = Span<u8>(stack: 81)
        var work_grid = Span<u8>(stack: 81)
        var trail = Span<u8>(stack: 81)
        var best_loss: u32 = 0x7FFFFFFF
        var best_grade: u32 = 0
        var best_clues: u32 = 81

        for _ in 0..max_tries {
            let _ = SudokuGenerator.dig_fresh(
                target_clues: target_clues,
                naked_only: naked_only,
                &cand_puzzle,
                &sol_grid,
                &work_grid,
                &trail,
                &scratch,
                &rng_state,
            )
            var grade: u32 = SudokuSolver__grade_full(cand_puzzle, &work_grid, &trail, &scratch)
            if climb > 0 {
                grade = SudokuGenerator.hill_climb_minimal(
                    steps: climb,
                    &cand_puzzle,
                    sol_grid,
                    &work_grid,
                    &trail,
                    &scratch,
                    &rng_state,
                    cur_grade: grade,
                )
            }
            let loss: u32 = SudokuGenerator.match_loss(level: lv, grade: grade)
            if loss < best_loss {
                best_loss = loss
                best_grade = grade
                best_clues = SudokuGenerator.count_clues(cand_puzzle)
                for i in 0..81 {
                    puzzle[i] = cand_puzzle[i]
                    solution[i] = sol_grid[i]
                }
                if lv < 10 && loss <= 25 {
                    break
                }
            }
        }
        (best_clues << 24) | best_grade
    }
}

/// WASM export: generates a calibrated, strictly unique-solution Sudoku for `level` (`1..10`).
pub fun sudoku_generate(
    level: u32,
    seed: u64,
    puzzle: inout Span<u8>,
    solution: inout Span<u8>,
    work: inout Span<u8>,
    scratch: inout Span<u16>,
    rng_state: inout Span<u64>,
) -> u32
spec {
    effects div
    requires puzzle.count >= 81 && solution.count >= 81 && scratch.count >= 222 && rng_state.count >= 1
} {
    SudokuGenerator.generate(
        level: level,
        seed: seed,
        &puzzle,
        &solution,
        &work,
        &scratch,
        &rng_state,
    )
}
