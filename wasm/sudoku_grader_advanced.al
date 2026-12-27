/// Advanced Tier 4–5 Human-Technique Sudoku Grader Steps:
///   Tier 4: Naked & Hidden Pairs | Tier 5: X-Wing & XY-Wing.
proven mod wasm.sudoku_grader_advanced

use wasm.sudoku_board

/// Formally verified, zero-allocation Tier 4–5 elimination techniques.
pub struct SudokuGraderAdvanced {
    /// Maps `(kind, unit, idx)` (`kind`: `0`=row, `1`=col, `2`=box) to cell index `0..80`.
    pub static fun unitCell(kind: u8, unit: usize, idx: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires unit < 9 && idx < 9
        ensures result < 81
    } {
        switch kind {
            case 0 { unit * 9 + idx }
            case 1 { idx * 9 + unit }
            default { ((unit / 3) * 3 + (idx / 3)) * 9 + ((unit % 3) * 3 + (idx % 3)) }
        }
    }

    private static fun peersSee(_ a: usize, _ b: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if a == b {
            return false
        }
        let ra: usize = a / 9
        let ca: usize = a % 9
        let rb: usize = b / 9
        let cb: usize = b % 9
        ra == rb || ca == cb || ((ra / 3) == (rb / 3) && (ca / 3) == (cb / 3))
    }

