/// SOTA 6-Tier Human-Technique Sudoku Grader (Pelánek 2014 / HoDoKu / Sudoku Explainer).
///   Tier 1: Naked Singles | Tier 2: Hidden Singles | Tier 3: Pointing & Claiming
///   Tier 4: Naked & Hidden Pairs | Tier 5: X-Wing & XY-Wing | Tier 6: Bifurcation (T&E)
proven mod wasm.sudoku_grader

use wasm.sudoku_board
use wasm.sudoku_grader_advanced

/// Formally verified, zero-allocation 6-tier human-technique Sudoku grader.
pub struct SudokuGrader {
    private static fun firstDigit(_ mask: u16) -> u8
    spec {
        effects no_alloc, no_recursion
        ensures result <= 32
    } {
        mask == 0 ? 0 : (Bits.trailingZeros32(mask as u32) as u8)
    }

    private static fun prunePeer(_ p: usize, inv: u16, _ grid: Span<u8>, cands: inout Span<u16>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires p < 81 && grid.count >= 81 && cands.count >= 81
    } {
        if grid[p] != 0 {
            return true
        }
        cands[p] = cands[p] & inv
        cands[p] != 0
    }

    private static fun placeAndPrune(pos: usize, digit: u8, grid: inout Span<u8>, cands: inout Span<u16>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires pos < 81 && digit <= 9 && grid.count >= 81 && cands.count >= 81
    } {
        grid[pos] = digit
        cands[pos] = 0
        let inv: u16 = ~SudokuBoard.digitBit(digit)
        let r: usize = pos / 9
        let c: usize = pos % 9
        let b: usize = (r / 3) * 3 + (c / 3)
        for i in 0..9 {
            if !SudokuGrader.prunePeer(r * 9 + i, inv: inv, grid, &cands) {
                return false
            }
            if !SudokuGrader.prunePeer(i * 9 + c, inv: inv, grid, &cands) {
                return false
            }
            let bp: usize = SudokuGraderAdvanced.unitCell(kind: 2, unit: b, idx: i)
            if !SudokuGrader.prunePeer(bp, inv: inv, grid, &cands) {
                return false
            }
        }
        true
    }

    private static fun initState(_ puzzle: Span<u8>, grid: inout Span<u8>, cands: inout Span<u16>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires puzzle.count >= 81 && grid.count >= 81 && cands.count >= 81
    } {
        for i in 0..81 {
            grid[i] = 0
            cands[i] = 0x03FE
        }
        for i in 0..81 {
            let v: u8 = puzzle[i]
            if v > 9 {
                return false
            }
            if v != 0 {
                if (cands[i] & SudokuBoard.digitBit(v)) == 0 {
                    return false
                }
                if !SudokuGrader.placeAndPrune(pos: i, digit: v, &grid, &cands) {
                    return false
                }
            }
        }
        true
    }

    /// Tier 1: Naked Single.
    private static fun stepNakedSingle(grid: inout Span<u8>, cands: inout Span<u16>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires grid.count >= 81 && cands.count >= 81
    } {
        for pos in 0..81 {
            if grid[pos] == 0 && SudokuBoard.popcount9(cands[pos]) == 1 {
                let d: u8 = SudokuGrader.firstDigit(cands[pos])
                if d >= 1 && d <= 9 {
                    return SudokuGrader.placeAndPrune(pos: pos, digit: d, &grid, &cands)
                }
            }
        }
        false
    }

    private static fun findSingleInUnit(kind: u8, unit: usize, bit: u16, _ cands: Span<u16>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires unit < 9 && cands.count >= 81
        ensures result <= 81
    } {
        var count: u32 = 0
        var lastPos: usize = 81
        for idx in 0..9 {
            let p: usize = SudokuGraderAdvanced.unitCell(kind: kind, unit: unit, idx: idx)
            if (cands[p] & bit) != 0 {
                count = count +% 1
                lastPos = p
            }
        }
        count == 1 ? lastPos : 81
    }

    /// Tier 2: Hidden Single across all 27 units.
    private static fun stepHiddenSingle(grid: inout Span<u8>, cands: inout Span<u16>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires grid.count >= 81 && cands.count >= 81
    } {
        for kind in 0..3 {
            for unit in 0..9 {
                for d in 1..10 {
                    let bit: u16 = SudokuBoard.digitBit(d as u8)
                    let pos: usize = SudokuGrader.findSingleInUnit(kind: kind as u8, unit: unit, bit: bit, cands)
                    if pos < 81 {
                        return SudokuGrader.placeAndPrune(pos: pos, digit: d as u8, &grid, &cands)
                    }
                }
            }
        }
        false
    }

