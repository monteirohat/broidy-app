import XCTest

/// The app in another of its languages, screen after screen, each shot: to
/// see that its words fit where they're put. Not one of the tests: it's
/// run when `LANGUAGE_TOUR` names a folder for the shots, in the language
/// `MEDIA_LANGUAGE` asks for ("pt-BR"), its words read from the string
/// catalog `MEDIA_CATALOG` (a copy of it outside Desktop and Documents,
/// which the test can't read):
///
///     cp Broidy/Localizable.xcstrings /tmp/catalog.xcstrings
///     TEST_RUNNER_LANGUAGE_TOUR=/tmp/tour TEST_RUNNER_MEDIA_LANGUAGE=pt-BR \
///     TEST_RUNNER_MEDIA_CATALOG=/tmp/catalog.xcstrings \
///     xcodebuild -project Broidy.xcodeproj -scheme Broidy \
///         -destination 'platform=iOS Simulator,name=iPad Air 11-inch (M4)' \
///         -only-testing:BroidyUITests/LanguageTour test
@MainActor
final class LanguageTour: XCTestCase {
    private var app: XCUIApplication!
    private var folder: URL!
    private var words: [String: String] = [:]
    private var shots = 0

    override func setUp() async throws {
        let asked = ProcessInfo.processInfo.environment
        guard let folder = asked["LANGUAGE_TOUR"] else {
            throw XCTSkip("Only to look at the app in another language: LANGUAGE_TOUR")
        }
        self.folder = URL(fileURLWithPath: folder)
        let language = asked["MEDIA_LANGUAGE"] ?? "pt-BR"
        if let catalog = asked["MEDIA_CATALOG"],
           let file = try? Data(contentsOf: URL(fileURLWithPath: catalog)),
           let read = try? JSONSerialization.jsonObject(with: file) as? [String: Any],
           let strings = read["strings"] as? [String: [String: Any]] {
            for (english, entry) in strings {
                let unit = ((entry["localizations"] as? [String: Any])?[language] as? [String: Any])?["stringUnit"] as? [String: Any]
                if let said = unit?["value"] as? String {
                    words[english] = said
                }
            }
        }
        // (On, whatever isn't where it's looked for: what can be seen is.)
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments = [
            "-AppleLanguages", "(\(language))", "-AppleLocale", language.replacingOccurrences(of: "-", with: "_"),
            "-unit", "mm", "-recentShapes", "()", "-ownShapes", "()", "-rulers", "NO",
            "-recentThreads", "()", "-threadChart", "Basic", "-ownThreads", "()",
            "-exportFormats", "(dst)", "-freshDesigns", "-appearance", "light",
        ]
        app.launch()
    }

    /// What's on the screen, as "<n>-`name`.png".
    private func shoot(_ name: String) {
        sleep(1)
        shots += 1
        let png = XCUIScreen.main.screenshot().pngRepresentation
        try? png.write(to: folder.appendingPathComponent(String(format: "%02d-%@.png", shots, name)))
    }

    private func t(_ english: String) -> String { words[english] ?? english }

    /// The button the app calls `english` (or that's known by it), the one
    /// on top where there are more of them.
    private func button(_ english: String) -> XCUIElement {
        let all = app.buttons.matching(NSPredicate(format: "identifier == %@ OR label == %@", english, t(english)))
        return all.allElementsBoundByIndex.last { $0.isHittable } ?? all.firstMatch
    }

    /// Taps what's there of these, the first of them found.
    private func tapFirst(_ english: [String]) {
        for name in english where button(name).exists {
            button(name).tap()
            return
        }
    }

    /// A menu of the tools (or of the threads) put away: a tap by the
    /// right edge, off the hoop and clear of the bars.
    private func away() {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.985, dy: 0.5)).tap()
        sleep(1)
    }

    func testEveryScreenInTheLanguageAsked() {
        // Home, and what's opened from it.
        shoot("home")
        button("Settings").tap()
        shoot("settings")
        tapFirst(["Done"])
        if button("about-app").exists {
            button("about-app").tap()
            shoot("about")
            tapFirst(["Done"])
        }
        let new = app.buttons["new-design-center"].exists ? app.buttons["new-design-center"] : app.buttons["new-design-bar"]
        new.tap()
        shoot("new-design")
        button("Create").tap()
        sleep(1)
        shoot("editor")

        // The tools behind each of the palette's (held down).
        for tool in ["Running stitch", "Satin stitch", "Fill stitch", "Pen", "Eraser"] {
            button(tool).press(forDuration: 0.9)
            shoot("tools-\(tool)")
            away()
        }

        // A shape, and the stitches it can be sewn in.
        button("Shapes").tap()
        shoot("shapes")
        if app.buttons["shape-heart"].waitForExistence(timeout: 5) {
            app.buttons["shape-heart"].tap()
        }
        shoot("picked")
        button("Stitches").tap()
        let panel = app.descendants(matching: .any)["stitch-panel"]
        for kind in ["Fill", "Satin", "Run", "Contour", "Blanket", "Appliqué", "Meander", "Ripple", "Cross-stitch", "Tartan", "Motif", "Manual"] {
            let tile = panel.buttons.matching(NSPredicate(format: "label == %@", t(kind))).firstMatch
            guard tile.exists else { continue }
            tile.tap()
            shoot("stitch-\(kind)")
            panel.swipeUp()
            shoot("stitch-\(kind)-below")
            panel.swipeDown()
        }
        panel.buttons.matching(NSPredicate(format: "label == %@", t("Fill"))).firstMatch.tap()
        button("Stitches").tap()

        // The other panels.
        button("Sequence").tap()
        shoot("sequence")
        button("Sequence").tap()
        button("Design settings").tap()
        shoot("design-settings")
        // (Its lower part: the right side, scrolled.)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.75))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.3)))
        shoot("design-settings-below")
        button("Design settings").tap()
        button("Layers").tap()
        shoot("layers")
        button("Layers").tap()

        // Threads.
        button("Thread color").tap()
        shoot("threads")
        away()

        // A fill sewn as a sashiko.
        button("Stitches").tap()
        panel.buttons.matching(NSPredicate(format: "label == %@", t("Fill"))).firstMatch.tap()
        if app.buttons["sashiko-button"].waitForExistence(timeout: 5) {
            app.buttons["sashiko-button"].tap()
            shoot("sashiko")
            tapFirst(["Cancel"])
        }
        button("Stitches").tap()

        // Lettering.
        button("Type").tap()
        shoot("lettering")
        tapFirst(["Close"])

        // The bars of the tools that have one.
        button("Running stitch").press(forDuration: 0.9)
        app.buttons["tool-border"].tap()
        shoot("border")
        button("Eraser").press(forDuration: 0.9)
        if app.buttons["tool-scissors"].exists { app.buttons["tool-scissors"].tap() }
        shoot("scissors")
        button("Pen").tap()
        shoot("pen")
        button("Select").tap()
        app.buttons["zoom-toggle"].tap()
        shoot("zoom")
        app.buttons["zoom-toggle"].tap()

        // The design's details, the player, and export.
        app.buttons["design-details"].tap()
        shoot("details")
        tapFirst(["Cancel", "Done"])
        app.buttons["view-player"].tap()
        sleep(3)
        shoot("player")
        tapFirst(["Close player"])
        button("Export").tap()
        shoot("export")
        tapFirst(["Close"])
    }
}
