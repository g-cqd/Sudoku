internal import Esperluette

/// Scoped CSS tokens faithfully preserving the original Sudoku visual design
/// (`#F1EEEA` warm paper, `#6d5b50` espresso accent, `#afa49d` muted clue ink, `#dcd9d4` rules,
/// translucent white cells and side panel, `7.5rem` logo, `40×40px` cells, `3px` box gaps).
@CSSTokens(
    "sudoku-banner",
    "sd-body",
    "sd-grid",
    "sd-region",
    "sd-cell",
    "sd-input",
    "sd-readonly",
    "sd-conflict",
    "sd-solved",
    "sd-panel",
    "sd-pan-block",
    "sd-label",
    "sd-sp-label",
    "sd-label-wrap",
    "sd-pan-input",
    "sd-button"
)
enum SudokuTheme {
    /// Dynamic classes toggled at runtime by `sudoku-app.js` / Ampersand signals.
    static let dynamicClasses: Set<String> = [
        sdReadonly.name,
        sdConflict.name,
        sdSolved.name
    ]

    /// CSS variables preserved through CSS optimization.
    static let dynamicVariables: Set<String> = [
        "--head-stack",
        "--body-stack",
        "--accent",
        "--bg",
        "--surface",
        "--border",
        "--muted",
        "--focus"
    ]

