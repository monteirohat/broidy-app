import XCTest

/// The README's pictures and short films (`docs/media`), and the App
/// Store's: designs made as anyone would make them, shot along the way, on
/// whichever iPad and in whichever of the app's languages. Not one of the
/// tests: it runs only when `scripts/readme-media.sh` or
/// `scripts/store-shots.sh` asks for it.
@MainActor
final class ReadmeMedia: XCTestCase {
    private var app: XCUIApplication!
    /// Where the pictures go, and when each film begins and ends.
    private var folder: URL!
    /// The app's words in the language it's shown in, by what they are in
    /// English: none, in English.
    private var words: [String: String] = [:]
    /// It's in Portuguese.
    private var portuguese = false

    override func setUp() async throws {
        let asked = ProcessInfo.processInfo.environment
        guard let folder = asked["README_MEDIA"] else {
            throw XCTSkip("Only for the README's and the App Store's pictures: scripts/readme-media.sh, scripts/store-shots.sh")
        }
        self.folder = URL(fileURLWithPath: folder)
        // In another language than English (`MEDIA_LANGUAGE`, "pt-BR"):
        // what the app's words are in it, from its string catalog
        // (`MEDIA_CATALOG`).
        let language = asked["MEDIA_LANGUAGE"] ?? "en"
        portuguese = language.hasPrefix("pt")
        if language != "en", let catalog = asked["MEDIA_CATALOG"],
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
        continueAfterFailure = false
        app = XCUIApplication()
        // As the tests have it, but in the language asked for: millimetres,
        // nothing left from before.
        app.launchArguments = [
            "-AppleLanguages", "(\(language))", "-AppleLocale", language.replacingOccurrences(of: "-", with: "_"),
            "-unit", "mm", "-recentShapes", "()", "-ownShapes", "()",
            "-rulers", "NO", "-recentThreads", "()", "-threadChart", "Basic", "-ownThreads", "()",
            "-exportFormats", "(dst)", "-freshDesigns", "-appearance", "light",
        ]
        app.launch()
    }

    // MARK: Shooting

    /// What's on the screen, as `name`.png.
    private func shoot(_ name: String) {
        // (Once what was asked has settled.)
        sleep(1)
        let png = XCUIScreen.main.screenshot().pngRepresentation
        try? png.write(to: folder.appendingPathComponent("\(name).png"))
    }

    /// What's done in `scene` is to be a film called `name`: when it
    /// begins and when it ends are written down, to cut it out of the
    /// screen as it's filmed.
    private func film(_ name: String, _ scene: () -> Void) {
        let start = Date().timeIntervalSince1970
        scene()
        // (A moment more, to see how it ends.)
        sleep(1)
        let line = "\(name) \(start) \(Date().timeIntervalSince1970)\n"
        let marks = folder.appendingPathComponent("films.txt")
        if let handle = try? FileHandle(forWritingTo: marks) {
            handle.seekToEndOfFile()
            handle.write(Data(line.utf8))
            try? handle.close()
        } else {
            try? Data(line.utf8).write(to: marks)
        }
    }

    // MARK: Doing

    /// What the app calls `english` in its language.
    private func t(_ english: String) -> String { words[english] ?? english }

    /// The button the app calls `english` (or that's known by it), the
    /// one on top where there are more of them (a panel's over a sheet's).
    private func button(_ english: String) -> XCUIElement {
        let all = app.buttons.matching(NSPredicate(format: "identifier == %@ OR label == %@", english, t(english)))
        return all.allElementsBoundByIndex.last { $0.isHittable } ?? all.firstMatch
    }

    private var canvas: XCUIElement { app.descendants(matching: .any)["canvas"] }
    private var picked: String { canvas.value as? String ?? "" }

    /// The number in "816 stitches", in the title.
    private var stitchCount: Int {
        let said = app.buttons["design-details"].label.components(separatedBy: ", ").last ?? ""
        return Int((said.split(separator: " ").first ?? "").filter(\.isNumber)) ?? -1
    }

