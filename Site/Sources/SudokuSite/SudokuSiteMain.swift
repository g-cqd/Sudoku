internal import AmpersandCore
internal import Esperluette
internal import Foundation

/// Reactive Ampersand signals compiled into `sudoku-app.js` via `AmpersandCompiler`.
enum SudokuSignals {
    static let difficulty = Signal("difficulty", initial: 1)
    static let isSolved = Signal("isSolved", initial: false)

    static var liveIR: LiveIR {
        LiveIR(
            signals: [
                difficulty.decl,
                isSolved.decl
            ],
            derived: [],
            bindings: [
                .classToggle(bindingID: "sudoku", token: SudokuTheme.sdSolved, when: isSolved.node)
            ]
        )
    }
}

@main
struct SudokuSite: Site {
    var configuration: SiteConfiguration {
        SiteConfiguration(
            title: "Sudoku",
            summary: "Minimalist 9×9 Sudoku compiled from al to WebAssembly.",
            host: "g-cqd.github.io",
            baseURL: "https://g-cqd.github.io/Sudoku",
            locales: [.english],
            styleSheet: SudokuTheme.styleSheet
        ) {
            $0.hosting = .githubPages
            $0.cssOptimization = CSSOptimizationOptions(
                pruneUnusedRules: false,
                pruneUnusedVariables: false,
                factorDeclarations: true,
                bundling: .inlineOnly,
                compactClasses: false,
                preservedClasses: SudokuTheme.dynamicClasses,
                preservedVariables: SudokuTheme.dynamicVariables
            )
            $0.features.optimizeSVGs = false
        }
    }

    @Routes
    func routes(in _: SiteBuildContext) throws -> [SitePageEntry] {
        SudokuHomePage()
    }

    func artifacts(in _: SiteBuildContext) throws -> [SiteArtifact] {
        [
            SiteArtifact.customOutput(paths: ["sudoku-app.js"]) { ctx in
                let compiled = AmpersandCompiler.compile(
                    SudokuSignals.liveIR,
                    bundleKernel: true,
                    extraFeatures: []
                )
                let fullJS = compiled.javascript + "\n" + SudokuWasmClient.controllerJS
                let dst = URL(fileURLWithPath: ctx.outputDirectory).appendingPathComponent("sudoku-app.js")
                try Data(fullJS.utf8).write(to: dst)
            }
        ]
    }
}

@Page("/")
struct SudokuHomePage: Page {
    var metadata: PageMetadata {
        PageMetadata(
            title: "Sudoku",
            description: "Minimalist 9×9 Sudoku powered by al WebAssembly."
        )
    }

    var body: some View {
        header(id: "page-header") {
            div(classes: .class(SudokuTheme.sudokuBanner)) {
                rawHTML(
                    """
                    <h1>
                      <picture id="sudoku-logo">
                        <source srcset="logo-n.svg, logo-wn.svg 2x">
                        <img id="main-logo" src="logo-wn.svg" alt="SUDOKU – 数独" width="749" height="533" draggable="false">
                      </picture>
                    </h1>
                    """,
                    markdownFallback: "# SUDOKU – 数独"
                )
            }
        }
        main(id: "page-content") {
            article(id: "sudoku", .custom("data-es-b", "sudoku")) {
                section(classes: .class(SudokuTheme.sdBody)) {
                    div(classes: .class(SudokuTheme.sdGrid), .custom("role", "grid")) {
                        for region in 0 ..< 9 {
                            regionBox(region)
                        }
                    }
                    .ariaLabel("Sudoku")
                }
                aside(classes: .class(SudokuTheme.sdPanel)) {
                    div(classes: .class(SudokuTheme.sdPanBlock)) {
                        label(for: "sd-complexity", classes: .class(SudokuTheme.sdLabel)) {
                            span("Difficulty", classes: .class(SudokuTheme.sdSpLabel))
                            input(
                                type: "number",
                                id: "sd-complexity",
                                classes: .class(SudokuTheme.sdPanInput),
                                .custom("min", "1"),
                                .custom("max", "10"),
                                .custom("value", "1"),
                                .custom("inputmode", "numeric"),
                                .custom("autocomplete", "off")
                            )
                        }
                        div(classes: .class(SudokuTheme.sdLabelWrap)) {
                            button(
                                type: .button,
                                id: "sd-btn-dec",
                                classes: .class(SudokuTheme.sdButton),
                                .custom("aria-label", "Decrease difficulty")
                            ) { "-" }
                            button(
                                type: .button,
                                id: "sd-btn-inc",
                                classes: .class(SudokuTheme.sdButton),
                                .custom("aria-label", "Increase difficulty")
                            ) { "+" }
                        }
                    }
                }
            }
        }
        footer(id: "page-footer") {}
        rawHTML(
            """
            <script type="module" src="sudoku-app.js"></script>
            """,
            markdownFallback: ""
        )
    }

    private func regionBox(_ region: Int) -> HTMLFlow {
        let rx = region % 3
        let ry = region / 3
        return HTMLFlow {
            div(classes: .class(SudokuTheme.sdRegion), .custom("role", "rowgroup")) {
                for cell in 0 ..< 9 {
                    let x = rx * 3 + (cell % 3)
                    let y = ry * 3 + (cell / 3)
                    let pos = y * 9 + x
                    div(classes: .class(SudokuTheme.sdCell)) {
                        input(
                            type: "text",
                            id: "sd-\(x)-\(y)",
                            classes: .class(SudokuTheme.sdInput),
                            .custom("inputmode", "numeric"),
                            .custom("pattern", "[1-9]"),
                            .custom("maxlength", "1"),
                            .custom("autocomplete", "off"),
                            .custom("aria-label", "Row \(y + 1), Column \(x + 1)"),
                            .custom("data-pos", "\(pos)"),
                            .custom("data-x", "\(x)"),
                            .custom("data-y", "\(y)")
                        )
                    }
                }
            }
        }
    }
}