    private static fun pruneLineOutsideBox(isRow: bool, line: usize, boxId: usize, bit: u16, cands: inout Span<u16>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires line < 9 && cands.count >= 81
    } {
        let inv: u16 = ~bit
        var changed: bool = false
        for i in 0..9 {
            let p: usize = isRow ? (line * 9 + i) : (i * 9 + line)
            if SudokuBoard.boxIndex(row: p / 9, col: p % 9) != boxId && (cands[p] & bit) != 0 {
                cands[p] = cands[p] & inv
                changed = true
            }
        }
        changed
    }

    private static fun pruneBoxOutsideLine(boxId: usize, isRow: bool, line: usize, bit: u16, cands: inout Span<u16>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires boxId < 9 && cands.count >= 81
    } {
        let inv: u16 = ~bit
        var changed: bool = false
        for idx in 0..9 {
            let p: usize = SudokuGraderAdvanced.unitCell(kind: 2, unit: boxId, idx: idx)
            if (isRow ? (p / 9) : (p % 9)) != line && (cands[p] & bit) != 0 {
                cands[p] = cands[p] & inv
                changed = true
            }
        }
        changed
    }

    private static fun tryPointingBox(b: usize, bit: u16, cands: inout Span<u16>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires b < 9 && cands.count >= 81
    } {
        var rm: u16 = 0
        var cm: u16 = 0
        var sr: usize = 0
        var sc: usize = 0
        for idx in 0..9 {
            let p: usize = SudokuGraderAdvanced.unitCell(kind: 2, unit: b, idx: idx)
            if (cands[p] & bit) != 0 {
                sr = p / 9
                sc = p % 9
                rm |= (1 as u16) << (sr as u16)
                cm |= (1 as u16) << (sc as u16)
            }
        }
        if rm != 0 && (rm & (rm - 1)) == 0 && sr < 9 && SudokuGrader.pruneLineOutsideBox(isRow: true, line: sr, boxId: b, bit: bit, &cands) {
            return true
        }
        cm != 0 && (cm & (cm - 1)) == 0 && sc < 9 && SudokuGrader.pruneLineOutsideBox(isRow: false, line: sc, boxId: b, bit: bit, &cands)
    }

    /// Tier 3a: Pointing Candidates (box -> row/col).
    private static fun stepPointing(cands: inout Span<u16>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires cands.count >= 81
    } {
        for b in 0..9 {
            for d in 1..10 {
                if SudokuGrader.tryPointingBox(b: b, bit: SudokuBoard.digitBit(d as u8), &cands) {
                    return true
                }
            }
        }
        false
    }

    private static fun tryClaimingLine(isRow: bool, line: usize, bit: u16, cands: inout Span<u16>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires line < 9 && cands.count >= 81
    } {
        var bm: u16 = 0
        var sb: usize = 0
        for i in 0..9 {
            let p: usize = isRow ? (line * 9 + i) : (i * 9 + line)
            if (cands[p] & bit) != 0 {
                sb = ((p / 9) / 3) * 3 + ((p % 9) / 3)
                bm |= (1 as u16) << (sb as u16)
            }
        }
        bm != 0 && (bm & (bm - 1)) == 0 && sb < 9
            && SudokuGrader.pruneBoxOutsideLine(boxId: sb, isRow: isRow, line: line, bit: bit, &cands)
    }

    /// Tier 3b: Claiming / Box-Line Reduction (row/col -> box).
    private static fun stepClaiming(cands: inout Span<u16>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires cands.count >= 81
    } {
        for axis in 0..2 {
            let isRow: bool = axis == 0
            for line in 0..9 {
                for d in 1..10 {
                    if SudokuGrader.tryClaimingLine(isRow: isRow, line: line, bit: SudokuBoard.digitBit(d as u8), &cands) {
                        return true
                    }
                }
            }
        }
        false
    }

    private static fun countEmpty(_ grid: Span<u8>) -> u32
    spec {
        effects no_alloc, no_recursion
        requires grid.count >= 81
        ensures result <= 81
    } {
        var n: u32 = 0
        for i in 0..81 {
            if grid[i] == 0 {
                n = n +% 1
            }
        }
        n <= 81 ? n : 81
    }

