/// Formally verified 9×9 Sudoku bitmask primitives, `DigitMask`, and deterministic `SplitMix64` PRNG.
proven mod wasm.sudoku_board

/// Refined 9×9 cell index (`0..80`).
pub type CellIndex = usize where value < 81

/// Refined row, column, or 3×3 box index (`0..8`).
pub type UnitIndex = usize where value < 9

/// Refined Sudoku cell digit (`0` = empty, `1..9` = placed digit).
pub type Digit = u8 where value <= 9

/// Refined non-empty Sudoku digit (`1..9`).
pub type NonZeroDigit = u8 where value >= 1 && value <= 9

/// Deterministic SplitMix64 PRNG with non-zero state invariant (`self.state >= 1`).
pub struct SplitMix64 {
    private var state: u64

    invariant {
        self.state >= 1
    }

    /// Initializes SplitMix64 from `seed` (mapping `0` to `1`).
    pub init(_ seed: u64)
    spec { effects no_alloc, no_recursion } {
        let s: u64 = seed & 0x7FFF_FFFF_FFFF_FFFF
        SplitMix64(state: s >= 1 ? s : 1)
    }

    /// Advances raw SplitMix64 state by the golden-ratio Weyl constant.
    pub static fun step(_ state: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        state +% 0x9E37_79B9_7F4A_7C15
    }

    /// Applies the Stafford Mix13 avalanche finalizer.
    pub static fun mix(_ state: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        let z1: u64 = (state ^ (state >> 30)) *% 0xBF58_476D_1CE4_E5B9
        let z2: u64 = (z1 ^ (z1 >> 27)) *% 0x94D0_49BB_1331_11EB
        z2 ^ (z2 >> 31)
    }

    /// Unbiased Lemire (2019) multiply-high sampler in `0..<bound`, advancing `rngState[0]`.
    pub static fun nextBounded(_ bound: u64, rngState: inout Span<u64>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires bound > 0 && rngState.count >= 1
    } {
        var st: u64 = rngState[0]
        var m: u64 = 0
        let thresh: u64 = (0x1_0000_0000 -% bound) % bound
        while true limit 64 {
            st = SplitMix64.step(st)
            let r: u64 = SplitMix64.mix(st) & 0xFFFF_FFFF
            m = r *% bound
            let lo: u64 = m & 0xFFFF_FFFF
            if lo >= bound || lo >= thresh {
                break
            }
        }
        rngState[0] = st
        (m >> 32) as usize
    }
}

/// 9-bit candidate bitmask value type (`bits 1..9`, `0x03FE` = `{1..9}`) with
/// FormalSAT-enforced representation invariant, `Equatable` conformance, and refined digit subscripting.
pub struct DigitMask: Equatable {
    /// Active digit bitset (bit `d` set iff digit `d` in `1..9` is a candidate).
    pub let bits: u16

    invariant {
        self.bits <= 0x03FE
    }

    /// Constructs a sanitized `DigitMask` masking out unused bits `0` and `10..15`.
    pub init(_ bits: u16)
    spec { effects no_alloc, no_recursion } {
        let masked: u16 = bits & 0x03FE
        DigitMask(bits: masked <= 0x03FE ? masked : 0)
    }

    /// Returns the full candidate mask `{1..9}` (`0x03FE`).
    pub static fun full() -> DigitMask
    spec {
        effects no_alloc, no_recursion
        ensures result.bits == 0x03FE
    } {
        Self(bits: 0x03FE)
    }

    /// Returns `true` iff `digit` (`1..9`) is present in this candidate set.
    pub fun contains(_ digit: NonZeroDigit) -> bool
    spec { effects no_alloc, no_recursion } {
        (self.bits & ((1 as u16) << (digit as u16))) != 0
    }

    /// Returns `true` iff `digit` (`1..9`) is present in this candidate set (`usize` subscript index).
    pub subscript(self, _ digit: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires digit >= 1 && digit <= 9
    } {
        (self.bits & ((1 as u16) << (digit as u16))) != 0
    }
}

#assert(reflect.sizeOf(DigitMask) == 8)
#assert(reflect.hasField(DigitMask, "bits"))
#assert(reflect.isValueType(DigitMask))
#assert(reflect.sizeOf(SplitMix64) == 8)

/// Formally verified 9×9 Sudoku bitmask & constraint primitives.
pub struct SudokuBoard {
    /// Returns the 3×3 box index (`0..8`) for `(row, col)`.
    pub static fun boxIndex(row: UnitIndex, col: UnitIndex) -> UnitIndex
    spec {
        effects no_alloc, no_recursion
        ensures result < 9
    } {
        (row / 3) * 3 + (col / 3)
    }

    /// Maps digit `1..9` to bit `1 << digit` (`0` for empty cell `0`).
    pub static fun digitBit(_ digit: Digit) -> u16
    spec {
        effects no_alloc, no_recursion
        ensures result <= 0x0200
    } {
        digit == 0 ? 0 : ((1 as u16) << (digit as u16))
    }

