// style:disable:file lint naming_convention, file_length, cyclomatic_complexity -- C-ABI WASM exports & 6-tier grader
safe mod aemi.sudoku.grader

native fun SudokuBoard__box_index(row: usize, col: usize) -> usize
native fun SudokuBoard__digit_bit(_ digit: u8) -> u16
native fun SudokuBoard__popcount9(_ mask: u16) -> u32

/// SOTA Human-Technique Sudoku Grader (Pelánek 2014 / HoDoKu / Sudoku Explainer):
///   Tier 1: Naked Singles | Tier 2: Hidden Singles | Tier 3: Pointing & Claiming
///   Tier 4: Naked & Hidden Pairs | Tier 5: X-Wing & XY-Wing | Tier 6: Bifurcation (T&E)
pub struct SudokuGrader {
    private static fun first_digit(_ mask: u16) -> u8 {
        mask == 0 ? 0 : (Bits.trailingZeros32(mask as u32) as u8)
    }

    private static fun unit_cell(kind: u8, unit: usize, idx: usize) -> usize
    spec {
        requires unit < 9 && idx < 9
        ensures result < 81
    } {
        switch kind {
            case 0 { unit * 9 + idx }
            case 1 { idx * 9 + unit }
            default { ((unit / 3) * 3 + (idx / 3)) * 9 + ((unit % 3) * 3 + (idx % 3)) }
        }
    }

    private static fun peers_see(_ a: usize, _ b: usize) -> bool {
        if a == b {
            return false
        }
        let ra: usize = a / 9
        let ca: usize = a % 9
        let rb: usize = b / 9
        let cb: usize = b % 9
        ra == rb || ca == cb || ((ra / 3) == (rb / 3) && (ca / 3) == (cb / 3))
    }

    private static fun popcount_low9(_ mask: u16) -> u32 {
        Bits.popcount32((mask as u32) & 0x01FF)
    }

    static fun place_and_prune(pos: usize, digit: u8, grid: inout Span<u8>, cands: inout Span<u16>) -> bool
    spec {
        requires pos < 81 && grid.count >= 81 && cands.count >= 81
    } {
        grid[pos] = digit
        cands[pos] = 0
        let inv: u16 = ~SudokuBoard__digit_bit(digit)
        let r: usize = pos / 9
        let c: usize = pos % 9
        let b: usize = (r / 3) * 3 + (c / 3)
        for i in 0..9 {
            let rp: usize = r * 9 + i
            if grid[rp] == 0 {
                cands[rp] = cands[rp] & inv
                if cands[rp] == 0 {
                    return false
                }
            }
            let cp: usize = i * 9 + c
            if grid[cp] == 0 {
                cands[cp] = cands[cp] & inv
                if cands[cp] == 0 {
                    return false
                }
            }
            let bp: usize = SudokuGrader.unit_cell(kind: 2, unit: b, idx: i)
            if grid[bp] == 0 {
                cands[bp] = cands[bp] & inv
                if cands[bp] == 0 {
                    return false
                }
            }
        }
        true
    }

    static fun init_state(_ puzzle: Span<u8>, grid: inout Span<u8>, cands: inout Span<u16>) -> bool
    spec {
        requires puzzle.count >= 81 && grid.count >= 81 && cands.count >= 81
    } {
        for i in 0..81 {
            grid[i] = 0
            cands[i] = 0x03FE
        }
        for i in 0..81 {
            let v: u8 = puzzle[i]
            if v != 0 {
                if (cands[i] & SudokuBoard__digit_bit(v)) == 0 {
                    return false
                }
                if !SudokuGrader.place_and_prune(pos: i, digit: v, &grid, &cands) {
                    return false
                }
            }
        }
        true
    }

    /// Tier 1: Naked Single.
    static fun step_naked_single(grid: inout Span<u8>, cands: inout Span<u16>) -> bool
    spec {
        requires grid.count >= 81 && cands.count >= 81
    } {
        for pos in 0..81 {
            if grid[pos] == 0 && SudokuBoard__popcount9(cands[pos]) == 1 {
                return SudokuGrader.place_and_prune(pos: pos, digit: SudokuGrader.first_digit(cands[pos]), &grid, &cands)
            }
        }
        false
    }