    private static fun stepHierarchy(grid: inout Span<u8>, cands: inout Span<u16>) -> u32
    spec {
        effects no_alloc, no_recursion
        requires grid.count >= 81 && cands.count >= 81
        ensures result <= 5
    } {
        if SudokuGrader.stepNakedSingle(&grid, &cands) {
            return 1
        }
        if SudokuGrader.stepHiddenSingle(&grid, &cands) {
            return 2
        }
        if SudokuGrader.stepPointing(&cands) || SudokuGrader.stepClaiming(&cands) {
            return 3
        }
        if SudokuGraderAdvanced.stepNakedPair(&cands) || SudokuGraderAdvanced.stepHiddenPair(&cands) {
            return 4
        }
        if SudokuGraderAdvanced.stepXWing(&cands) || SudokuGraderAdvanced.stepXYWing(&cands) {
            return 5
        }
        0
    }

    /// Grades `puzzle` across Tiers 1..5; on stall returns `(6 << 16) | score` with `workGrid`
    /// holding the residual stalled grid for exact propagation-guided T&E guess counting.
    pub static fun gradeLogic(_ puzzle: Span<u8>, workGrid: inout Span<u8>, cands: inout Span<u16>) -> u32
    spec {
        effects no_alloc, no_recursion
        requires puzzle.count >= 81 && workGrid.count >= 81 && cands.count >= 81
    } {
        if !SudokuGrader.initState(puzzle, &workGrid, &cands) {
            return 0
        }
        var maxTier: u32 = 1
        var score: u32 = 0
        var openingSingles: u32 = 0
        var hitHard: bool = false
        for _ in 0..280 {
            if SudokuGrader.countEmpty(workGrid) == 0 {
                return (maxTier << 16) | (score & 0xFFFF)
            }
            let t: u32 = SudokuGrader.stepHierarchy(&workGrid, &cands)
            if t == 0 {
                break
            }
            if t > maxTier {
                maxTier = t
            }
            if t == 1 && !hitHard {
                openingSingles = openingSingles +% 1
            }
            if t >= 3 {
                hitHard = true
            }
            let pts: u32 = switch t {
                case 1 { 1 }
                case 2 { 4 }
                case 3 { 16 }
                case 4 { 34 }
                default { 70 }
            }
            score = score +% pts
        }
        let rem: u32 = SudokuGrader.countEmpty(workGrid)
        if rem == 0 {
            return (maxTier << 16) | (score & 0xFFFF)
        }
        let earlyBonus: u32 = openingSingles < 12 ? ((12 - openingSingles) *% 6) : 0
        (6 << 16) | ((score +% 220 +% rem *% 4 +% earlyBonus) & 0xFFFF)
    }
}

test "SudokuGrader classifies easy Tier-1 and hard Tier-6 puzzles" {
    let easy: Span<u8> = [
        5, 3, 0, 0, 7, 0, 0, 0, 0, 6, 0, 0, 1, 9, 5, 0, 0, 0, 0, 9, 8, 0, 0, 0, 0, 6, 0,
        8, 0, 0, 0, 6, 0, 0, 0, 3, 4, 0, 0, 8, 0, 3, 0, 0, 1, 7, 0, 0, 0, 2, 0, 0, 0, 6,
        0, 6, 0, 0, 0, 0, 2, 8, 0, 0, 0, 0, 4, 1, 9, 0, 0, 5, 0, 0, 0, 0, 8, 0, 0, 7, 9,
    ]
    var work = Span<u8>(stack: 81)
    var cands = Span<u16>(stack: 81)
    let gEasy: u32 = SudokuGrader.gradeLogic(easy, &work, &cands)
    expect((gEasy >> 16) <= 2 && SudokuBoard.isSolved(work))
    let hard: Span<u8> = [
        8, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 3, 6, 0, 0, 0, 0, 0, 0, 7, 0, 0, 9, 0, 2, 0, 0,
        0, 5, 0, 0, 0, 7, 0, 0, 0, 0, 0, 0, 0, 4, 5, 7, 0, 0, 0, 0, 0, 1, 0, 0, 0, 3, 0,
        0, 0, 1, 0, 0, 0, 0, 6, 8, 0, 0, 8, 5, 0, 0, 0, 1, 0, 0, 9, 0, 0, 0, 0, 4, 0, 0,
    ]
    let gHard: u32 = SudokuGrader.gradeLogic(hard, &work, &cands)
    expect((gHard >> 16) == 6 && (gHard & 0xFFFF) >= 220)
}
