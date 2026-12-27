/// SOTA 1..10 Difficulty-Calibrated Unique-Solution Sudoku Generator with
/// Minimal-Space Vicinity Search (Stochastic Hill-Climbing for Levels 9–10).
proven mod wasm.sudoku_gen

use wasm.sudoku_board
use wasm.sudoku_grader
use wasm.sudoku_solver

/// Zero-allocation calibrated Sudoku generator (`levels 1..10`, guaranteed unique solution).
pub struct SudokuGenerator {
    private static fun shuffleOrder(scratch: inout Span<u16>, rngState: inout Span<u64>)
    spec {
        effects no_alloc, no_recursion
        requires scratch.count >= 117 && rngState.count >= 1
    } {
        for i in 0..81 {
            scratch[36 + i] = i as u16
        }
        var rem: usize = 80
        while rem > 0 invariant rem <= 80 limit 80 {
            let j: usize = SplitMix64.nextBounded((rem +% 1) as u64, &rngState)
            if j <= 80 {
                let tmp: u16 = scratch[36 + rem]
                scratch[36 + rem] = scratch[36 + j]
                scratch[36 + j] = tmp
            }
            rem = rem -% 1
        }
    }

    private static fun countClues(_ grid: Span<u8>) -> u32
    spec {
        effects no_alloc, no_recursion
        requires grid.count >= 81
        ensures result <= 81
    } {
        var c: u32 = 0
        for i in 0..81 {
            if grid[i] != 0 { c = c +% 1 }
        }
        c <= 81 ? c : 81
    }

    private static fun tryRemoveCell(
        pos: usize,
        nakedOnly: bool,
        candPuzzle: inout Span<u8>,
        workGrid: inout Span<u8>,
        cands: inout Span<u16>,
        trail: inout Span<u8>,
        scratch: inout Span<u16>,
    ) -> bool
    spec {
        effects no_alloc
        requires pos < 81 && candPuzzle.count >= 81 && workGrid.count >= 81 && cands.count >= 81 && trail.count >= 81 && scratch.count >= 222
    } {
        let backup: u8 = candPuzzle[pos]
        if backup == 0 { return false }
        candPuzzle[pos] = 0
        if SudokuSolver.countSolutions(&candPuzzle, limit: 2, &scratch, &trail) != 1 {
            candPuzzle[pos] = backup
            return false
        }
        if nakedOnly && (SudokuGrader.gradeLogic(candPuzzle, &workGrid, &cands) >> 16) != 1 {
            candPuzzle[pos] = backup
            return false
        }
        true
    }

    /// Digs clues from `candPuzzle` down to `targetClues` while proving strict uniqueness (`sols == 1`).
    private static fun digExisting(
        targetClues: u32,
        nakedOnly: bool,
        candPuzzle: inout Span<u8>,
        workGrid: inout Span<u8>,
        trail: inout Span<u8>,
        scratch: inout Span<u16>,
        rngState: inout Span<u64>,
    ) -> u32
    spec {
        effects no_alloc
        requires candPuzzle.count >= 81 && workGrid.count >= 81 && trail.count >= 81 && scratch.count >= 222 && rngState.count >= 1
    } {
        SudokuGenerator.shuffleOrder(&scratch, &rngState)
        var cands = Span<u16>(stack: 81)
        var clues: u32 = SudokuGenerator.countClues(candPuzzle)
        for k in 0..81 {
            if clues <= targetClues { break }
            let pos = scratch[36 + k] as usize
            if pos < 81 && SudokuGenerator.tryRemoveCell(pos: pos, nakedOnly: nakedOnly, &candPuzzle, &workGrid, &cands, &trail, &scratch) {
                clues = clues -% 1
            }
        }
        clues
    }

