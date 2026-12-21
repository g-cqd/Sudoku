// style:disable:file lint naming_convention, file_length, function_body_length, cyclomatic_complexity -- C-ABI WASM exports & Tdoku hot loop
safe mod aemi.sudoku.solver

native fun SplitMix64__step(_ state: u64) -> u64
native fun SplitMix64__mix(_ state: u64) -> u64
native fun SudokuBoard__box_index(row: usize, col: usize) -> usize
native fun SudokuBoard__digit_bit(_ digit: u8) -> u16
native fun SudokuBoard__popcount9(_ mask: u16) -> u32
native "al" fun SudokuGrader__grade_logic(_ puzzle: Span<u8>, work_grid: inout Span<u8>, cands: inout Span<u16>) -> u32

/// Unbiased Lemire (2019) multiply-high sampler backed by SplitMix64 with `init(_ seed:)`.
struct SudokuRng {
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

/// Tdoku/FSSS2-style unit-propagating (Naked + Hidden Singles) bitmask Sudoku solver & uniqueness prover.
/// Uses hardware `Bits.popcount32` (`i32.popcnt`) + `Bits.trailingZeros32` (`i32.ctz`) + bit-iterated loops!
pub struct SudokuSolver {
    private static fun init_masks(_ grid: Span<u8>, scratch: inout Span<u16>) -> bool
    spec {
        requires grid.count >= 81 && scratch.count >= 27
    } {
        for i in 0..27 {
            scratch[i] = 0
        }
        for pos in 0..81 {
            let v: u8 = grid[pos]
            if v > 9 {
                return false
            }
            if v != 0 {
                let r: usize = pos / 9
                let c: usize = pos % 9
                let b: usize = (r / 3) * 3 + (c / 3)
                let bit: u16 = ((1 as u32) << (v as u32)) as u16
                if ((scratch[r] | scratch[9 + c] | scratch[18 + b]) & bit) != 0 {
                    return false
                }
                scratch[r] = scratch[r] | bit
                scratch[9 + c] = scratch[9 + c] | bit
                scratch[18 + b] = scratch[18 + b] | bit
            }
        }
        true
    }

    private static fun candidates_at(_ pos: usize, _ scratch: Span<u16>) -> u32
    spec {
        requires pos < 81 && scratch.count >= 27
    } {
        let r: usize = pos / 9
        let c: usize = pos % 9
        let b: usize = (r / 3) * 3 + (c / 3)
        let used: u32 = (scratch[r] | scratch[9 + c] | scratch[18 + b]) as u32
        (used ^ 0x03FE) & 0x03FE
    }

    private static fun place_bit(_ pos: usize, bit: u16, scratch: inout Span<u16>)
    spec {
        requires pos < 81 && scratch.count >= 27
    } {
        let r: usize = pos / 9
        let c: usize = pos % 9
        let b: usize = (r / 3) * 3 + (c / 3)
        scratch[r] = scratch[r] | bit
        scratch[9 + c] = scratch[9 + c] | bit
        scratch[18 + b] = scratch[18 + b] | bit
    }

    private static fun remove_bit(_ pos: usize, bit: u16, scratch: inout Span<u16>)
    spec {
        requires pos < 81 && scratch.count >= 27
    } {
        let r: usize = pos / 9
        let c: usize = pos % 9
        let b: usize = (r / 3) * 3 + (c / 3)
        let inv: u16 = ~bit
        scratch[r] = scratch[r] & inv
        scratch[9 + c] = scratch[9 + c] & inv
        scratch[18 + b] = scratch[18 + b] & inv
    }

    /// Hardware `i32.ctz` lowest set digit (`1..9`), replacing O(9) scan loop!
    private static fun first_digit(_ mask: u32) -> u8 {
        mask == 0 ? 0 : (Bits.trailingZeros32(mask) as u8)
    }

    private static fun pick_mrv(_ grid: Span<u8>, _ scratch: Span<u16>) -> usize
    spec {
        requires grid.count >= 81 && scratch.count >= 27
        ensures result <= 82
    } {
        var best_pos: usize = 81
        var best_cnt: u32 = 10
        for pos in 0..81 invariant best_pos <= 81 {
            if grid[pos] == 0 {
                let cand: u32 = SudokuSolver.candidates_at(pos, scratch)
                if cand == 0 {
                    return 82
                }
                let cnt: u32 = Bits.popcount32(cand)
                if cnt < best_cnt {
                    best_cnt = cnt
                    best_pos = pos
                    if cnt == 1 {
                        return pos
                    }
                }
            }
        }
        best_pos
    }