    /// Tier 2: Hidden Single across all 27 units.
    static fun step_hidden_single(grid: inout Span<u8>, cands: inout Span<u16>) -> bool
    spec {
        requires grid.count >= 81 && cands.count >= 81
    } {
        for kind in 0..3 {
            for unit in 0..9 {
                for d in 1..10 {
                    let bit: u16 = SudokuBoard__digit_bit(d as u8)
                    var count: u32 = 0
                    var last_pos: usize = 81
                    for idx in 0..9 {
                        let p: usize = SudokuGrader.unit_cell(kind: kind as u8, unit: unit, idx: idx)
                        if (cands[p] & bit) != 0 {
                            count = count +% 1
                            last_pos = p
                        }
                    }
                    if count == 1 && last_pos < 81 {
                        return SudokuGrader.place_and_prune(pos: last_pos, digit: d as u8, &grid, &cands)
                    }
                }
            }
        }
        false
    }

    static fun prune_line_outside_box(is_row: bool, line: usize, box_id: usize, bit: u16, cands: inout Span<u16>) -> bool
    spec {
        requires line < 9 && cands.count >= 81
    } {
        let inv: u16 = ~bit
        var changed: bool = false
        for i in 0..9 {
            let p: usize = is_row ? (line * 9 + i) : (i * 9 + line)
            if SudokuBoard__box_index(row: p / 9, col: p % 9) != box_id && (cands[p] & bit) != 0 {
                cands[p] = cands[p] & inv
                changed = true
            }
        }
        changed
    }

    static fun prune_box_outside_line(box_id: usize, is_row: bool, line: usize, bit: u16, cands: inout Span<u16>) -> bool
    spec {
        requires box_id < 9 && cands.count >= 81
    } {
        let inv: u16 = ~bit
        var changed: bool = false
        for idx in 0..9 {
            let p: usize = SudokuGrader.unit_cell(kind: 2, unit: box_id, idx: idx)
            if (is_row ? (p / 9) : (p % 9)) != line && (cands[p] & bit) != 0 {
                cands[p] = cands[p] & inv
                changed = true
            }
        }
        changed
    }

    /// Tier 3a: Pointing Candidates (box -> row/col).
    static fun step_pointing(cands: inout Span<u16>) -> bool
    spec {
        requires cands.count >= 81
    } {
        for b in 0..9 {
            for d in 1..10 {
                let bit: u16 = SudokuBoard__digit_bit(d as u8)
                var rm: u16 = 0
                var cm: u16 = 0
                var sr: usize = 0
                var sc: usize = 0
                for idx in 0..9 {
                    let p: usize = SudokuGrader.unit_cell(kind: 2, unit: b, idx: idx)
                    if (cands[p] & bit) != 0 {
                        sr = p / 9
                        sc = p % 9
                        rm |= (1 as u16) << (sr as u16)
                        cm |= (1 as u16) << (sc as u16)
                    }
                }
                if rm != 0 && (rm & (rm - 1)) == 0 && sr < 9 {
                    if SudokuGrader.prune_line_outside_box(is_row: true, line: sr, box_id: b, bit: bit, &cands) {
                        return true
                    }
                }
                if cm != 0 && (cm & (cm - 1)) == 0 && sc < 9 {
                    if SudokuGrader.prune_line_outside_box(is_row: false, line: sc, box_id: b, bit: bit, &cands) {
                        return true
                    }
                }
            }
        }
        false
    }

    /// Tier 3b: Claiming / Box-Line Reduction (row/col -> box).
    static fun step_claiming(cands: inout Span<u16>) -> bool
    spec {
        requires cands.count >= 81
    } {
        for axis in 0..2 {
            let is_row: bool = axis == 0
            for line in 0..9 {
                for d in 1..10 {
                    let bit: u16 = SudokuBoard__digit_bit(d as u8)
                    var bm: u16 = 0
                    var sb: usize = 0
                    for i in 0..9 {
                        let p: usize = is_row ? (line * 9 + i) : (i * 9 + line)
                        if (cands[p] & bit) != 0 {
                            sb = ((p / 9) / 3) * 3 + ((p % 9) / 3)
                            bm |= (1 as u16) << (sb as u16)
                        }
                    }
                    if bm != 0 && (bm & (bm - 1)) == 0 && sb < 9 {
                        if SudokuGrader.prune_box_outside_line(box_id: sb, is_row: is_row, line: line, bit: bit, &cands) {
                            return true
                        }
                    }
                }
            }
        }
        false
    }

    static fun prune_pair_in_unit(
        kind: u8,
        unit: usize,
        skip_a: usize,
        skip_b: usize,
        pm: u16,
        cands: inout Span<u16>,
    ) -> bool
    spec {
        requires unit < 9 && cands.count >= 81
    } {
        let inv: u16 = ~pm
        var changed: bool = false
        for idx in 0..9 {
            if idx != skip_a && idx != skip_b {
                let p: usize = SudokuGrader.unit_cell(kind: kind, unit: unit, idx: idx)
                if (cands[p] & pm) != 0 {
                    cands[p] = cands[p] & inv
                    changed = true
                }
            }
        }
        changed
    }

