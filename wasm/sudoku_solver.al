draft mod aemi.sudoku.solver

native fun SplitMix64__step(_ state: u64) -> u64
native fun SplitMix64__mix(_ state: u64) -> u64
native fun SudokuBoard__box_index(row: usize, col: usize) -> usize
native fun SudokuBoard__digit_bit(_ digit: u8) -> u16
native fun SudokuBoard__popcount9(_ mask: u16) -> u32
native "al" fun SudokuGrader__grade_logic(_ puzzle: Span<u8>, mut work_grid: Span<u8>, mut cands: Span<u16>) -> u32

/// Unbiased Lemire (2019) multiply-high sampler backed by SplitMix64.
struct SudokuRng {
    var state: u64

    fun next_bounded(mut self, _ limit: u64) -> usize
    spec { effects div } {
        var m: u64 = 0
        for true {
            self.state = SplitMix64__step(self.state)
            let r: u64 = SplitMix64__mix(self.state) & 0xFFFFFFFF
            m = r *% limit
            let lo: u64 = m & 0xFFFFFFFF
            if lo >= limit || lo >= ((0x100000000 -% limit) % limit) { break }
        }
        (m >> 32) as usize
    }
}

/// Tdoku/FSSS2-style unit-propagating (Naked + Hidden Singles) bitmask Sudoku solver & uniqueness prover.
pub struct SudokuSolver {
    fun init_masks(_ grid: Span<u8>, mut scratch: Span<u16>) -> bool {
        for i in 0..27 { scratch[i] = 0 }
        for pos in 0..81 {
            let v: u8 = grid[pos]
            if v > 9 { return false }
            if v != 0 {
                let r: usize = pos / 9; let c: usize = pos % 9
                let b: usize = SudokuBoard__box_index(row: r, col: c)
                let bit: u16 = SudokuBoard__digit_bit(v)
                if ((scratch[r] | scratch[9 + c] | scratch[18 + b]) & bit) != 0 { return false }
                scratch[r] = scratch[r] | bit
                scratch[9 + c] = scratch[9 + c] | bit
                scratch[18 + b] = scratch[18 + b] | bit
            }
        }
        true
    }

    fun candidates_at(_ pos: usize, _ scratch: Span<u16>) -> u16 {
        let r: usize = pos / 9; let c: usize = pos % 9
        let b: usize = SudokuBoard__box_index(row: r, col: c)
        0x03FE & ~(scratch[r] | scratch[9 + c] | scratch[18 + b])
    }

    fun place_bit(_ pos: usize, bit: u16, mut scratch: Span<u16>) {
        let r: usize = pos / 9; let c: usize = pos % 9
        let b: usize = SudokuBoard__box_index(row: r, col: c)
        scratch[r] = scratch[r] | bit; scratch[9 + c] = scratch[9 + c] | bit; scratch[18 + b] = scratch[18 + b] | bit
    }

    fun remove_bit(_ pos: usize, bit: u16, mut scratch: Span<u16>) {
        let r: usize = pos / 9; let c: usize = pos % 9
        let b: usize = SudokuBoard__box_index(row: r, col: c)
        let inv: u16 = ~bit
        scratch[r] = scratch[r] & inv; scratch[9 + c] = scratch[9 + c] & inv; scratch[18 + b] = scratch[18 + b] & inv
    }

    fun first_digit(_ mask: u16) -> u8 {
        for d in 1..10 { if (mask & SudokuBoard__digit_bit(d as u8)) != 0 { return d as u8 } }
        0
    }

    fun pick_mrv(_ grid: Span<u8>, _ scratch: Span<u16>) -> usize {
        var best_pos: usize = 81; var best_cnt: u32 = 10
        for pos in 0..81 {
            if grid[pos] == 0 {
                let cand: u16 = SudokuSolver.candidates_at(pos, scratch)
                if cand == 0 { return 82 }
                let cnt: u32 = SudokuBoard__popcount9(cand)
                if cnt < best_cnt { best_cnt = cnt; best_pos = pos; if cnt == 1 { return pos } }
            }
        }
        best_pos
    }