    private static fun popcountLow9(_ mask: u16) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result <= 9
    } {
        let c: u32 = Bits.popcount32((mask as u32) & 0x01FF)
        c <= 9 ? c : 9
    }

    private static fun prunePairInUnit(kind: u8, unit: usize, skipA: usize, skipB: usize, pm: u16, cands: inout Span<u16>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires unit < 9 && cands.count >= 81
    } {
        let inv: u16 = ~pm
        var changed: bool = false
        for idx in 0..9 {
            if idx != skipA && idx != skipB {
                let p: usize = SudokuGraderAdvanced.unitCell(kind: kind, unit: unit, idx: idx)
                if (cands[p] & pm) != 0 {
                    cands[p] = cands[p] & inv
                    changed = true
                }
            }
        }
        changed
    }

    private static fun tryNakedPairInUnit(kind: u8, unit: usize, cands: inout Span<u16>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires unit < 9 && cands.count >= 81
    } {
        for i in 0..8 {
            let mi: u16 = cands[SudokuGraderAdvanced.unitCell(kind: kind, unit: unit, idx: i)]
            if SudokuBoard.popcount9(mi) != 2 {
                continue
            }
            for j in (i + 1)..9 {
                if cands[SudokuGraderAdvanced.unitCell(kind: kind, unit: unit, idx: j)] == mi
                    && SudokuGraderAdvanced.prunePairInUnit(kind: kind, unit: unit, skipA: i, skipB: j, pm: mi, &cands)
                {
                    return true
                }
            }
        }
        false
    }

    /// Tier 4a: Naked Pairs across all 27 units.
    pub static fun stepNakedPair(cands: inout Span<u16>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires cands.count >= 81
    } {
        for kind in 0..3 {
            for unit in 0..9 {
                if SudokuGraderAdvanced.tryNakedPairInUnit(kind: kind as u8, unit: unit, &cands) {
                    return true
                }
            }
        }
        false
    }

    private static fun unitDigitPosMask(kind: u8, unit: usize, bit: u16, _ cands: Span<u16>) -> u16
    spec {
        effects no_alloc, no_recursion
        requires unit < 9 && cands.count >= 81
    } {
        var m: u16 = 0
        for idx in 0..9 {
            if (cands[SudokuGraderAdvanced.unitCell(kind: kind, unit: unit, idx: idx)] & bit) != 0 {
                m |= (1 as u16) << (idx as u16)
            }
        }
        m
    }

    private static fun restrictHiddenPair(kind: u8, unit: usize, posMask: u16, pairBits: u16, cands: inout Span<u16>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires unit < 9 && cands.count >= 81
    } {
        var changed: bool = false
        for idx in 0..9 {
            if (posMask & ((1 as u16) << (idx as u16))) != 0 {
                let p: usize = SudokuGraderAdvanced.unitCell(kind: kind, unit: unit, idx: idx)
                if (cands[p] & ~pairBits) != 0 {
                    cands[p] = cands[p] & pairBits
                    changed = true
                }
            }
        }
        changed
    }

    private static fun tryHiddenPairInUnit(kind: u8, unit: usize, cands: inout Span<u16>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires unit < 9 && cands.count >= 81
    } {
        for d1 in 1..9 {
            let b1: u16 = SudokuBoard.digitBit(d1 as u8)
            let m1: u16 = SudokuGraderAdvanced.unitDigitPosMask(kind: kind, unit: unit, bit: b1, cands)
            if SudokuGraderAdvanced.popcountLow9(m1) != 2 {
                continue
            }
            for d2 in (d1 + 1)..10 {
                let b2: u16 = SudokuBoard.digitBit(d2 as u8)
                if SudokuGraderAdvanced.unitDigitPosMask(kind: kind, unit: unit, bit: b2, cands) == m1
                    && SudokuGraderAdvanced.restrictHiddenPair(kind: kind, unit: unit, posMask: m1, pairBits: b1 | b2, &cands)
                {
                    return true
                }
            }
        }
        false
    }

    /// Tier 4b: Hidden Pairs across all 27 units.
    pub static fun stepHiddenPair(cands: inout Span<u16>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires cands.count >= 81
    } {
        for kind in 0..3 {
            for unit in 0..9 {
                if SudokuGraderAdvanced.tryHiddenPairInUnit(kind: kind as u8, unit: unit, &cands) {
                    return true
                }
            }
        }
        false
    }

    private static fun lineDigitMask(isRow: bool, line: usize, bit: u16, _ cands: Span<u16>) -> u16
    spec {
        effects no_alloc, no_recursion
        requires line < 9 && cands.count >= 81
    } {
        var mask: u16 = 0
        for i in 0..9 {
            let p: usize = isRow ? (line * 9 + i) : (i * 9 + line)
            if (cands[p] & bit) != 0 {
                mask |= (1 as u16) << (i as u16)
            }
        }
        mask
    }

    private static fun applyXWingElims(isRow: bool, l1: usize, l2: usize, m1: u16, bit: u16, cands: inout Span<u16>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires cands.count >= 81
    } {
        let inv: u16 = ~bit
        var changed: bool = false
        for cross in 0..9 {
            if (m1 & ((1 as u16) << (cross as u16))) == 0 {
                continue
            }
            for other in 0..9 {
                let p: usize = isRow ? (other * 9 + cross) : (cross * 9 + other)
                if other != l1 && other != l2 && (cands[p] & bit) != 0 {
                    cands[p] = cands[p] & inv
                    changed = true
                }
            }
        }
        changed
    }

    private static fun tryXWingDigit(isRow: bool, bit: u16, cands: inout Span<u16>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires cands.count >= 81
    } {
        for l1 in 0..8 {
            let m1: u16 = SudokuGraderAdvanced.lineDigitMask(isRow: isRow, line: l1, bit: bit, cands)
            if SudokuGraderAdvanced.popcountLow9(m1) != 2 {
                continue
            }
            for l2 in (l1 + 1)..9 {
                if SudokuGraderAdvanced.lineDigitMask(isRow: isRow, line: l2, bit: bit, cands) == m1
                    && SudokuGraderAdvanced.applyXWingElims(isRow: isRow, l1: l1, l2: l2, m1: m1, bit: bit, &cands)
                {
                    return true
                }
            }
        }
        false
    }

    /// Tier 5a: X-Wing across rows and columns.
    pub static fun stepXWing(cands: inout Span<u16>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires cands.count >= 81
    } {
        for axis in 0..2 {
            let isRow: bool = axis == 0
            for d in 1..10 {
                if SudokuGraderAdvanced.tryXWingDigit(isRow: isRow, bit: SudokuBoard.digitBit(d as u8), &cands) {
                    return true
                }
            }
        }
        false
    }

    private static fun applyXYWingElims(w1: usize, w2: usize, zBit: u16, cands: inout Span<u16>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires cands.count >= 81
    } {
        let inv: u16 = ~zBit
        var changed: bool = false
        for target in 0..81 {
            if target != w1 && target != w2 && (cands[target] & zBit) != 0
                && SudokuGraderAdvanced.peersSee(target, w1) && SudokuGraderAdvanced.peersSee(target, w2)
            {
                cands[target] = cands[target] & inv
                changed = true
            }
        }
        changed
    }

    private static fun tryXYWingPivot(pivot: usize, mp: u16, cands: inout Span<u16>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires pivot < 81 && cands.count >= 81
    } {
        for w1 in 0..81 {
            if !SudokuGraderAdvanced.peersSee(pivot, w1) {
                continue
            }
            let m1: u16 = cands[w1]
            if SudokuBoard.popcount9(m1) != 2 || SudokuBoard.popcount9(mp & m1) != 1 {
                continue
            }
            let zBit: u16 = m1 & ~mp
            let neededW2: u16 = (mp & ~m1) | zBit
            for w2 in (w1 + 1)..81 {
                if cands[w2] == neededW2 && SudokuGraderAdvanced.peersSee(pivot, w2)
                    && SudokuGraderAdvanced.applyXYWingElims(w1: w1, w2: w2, zBit: zBit, &cands)
                {
                    return true
                }
            }
        }
        false
    }

    /// Tier 5b: XY-Wing (bivalue pivot AB seeing bivalue wings AC and BC -> prune C from common peers).
    pub static fun stepXYWing(cands: inout Span<u16>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires cands.count >= 81
    } {
        for pivot in 0..81 {
            let mp: u16 = cands[pivot]
            if SudokuBoard.popcount9(mp) == 2 && SudokuGraderAdvanced.tryXYWingPivot(pivot: pivot, mp: mp, &cands) {
                return true
            }
        }
        false
    }
}

test "SudokuGraderAdvanced eliminates Naked Pairs cleanly" {
    var cands = Span<u16>(stack: 81)
    let pairMask: u16 = SudokuBoard.digitBit(1) | SudokuBoard.digitBit(2)
    cands[0] = pairMask
    cands[1] = pairMask
    cands[2] = pairMask | SudokuBoard.digitBit(3)
    expect(SudokuGraderAdvanced.stepNakedPair(&cands))
    expect(cands[2] == SudokuBoard.digitBit(3))
}