    /// A place in the hoop, mm from its middle: a 100 mm hoop, as it's
    /// shown to begin with, as large as fits 40 points in from the sides
    /// and 90 from the top and bottom, about the middle of the screen.
    private func at(_ x: Double, _ y: Double) -> XCUICoordinate {
        let screen = app.windows.firstMatch.frame.size
        let scale = min((screen.width - 80) / 100, (screen.height - 180) / 100)
        return app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: screen.width / 2 + scale * x, dy: screen.height / 2 + scale * y))
    }

    /// A stroke drawn from one place to another (mm), at a pace the eye
    /// can follow.
    private func draw(_ from: (Double, Double), _ to: (Double, Double), pace: CGFloat = 260) {
        at(from.0, from.1).press(forDuration: 0.05, thenDragTo: at(to.0, to.1), withVelocity: XCUIGestureVelocity(pace), thenHoldForDuration: 0.1)
    }

    /// The thread to sew in (and what's picked sewn in it). (The
    /// lettering panel has a button for it of its own, over the tools'.)
    private func thread(_ name: String) {
        button("Thread color").tap()
        let color = app.buttons[t(name)]
        XCTAssertTrue(color.waitForExistence(timeout: 5), "no \(name) thread")
        color.tap()
        XCTAssertTrue(color.waitForNonExistence(timeout: 5), "the threads didn't go away")
    }

    /// A new design called `name`, on the first hoop offered.
    private func newDesign(_ name: String) {
        let new = app.buttons["new-design-center"].exists ? app.buttons["new-design-center"] : app.buttons["new-design-bar"]
        XCTAssertTrue(new.waitForExistence(timeout: 5))
        new.tap()
        let field = app.textFields["design-name"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        // (What it's called to begin with, taken out from its end.)
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 30))
        field.typeText(name)
        button("Create").tap()
        XCTAssertTrue(button("Satin stitch").waitForExistence(timeout: 5), "the editor didn't open")
    }

    /// The hoop shown as `how` says (a button of the zoom bar), and the
    /// bar put away again.
    private func fit(_ how: String) {
        app.buttons["zoom-toggle"].tap()
        let fit = button(how)
        XCTAssertTrue(fit.waitForExistence(timeout: 5), "no \(how)")
        fit.tap()
        app.buttons["zoom-toggle"].tap()
        sleep(1)
    }

    /// Nothing picked: a tap on the bare cloth, with the arrow.
    private func pickNothing() {
        button("Select").tap()
        at(-46, -46).tap()
        XCTAssertEqual(picked, "", "something's still picked")
    }

    // MARK: The pictures

    func testTheREADMEsPicturesAndFilms() {
        // Drawn: a shape is one tap, and a stroke is stitches as it's
        // drawn.
        newDesign(portuguese ? "Jardim" : "Garden")
        film("draw") {
            button("Shapes").tap()
            XCTAssertTrue(app.buttons["shape-flower"].waitForExistence(timeout: 5))
            app.buttons["shape-flower"].tap()
            XCTAssertTrue(app.buttons["shape-flower"].waitForNonExistence(timeout: 5))
            thread("Pink")
            at(0, 0).press(forDuration: 0.3, thenDragTo: at(0, -12))
            pickNothing()
            thread("Green")
            button("Satin stitch").tap()
            draw((0, 9), (0, 38))
            draw((0, 30), (-13, 21))
            draw((0, 33), (13, 25))
            button("Running stitch").tap()
            draw((-40, 39), (40, 39), pace: 420)
        }
        button("Designs").tap()

        // A heart sewn as a sashiko, with a border round it, over a text.
        newDesign(portuguese ? "Coração sashiko" : "Sashiko heart")
        button("Type").tap()
        let field = app.descendants(matching: .any)["lettering-text"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "no lettering panel")
        button("Add to Design").tap()
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        _ = app.keyboards.firstMatch.waitForExistence(timeout: 5)
        // ("Text" taken out: more deletes than it has letters, in case
        // one's lost on the way.)
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8))
        field.typeText("Broidy")
        XCTAssertEqual(picked, "Broidy", "it isn't what was typed")
        button("Font").tap()
        // (The list makes its rows as they come into view: looked for.)
        let search = app.textFields["font-search"]
        XCTAssertTrue(search.waitForExistence(timeout: 5), "no fonts to pick")
        search.tap()
        search.typeText("dancing")
        let font = app.buttons["font-Dancing Script"]
        XCTAssertTrue(font.waitForExistence(timeout: 5), "no Dancing Script")
        font.tap()
        XCTAssertTrue(font.waitForNonExistence(timeout: 5))
        // About 12 mm tall. (A slider's set by where it's touched: near
        // enough, then nearer.)
        let height = app.sliders[t("Height")]
        func tall() -> Double {
            Double((height.value as? String ?? "").prefix { $0.isNumber || $0 == "." || $0 == "," }.replacingOccurrences(of: ",", with: ".")) ?? 0
        }
        var share: CGFloat = 0.2
        for _ in 0..<6 where abs(tall() - 12) > 1 {
            height.adjust(toNormalizedSliderPosition: share)
            share *= tall() > 12 ? 0.85 : 1.15
        }
        thread("Navy")
        // Done typing: the keyboard put away (if it's still there, and
        // not on its way already).
        sleep(1)
        let keys = app.keyboards.buttons
        let hide = [keys["Hide keyboard"], keys["Ocultar teclado"], keys.allElementsBoundByIndex.last].compactMap(\.self).first { $0.exists }
        if let hide, app.windows.firstMatch.frame.contains(CGPoint(x: hide.frame.midX, y: hide.frame.midY)) {
            hide.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        // (Gone from the screen: the simulator may keep it, out of sight.)
        let keyboard = app.keyboards.firstMatch
        let gone = expectation(
            for: NSPredicate { _, _ in !keyboard.exists || keyboard.frame.minY >= self.app.windows.firstMatch.frame.maxY - 1 },
            evaluatedWith: nil
        )
        wait(for: [gone], timeout: 5)
        button("Close").tap()
        button("Select").tap()
        XCTAssertEqual(picked, "Broidy")
        // Down under where the heart goes.
        at(0, 0).press(forDuration: 0.3, thenDragTo: at(0, 33))
        pickNothing()

        button("Shapes").tap()
        XCTAssertTrue(app.buttons["shape-heart"].waitForExistence(timeout: 5))
        app.buttons["shape-heart"].tap()
        XCTAssertTrue(app.buttons["shape-heart"].waitForNonExistence(timeout: 5))
        XCTAssertFalse(picked.isEmpty, "the heart isn't picked")
        thread("Red")
        at(0, 0).press(forDuration: 0.3, thenDragTo: at(0, -6))

        film("sashiko") {
            button("Stitches").tap()
            let open = app.buttons["sashiko-button"]
            XCTAssertTrue(open.waitForExistence(timeout: 5))
            open.tap()
            XCTAssertTrue(app.navigationBars["Sashiko"].waitForExistence(timeout: 5))
            for name in ["seigaiha", "shippo", "kikko", "asanoha"] {
                sleep(1)
                app.buttons["sashiko-\(name)"].tap()
            }
            sleep(1)
            shoot("sashiko")
            app.buttons["sashiko-apply"].tap()
            XCTAssertTrue(app.navigationBars["Sashiko"].waitForNonExistence(timeout: 5))
            button("Stitches").tap()
        }

        // The border, round the heart.
        let unbordered = stitchCount
        button("Running stitch").press(forDuration: 0.9)
        let border = app.buttons["tool-border"]
        XCTAssertTrue(border.waitForExistence(timeout: 5))
        border.tap()
        at(-9, -12).tap()
        let bordered = expectation(for: NSPredicate { _, _ in self.stitchCount > unbordered + 50 }, evaluatedWith: nil)
        wait(for: [bordered], timeout: 5)
        pickNothing()
        shoot("editor")

        // The panels, with the hoop shown in what they and the tools leave
        // clear of it: all of the design in sight.
        button("Layers").tap()
        fit("Fit hoop between the panels")
        shoot("layers")
        // The text's lettering: the text picked, then the type tool.
        app.buttons["layer-check-1"].tap()
        XCTAssertEqual(picked, "Broidy")
        button("Type").tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5), "no lettering panel")
        shoot("lettering")
        button("Close").tap()
        button("Select").tap()
        fit("Fit hoop to screen")
        pickNothing()

        // Sewn, a stitch at a time.
        film("player") {
            app.buttons["view-player"].tap()
            XCTAssertTrue(app.buttons["player-play"].waitForExistence(timeout: 5))
            // (Quicker than it begins: all of it, in a few seconds.)
            app.sliders[t("Speed")].adjust(toNormalizedSliderPosition: 0.85)
            sleep(4)
            // (To the end, and a moment to see it there.)
            let stitch = app.descendants(matching: .any)["player-stitch"]
            let sewn = expectation(
                for: NSPredicate { _, _ in
                    let said = (stitch.value as? String ?? "").components(separatedBy: " / ")
                    return said.count == 2 && said[0] == said[1]
                },
                evaluatedWith: nil
            )
            wait(for: [sewn], timeout: 30)
            sleep(3)
        }
        // For the App Store: the needle three quarters of the way, the
        // text sewn and the heart begun.
        app.descendants(matching: .any)["player-timeline"].coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5)).tap()
        shoot("player")
        button("Close player").tap()

        button("Export").tap()
        XCTAssertTrue(app.navigationBars[t("Export")].waitForExistence(timeout: 5))
        shoot("export")
        button("Close").tap()

        button("Designs").tap()
        XCTAssertTrue(app.buttons["new-design-bar"].waitForExistence(timeout: 5))
        shoot("designs")
    }
}