    fun find_hidden_single(_ grid: Span<u8>, mut scratch: Span<u16>) -> usize {
        for kind in 0..3 {
            for unit in 0..9 {
                let missing: u16 = 0x03FE & ~scratch[(kind * 9) + unit]
                if missing == 0 { continue }
                for d in 1..10 {
                    let bit: u16 = SudokuBoard__digit_bit(d as u8)
                    if (missing & bit) == 0 { continue }
                    var cnt: u32 = 0; var last: usize = 81
                    for idx in 0..9 {
                        let p: usize = switch kind {
                            case 0 { unit * 9 + idx }
                            case 1 { idx * 9 + unit }
                            default { ((unit / 3) * 3 + (idx / 3)) * 9 + ((unit % 3) * 3 + (idx % 3)) }
                        }
                        if grid[p] == 0 && (SudokuSolver.candidates_at(p, scratch) & bit) != 0 {
                            cnt += 1; last = p; if cnt > 1 { break }
                        }
                    }
                    if cnt == 0 { return 82 }
                    if cnt == 1 { scratch[221] = d as u16; return last }
                }
            }
        }
        81
    }

    fun undo_trail(mut grid: Span<u8>, mut scratch: Span<u16>, _ trail: Span<u8>, from: usize, to: usize) {
        var i: usize = to
        for i > from {
            i -= 1
            let p: usize = trail[i] as usize
            let d: u8 = grid[p]
            grid[p] = 0
            SudokuSolver.remove_bit(p, bit: SudokuBoard__digit_bit(d), mut scratch)
        }
    }

    /// Propagates all naked & hidden singles before branching on MRV cell (Tdoku/FSSS2 principle).
    fun count_prop_dfs(
        mut grid: Span<u8>,
        mut scratch: Span<u16>,
        mut trail: Span<u8>,
        t_start: usize,
        limit: u32,
        found: u32,
    ) -> u32 {
        var t_len: usize = t_start
        var branch_pos: usize = 81
        for true {
            let p: usize = SudokuSolver.pick_mrv(grid, scratch)
            if p == 82 { SudokuSolver.undo_trail(mut grid, mut scratch, trail, from: t_start, to: t_len); return found }
            if p == 81 { SudokuSolver.undo_trail(mut grid, mut scratch, trail, from: t_start, to: t_len); return found +% 1 }
            let cand: u16 = SudokuSolver.candidates_at(p, scratch)
            if SudokuBoard__popcount9(cand) == 1 {
                let d: u8 = SudokuSolver.first_digit(cand)
                grid[p] = d; SudokuSolver.place_bit(p, bit: SudokuBoard__digit_bit(d), mut scratch)
                trail[t_len] = p as u8; t_len += 1; continue
            }
            let hp: usize = SudokuSolver.find_hidden_single(grid, mut scratch)
            if hp == 82 { SudokuSolver.undo_trail(mut grid, mut scratch, trail, from: t_start, to: t_len); return found }
            if hp < 81 {
                let hd: u8 = scratch[221] as u8
                grid[hp] = hd; SudokuSolver.place_bit(hp, bit: SudokuBoard__digit_bit(hd), mut scratch)
                trail[t_len] = hp as u8; t_len += 1; continue
            }
            branch_pos = p; break
        }
        if scratch[220] < 60000 { scratch[220] = scratch[220] +% 1 }
        let cand: u16 = SudokuSolver.candidates_at(branch_pos, scratch)
        var acc: u32 = found
        for d in 1..10 {
            let bit: u16 = SudokuBoard__digit_bit(d as u8)
            if (cand & bit) != 0 {
                grid[branch_pos] = d as u8; SudokuSolver.place_bit(branch_pos, bit: bit, mut scratch)
                acc = SudokuSolver.count_prop_dfs(mut grid, mut scratch, mut trail, t_start: t_len, limit: limit, found: acc)
                SudokuSolver.remove_bit(branch_pos, bit: bit, mut scratch); grid[branch_pos] = 0
                if acc >= limit { break }
            }
        }
        SudokuSolver.undo_trail(mut grid, mut scratch, trail, from: t_start, to: t_len)
        acc
    }