    private static fun digFresh(
        targetClues: u32,
        nakedOnly: bool,
        candPuzzle: inout Span<u8>,
        solGrid: inout Span<u8>,
        workGrid: inout Span<u8>,
        trail: inout Span<u8>,
        scratch: inout Span<u16>,
        rngState: inout Span<u64>,
    ) -> u32
    spec {
        effects no_alloc
        requires candPuzzle.count >= 81 && solGrid.count >= 81 && workGrid.count >= 81 && trail.count >= 81 && scratch.count >= 222 && rngState.count >= 1
    } {
        for i in 0..81 { solGrid[i] = 0 }
        for i in 0..27 { scratch[i] = 0 }
        let _ = SudokuSolver.fillRandom(&solGrid, &scratch, &rngState)
        for i in 0..81 { candPuzzle[i] = solGrid[i] }
        SudokuGenerator.digExisting(targetClues: targetClues, nakedOnly: nakedOnly, &candPuzzle, &workGrid, &trail, &scratch, &rngState)
    }

    /// SOTA Vicinity Search / Hill-Climbing in minimal-Sudoku space.
    private static fun hillClimbMinimal(
        steps: usize,
        candPuzzle: inout Span<u8>,
        _ solGrid: Span<u8>,
        workGrid: inout Span<u8>,
        trail: inout Span<u8>,
        scratch: inout Span<u16>,
        rngState: inout Span<u64>,
        curGrade: u32,
    ) -> u32
    spec {
        effects no_alloc
        requires candPuzzle.count >= 81 && solGrid.count >= 81 && workGrid.count >= 81 && trail.count >= 81 && scratch.count >= 222 && rngState.count >= 1
    } {
        var bestG: u32 = curGrade
        var bestGrid = Span<u8>(stack: 81)
        for i in 0..81 { bestGrid[i] = candPuzzle[i] }
        for _ in 0..steps {
            for i in 0..81 { candPuzzle[i] = bestGrid[i] }
            for _ in 0..2 {
                let p: usize = SplitMix64.nextBounded(81, &rngState)
                if p < 81 { candPuzzle[p] = solGrid[p] }
            }
            let _ = SudokuGenerator.digExisting(targetClues: 17, nakedOnly: false, &candPuzzle, &workGrid, &trail, &scratch, &rngState)
            let g: u32 = SudokuSolver.gradeFull(candPuzzle, &workGrid, &trail, &scratch)
            if g > bestG {
                bestG = g
                for i in 0..81 { bestGrid[i] = candPuzzle[i] }
            }
        }
        for i in 0..81 { candPuzzle[i] = bestGrid[i] }
        bestG
    }

    private static fun targetCluesFor(_ level: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result >= 17 && result <= 48
    } {
        switch level {
            case 1 { 48 }
            case 2 { 43 }
            case 3 { 38 }
            case 4 { 34 }
            case 5 { 31 }
            case 6 { 29 }
            case 7 { 27 }
            case 8 { 24 }
            default { 17 }
        }
    }

    private static fun targetScoreFor(_ level: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result >= 33 && result <= 5000
    } {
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

    private static fun minTierFor(_ level: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result >= 1 && result <= 6
    } {
        switch level {
            case 1 { 1 }
            case 2..=4 { 2 }
            case 5..=6 { 3 }
            case 7 { 4 }
            case 8 { 5 }
            default { 6 }
        }
    }

    private static fun maxTierFor(_ level: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result >= 1 && result <= 6
    } {
        switch level {
            case 1 { 1 }
            case 2..=4 { 2 }
            case 5 { 3 }
            case 6 { 4 }
            case 7 { 5 }
            default { 6 }
        }
    }

    private static fun attemptsFor(_ level: u32) -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result >= 1 && result <= 14
    } {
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

    private static fun climbStepsFor(_ level: u32) -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result <= 10
    } {
        switch level {
            case 9 { 6 }
            case 10 { 10 }
            default { 0 }
        }
    }