    /// Tier 4a: Naked Pairs across all 27 units.
    static fun step_naked_pair(cands: inout Span<u16>) -> bool
    spec {
        requires cands.count >= 81
    } {
        for kind in 0..3 {
            for unit in 0..9 {
                for i in 0..8 {
                    let mi: u16 = cands[SudokuGrader.unit_cell(kind: kind as u8, unit: unit, idx: i)]
                    if SudokuBoard__popcount9(mi) == 2 {
                        for j in (i + 1)..9 {
                            if cands[SudokuGrader.unit_cell(kind: kind as u8, unit: unit, idx: j)] == mi {
                                if SudokuGrader.prune_pair_in_unit(kind: kind as u8, unit: unit, skip_a: i, skip_b: j, pm: mi, &cands) {
                                    return true
                                }
                            }
                        }
                    }
                }
            }
        }
        false
    }

    static fun unit_digit_pos_mask(kind: u8, unit: usize, bit: u16, _ cands: Span<u16>) -> u16
    spec {
        requires unit < 9 && cands.count >= 81
    } {
        var m: u16 = 0
        for idx in 0..9 {
            if (cands[SudokuGrader.unit_cell(kind: kind, unit: unit, idx: idx)] & bit) != 0 {
                m |= (1 as u16) << (idx as u16)
            }
        }
        m
    }

    static fun restrict_hidden_pair(kind: u8, unit: usize, pos_mask: u16, pair_bits: u16, cands: inout Span<u16>) -> bool
    spec {
        requires unit < 9 && cands.count >= 81
    } {
        var changed: bool = false
        for idx in 0..9 {
            if (pos_mask & ((1 as u16) << (idx as u16))) != 0 {
                let p: usize = SudokuGrader.unit_cell(kind: kind, unit: unit, idx: idx)
                if (cands[p] & ~pair_bits) != 0 {
                    cands[p] = cands[p] & pair_bits
                    changed = true
                }
            }
        }
        changed
    }

    /// Tier 4b: Hidden Pairs across all 27 units.
    static fun step_hidden_pair(cands: inout Span<u16>) -> bool
    spec {
        requires cands.count >= 81
    } {
        for kind in 0..3 {
            for unit in 0..9 {
                for d1 in 1..9 {
                    let b1: u16 = SudokuBoard__digit_bit(d1 as u8)
                    let m1: u16 = SudokuGrader.unit_digit_pos_mask(kind: kind as u8, unit: unit, bit: b1, cands)
                    if SudokuGrader.popcount_low9(m1) == 2 {
                        for d2 in (d1 + 1)..10 {
                            let b2: u16 = SudokuBoard__digit_bit(d2 as u8)
                            if SudokuGrader.unit_digit_pos_mask(kind: kind as u8, unit: unit, bit: b2, cands) == m1 {
                                if SudokuGrader.restrict_hidden_pair(kind: kind as u8, unit: unit, pos_mask: m1, pair_bits: b1 | b2, &cands) {
                                    return true
                                }
                            }
                        }
                    }
                }
            }
        }
        false
    }

    static fun line_digit_mask(is_row: bool, line: usize, bit: u16, _ cands: Span<u16>) -> u16
    spec {
        requires line < 9 && cands.count >= 81
    } {
        var mask: u16 = 0
        for i in 0..9 {
            let p: usize = is_row ? (line * 9 + i) : (i * 9 + line)
            if (cands[p] & bit) != 0 {
                mask |= (1 as u16) << (i as u16)
            }
        }
        mask
    }

    static fun apply_x_wing_elims(is_row: bool, l1: usize, l2: usize, m1: u16, bit: u16, cands: inout Span<u16>) -> bool
    spec {
        requires cands.count >= 81
    } {
        let inv: u16 = ~bit
        var changed: bool = false
        for cross in 0..9 {
            if (m1 & ((1 as u16) << (cross as u16))) != 0 {
                for other in 0..9 {
                    if other != l1 && other != l2 {
                        let p: usize = is_row ? (other * 9 + cross) : (cross * 9 + other)
                        if (cands[p] & bit) != 0 {
                            cands[p] = cands[p] & inv
                            changed = true
                        }
                    }
                }
            }
        }
        changed
    }

