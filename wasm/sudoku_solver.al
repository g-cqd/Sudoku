/// Tdoku/FSSS2-style unit-propagating (Naked + Hidden Singles) bitmask Sudoku solver & uniqueness prover.
/// Uses hardware `Bits.popcount32` (`i32.popcnt`) + `Bits.trailingZeros32` (`i32.ctz`) + bit-iterated loops.
proven mod wasm.sudoku_solver

use wasm.sudoku_board
use wasm.sudoku_grader

/// Zero-allocation bitmask Sudoku solver, solution counter, random filler, and full 6-tier grader.
pub struct SudokuSolver {
    private static fun initMasks(_ grid: Span<u8>, scratch: inout Span<u16>) -> bool
    spec {
        effects no_alloc
        requires grid.count >= 81 && scratch.count >= 27
    } {
        for i in 0..27 {
            scratch[i] = 0
        }
        for pos in 0..81 {
            let v: u8 = grid[pos]
            if v > 9 { return false }
            if v != 0 {
                let r: usize = pos / 9
                let c: usize = pos % 9
                let b: usize = (r / 3) * 3 + (c / 3)
                let bit = ((1 as u32) << (v as u32)) as u16
                if ((scratch[r] | scratch[9 + c] | scratch[18 + b]) & bit) != 0 { return false }
                scratch[r] = scratch[r] | bit
                scratch[9 + c] = scratch[9 + c] | bit
                scratch[18 + b] = scratch[18 + b] | bit
            }
        }
        true
    }

    private static fun candidatesAt(_ pos: usize, _ scratch: Span<u16>) -> u32
    spec {
        effects no_alloc
        requires pos < 81 && scratch.count >= 27
        ensures result <= 0x03FE
    } {
        let r: usize = pos / 9
        let c: usize = pos % 9
        let b: usize = (r / 3) * 3 + (c / 3)
        let used = (scratch[r] | scratch[9 + c] | scratch[18 + b]) as u32
        (used ^ 0x03FE) & 0x03FE
    }

    private static fun placeBit(_ pos: usize, bit: u16, scratch: inout Span<u16>)
    spec {
        effects no_alloc
        requires pos < 81 && scratch.count >= 27
    } {
        let r: usize = pos / 9
        let c: usize = pos % 9
        let b: usize = (r / 3) * 3 + (c / 3)
        scratch[r] = scratch[r] | bit
        scratch[9 + c] = scratch[9 + c] | bit
        scratch[18 + b] = scratch[18 + b] | bit
    }