    /// Vector-like bitmask single-pass Hidden Singles: computes `once` and `twice` masks across all 9
    /// cells of each unit in ONE pass instead of looping `for d in 1..10` × 9 cells (9× less work!).
    private static fun find_hidden_single(_ grid: Span<u8>, scratch: inout Span<u16>) -> usize
    spec {
        requires grid.count >= 81 && scratch.count >= 222
        ensures result <= 82
    } {
        // 1. Rows (kind 0)
        for r in 0..9 {
            let missing: u32 = ((scratch[r] as u32) ^ 0x03FE) & 0x03FE
            if missing == 0 {
                continue
            }
            var once: u32 = 0
            var twice: u32 = 0
            let base: usize = r * 9
            for c in 0..9 {
                let p: usize = base + c
                if grid[p] == 0 {
                    let cm: u32 = SudokuSolver.candidates_at(p, scratch)
                    twice = twice | (once & cm)
                    once = once | cm
                }
            }
            if (once & missing) != missing {
                return 82
            }
            let singles: u32 = (once & ~twice) & missing
            if singles != 0 {
                let d: u32 = Bits.trailingZeros32(singles)
                let bit: u32 = 1 << (d & 31)
                for c in 0..9 {
                    let p: usize = base + c
                    if grid[p] == 0 && (SudokuSolver.candidates_at(p, scratch) & bit) != 0 {
                        scratch[221] = d as u16
                        return p
                    }
                }
            }
        }
        // 2. Columns (kind 1)
        for c in 0..9 {
            let missing: u32 = ((scratch[9 + c] as u32) ^ 0x03FE) & 0x03FE
            if missing == 0 {
                continue
            }
            var once: u32 = 0
            var twice: u32 = 0
            for r in 0..9 {
                let p: usize = r * 9 + c
                if grid[p] == 0 {
                    let cm: u32 = SudokuSolver.candidates_at(p, scratch)
                    twice = twice | (once & cm)
                    once = once | cm
                }
            }
            if (once & missing) != missing {
                return 82
            }
            let singles: u32 = (once & ~twice) & missing
            if singles != 0 {
                let d: u32 = Bits.trailingZeros32(singles)
                let bit: u32 = 1 << (d & 31)
                for r in 0..9 {
                    let p: usize = r * 9 + c
                    if grid[p] == 0 && (SudokuSolver.candidates_at(p, scratch) & bit) != 0 {
                        scratch[221] = d as u16
                        return p
                    }
                }
            }
        }
        // 3. Boxes (kind 2)
        for b in 0..9 {
            let missing: u32 = ((scratch[18 + b] as u32) ^ 0x03FE) & 0x03FE
            if missing == 0 {
                continue
            }
            var once: u32 = 0
            var twice: u32 = 0
            let br: usize = (b / 3) * 3
            let bc: usize = (b % 3) * 3
            for dr in 0..3 {
                let rowBase: usize = (br + dr) * 9 + bc
                for dc in 0..3 {
                    let p: usize = rowBase + dc
                    if grid[p] == 0 {
                        let cm: u32 = SudokuSolver.candidates_at(p, scratch)
                        twice = twice | (once & cm)
                        once = once | cm
                    }
                }
            }
            if (once & missing) != missing {
                return 82
            }
            let singles: u32 = (once & ~twice) & missing
            if singles != 0 {
                let d: u32 = Bits.trailingZeros32(singles)
                let bit: u32 = 1 << (d & 31)
                for dr in 0..3 {
                    let rowBase: usize = (br + dr) * 9 + bc
                    for dc in 0..3 {
                        let p: usize = rowBase + dc
                        if grid[p] == 0 && (SudokuSolver.candidates_at(p, scratch) & bit) != 0 {
                            scratch[221] = d as u16
                            return p
                        }
                    }
                }
            }
        }
        81
    }

    private static fun undo_trail(
        grid: inout Span<u8>,
        scratch: inout Span<u16>,
        _ trail: Span<u8>,
        from: usize,
        to: usize,
    )
    spec {
        requires grid.count >= 81 && scratch.count >= 27 && trail.count >= 81 && from <= to && to <= 81
    } {
        var i: usize = to
        for i > from invariant i >= from && i <= 81 limit i - from {
            i = i - 1
            let p: usize = trail[i] as usize
            if p < 81 {
                let d: u8 = grid[p]
                grid[p] = 0
                SudokuSolver.remove_bit(p, bit: ((1 as u32) << ((d as u32) & 31)) as u16, &scratch)
            }
        }
    }

