// style:disable:file lint naming_convention, file_length -- C-ABI export names match sudoku-app.js
proven mod aemi.sudoku.board

/// Refined 9x9 cell index (`0..80`).
pub type CellIndex = usize where value < 81

/// Refined row, column, or 3x3 box index (`0..8`).
pub type UnitIndex = usize where value < 9

/// Refined Sudoku cell digit (`0` = empty, `1..9` = placed digit).
pub type Digit = u8 where value <= 9

/// Refined non-empty Sudoku digit (`1..9`).
pub type NonZeroDigit = u8 where value >= 1 && value <= 9

/// Deterministic SplitMix64 PRNG with non-zero state invariant (`self.state != 0`).
pub struct SplitMix64 {
    private var state: u64

    invariant {
        self.state >= 1
    }

    /// Initializes SplitMix64 from `seed` (mapping `0` to a non-zero seed).
    pub init(_ seed: u64)
    spec { effects no_alloc, no_recursion } {
        let s: u64 = seed & 0x7FFF_FFFF_FFFF_FFFF
        SplitMix64(state: s >= 1 ? s : 1)
    }

    /// Advances raw SplitMix64 state by the golden-ratio Weyl constant.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun step(_ state: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        state +% 0x9E3779B97F4A7C15
    }

    /// Applies the Stafford Mix13 avalanche finalizer.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun mix(_ state: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        let z1: u64 = (state ^ (state >> 30)) *% 0xBF58476D1CE4E5B9
        let z2: u64 = (z1 ^ (z1 >> 27)) *% 0x94D049BB133111EB
        z2 ^ (z2 >> 31)
    }
}

/// 9-bit candidate bitmask value type (`bits 1..9`, `0x03FE` = `{1..9}`) with
/// FormalSAT-enforced representation invariant, `@derive(Equatable)`, and refined digit subscripting.
@derive(Equatable)
pub struct DigitMask {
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
    spec { effects no_alloc, no_recursion } {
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
    pub static fun box_index(row: UnitIndex, col: UnitIndex) -> UnitIndex
    spec {
        effects no_alloc, no_recursion
        ensures result < 9
    } {
        (row / 3) * 3 + (col / 3)
    }

    /// Maps digit `1..9` to bit `1 << digit` (`0` for empty cell `0`).
    pub static fun digit_bit(_ digit: Digit) -> u16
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

    /// Returns `true` iff cell `pos` is empty (`0`) or has no duplicate in its row, column, or 3×3 box.
    pub static fun check_cell(_ grid: Span<u8>, pos: CellIndex) -> bool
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
        for i in 0..9 {
            let r_idx: usize = row * 9 + i
            if r_idx != pos && grid[r_idx] == val {
                return false
            }
            let c_idx: usize = i * 9 + col
            if c_idx != pos && grid[c_idx] == val {
                return false
            }
        }
        let br: usize = (row / 3) * 3
        let bc: usize = (col / 3) * 3
        for dr in 0..3 {
            for dc in 0..3 {
                let b_idx: usize = (br + dr) * 9 + (bc + dc)
                if b_idx != pos && grid[b_idx] == val {
                    return false
                }
            }
        }
        true
    }

    /// Writes `flags[i] = 1` for every cell `i` that conflicts with a peer, `0` otherwise.
    /// Returns the total number of conflicting cells (`0..81`).
    pub static fun conflict_mask(_ grid: Span<u8>, flags: inout Span<u8>) -> u32
    spec {
        effects no_alloc, no_recursion
        requires grid.count >= 81 && flags.count >= 81
    } {
        var conflicts: u32 = 0
        for pos in 0..81 {
            if SudokuBoard.check_cell(grid, pos: pos) {
                flags[pos] = 0
            } else {
                flags[pos] = 1
                conflicts = conflicts +% 1
            }
        }
        conflicts
    }

    static fun check_lines(_ grid: Span<u8>) -> bool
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
                rm |= SudokuBoard.digit_bit(rv)
                cm |= SudokuBoard.digit_bit(cv)
            }
            if rm != 0x03FE || cm != 0x03FE {
                return false
            }
        }
        true
    }

    static fun check_boxes(_ grid: Span<u8>) -> bool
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
                    bm |= SudokuBoard.digit_bit(bv)
                }
            }
            if bm != 0x03FE {
                return false
            }
        }
        true
    }

    /// Returns `true` iff all 81 cells hold `1..9` and every row, column, and 3×3 box contains all 9 digits.
    pub static fun is_solved(_ grid: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires grid.count >= 81
    } {
        SudokuBoard.check_lines(grid) && SudokuBoard.check_boxes(grid)
    }
}

/// WASM export: checks whether cell `pos` has no conflicting peers.
pub fun sudoku_check_cell(_ grid: Span<u8>, pos: CellIndex) -> bool
spec {
    effects no_alloc, no_recursion
    requires grid.count >= 81
} {
    SudokuBoard.check_cell(grid, pos: pos)
}

/// WASM export: writes per-cell conflict flags (`0`/`1`) and returns total conflicts.
pub fun sudoku_conflict_mask(_ grid: Span<u8>, flags: inout Span<u8>) -> u32
spec {
    effects no_alloc, no_recursion
    requires grid.count >= 81 && flags.count >= 81
} {
    SudokuBoard.conflict_mask(grid, &flags)
}

/// WASM export: checks whether all 81 cells form a complete valid Sudoku solution.
pub fun sudoku_is_solved(_ grid: Span<u8>) -> bool
spec {
    effects no_alloc, no_recursion
    requires grid.count >= 81
} {
    SudokuBoard.is_solved(grid)
}

suite "FormalSAT-Proven SudokuBoard Invariants" {
    test "valid completed grid passes is_solved and has zero conflicts" {
        var g: Span<u8> = [
            5, 3, 4, 6, 7, 8, 9, 1, 2,
            6, 7, 2, 1, 9, 5, 3, 4, 8,
            1, 9, 8, 3, 4, 2, 5, 6, 7,
            8, 5, 9, 7, 6, 1, 4, 2, 3,
            4, 2, 6, 8, 5, 3, 7, 9, 1,
            7, 1, 3, 9, 2, 4, 8, 5, 6,
            9, 6, 1, 5, 3, 7, 2, 8, 4,
            2, 8, 7, 4, 1, 9, 6, 3, 5,
            3, 4, 5, 2, 8, 6, 1, 7, 9
        ]
        var flags = Span<u8>(stack: 81)
        let c0: u32 = sudoku_conflict_mask(g, &flags)
        let solved0: bool = sudoku_is_solved(g)
        let fullMask: DigitMask = .full()

        // Introduce a box-only conflict in top-right box (row 0 col 6 = 9 -> set row 1 col 7 = 9 too)
        g[16] = 9
        let bad_box: bool = !sudoku_check_cell(g, pos: 16)
        let solved1: bool = sudoku_is_solved(g)
        let c1: u32 = sudoku_conflict_mask(g, &flags)

        solved0 && c0 == 0 && bad_box && !solved1 && c1 >= 2 && flags[16] == 1 && flags[6] == 1
            && SudokuBoard.box_index(row: 1, col: 7) == 2
            && SudokuBoard.popcount9(0x03FE) == 9
            && fullMask == DigitMask(0x03FE) && fullMask[9] && fullMask.contains(9)
    }
}