    fun solve_dfs(mut grid: Span<u8>, mut scratch: Span<u16>) -> bool {
        let pos: usize = SudokuSolver.pick_mrv(grid, scratch)
        if pos == 81 { return true }
        if pos == 82 { return false }
        let cand: u16 = SudokuSolver.candidates_at(pos, scratch)
        for d in 1..10 {
            let bit: u16 = SudokuBoard__digit_bit(d as u8)
            if (cand & bit) != 0 {
                grid[pos] = d as u8; SudokuSolver.place_bit(pos, bit: bit, mut scratch)
                if SudokuSolver.solve_dfs(mut grid, mut scratch) { return true }
                SudokuSolver.remove_bit(pos, bit: bit, mut scratch); grid[pos] = 0
            }
        }
        false
    }

    pub fun fill_random(mut grid: Span<u8>, mut scratch: Span<u16>, mut rng_state: Span<u64>) -> bool
    spec { effects div } {
        let pos: usize = SudokuSolver.pick_mrv(grid, scratch)
        if pos == 81 { return true }
        if pos == 82 { return false }
        let cand: u16 = SudokuSolver.candidates_at(pos, scratch)
        var rng = SudokuRng(state: rng_state[0])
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
            let d: u8 = (((start + step * stride) % 9) + 1) as u8
            let bit: u16 = SudokuBoard__digit_bit(d)
            if (cand & bit) != 0 {
                grid[pos] = d; SudokuSolver.place_bit(pos, bit: bit, mut scratch)
                if SudokuSolver.fill_random(mut grid, mut scratch, mut rng_state) { return true }
                SudokuSolver.remove_bit(pos, bit: bit, mut scratch); grid[pos] = 0
            }
        }
        false
    }

    pub fun count_solutions(mut grid: Span<u8>, limit: u32, mut scratch: Span<u16>, mut trail: Span<u8>) -> u32 {
        if !SudokuSolver.init_masks(grid, mut scratch) { return 0 }
        scratch[220] = 0
        SudokuSolver.count_prop_dfs(mut grid, mut scratch, mut trail, t_start: 0, limit: limit, found: 0)
    }

    pub fun solve(mut grid: Span<u8>, mut scratch: Span<u16>) -> u32 {
        if !SudokuSolver.init_masks(grid, mut scratch) { return 0 }
        SudokuSolver.solve_dfs(mut grid, mut scratch) ? 1 : 0
    }

    /// Full 6-tier difficulty grade: `(tier << 16) | score`.
    /// On stall (`tier == 6`), measures exact propagation-guided T&E guesses (`scratch[220]`).
    pub fun grade_full(_ puzzle: Span<u8>, mut work_grid: Span<u8>, mut trail: Span<u8>, mut scratch: Span<u16>) -> u32 {
        let base: u32 = SudokuGrader__grade_logic(puzzle, mut work_grid, mut scratch[128..209])
        let tier: u32 = base >> 16
        let score: u32 = base & 0xFFFF
        if tier < 6 { return base }
        let _ = SudokuSolver.count_solutions(mut work_grid, limit: 2, mut scratch, mut trail)
        let guesses: u32 = scratch[220] as u32
        let extra: u32 = guesses > 1500 ? 45000 : (guesses * 30)
        let total: u32 = score + extra
        (6 << 16) | (total > 65000 ? 65000 : total)
    }
}

pub fun sudoku_count_solutions(mut grid: Span<u8>, limit: u32, mut scratch: Span<u16>, mut trail: Span<u8>) -> u32 {
    SudokuSolver.count_solutions(mut grid, limit: limit, mut scratch, mut trail)
}

pub fun sudoku_solve(mut grid: Span<u8>, mut scratch: Span<u16>) -> u32 {
    SudokuSolver.solve(mut grid, mut scratch)
}

pub fun sudoku_grade(_ puzzle: Span<u8>, mut work_grid: Span<u8>, mut trail: Span<u8>, mut scratch: Span<u16>) -> u32 {
    SudokuSolver.grade_full(puzzle, mut work_grid, mut trail, mut scratch)
}