    /// Propagates all naked & hidden singles before branching on MRV cell (Tdoku/FSSS2 principle).
    private static fun count_prop_dfs(
        grid: inout Span<u8>,
        scratch: inout Span<u16>,
        trail: inout Span<u8>,
        t_start: usize,
        limit: u32,
        found: u32,
    ) -> u32
    spec {
        effects div
        requires grid.count >= 81 && scratch.count >= 222 && trail.count >= 81 && t_start <= 81
    } {
        var t_len: usize = t_start
        var branch_pos: usize = 81
        for true invariant t_len >= t_start && t_len <= 81 {
            let p: usize = SudokuSolver.pick_mrv(grid, scratch)
            if p == 82 {
                SudokuSolver.undo_trail(&grid, &scratch, trail, from: t_start, to: t_len)
                return found
            }
            if p == 81 {
                SudokuSolver.undo_trail(&grid, &scratch, trail, from: t_start, to: t_len)
                return found +% 1
            }
            let cand: u32 = SudokuSolver.candidates_at(p, scratch)
            if Bits.popcount32(cand) == 1 && t_len < 81 {
                let d: u8 = SudokuSolver.first_digit(cand)
                grid[p] = d
                SudokuSolver.place_bit(p, bit: cand as u16, &scratch)
                trail[t_len] = p as u8
                t_len = t_len +% 1
                continue
            }
            let hp: usize = SudokuSolver.find_hidden_single(grid, &scratch)
            if hp == 82 {
                SudokuSolver.undo_trail(&grid, &scratch, trail, from: t_start, to: t_len)
                return found
            }
            if hp < 81 && t_len < 81 {
                let hd: u8 = scratch[221] as u8
                grid[hp] = hd
                SudokuSolver.place_bit(hp, bit: ((1 as u32) << ((hd as u32) & 31)) as u16, &scratch)
                trail[t_len] = hp as u8
                t_len = t_len +% 1
                continue
            }
            branch_pos = p
            break
        }
        let final_t_len: usize = t_len >= t_start && t_len <= 81 ? t_len : t_start
        if scratch[220] < 60000 {
            scratch[220] = scratch[220] +% 1
        }
        var acc: u32 = found
        if branch_pos < 81 {
            var cand: u32 = SudokuSolver.candidates_at(branch_pos, scratch)
            for cand != 0 {
                let d: u32 = Bits.trailingZeros32(cand)
                let bit: u32 = 1 << (d & 31)
                cand = cand ^ bit
                grid[branch_pos] = d as u8
                SudokuSolver.place_bit(branch_pos, bit: bit as u16, &scratch)
                acc = SudokuSolver.count_prop_dfs(&grid, &scratch, &trail, t_start: final_t_len, limit: limit, found: acc)
                SudokuSolver.remove_bit(branch_pos, bit: bit as u16, &scratch)
                grid[branch_pos] = 0
                if acc >= limit {
                    break
                }
            }
        }
        SudokuSolver.undo_trail(&grid, &scratch, trail, from: t_start, to: final_t_len)
        acc
    }

    private static fun solve_dfs(grid: inout Span<u8>, scratch: inout Span<u16>) -> bool
    spec {
        effects div
        requires grid.count >= 81 && scratch.count >= 27
    } {
        let pos: usize = SudokuSolver.pick_mrv(grid, scratch)
        if pos == 81 {
            return true
        }
        if pos == 82 {
            return false
        }
        var cand: u32 = SudokuSolver.candidates_at(pos, scratch)
        for cand != 0 {
            let d: u32 = Bits.trailingZeros32(cand)
            let bit: u32 = 1 << (d & 31)
            cand = cand ^ bit
            grid[pos] = d as u8
            SudokuSolver.place_bit(pos, bit: bit as u16, &scratch)
            if SudokuSolver.solve_dfs(&grid, &scratch) {
                return true
            }
            SudokuSolver.remove_bit(pos, bit: bit as u16, &scratch)
            grid[pos] = 0
        }
        false
    }