    /// Tier 5a: X-Wing across rows and columns.
    static fun step_x_wing(cands: inout Span<u16>) -> bool
    spec {
        requires cands.count >= 81
    } {
        for axis in 0..2 {
            let is_row: bool = axis == 0
            for d in 1..10 {
                let bit: u16 = SudokuBoard__digit_bit(d as u8)
                for l1 in 0..8 {
                    let m1: u16 = SudokuGrader.line_digit_mask(is_row: is_row, line: l1, bit: bit, cands)
                    if SudokuGrader.popcount_low9(m1) == 2 {
                        for l2 in (l1 + 1)..9 {
                            if SudokuGrader.line_digit_mask(is_row: is_row, line: l2, bit: bit, cands) == m1 {
                                if SudokuGrader.apply_x_wing_elims(is_row: is_row, l1: l1, l2: l2, m1: m1, bit: bit, &cands) {
                                    return true
                                }
                            }
                        }
                    }
                }
            }
        }
        false
    }

    static fun apply_xy_wing_elims(w1: usize, w2: usize, z_bit: u16, cands: inout Span<u16>) -> bool
    spec {
        requires cands.count >= 81
    } {
        let inv: u16 = ~z_bit
        var changed: bool = false
        for target in 0..81 {
            if target != w1 && target != w2 && (cands[target] & z_bit) != 0 {
                if SudokuGrader.peers_see(target, w1) && SudokuGrader.peers_see(target, w2) {
                    cands[target] = cands[target] & inv
                    changed = true
                }
            }
        }
        changed
    }

    /// Tier 5b: XY-Wing (bivalue pivot AB seeing bivalue wings AC and BC -> prune C from common peers).
    static fun step_xy_wing(cands: inout Span<u16>) -> bool
    spec {
        requires cands.count >= 81
    } {
        for pivot in 0..81 {
            let mp: u16 = cands[pivot]
            if SudokuBoard__popcount9(mp) != 2 {
                continue
            }
            for w1 in 0..81 {
                if !SudokuGrader.peers_see(pivot, w1) {
                    continue
                }
                let m1: u16 = cands[w1]
                if SudokuBoard__popcount9(m1) != 2 || SudokuBoard__popcount9(mp & m1) != 1 {
                    continue
                }
                let z_bit: u16 = m1 & ~mp
                let needed_w2: u16 = (mp & ~m1) | z_bit
                for w2 in (w1 + 1)..81 {
                    if cands[w2] == needed_w2 && SudokuGrader.peers_see(pivot, w2) {
                        if SudokuGrader.apply_xy_wing_elims(w1: w1, w2: w2, z_bit: z_bit, &cands) {
                            return true
                        }
                    }
                }
            }
        }
        false
    }

    static fun count_empty(_ grid: Span<u8>) -> u32
    spec {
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

    static fun step_hierarchy(grid: inout Span<u8>, cands: inout Span<u16>) -> u32
    spec {
        requires grid.count >= 81 && cands.count >= 81
    } {
        if SudokuGrader.step_naked_single(&grid, &cands) {
            return 1
        }
        if SudokuGrader.step_hidden_single(&grid, &cands) {
            return 2
        }
        if SudokuGrader.step_pointing(&cands) || SudokuGrader.step_claiming(&cands) {
            return 3
        }
        if SudokuGrader.step_naked_pair(&cands) || SudokuGrader.step_hidden_pair(&cands) {
            return 4
        }
        if SudokuGrader.step_x_wing(&cands) || SudokuGrader.step_xy_wing(&cands) {
            return 5
        }
        0
    }

    /// Grades `puzzle` across Tiers 1..5; on stall returns `(6 << 16) | score` with `work_grid`
    /// holding the residual stalled grid for exact propagation-guided T&E guess counting.
    pub static fun grade_logic(_ puzzle: Span<u8>, work_grid: inout Span<u8>, cands: inout Span<u16>) -> u32
    spec {
        requires puzzle.count >= 81 && work_grid.count >= 81 && cands.count >= 81
    } {
        if !SudokuGrader.init_state(puzzle, &work_grid, &cands) {
            return 0
        }
        var max_tier: u32 = 1
        var score: u32 = 0
        var opening_singles: u32 = 0
        var hit_hard: bool = false
        for _ in 0..280 {
            if SudokuGrader.count_empty(work_grid) == 0 {
                return (max_tier << 16) | (score & 0xFFFF)
            }
            let t: u32 = SudokuGrader.step_hierarchy(&work_grid, &cands)
            if t == 0 {
                break
            }
            if t > max_tier {
                max_tier = t
            }
            if t == 1 && !hit_hard {
                opening_singles = opening_singles +% 1
            }
            if t >= 3 {
                hit_hard = true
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
        let rem: u32 = SudokuGrader.count_empty(work_grid)
        if rem == 0 {
            return (max_tier << 16) | (score & 0xFFFF)
        }
        let early_bonus: u32 = opening_singles < 12 ? ((12 - opening_singles) *% 6) : 0
        (6 << 16) | ((score +% 220 +% rem *% 4 +% early_bonus) & 0xFFFF)
    }
}