    /// Counts active candidate bits in `mask` across digits `1..9` using hardware `Bits.popcount32` (`i32.popcnt`).
    pub static fun popcount9(_ mask: u16) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result <= 9
    } {
        let m = (mask as u32) & 0x03FE
        let c: u32 = Bits.popcount32(m)
        c <= 9 ? c : 9
    }

    private static fun hasLineConflict(_ grid: Span<u8>, pos: CellIndex, row: usize, col: usize, val: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        requires grid.count >= 81 && row < 9 && col < 9
    } {
        for i in 0..9 {
            let rIdx: usize = row * 9 + i
            if rIdx != pos && grid[rIdx] == val {
                return true
            }
            let cIdx: usize = i * 9 + col
            if cIdx != pos && grid[cIdx] == val {
                return true
            }
        }
        false
    }

    private static fun hasBoxConflict(_ grid: Span<u8>, pos: CellIndex, row: usize, col: usize, val: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        requires grid.count >= 81 && row < 9 && col < 9
    } {
        let br: usize = (row / 3) * 3
        let bc: usize = (col / 3) * 3
        for dr in 0..3 {
            for dc in 0..3 {
                let bIdx: usize = (br + dr) * 9 + (bc + dc)
                if bIdx != pos && grid[bIdx] == val {
                    return true
                }
            }
        }
        false
    }

    /// Returns `true` iff cell `pos` is empty (`0`) or has no duplicate in its row, column, or 3×3 box.
    pub static fun checkCell(_ grid: Span<u8>, pos: CellIndex) -> bool
    spec {
        effects no_alloc, no_recursion
        requires grid.count >= 81
    } {
        let val: u8 = grid[pos]
        if val == 0 {
            return true
        }
        if val > 9 {
            return false
        }
        let row: usize = pos / 9
        let col: usize = pos % 9
        !SudokuBoard.hasLineConflict(grid, pos: pos, row: row, col: col, val: val)
            && !SudokuBoard.hasBoxConflict(grid, pos: pos, row: row, col: col, val: val)
    }

    /// Writes `flags[i] = 1` for every cell `i` that conflicts with a peer, `0` otherwise.
    /// Returns the total number of conflicting cells (`0..81`).
    pub static fun conflictMask(_ grid: Span<u8>, flags: inout Span<u8>) -> u32
    spec {
        effects no_alloc, no_recursion
        requires grid.count >= 81 && flags.count >= 81
    } {
        var conflicts: u32 = 0
        for pos in 0..81 {
            if SudokuBoard.checkCell(grid, pos: pos) {
                flags[pos] = 0
            } else {
                flags[pos] = 1
                conflicts = conflicts +% 1
            }
        }
        conflicts
    }

    private static fun checkLines(_ grid: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires grid.count >= 81
    } {
        for r in 0..9 {
            var rm: u16 = 0
            var cm: u16 = 0
            for c in 0..9 {
                let rv: u8 = grid[r * 9 + c]
                let cv: u8 = grid[c * 9 + r]
                if rv == 0 || rv > 9 || cv == 0 || cv > 9 {
                    return false
                }
                rm |= SudokuBoard.digitBit(rv)
                cm |= SudokuBoard.digitBit(cv)
            }
            if rm != 0x03FE || cm != 0x03FE {
                return false
            }
        }
        true
    }

    private static fun checkBoxes(_ grid: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires grid.count >= 81
    } {
        for b in 0..9 {
            let br: usize = (b / 3) * 3
            let bc: usize = (b % 3) * 3
            var bm: u16 = 0
            for dr in 0..3 {
                for dc in 0..3 {
                    let bv: u8 = grid[(br + dr) * 9 + (bc + dc)]
                    if bv == 0 || bv > 9 {
                        return false
                    }
                    bm |= SudokuBoard.digitBit(bv)
                }
            }
            if bm != 0x03FE {
                return false
            }
        }
        true
    }

    /// Returns `true` iff all 81 cells hold `1..9` and every row, column, and 3×3 box contains all 9 digits.
    pub static fun isSolved(_ grid: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires grid.count >= 81
    } {
        SudokuBoard.checkLines(grid) && SudokuBoard.checkBoxes(grid)
    }
}

suite "FormalSAT-Proven SudokuBoard Invariants" {
    test "valid completed grid passes isSolved, conflictMask, DigitMask & SplitMix64" {
        var g: Span<u8> = [
            5, 3, 4, 6, 7, 8, 9, 1, 2,
            6, 7, 2, 1, 9, 5, 3, 4, 8,
            1, 9, 8, 3, 4, 2, 5, 6, 7,
            8, 5, 9, 7, 6, 1, 4, 2, 3,
            4, 2, 6, 8, 5, 3, 7, 9, 1,
            7, 1, 3, 9, 2, 4, 8, 5, 6,
            9, 6, 1, 5, 3, 7, 2, 8, 4,
            2, 8, 7, 4, 1, 9, 6, 3, 5,
            3, 4, 5, 2, 8, 6, 1, 7, 9,
        ]
        var flags = Span<u8>(stack: 81)
        expect(SudokuBoard.conflictMask(g, &flags) == 0 && SudokuBoard.isSolved(g))
        let fullMask: DigitMask = .full()
        expect(fullMask == DigitMask(0x03FE) && fullMask[9] && fullMask.contains(9))

        g[16] = 9
        expect(!SudokuBoard.checkCell(g, pos: 16) && !SudokuBoard.isSolved(g))
        expect(SudokuBoard.conflictMask(g, &flags) >= 2 && flags[16] == 1 && flags[6] == 1)
        expect(SudokuBoard.boxIndex(row: 1, col: 7) == 2 && SudokuBoard.popcount9(0x03FE) == 9)

        var rng = Span<u64>(stack: 1)
        rng[0] = 42
        let sample: usize = SplitMix64.nextBounded(9, &rng)
        expect(sample < 9 && rng[0] != 42)
    }
}