    /// Fills `grid` with a uniformly sampled valid completed 9×9 Sudoku solution.
    pub static fun fill_random(grid: inout Span<u8>, scratch: inout Span<u16>, rng_state: inout Span<u64>) -> bool
    spec {
        effects div
        requires grid.count >= 81 && scratch.count >= 27 && rng_state.count >= 1
    } {
        let pos: usize = SudokuSolver.pick_mrv(grid, scratch)
        if pos == 81 {
            return true
        }
        if pos == 82 {
            return false
        }
        let cand: u32 = SudokuSolver.candidates_at(pos, scratch)
        var rng = SudokuRng(rng_state[0])
        let start: usize = rng.next_bounded(9)
        let stride_pick: usize = rng.next_bounded(6)
        rng_state[0] = rng.state
        let stride: usize = switch stride_pick {
            case 0 { 1 }
            case 1 { 2 }
            case 2 { 4 }
            case 3 { 5 }
            case 4 { 7 }
            default { 8 }
        }
        for step in 0..9 {
            let d: u32 = (((start +% (step *% stride)) % 9) +% 1) as u32
            let bit: u32 = 1 << (d & 31)
            if (cand & bit) != 0 {
                grid[pos] = d as u8
                SudokuSolver.place_bit(pos, bit: bit as u16, &scratch)
                if SudokuSolver.fill_random(&grid, &scratch, &rng_state) {
                    return true
                }
                SudokuSolver.remove_bit(pos, bit: bit as u16, &scratch)
                grid[pos] = 0
            }
        }
        false
    }

    /// Counts solutions to `grid` up to `limit` using Tdoku-style unit propagation + MRV branching.
    pub static fun count_solutions(
        grid: inout Span<u8>,
        limit: u32,
        scratch: inout Span<u16>,
        trail: inout Span<u8>,
    ) -> u32
    spec {
        effects div
        requires grid.count >= 81 && scratch.count >= 222 && trail.count >= 81
    } {
        if !SudokuSolver.init_masks(grid, &scratch) {
            return 0
        }
        scratch[220] = 0
        SudokuSolver.count_prop_dfs(&grid, &scratch, &trail, t_start: 0, limit: limit, found: 0)
    }

    /// Solves `grid` in-place via MRV backtracking (`1` = solved, `0` = unsatisfiable).
    pub static fun solve(grid: inout Span<u8>, scratch: inout Span<u16>) -> u32
    spec {
        effects div
        requires grid.count >= 81 && scratch.count >= 27
    } {
        if !SudokuSolver.init_masks(grid, &scratch) {
            return 0
        }
        SudokuSolver.solve_dfs(&grid, &scratch) ? 1 : 0
    }

    /// Full 6-tier difficulty grade: `(tier << 16) | score`.
    /// On stall (`tier == 6`), measures exact propagation-guided T&E guesses (`scratch[220]`).
    pub static fun grade_full(
        _ puzzle: Span<u8>,
        work_grid: inout Span<u8>,
        trail: inout Span<u8>,
        scratch: inout Span<u16>,
    ) -> u32
    spec {
        effects div
        requires puzzle.count >= 81 && work_grid.count >= 81 && trail.count >= 81 && scratch.count >= 222
    } {
        var cands = Span<u16>(stack: 81)
        let base: u32 = SudokuGrader__grade_logic(puzzle, &work_grid, &cands)
        let tier: u32 = base >> 16
        let score: u32 = base & 0xFFFF
        if tier < 6 {
            return base
        }
        let _ = SudokuSolver.count_solutions(&work_grid, limit: 2, &scratch, &trail)
        let guesses: u32 = scratch[220] as u32
        let extra: u32 = guesses > 1500 ? 45000 : (guesses *% 30)
        let total: u32 = score +% extra
        (6 << 16) | (total > 65000 ? 65000 : total)
    }
}

/// WASM export: counts solutions up to `limit` (pass `limit: 2` for uniqueness proof).
pub fun sudoku_count_solutions(
    grid: inout Span<u8>,
    limit: u32,
    scratch: inout Span<u16>,
    trail: inout Span<u8>,
) -> u32
spec {
    effects div
    requires grid.count >= 81 && scratch.count >= 222 && trail.count >= 81
} {
    SudokuSolver.count_solutions(&grid, limit: limit, &scratch, &trail)
}

/// WASM export: solves `grid` in-place (`1` = solved, `0` = unsolvable).
pub fun sudoku_solve(grid: inout Span<u8>, scratch: inout Span<u16>) -> u32
spec {
    effects div
    requires grid.count >= 81 && scratch.count >= 27
} {
    SudokuSolver.solve(&grid, &scratch)
}

/// WASM export: grades `puzzle` across Tiers 1..6 and returns `(tier << 16) | score`.
pub fun sudoku_grade(
    _ puzzle: Span<u8>,
    work_grid: inout Span<u8>,
    trail: inout Span<u8>,
    scratch: inout Span<u16>,
) -> u32
spec {
    effects div
    requires puzzle.count >= 81 && work_grid.count >= 81 && trail.count >= 81 && scratch.count >= 222
} {
    SudokuSolver.grade_full(puzzle, &work_grid, &trail, &scratch)
}