    private static fun matchLoss(level: u32, grade: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        let tier: u32 = grade >> 16
        let score: u32 = grade & 0xFFFF
        if level == 10 {
            let bonus: u32 = tier == 6 ? 20000 : (tier *% 800)
            let val: u32 = bonus +% score
            return val >= 100000 ? 0 : (100000 - val)
        }
        let wantMin: u32 = SudokuGenerator.minTierFor(level)
        let wantMax: u32 = SudokuGenerator.maxTierFor(level)
        let wantS: u32 = SudokuGenerator.targetScoreFor(level)
        var penalty: u32 = 0
        if tier < wantMin { penalty = penalty +% (wantMin - tier) *% 450 }
        if tier > wantMax { penalty = penalty +% (tier - wantMax) *% 700 }
        let ds: u32 = score >= wantS ? (score - wantS) : (wantS - score)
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
        rngState: inout Span<u64>,
    ) -> u32
    spec {
        effects no_alloc
        requires puzzle.count >= 81 && solution.count >= 81 && scratch.count >= 222 && rngState.count >= 1
    } {
        let _keepWork: usize = work.count
        let lv: u32 = level < 1 ? 1 : (level > 10 ? 10 : level)
        let targetClues: u32 = SudokuGenerator.targetCluesFor(lv)
        let nakedOnly: bool = lv == 1
        let maxTries: usize = SudokuGenerator.attemptsFor(lv)
        let climb: usize = SudokuGenerator.climbStepsFor(lv)
        rngState[0] = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed

        var candPuzzle = Span<u8>(stack: 81)
        var solGrid = Span<u8>(stack: 81)
        var workGrid = Span<u8>(stack: 81)
        var trail = Span<u8>(stack: 81)
        var bestLoss: u32 = 0x7FFF_FFFF
        var bestGrade: u32 = 0
        var bestClues: u32 = 81

        for _ in 0..maxTries {
            let _ = SudokuGenerator.digFresh(targetClues: targetClues, nakedOnly: nakedOnly, &candPuzzle, &solGrid, &workGrid, &trail, &scratch, &rngState)
            var grade: u32 = SudokuSolver.gradeFull(candPuzzle, &workGrid, &trail, &scratch)
            if climb > 0 {
                grade = SudokuGenerator.hillClimbMinimal(steps: climb, &candPuzzle, solGrid, &workGrid, &trail, &scratch, &rngState, curGrade: grade)
            }
            let loss: u32 = SudokuGenerator.matchLoss(level: lv, grade: grade)
            if loss < bestLoss {
                bestLoss = loss
                bestGrade = grade
                bestClues = SudokuGenerator.countClues(candPuzzle)
                for i in 0..81 {
                    puzzle[i] = candPuzzle[i]
                    solution[i] = solGrid[i]
                }
                if lv < 10 && loss <= 25 { break }
            }
        }
        (bestClues << 24) | bestGrade
    }
}

test "SudokuGenerator generates verified unique-solution puzzles across Easy, Medium & Hard" {
    var puzzle = Span<u8>(stack: 81)
    var solution = Span<u8>(stack: 81)
    var work = Span<u8>(stack: 81)
    var trail = Span<u8>(stack: 81)
    var scratch = Span<u16>(stack: 222)
    var rng = Span<u64>(stack: 1)

    let levels: Span<u32> = [1, 5, 8]
    for lv in levels {
        let meta: u32 = SudokuGenerator.generate(level: lv, seed: 2026 +% (lv as u64), &puzzle, &solution, &work, &scratch, &rng)
        expect((meta >> 24) >= 17 && (meta >> 24) <= 48 && SudokuBoard.isSolved(solution))
        for i in 0..81 { work[i] = puzzle[i] }
        expect(SudokuSolver.countSolutions(&work, limit: 2, &scratch, &trail) == 1)
        for i in 0..81 { work[i] = puzzle[i] }
        expect(SudokuSolver.solve(&work, &scratch) == 1 && SudokuBoard.isSolved(work))
    }
}