    static var styleSheet: StyleSheet {
        StyleSheet {
            Layer(.reset) {
                Rule(.raw("*, ::after, ::before")) {
                    boxSizing(.borderBox)
                }
                Rule(.raw("html, body")) {
                    margin(0.px)
                    padding(0.px)
                }
                Rule(.raw("source")) {
                    display(.none)
                }
                Rule(.raw("input:focus, button:focus-visible")) {
                    custom("outline", "none")
                }
            }

            Layer(.tokens) {
                Rule(.raw(":root, input, button")) {
                    custom(
                        "--head-stack",
                        "'Inter Display V', 'Inter Display', 'Inter V', 'Inter', -apple-system, BlinkMacSystemFont, 'Helvetica Neue', Helvetica, sans-serif"
                    )
                    custom(
                        "--body-stack",
                        "'Inter V', 'Inter', 'Inter Display V', 'Inter Display', -apple-system, BlinkMacSystemFont, 'Helvetica Neue', Helvetica, sans-serif"
                    )
                    custom("--accent", "#6d5b50")
                    custom("--bg", "#F1EEEA")
                    custom("--surface", "rgba(255, 255, 255, 0.5)")
                    custom("--border", "#dcd9d4")
                    custom("--muted", "#afa49d")
                    custom("--focus", "hsla(23, 10%, 55%, 1)")
                    fontSize(16.px)
                    fontWeight(.regular)
                    letterSpacing(-0.033.rem)
                    lineHeight(1.5)
                    custom("font-family", "var(--body-stack)")
                }
            }

            Layer(.base) {
                Rule(.raw("body")) {
                    custom("background-color", "var(--bg)")
                    maxWidth(100.pct)
                }
                Rule(.raw("h1, h2, h3, h4, h5, h6")) {
                    custom("font-family", "var(--head-stack)")
                    letterSpacing(-0.011.rem)
                }
                Rule(.raw("#page-header, #page-content")) {
                    margin(0.px)
                    width(100.pct)
                }
                Rule(.raw("#page-header")) {
                    position(.relative)
                }
                Rule(.raw(".sudoku-banner, #sudoku")) {
                    custom("margin", "0 auto")
                    maxWidth(80.vw)
                    custom("width", "70ch")
                }
                Rule(sudokuBanner) {
                    padding(.block, 3.rem)
                    padding(.inline, 0.px)
                }
                Rule(.raw(".sudoku-banner h1")) {
                    margin(0.px)
                    lineHeight(0)
                    fontSize(1.rem)
                }
                Rule(.raw(".sudoku-banner img")) {
                    height(.auto)
                    width(7.5.rem)
                    custom("-webkit-user-select", "none")
                    custom("user-select", "none")
                    custom("-webkit-user-drag", "none")
                }
                Rule(.raw("picture")) {
                    display(.block)
                    lineHeight(0)
                    custom("width", "min-content")
                }
            }

            Layer(.components) {
                Rule(.raw("#sudoku")) {
                    display(.flex)
                    custom("flex-flow", "row wrap")
                    alignItems(.flexStart)
                }
                Rule(.raw(".sd-grid, .sd-region, .sd-cell, .sd-input")) {
                    custom("-webkit-user-select", "none")
                    custom("-moz-user-select", "none")
                    custom("user-select", "none")
                }
                // Fixed original typo `grid-template-rows: repear(3, min-content)` -> `repeat(3, min-content)`
                Rule(.raw(".sd-grid, .sd-region")) {
                    display(.grid)
                    custom("grid-auto-flow", "row dense")
                    custom("grid-template-columns", "repeat(3, min-content)")
                    custom("grid-template-rows", "repeat(3, min-content)")
                }
                Rule(sdGrid) {
                    columnGap(3.px)
                    rowGap(3.px)
                    custom("flex", "0 1 auto")
                    custom("margin", "0 1.5rem 1.5rem 0")
                    custom("max-width", "calc(80vw - 12px)")
                }
                Rule(sdPanel) {
                    custom("flex", "0 1 auto")
                    height(.auto)
                    margin(.blockEnd, 1.rem)
                }
                Rule(sdPanBlock) {
                    display(.block)
                    custom("background-color", "var(--surface)")
                    custom("border", "2px solid var(--border)")
                    borderRadius(0.5.rem)
                    padding(1.25.rem)
                    custom("transition", "border-color 180ms ease")
                }
                Rule(.raw("#sudoku.sd-solved .sd-pan-block")) {
                    custom("border-color", "var(--accent)")
                }
                Rule(sdRegion) {
                    custom("border", "1px solid var(--border)")
                    columnGap(0.px)
                    rowGap(0.px)
                }

                // Exact outer rounded corners of the 9×9 board
                Rule(.raw(".sd-region:first-child")) {
                    custom("border-top-left-radius", "0.5rem")
                }
                Rule(.raw(".sd-region:first-child .sd-cell:first-child, .sd-region:first-child .sd-cell:first-child .sd-input, .sd-region:first-child .sd-cell:first-child:focus-within::before")) {
                    custom("border-top-left-radius", "0.45rem")
                }
                Rule(.raw(".sd-region:nth-child(3)")) {
                    custom("border-top-right-radius", "0.5rem")
                }
                Rule(.raw(".sd-region:nth-child(3) .sd-cell:nth-child(3), .sd-region:nth-child(3) .sd-cell:nth-child(3) .sd-input, .sd-region:nth-child(3) .sd-cell:nth-child(3):focus-within::before")) {
                    custom("border-top-right-radius", "0.45rem")
                }
                Rule(.raw(".sd-region:nth-child(7)")) {
                    custom("border-bottom-left-radius", "0.5rem")
                }
                Rule(.raw(".sd-region:nth-child(7) .sd-cell:nth-child(7), .sd-region:nth-child(7) .sd-cell:nth-child(7) .sd-input, .sd-region:nth-child(7) .sd-cell:nth-child(7):focus-within::before")) {
                    custom("border-bottom-left-radius", "0.45rem")
                }
                Rule(.raw(".sd-region:last-child")) {
                    custom("border-bottom-right-radius", "0.5rem")
                }
                Rule(.raw(".sd-region:last-child .sd-cell:last-child, .sd-region:last-child .sd-cell:last-child .sd-input, .sd-region:last-child .sd-cell:last-child:focus-within::before")) {
                    custom("border-bottom-right-radius", "0.45rem")
                }

                // Exact 40×40px responsive square cells
                Rule(.raw(".sd-cell, .sd-input")) {
                    height(40.px)
                    width(40.px)
                    custom("max-width", "calc((80vw - 12px) / 9)")
                    custom("max-height", "calc((80vw - 12px) / 9)")
                    overflow(.hidden)
                    position(.relative)
                }
                Rule(sdCell) {
                    lineHeight(0)
                }
                // Fixed: `pointer-events: none` ensures the 2px focus frame never intercepts cell clicks
                Rule(.raw(".sd-cell:focus-within::before")) {
                    custom("content", "''")
                    custom("border", "2px solid var(--focus)")
                    display(.block)
                    custom("height", "calc(100% + 2px)")
                    position(.absolute)
                    custom("top", "-1px")
                    custom("left", "-1px")
                    custom("width", "calc(100% + 2px)")
                    zIndex(10)
                    custom("pointer-events", "none")
                }

                Rule(sdInput) {
                    custom("-webkit-appearance", "none")
                    custom("-moz-appearance", "textfield")
                    custom("appearance", "none")
                    custom("background-color", "var(--surface)")
                    borderRadius(0.px)
                    custom("border", "1px solid var(--border)")
                    custom("color", "var(--accent)")
                    custom("font-family", "var(--head-stack)")
                    letterSpacing(-0.011.rem)
                    fontSize(1.5.rem)
                    fontWeight(.bold)
                    lineHeight(0)
                    margin(0.px)
                    overflow(.hidden)
                    padding(0.px)
                    position(.relative)
                    textAlign(.center)
                    custom("caret-color", "transparent")
                    cursor(.pointer)
                }
                Rule(.raw(".sd-input.sd-readonly")) {
                    custom("color", "var(--muted)")
                }
                Rule(.raw(".sd-input.sd-readonly:focus")) {
                    custom("border-color", "var(--border)")
                }
                Rule(.raw(".sd-input.sd-conflict")) {
                    custom("background-color", "rgba(109, 91, 80, 0.14)")
                }
                Rule(.raw(".sd-input::-webkit-outer-spin-button, .sd-pan-input::-webkit-outer-spin-button, .sd-input::-webkit-inner-spin-button, .sd-pan-input::-webkit-inner-spin-button")) {
                    custom("-webkit-appearance", "none")
                    margin(0.px)
                }

                // Side panel controls (exact original layout & typography)
                Rule(.raw(".sd-label, .sd-label > *")) {
                    textAlign(.right)
                }
                Rule(.raw(".sd-label > *")) {
                    margin(.inlineStart, .auto)
                    margin(.inlineEnd, 0.px)
                }
                Rule(sdSpLabel) {
                    custom("color", "var(--muted)")
                    display(.block)
                    fontWeight(.extraBold)
                    fontSize(0.6.rem)
                    custom("font-style", "normal")
                    letterSpacing(0.2.rem)
                    textTransform(.uppercase)
                }
                Rule(sdLabelWrap) {
                    display(.flex)
                    justifyContent(.spaceBetween)
                    margin(.blockStart, 0.5.rem)
                    width(100.pct)
                }
                Rule(.raw(".sd-label-wrap > :first-child")) {
                    margin(.inlineEnd, 1.rem)
                }
                Rule(sdPanInput) {
                    custom("-webkit-appearance", "none")
                    custom("-moz-appearance", "textfield")
                    custom("appearance", "none")
                    backgroundColor(.transparent)
                    custom("border", "0")
                    custom("color", "var(--accent)")
                    display(.block)
                    fontSize(2.rem)
                    fontWeight(.bold)
                    height(.auto)
                    lineHeight(1)
                    custom("margin", "0.5rem 0 0 0")
                    padding(0.px)
                    width(100.pct)
                    custom("max-width", "none")
                    custom("max-height", "none")
                }
                Rule(sdButton) {
                    custom("-webkit-appearance", "none")
                    custom("background-color", "var(--accent)")
                    borderRadius(0.2.rem)
                    custom("border", "2px solid var(--accent)")
                    custom("color", "white")
                    display(.block)
                    fontSize(1.5.rem)
                    custom("font-feature-settings", "'case'")
                    fontWeight(.bold)
                    height(2.5.rem)
                    lineHeight(0)
                    width(2.5.rem)
                    textAlign(.center)
                    padding(0.px)
                    cursor(.pointer)
                }
                Rule(.raw(".sd-button:active:not(:disabled)")) {
                    backgroundColor(.transparent)
                    custom("color", "var(--accent)")
                }
                Rule(.raw(".sd-button:disabled")) {
                    opacity(0.45)
                    cursor(.default)
                }
            }
        }
    }
}