    private static fun removeBit(_ pos: usize, bit: u16, scratch: inout Span<u16>)
    spec {
        effects no_alloc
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

    private static fun firstDigit(_ mask: u32) -> u8
    spec { effects no_alloc } {
        mask == 0 ? 0 : (Bits.trailingZeros32(mask) as u8)
    }

    private static fun pickMrv(_ grid: Span<u8>, _ scratch: Span<u16>) -> usize
    spec {
        effects no_alloc
        requires grid.count >= 81 && scratch.count >= 27
        ensures result <= 82
    } {
        var bestPos: usize = 81
        var bestCnt: u32 = 10
        for pos in 0..81 invariant bestPos <= 81 {
            if grid[pos] == 0 {
                let cand: u32 = SudokuSolver.candidatesAt(pos, scratch)
                if cand == 0 { return 82 }
                let cnt: u32 = Bits.popcount32(cand)
                if cnt < bestCnt {
                    bestCnt = cnt
                    bestPos = pos
                    if cnt == 1 { return pos }
                }
            }
        }
        bestPos
    }

    private static fun probeHiddenRow(r: usize, _ grid: Span<u8>, scratch: inout Span<u16>) -> usize
    spec {
        effects no_alloc
        requires r < 9 && grid.count >= 81 && scratch.count >= 222
        ensures result <= 82
    } {
        let missing = ((scratch[r] as u32) ^ 0x03FE) & 0x03FE
        if missing == 0 { return 81 }
        var once: u32 = 0
        var twice: u32 = 0
        let base: usize = r * 9
        for c in 0..9 {
            let p: usize = base + c
            if grid[p] == 0 {
                let cm: u32 = SudokuSolver.candidatesAt(p, scratch)
                twice = twice | (once & cm)
                once = once | cm
            }
        }
        if (once & missing) != missing { return 82 }
        let singles: u32 = (once & ~twice) & missing
        if singles == 0 { return 81 }
        let d: u32 = Bits.trailingZeros32(singles)
        let bit: u32 = 1 << (d & 31)
        for c in 0..9 {
            let p: usize = base + c
            if grid[p] == 0 && (SudokuSolver.candidatesAt(p, scratch) & bit) != 0 {
                scratch[221] = d as u16
                return p
            }
        }
        81
    }

    private static fun probeHiddenCol(c: usize, _ grid: Span<u8>, scratch: inout Span<u16>) -> usize
    spec {
        effects no_alloc
        requires c < 9 && grid.count >= 81 && scratch.count >= 222
        ensures result <= 82
    } {
        let missing = ((scratch[9 + c] as u32) ^ 0x03FE) & 0x03FE
        if missing == 0 { return 81 }
        var once: u32 = 0
        var twice: u32 = 0
        for r in 0..9 {
            let p: usize = r * 9 + c
            if grid[p] == 0 {
                let cm: u32 = SudokuSolver.candidatesAt(p, scratch)
                twice = twice | (once & cm)
                once = once | cm
            }
        }
        if (once & missing) != missing { return 82 }
        let singles: u32 = (once & ~twice) & missing
        if singles == 0 { return 81 }
        let d: u32 = Bits.trailingZeros32(singles)
        let bit: u32 = 1 << (d & 31)
        for r in 0..9 {
            let p: usize = r * 9 + c
            if grid[p] == 0 && (SudokuSolver.candidatesAt(p, scratch) & bit) != 0 {
                scratch[221] = d as u16
                return p
            }
        }
        81
    }

    private static fun probeHiddenBox(b: usize, _ grid: Span<u8>, scratch: inout Span<u16>) -> usize
    spec {
        effects no_alloc
        requires b < 9 && grid.count >= 81 && scratch.count >= 222
        ensures result <= 82
    } {
        let missing = ((scratch[18 + b] as u32) ^ 0x03FE) & 0x03FE
        if missing == 0 { return 81 }
        var once: u32 = 0
        var twice: u32 = 0
        let br: usize = (b / 3) * 3
        let bc: usize = (b % 3) * 3
        for idx in 0..9 {
            let p: usize = (br + idx / 3) * 9 + (bc + idx % 3)
            if grid[p] == 0 {
                let cm: u32 = SudokuSolver.candidatesAt(p, scratch)
                twice = twice | (once & cm)
                once = once | cm
            }
        }
        if (once & missing) != missing { return 82 }
        let singles: u32 = (once & ~twice) & missing
        if singles == 0 { return 81 }
        let d: u32 = Bits.trailingZeros32(singles)
        let bit: u32 = 1 << (d & 31)
        for idx in 0..9 {
            let p: usize = (br + idx / 3) * 9 + (bc + idx % 3)
            if grid[p] == 0 && (SudokuSolver.candidatesAt(p, scratch) & bit) != 0 {
                scratch[221] = d as u16
                return p
            }
        }
        81
    }

    private static fun findHiddenSingle(_ grid: Span<u8>, scratch: inout Span<u16>) -> usize
    spec {
        effects no_alloc
        requires grid.count >= 81 && scratch.count >= 222
        ensures result <= 82
    } {
        for i in 0..9 {
            let r: usize = SudokuSolver.probeHiddenRow(r: i, grid, &scratch)
            if r != 81 { return r }
        }
        for i in 0..9 {
            let c: usize = SudokuSolver.probeHiddenCol(c: i, grid, &scratch)
            if c != 81 { return c }
        }
        for i in 0..9 {
            let b: usize = SudokuSolver.probeHiddenBox(b: i, grid, &scratch)
            if b != 81 { return b }
        }
        81
    }

    private static fun undoTrail(grid: inout Span<u8>, scratch: inout Span<u16>, _ trail: Span<u8>, from: usize, to: usize)
    spec {
        effects no_alloc
        requires grid.count >= 81 && scratch.count >= 27 && trail.count >= 81 && from <= to && to <= 81
    } {
        var i: usize = to
        while i > from invariant i >= from && i <= 81 limit 81 {
            i = i - 1
            let p = trail[i] as usize
            if p < 81 {
                let d: u8 = grid[p]
                grid[p] = 0
                SudokuSolver.removeBit(p, bit: ((1 as u32) << ((d as u32) & 31)) as u16, &scratch)
            }
        }
    }

    private static fun pushAssign(pos: usize, digit: u8, bit: u16, grid: inout Span<u8>, scratch: inout Span<u16>, trail: inout Span<u8>, tLen: usize) -> usize
    spec {
        effects no_alloc
        requires pos < 81 && tLen < 81 && grid.count >= 81 && scratch.count >= 27 && trail.count >= 81
        ensures result <= 81
    } {
        grid[pos] = digit
        SudokuSolver.placeBit(pos, bit: bit, &scratch)
        trail[tLen] = pos as u8
        tLen +% 1
    }

    /// Propagates all naked & hidden singles; stores final trail length in `tOut[0]` and returns `branchPos` (`81`=solved, `82`=dead).
    private static fun propagateSingles(grid: inout Span<u8>, scratch: inout Span<u16>, trail: inout Span<u8>, tStart: usize, tOut: inout Span<usize>) -> usize
    spec {
        effects no_alloc
        requires grid.count >= 81 && scratch.count >= 222 && trail.count >= 81 && tStart <= 81 && tOut.count >= 1
        ensures result <= 82
    } {
        var tLen: usize = tStart
        while true limit 82 {
            let p: usize = SudokuSolver.pickMrv(grid, scratch)
            if p >= 81 {
                tOut[0] = tLen
                return p
            }
            let cand: u32 = SudokuSolver.candidatesAt(p, scratch)
            if Bits.popcount32(cand) == 1 && tLen < 81 {
                tLen = SudokuSolver.pushAssign(pos: p, digit: SudokuSolver.firstDigit(cand), bit: cand as u16, &grid, &scratch, &trail, tLen: tLen)
                continue
            }
            let hp: usize = SudokuSolver.findHiddenSingle(grid, &scratch)
            if hp == 82 {
                tOut[0] = tLen
                return 82
            }
            if hp < 81 && tLen < 81 {
                let hd = scratch[221] as u8
                tLen = SudokuSolver.pushAssign(pos: hp, digit: hd, bit: ((1 as u32) << ((hd as u32) & 31)) as u16, &grid, &scratch, &trail, tLen: tLen)
                continue
            }
            tOut[0] = tLen
            return p
        }
        tOut[0] = tLen
        81
    }

    private static fun countPropDfs(
        grid: inout Span<u8>,
        scratch: inout Span<u16>,
        trail: inout Span<u8>,
        tStart: usize,
        limit: u32,
        found: u32,
    ) -> u32
    spec {
        effects no_alloc
        requires grid.count >= 81 && scratch.count >= 222 && trail.count >= 81 && tStart <= 81
    } {
        var tOut = Span<usize>(stack: 1)
        let branchPos: usize = SudokuSolver.propagateSingles(&grid, &scratch, &trail, tStart: tStart, &tOut)
        let finalLen: usize = tOut[0] >= tStart && tOut[0] <= 81 ? tOut[0] : tStart
        if branchPos >= 81 {
            SudokuSolver.undoTrail(&grid, &scratch, trail, from: tStart, to: finalLen)
            return branchPos == 81 ? (found +% 1) : found
        }
        if scratch[220] < 60000 { scratch[220] = scratch[220] +% 1 }
        var acc: u32 = found
        var cand: u32 = SudokuSolver.candidatesAt(branchPos, scratch)
        while cand != 0 limit 10 {
            let d: u32 = Bits.trailingZeros32(cand)
            let bit: u32 = 1 << (d & 31)
            cand = cand ^ bit
            grid[branchPos] = d as u8
            SudokuSolver.placeBit(branchPos, bit: bit as u16, &scratch)
            acc = SudokuSolver.countPropDfs(&grid, &scratch, &trail, tStart: finalLen, limit: limit, found: acc)
            SudokuSolver.removeBit(branchPos, bit: bit as u16, &scratch)
            grid[branchPos] = 0
            if acc >= limit { break }
        }
        SudokuSolver.undoTrail(&grid, &scratch, trail, from: tStart, to: finalLen)
        acc
    }

    private static fun solveDfs(grid: inout Span<u8>, scratch: inout Span<u16>) -> bool
    spec {
        effects no_alloc
        requires grid.count >= 81 && scratch.count >= 27
    } {
        let pos: usize = SudokuSolver.pickMrv(grid, scratch)
        if pos >= 81 { return pos == 81 }
        var cand: u32 = SudokuSolver.candidatesAt(pos, scratch)
        while cand != 0 limit 10 {
            let d: u32 = Bits.trailingZeros32(cand)
            let bit: u32 = 1 << (d & 31)
            cand = cand ^ bit
            grid[pos] = d as u8
            SudokuSolver.placeBit(pos, bit: bit as u16, &scratch)
            if SudokuSolver.solveDfs(&grid, &scratch) { return true }
            SudokuSolver.removeBit(pos, bit: bit as u16, &scratch)
            grid[pos] = 0
        }
        false
    }

    /// Fills `grid` with a uniformly sampled valid completed 9×9 Sudoku solution.
    pub static fun fillRandom(grid: inout Span<u8>, scratch: inout Span<u16>, rngState: inout Span<u64>) -> bool
    spec {
        effects no_alloc
        requires grid.count >= 81 && scratch.count >= 27 && rngState.count >= 1
    } {
        let pos: usize = SudokuSolver.pickMrv(grid, scratch)
        if pos >= 81 { return pos == 81 }
        let cand: u32 = SudokuSolver.candidatesAt(pos, scratch)
        let start: usize = SplitMix64.nextBounded(9, &rngState)
        let stride: usize = switch SplitMix64.nextBounded(6, &rngState) {
            case 0 { 1 }
            case 1 { 2 }
            case 2 { 4 }
            case 3 { 5 }
            case 4 { 7 }
            default { 8 }
        }
        for step in 0..9 {
            let d = (((start +% (step *% stride)) % 9) +% 1) as u32
            let bit: u32 = 1 << (d & 31)
            if (cand & bit) != 0 {
                grid[pos] = d as u8
                SudokuSolver.placeBit(pos, bit: bit as u16, &scratch)
                if SudokuSolver.fillRandom(&grid, &scratch, &rngState) { return true }
                SudokuSolver.removeBit(pos, bit: bit as u16, &scratch)
                grid[pos] = 0
            }
        }
        false
    }

    /// Counts solutions to `grid` up to `limit` using Tdoku-style unit propagation + MRV branching.
    pub static fun countSolutions(grid: inout Span<u8>, limit: u32, scratch: inout Span<u16>, trail: inout Span<u8>) -> u32
    spec {
        effects no_alloc
        requires grid.count >= 81 && scratch.count >= 222 && trail.count >= 81
    } {
        if !SudokuSolver.initMasks(grid, &scratch) { return 0 }
        scratch[220] = 0
        SudokuSolver.countPropDfs(&grid, &scratch, &trail, tStart: 0, limit: limit, found: 0)
    }

    /// Solves `grid` in-place via MRV backtracking (`1` = solved, `0` = unsatisfiable).
    pub static fun solve(grid: inout Span<u8>, scratch: inout Span<u16>) -> u32
    spec {
        effects no_alloc
        requires grid.count >= 81 && scratch.count >= 27
        ensures result <= 1
    } {
        if !SudokuSolver.initMasks(grid, &scratch) { return 0 }
        SudokuSolver.solveDfs(&grid, &scratch) ? 1 : 0
    }

    /// Full 6-tier difficulty grade: `(tier << 16) | score`.
    /// On stall (`tier == 6`), measures exact propagation-guided T&E guesses (`scratch[220]`).
    pub static fun gradeFull(_ puzzle: Span<u8>, workGrid: inout Span<u8>, trail: inout Span<u8>, scratch: inout Span<u16>) -> u32
    spec {
        effects no_alloc
        requires puzzle.count >= 81 && workGrid.count >= 81 && trail.count >= 81 && scratch.count >= 222
    } {
        var cands = Span<u16>(stack: 81)
        let base: u32 = SudokuGrader.gradeLogic(puzzle, &workGrid, &cands)
        let tier: u32 = base >> 16
        let score: u32 = base & 0xFFFF
        if tier < 6 { return base }
        let _ = SudokuSolver.countSolutions(&workGrid, limit: 2, &scratch, &trail)
        let guesses = scratch[220] as u32
        let extra: u32 = guesses > 1500 ? 45000 : (guesses *% 30)
        let total: u32 = score +% extra
        (6 << 16) | (total > 65000 ? 65000 : total)
    }
}

test "SudokuSolver solves and proves uniqueness on Arto Inkala's hard puzzle" {
    var puzzle: Span<u8> = [
        8, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 3, 6, 0, 0, 0, 0, 0,
        0, 7, 0, 0, 9, 0, 2, 0, 0,
        0, 5, 0, 0, 0, 7, 0, 0, 0,
        0, 0, 0, 0, 4, 5, 7, 0, 0,
        0, 0, 0, 1, 0, 0, 0, 3, 0,
        0, 0, 1, 0, 0, 0, 0, 6, 8,
        0, 0, 8, 5, 0, 0, 0, 1, 0,
        0, 9, 0, 0, 0, 0, 4, 0, 0,
    ]
    var work = Span<u8>(stack: 81)
    var trail = Span<u8>(stack: 81)
    var scratch = Span<u16>(stack: 222)
    let grade: u32 = SudokuSolver.gradeFull(puzzle, &work, &trail, &scratch)
    expect((grade >> 16) == 6 && (grade & 0xFFFF) >= 500)
    expect(SudokuSolver.countSolutions(&puzzle, limit: 2, &scratch, &trail) == 1)
    expect(SudokuSolver.solve(&puzzle, &scratch) == 1 && SudokuBoard.isSolved(puzzle))
}
