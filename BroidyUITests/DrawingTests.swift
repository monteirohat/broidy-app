import XCTest

/// The app as someone would use it: start a design, draw on the cloth with a
/// finger across the screen. (The simulator has no pen; a finger draws there
/// from the start.)
@MainActor
final class DrawingTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        // English and millimetres whatever the simulator is set to, and
        // whatever unit the last run left behind.
        // (And no shapes added lately, nor any of the person's own.)
        app.launchArguments = [
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-unit", "mm", "-recentShapes", "()", "-ownShapes", "()",
            "-downloadedShapes", "()", "-rulers", "NO", "-recentThreads", "()", "-threadChart", "Basic", "-ownThreads", "()",
            // (And exporting as it does to begin with: a DST.)
            "-exportFormats", "(dst)",
            // (And none of the designs the last run left behind.)
            "-freshDesigns",
            // (And no server for agents, whatever the last run left on.)
            "-mcpServer", "NO",
            // (And the cloth looked at as it is to begin with.)
            "-needlePoints", "NO", "-jumps", "NO", "-realisticThread", "NO",
            // (And the tools in one column, however the last run left them.)
            "-toolsInTwoColumns", "NO",
        ]
        app.launch()
    }

    override func tearDown() async throws {
        XCUIDevice.shared.orientation = .portrait
    }

    /// From the start screen into the editor, with the hoop the sheet offers first.
    private func startDesign() {
        app.buttons["new-design-center"].tap()
        app.buttons["Create"].tap()
        XCTAssertTrue(app.buttons["Satin stitch"].waitForExistence(timeout: 5), "the editor didn't open")
    }

    /// The hoop offered in the new-design sheet whose size reads `size`
    /// ("130 × 180 mm").
    private func hoop(_ size: String) -> XCUIElement {
        app.buttons[size]
    }

    /// Scrolls the sheet until `element` is there to use. (The list makes
    /// its rows as they come into view.)
    @discardableResult
    private func reach(_ element: XCUIElement) -> XCUIElement {
        var swipes = 0
        while !element.exists || !element.isHittable, swipes < 5 {
            app.collectionViews.firstMatch.swipeUp(velocity: .slow)
            swipes += 1
        }
        XCTAssertTrue(element.exists, "couldn't find \(element)")
        return element
    }

    /// The title up in the editor, which says what the design is ("Rosa,
    /// 130 × 180 mm, 816 stitches") and opens its details.
    private var title: XCUIElement {
        app.buttons["design-details"]
    }

    /// The title is there, and `part` is in what it says.
    private func titled(_ part: String) -> Bool {
        title.waitForExistence(timeout: 5) && title.label.contains(part)
    }

    /// The number in "816 stitches", up in the title.
    private var stitchCount: Int {
        XCTAssertTrue(title.waitForExistence(timeout: 5), "no stitch count on screen")
        // (Thousands are told apart: "2,345 stitches".)
        let count = title.label.components(separatedBy: ", ").last ?? ""
        return Int((count.split(separator: " ").first ?? "").filter(\.isNumber)) ?? -1
    }

    private func draw(from: CGVector, to: CGVector) {
        let start = app.coordinate(withNormalizedOffset: from)
        start.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: to))
    }

    /// Saves what's on screen where `SHOT_DIR` says, for looking at afterwards.
    private func shoot(_ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["SHOT_DIR"] else { return }
        let png = XCUIScreen.main.screenshot().pngRepresentation
        try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
    }

    func testAStrokeBecomesStitchesAndUndoTakesItBack() {
        shoot("home-empty")
        startDesign()
        XCTAssertEqual(stitchCount, 0)

        // A running stitch 2.5 mm long, across about a third of a 100 mm hoop.
        draw(from: CGVector(dx: 0.30, dy: 0.40), to: CGVector(dx: 0.65, dy: 0.45))
        let running = stitchCount
        XCTAssertGreaterThan(running, 8, "a line that long is more than a few stitches")
        XCTAssertLessThan(running, 40, "and not as many as a satin")

        // The same length in satin is many times the stitches.
        app.buttons["Satin stitch"].tap()
        draw(from: CGVector(dx: 0.30, dy: 0.55), to: CGVector(dx: 0.65, dy: 0.60))
        let both = stitchCount
        XCTAssertGreaterThan(both - running, 4 * running)
        shoot("drawn")

        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount, running)
        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount, 0)
        app.buttons["Redo"].tap()
        XCTAssertEqual(stitchCount, running)
    }

    func testAStrokeIsSewnInTheThreadChosen() {
        startDesign()
        app.buttons["Thread color"].tap()
        app.buttons["Red"].tap()
        app.buttons["Satin stitch"].tap()
        draw(from: CGVector(dx: 0.30, dy: 0.40), to: CGVector(dx: 0.70, dy: 0.60))
        XCTAssertGreaterThan(stitchCount, 50)
        XCTAssertEqual(app.buttons["Thread color"].value as? String, "Red")
    }

    func testANewDesignHasTheNameAndHoopAskedForAndIsKeptOnTheStartScreen() {
        app.buttons["new-design-bar"].tap()
        shoot("new-design")
        let name = app.textFields["design-name"]
        name.tap()
        name.press(forDuration: 1.2)
        app.menuItems["Select All"].tap()
        name.typeText("Rosa")
        reach(hoop("130 × 180 mm")).tap()
        app.buttons["Create"].tap()

        XCTAssertTrue(titled("Rosa"))
        XCTAssertTrue(titled("130 × 180 mm"))
        draw(from: CGVector(dx: 0.35, dy: 0.35), to: CGVector(dx: 0.65, dy: 0.65))
        let drawn = stitchCount
        XCTAssertGreaterThan(drawn, 8)

        // Back on the start screen it's there, with its hoop and when it
        // was changed, marked as the one last open; and it opens again.
        app.buttons["Designs"].tap()
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Rosa'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5), "the design isn't on the start screen")
        for part in ["130 × 180 mm", "Last opened", "ago"] {
            XCTAssertTrue(card.label.contains(part), "no \"\(part)\" in \(card.label)")
        }
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '1 design ·'")).firstMatch.exists)

        // A second design, never drawn on: now there are two, and the mark moves to it.
        app.buttons["new-design-bar"].tap()
        app.buttons["Create"].tap()
        app.buttons["Designs"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '2 designs ·'")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(card.label.contains("Last opened"), card.label)
        let second = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Untitled'")).firstMatch
        XCTAssertTrue(second.label.contains("Last opened"), second.label)
        shoot("home-designs")

        card.tap()
        XCTAssertEqual(stitchCount, drawn)
    }

    func testACustomHoopHasToBeASizeAHoopCanBe() {
        app.buttons["new-design-bar"].tap()
        let height = reach(app.textFields["Height"])
        height.tap()
        height.typeText("240")
        XCTAssertFalse(app.buttons["Create"].isEnabled, "a hoop has a width too")
        let width = app.textFields["Width"]
        width.tap()
        width.typeText("5")
        XCTAssertFalse(app.buttons["Create"].isEnabled, "5 mm is no hoop")
        // Create answers as the size is typed, without leaving the field.
        width.typeText("0")
        shoot("custom-hoop")
        XCTAssertTrue(app.buttons["Create"].isEnabled)
        app.buttons["Create"].tap()
        XCTAssertTrue(titled("50 × 240 mm"))
    }

    func testADesignInInchesShowsItsSizesInInches() {
        app.buttons["new-design-bar"].tap()
        XCTAssertTrue(hoop("100 × 100 mm").waitForExistence(timeout: 5))
        reach(app.buttons["inch"]).tap()
        // (The list is scrolled to its end by now: these are its last two.)
        XCTAssertTrue(hoop("9.4 × 14.2 in").waitForExistence(timeout: 5), "the hoops are still in mm")
        XCTAssertTrue(hoop("7.9 × 11.8 in").exists)

        // A custom hoop is typed in inches too.
        let height = app.textFields["Height"]
        height.tap()
        height.typeText("6")
        let width = app.textFields["Width"]
        width.tap()
        width.typeText("4.5")
        shoot("units-inch")

        // It's the same hoop in mm, and back.
        app.buttons["mm"].tap()
        XCTAssertEqual(width.value as? String, "114.3")
        XCTAssertEqual(height.value as? String, "152.4")
        app.buttons["inch"].tap()
        XCTAssertEqual(width.value as? String, "4.5")
        XCTAssertEqual(height.value as? String, "6")

        app.buttons["Create"].tap()
        XCTAssertTrue(titled("4.5 × 6.0 in"))
        // 4 mm wide, 0.4 mm apart, said in inches.
        app.buttons["Satin stitch"].tap()
        XCTAssertTrue(app.staticTexts["0.16 in"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["0.016 in"].exists)
        shoot("editor-inch")

        // The start screen says it in inches, and the next design starts in them.
        app.buttons["Designs"].tap()
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS '4.5 × 6.0 in'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        app.buttons["new-design-bar"].tap()
        XCTAssertTrue(hoop("3.9 × 3.9 in").waitForExistence(timeout: 5))
    }

    func testTheStandardHoopsAreOffered() {
        app.buttons["new-design-bar"].tap()
        let sizes = [
            "20 × 60 mm", "70 × 70 mm", "100 × 100 mm", "110 × 110 mm", "130 × 180 mm",
            "140 × 200 mm", "160 × 260 mm", "200 × 200 mm", "200 × 300 mm", "240 × 360 mm",
        ]
        for size in sizes {
            reach(hoop(size))
        }
        shoot("hoops")
        // A size and nothing more: no machine's name beside it.
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Janome' OR label CONTAINS 'PE800' OR label CONTAINS 'Skitch'")).firstMatch.exists)

        // The largest makes a design that size.
        hoop("240 × 360 mm").tap()
        app.buttons["Create"].tap()
        XCTAssertTrue(titled("240 × 360 mm"))
    }

    func testFourDesignsFillARowEvenlyWithTheIPadOnItsSide() {
        XCUIDevice.shared.orientation = .landscapeLeft
        for _ in 0..<5 {
            app.buttons["new-design-bar"].tap()
            app.buttons["Create"].tap()
            XCTAssertTrue(app.buttons["Designs"].waitForExistence(timeout: 5))
            app.buttons["Designs"].tap()
        }
        let cards = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Untitled'"))
        XCTAssertTrue(cards.element(boundBy: 4).waitForExistence(timeout: 5))
        let frames = (0..<5).map { cards.element(boundBy: $0).frame }
        shoot("home-landscape")

        // Four to a row, and the fifth starts the next.
        for frame in frames[1...3] {
            XCTAssertEqual(frame.minY, frames[0].minY, accuracy: 1)
            XCTAssertEqual(frame.width, frames[0].width, accuracy: 1)
        }
        XCTAssertGreaterThan(frames[4].minY, frames[0].maxY)
        XCTAssertEqual(frames[4].minX, frames[0].minX, accuracy: 1)

        // As far from the right edge as from the left.
        let screen = app.windows.firstMatch.frame
        XCTAssertEqual(frames[0].minX - screen.minX, screen.maxX - frames[3].maxX, accuracy: 1)

        // Neither label on a card is cut short or pushed under the other.
        let hoop = app.staticTexts["100 × 100 mm"].firstMatch.frame
        let opened = app.staticTexts["Last opened"].firstMatch.frame
        XCTAssertEqual(hoop.midY, opened.midY, accuracy: 1, "the two labels aren't side by side")
    }

    /// The cloth. Its value is the name of the object picked, if one is.
    /// The number a slider of the stitch panel is at: 2.5, of "2.5 mm".
    private func setting(_ name: String) -> Double {
        let slider = app.sliders[name]
        XCTAssertTrue(slider.waitForExistence(timeout: 5), "no \(name) to set")
        let digits = (slider.value as? String ?? "").prefix { $0.isNumber || $0 == "." || $0 == "-" }
        return Double(digits) ?? .nan
    }

    func testUnderTheKindsOfStitchIsHowTheOnePickedIsSewn() {
        startDesign()
        draw(from: CGVector(dx: 0.18, dy: 0.40), to: CGVector(dx: 0.50, dy: 0.44))
        let run = stitchCount
        app.buttons["Stitches"].tap()
        XCTAssertTrue(app.staticTexts["Stitch"].waitForExistence(timeout: 5))
        // Nothing to set until something's picked.
        XCTAssertFalse(app.sliders["Length"].exists)
        app.buttons["Select"].tap()
        tap(CGVector(dx: 0.34, dy: 0.42))
        XCTAssertEqual(picked, "Run 1")

        // A running stitch: how long a stitch is, and how many times over.
        // Under the kinds, in the same panel.
        XCTAssertEqual(setting("Length"), 2.5, accuracy: 0.01)
        XCTAssertGreaterThan(app.sliders["Length"].frame.minY, app.buttons["Manual"].frame.maxY)
        XCTAssertGreaterThan(app.sliders["Length"].frame.minX, app.windows.firstMatch.frame.midX)
        shoot("stitch-settings-run")
        // Shorter stitches, more of them; all of the drag is one change to undo.
        app.sliders["Length"].adjust(toNormalizedSliderPosition: 0)
        XCTAssertEqual(setting("Length"), 1, accuracy: 0.11)
        XCTAssertGreaterThan(stitchCount, 2 * run)
        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount, run)
        XCTAssertEqual(setting("Length"), 2.5, accuracy: 0.01)
        app.buttons["Triple"].tap()
        XCTAssertEqual(Double(stitchCount), 3 * Double(run), accuracy: 4)
        app.buttons["Single"].tap()
        XCTAssertEqual(stitchCount, run)

        // A satin: its own, and more of them.
        app.buttons["Satin"].tap()
        XCTAssertEqual(picked, "Satin 1")
        XCTAssertFalse(app.sliders["Length"].exists)
        XCTAssertEqual(setting("Width"), 4, accuracy: 0.01)
        XCTAssertEqual(setting("Density"), 0.4, accuracy: 0.001)
        for name in ["Pull comp.", "Lean", "Split over"] {
            XCTAssertTrue(app.sliders[name].exists, "no \(name)")
        }
        XCTAssertEqual(app.buttons.matching(identifier: "Satin").count, 2, "the kind, and the plain way to sew it")
        for name in ["S-stitch", "Zig-zag", "Underlay", "Reset to Defaults"] {
            XCTAssertTrue(app.buttons[name].exists, "no \(name)")
        }
        let satin = stitchCount
        shoot("stitch-settings-satin")
        // Closer together, more stitches.
        app.sliders["Density"].adjust(toNormalizedSliderPosition: 0)
        XCTAssertEqual(setting("Density"), 0.2, accuracy: 0.03)
        XCTAssertGreaterThan(Double(stitchCount), 1.5 * Double(satin))
        // Wider, there's more under it, and how far in that stays to set.
        XCTAssertFalse(app.sliders["Inset"].exists)
        app.sliders["Width"].adjust(toNormalizedSliderPosition: 1)
        XCTAssertEqual(setting("Width"), 10, accuracy: 0.6)
        XCTAssertTrue(app.sliders["Inset"].waitForExistence(timeout: 5))
        // Nothing under it at all: fewer stitches.
        let under = stitchCount
        /// Ticks, or unticks, a part of what's sewn under it.
        func underlay(_ part: String) {
            let automatic = app.buttons["Automatic"]
            if !automatic.exists {
                app.buttons["Underlay"].tap()
                XCTAssertTrue(automatic.waitForExistence(timeout: 5), "the underlay doesn't open")
            }
            // (The lowest of that name: "Contour" is a kind of stitch too,
            // up among the kinds.)
            let named = app.buttons.matching(identifier: part).allElementsBoundByIndex
            named.max { $0.frame.midY < $1.frame.midY }?.tap()
            // (The list may close on a tap: not to tap it again as it goes.)
            _ = automatic.waitForNonExistence(timeout: 2)
        }
        app.buttons["Underlay"].tap()
        XCTAssertTrue(app.buttons["Automatic"].waitForExistence(timeout: 5), "the underlay doesn't open")
        shoot("stitch-settings-underlay")
        underlay("Automatic")
        underlay("Contour")
        underlay("Zigzag")
        // (Out of the list.)
        if app.buttons["Automatic"].exists {
            tap(CGVector(dx: 0.2, dy: 0.8))
        }
        XCTAssertTrue(app.buttons["Automatic"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(picked, "Satin 1")
        XCTAssertLessThan(stitchCount, under)
        XCTAssertTrue(app.sliders["Inset"].waitForNonExistence(timeout: 5))
        // And as it was at first, all at once.
        app.buttons["Reset to Defaults"].tap()
        XCTAssertEqual(setting("Width"), 4, accuracy: 0.01)
        XCTAssertEqual(setting("Density"), 0.4, accuracy: 0.001)
        XCTAssertEqual(stitchCount, satin)
        XCTAssertEqual(picked, "Satin 1")
    }

    func testTheKindsOfStitchForAnAreaSewWhatTheLineGoesRound() {
        // A design with a spiral in it: a line that goes round an area.
        app.terminate()
        app.launchArguments.append("-demo")
        app.launch()
        XCTAssertTrue(app.buttons["Select"].waitForExistence(timeout: 5), "the editor didn't open")
        app.buttons["Select"].tap()
        app.buttons["Layers"].tap()
        XCTAssertTrue(layer("Run 1").waitForExistence(timeout: 5))
        layer("Run 1").tap()
        XCTAssertEqual(picked, "Run 1")
        app.buttons["Layers"].tap()
        app.buttons["Stitches"].tap()
        XCTAssertTrue(app.buttons["Fill"].waitForExistence(timeout: 5))
        let others = stitchCount

        // Each of them, and what there is to set of it.
        let kinds: [(name: String, sliders: [String], buttons: [String])] = [
            ("Fill", ["Angle", "Spacing", "Fade", "Length", "Pull comp.", "Inset"], ["Underlay"]),
            ("Contour", ["Spacing", "Length"], ["Rings", "Spiral"]),
            ("Appliqué", ["Cover", "Density"], []),
            ("Meander", ["Spacing", "Length"], []),
            ("Ripple", ["Spacing", "Length"], ["Rings", "Spiral"]),
            ("Cross-stitch", ["Cell"], []),
            ("Tartan", ["Angle", "Spacing"], []),
        ]
        var counts: [String: Int] = [:]
        for kind in kinds {
            app.buttons[kind.name].tap()
            XCTAssertEqual(picked, "\(kind.name) 1", "it isn't sewn as \(kind.name)")
            XCTAssertTrue(app.buttons[kind.name].isSelected)
            for name in kind.sliders {
                XCTAssertTrue(app.sliders[name].waitForExistence(timeout: 5), "\(kind.name) has no \(name)")
            }
            for name in kind.buttons {
                XCTAssertTrue(app.buttons[name].exists, "\(kind.name) has no \(name)")
            }
            counts[kind.name] = stitchCount
            XCTAssertGreaterThan(stitchCount, others / 2, "nothing much is sewn as \(kind.name)")
            shoot("stitch-area-\(kind.name)")
        }
        // They aren't all the same stitches under other names.
        XCTAssertGreaterThan(Set(counts.values).count, 5, "\(counts)")

        // A fill, set: rows further apart are fewer stitches, and the whole
        // drag is one change.
        app.buttons["Fill"].tap()
        let fill = stitchCount
        XCTAssertEqual(setting("Spacing"), 0.25, accuracy: 0.001)
        app.sliders["Spacing"].adjust(toNormalizedSliderPosition: 1)
        XCTAssertGreaterThan(setting("Spacing"), 0.45)
        XCTAssertLessThan(Double(stitchCount), 0.75 * Double(fill))
        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount, fill)
        // Its rows another way.
        // (A slider this short isn't set to the degree by a test's finger.)
        app.sliders["Angle"].adjust(toNormalizedSliderPosition: 0.75)
        XCTAssertGreaterThan(setting("Angle"), 15)
        shoot("stitch-fill-angle")
        // Fading, it has nothing under it, and can fade from the other side.
        XCTAssertFalse(app.buttons["Flip"].exists)
        app.sliders["Fade"].adjust(toNormalizedSliderPosition: 0.6)
        XCTAssertGreaterThan(setting("Fade"), 20)
        XCTAssertTrue(app.buttons["Flip"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Underlay"].exists)
        XCTAssertLessThan(stitchCount, fill)
        app.buttons["Flip"].tap()
        shoot("stitch-fill-fade")
        app.buttons["Reset to Defaults"].tap()
        XCTAssertEqual(stitchCount, fill)
        XCTAssertEqual(picked, "Fill 1")
    }

    private var canvas: XCUIElement {
        app.descendants(matching: .any)["canvas"]
    }

    private var picked: String {
        canvas.value as? String ?? ""
    }

    /// Brings the zoom bar out of its button in the corner, if it's shut.
    private func openZoom() {
        let toggle = app.buttons["zoom-toggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), "no zoom button in the corner")
        if !app.buttons["Zoom in"].exists {
            toggle.tap()
        }
        XCTAssertTrue(app.buttons["Zoom in"].waitForExistence(timeout: 5), "the zoom bar didn't come out")
        // (Once it's done coming out.)
        usleep(400_000)
    }

    private func tap(_ at: CGVector) {
        app.coordinate(withNormalizedOffset: at).tap()
    }

    func testTheArrowPicksAnObjectAndMovesIt() {
        startDesign()
        draw(from: CGVector(dx: 0.30, dy: 0.40), to: CGVector(dx: 0.65, dy: 0.45))
        let stitches = stitchCount
        // A point on the line drawn, and one well off it.
        let (on, off) = (CGVector(dx: 0.475, dy: 0.425), CGVector(dx: 0.475, dy: 0.62))

        // The arrow is the first tool, and has nothing to set.
        XCTAssertTrue(app.staticTexts["Stitch length"].exists)
        app.buttons["Select"].tap()
        XCTAssertFalse(app.staticTexts["Stitch length"].exists)
        XCTAssertLessThan(app.buttons["Select"].frame.minY, app.buttons["Running stitch"].frame.minY)

        // A tap on the object picks it; a tap beside it picks nothing; neither draws.
        tap(on)
        XCTAssertEqual(picked, "Run 1")
        tap(off)
        XCTAssertEqual(picked, "")
        XCTAssertEqual(stitchCount, stitches)

        // Dragged, it goes where it's dropped: it's there now, and not where it was.
        draw(from: on, to: off)
        XCTAssertEqual(picked, "Run 1")
        XCTAssertEqual(stitchCount, stitches)
        shoot("moved")
        tap(on)
        XCTAssertEqual(picked, "", "it's still where it was")
        tap(off)
        XCTAssertEqual(picked, "Run 1", "it isn't where it was dropped")

        // Undo puts it back.
        app.buttons["Undo"].tap()
        tap(off)
        XCTAssertEqual(picked, "")
        tap(on)
        XCTAssertEqual(picked, "Run 1")
        XCTAssertEqual(stitchCount, stitches)
    }

    func testTheLayersPanelListsWhatWasDrawnInTheOrderItIsSewn() {
        startDesign()
        // Beside the button for drawing with a finger.
        let (layers, finger) = (app.buttons["Layers"], app.buttons["Draw with finger"])
        XCTAssertEqual(layers.frame.midY, finger.frame.midY, accuracy: 1)
        XCTAssertEqual(layers.frame.minX, finger.frame.maxX, accuracy: 12)

        layers.tap()
        XCTAssertTrue(app.staticTexts["Nothing drawn yet."].waitForExistence(timeout: 5))
        // Down the right side of the screen.
        XCTAssertGreaterThan(app.staticTexts["Nothing drawn yet."].frame.midX, app.windows.firstMatch.frame.midX)

        // Drawn to the left of the panel, a running stitch and then a satin.
        draw(from: CGVector(dx: 0.18, dy: 0.40), to: CGVector(dx: 0.50, dy: 0.44))
        app.buttons["Satin stitch"].tap()
        draw(from: CGVector(dx: 0.18, dy: 0.56), to: CGVector(dx: 0.50, dy: 0.60))
        let run = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Run 1' AND label CONTAINS 'stitches'")).firstMatch
        let satin = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Satin 1' AND label CONTAINS 'stitches'")).firstMatch
        XCTAssertTrue(run.waitForExistence(timeout: 5), "the running stitch isn't in the layers")
        XCTAssertTrue(satin.exists, "the satin isn't in the layers")
        XCTAssertLessThan(run.frame.minY, satin.frame.minY, "sewn first, listed first")
        XCTAssertTrue(run.label.hasPrefix("1,") && run.label.hasSuffix("stitches"), run.label)
        XCTAssertTrue(satin.label.hasPrefix("2,"), satin.label)

        // Tapping a layer picks it out on the cloth.
        XCTAssertEqual(picked, "")
        satin.tap()
        XCTAssertEqual(picked, "Satin 1")
        XCTAssertTrue(satin.isSelected)
        XCTAssertFalse(run.isSelected)
        shoot("layers")

        app.buttons["Close"].tap()
        XCTAssertTrue(app.otherElements["layers-panel"].staticTexts["Layers"].waitForNonExistence(timeout: 5))
    }

    func testWhatsLikelyToGoWrongIsSignedInTheLayersAndListedToPickFrom() {
        startDesign()
        app.buttons["Layers"].tap()
        let panel = app.otherElements["layers-panel"]
        let sign = app.buttons["layers-issues"]
        let layer = { (name: String) in
            self.app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS 'stitches'", name)).firstMatch
        }

        // A line long enough to hold: nothing to say of it.
        draw(from: CGVector(dx: 0.18, dy: 0.40), to: CGVector(dx: 0.50, dy: 0.44))
        let sound = layer("Run 1")
        XCTAssertTrue(sound.waitForExistence(timeout: 5), "the line isn't in the layers")
        XCTAssertFalse(sign.waitForExistence(timeout: 2), "a sign of issues, of a line with none")
        XCTAssertEqual(sound.value as? String ?? "", "")
        let height = sound.frame.height

        // And one of a stitch or two: too short to hold. The sign comes
        // up beside the button that adds, to its left.
        draw(from: CGVector(dx: 0.30, dy: 0.60), to: CGVector(dx: 0.325, dy: 0.60))
        let short = layer("Run 2")
        XCTAssertTrue(short.waitForExistence(timeout: 5), "the short line isn't in the layers")
        XCTAssertTrue(sign.waitForExistence(timeout: 5), "no sign of issues, of a line too short to hold")
        let add = app.buttons["layers-add"]
        XCTAssertLessThanOrEqual(sign.frame.maxX, add.frame.minX + 1)
        XCTAssertEqual(sign.frame.midY, add.frame.midY, accuracy: 1)
        XCTAssertGreaterThan(sign.frame.minX, panel.staticTexts["Layers"].frame.maxX)
        XCTAssertEqual(sign.value as? String, "1")
        // The layer it's about has the sign too, and is no taller for it;
        // the other hasn't.
        XCTAssertEqual(short.value as? String, "Has issues")
        XCTAssertEqual(sound.value as? String ?? "", "")
        XCTAssertEqual(short.frame.height, height, accuracy: 0.5)
        XCTAssertEqual(sound.frame.height, height, accuracy: 0.5)
        shoot("issues-layers")

        // The sign opens the list: what it is, and the layer it's about.
        XCTAssertEqual(picked, "")
        XCTAssertFalse(app.buttons["Select"].isSelected)
        sign.tap()
        let issue = app.buttons["issue-1"]
        XCTAssertTrue(issue.waitForExistence(timeout: 5), "the list of issues didn't open")
        XCTAssertTrue(app.navigationBars["Issues"].exists)
        XCTAssertTrue(issue.label.contains("Thread too short to hold"), issue.label)
        XCTAssertTrue(issue.label.contains("Run 2"), issue.label)
        XCTAssertFalse(app.buttons["issue-2"].exists)
        shoot("issues-list")

        // Tapped, it picks that layer out, with the arrow.
        issue.tap()
        XCTAssertTrue(issue.waitForNonExistence(timeout: 5), "the list stayed open")
        XCTAssertEqual(picked, "Run 2")
        XCTAssertTrue(app.buttons["Select"].isSelected)
        XCTAssertTrue(short.isSelected)
        XCTAssertFalse(sound.isSelected)
        shoot("issues-picked")

        // Hidden, it isn't sewn: nothing's left to say.
        app.buttons["Hide Run 2"].tap()
        XCTAssertTrue(sign.waitForNonExistence(timeout: 5), "still a sign of issues, with the layer hidden")
        XCTAssertEqual(short.value as? String ?? "", "")
    }

    func testALayersEyeHidesItAndItsLockKeepsItWhereItIs() {
        startDesign()
        app.buttons["Layers"].tap()
        // Drawn to the left of the panel.
        draw(from: CGVector(dx: 0.18, dy: 0.40), to: CGVector(dx: 0.50, dy: 0.44))
        let stitches = stitchCount
        let (on, off) = (CGVector(dx: 0.34, dy: 0.42), CGVector(dx: 0.34, dy: 0.62))
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Run 1' AND label CONTAINS 'stitches'")).firstMatch
        app.buttons["Select"].tap()
        tap(on)
        XCTAssertEqual(picked, "Run 1")
        tap(off)

        // The eye and the lock are in the layer's row, the eye first.
        let (hide, lock) = (app.buttons["Hide Run 1"], app.buttons["Lock Run 1"])
        XCTAssertTrue(hide.waitForExistence(timeout: 5), "the layer has no eye")
        XCTAssertTrue(lock.exists, "the layer has no lock")
        XCTAssertEqual(hide.frame.midY, row.frame.midY, accuracy: 2)
        XCTAssertEqual(lock.frame.midY, row.frame.midY, accuracy: 2)
        XCTAssertGreaterThan(hide.frame.minX, row.frame.maxX - 1)
        XCTAssertGreaterThan(lock.frame.minX, hide.frame.maxX - 1)

        // Hidden, it isn't on the cloth to pick; it's still in the design.
        hide.tap()
        XCTAssertTrue(app.buttons["Show Run 1"].waitForExistence(timeout: 5))
        XCTAssertFalse(hide.exists)
        tap(on)
        XCTAssertEqual(picked, "")
        XCTAssertEqual(stitchCount, stitches)
        XCTAssertTrue(row.exists)
        shoot("layer-hidden")
        app.buttons["Show Run 1"].tap()
        tap(on)
        XCTAssertEqual(picked, "Run 1")
        tap(off)

        // Locked, the arrow doesn't pick it on the cloth or move it.
        lock.tap()
        XCTAssertTrue(app.buttons["Unlock Run 1"].waitForExistence(timeout: 5))
        tap(on)
        XCTAssertEqual(picked, "")
        draw(from: on, to: off)
        XCTAssertEqual(picked, "")
        // Its row still picks it, to see which it is.
        row.tap()
        XCTAssertEqual(picked, "Run 1")
        shoot("layer-locked")
        tap(off)

        // Let go, it's where it always was, and moves again.
        app.buttons["Unlock Run 1"].tap()
        XCTAssertTrue(lock.waitForExistence(timeout: 5))
        tap(off)
        XCTAssertEqual(picked, "", "it moved while it was locked")
        draw(from: on, to: off)
        tap(off)
        XCTAssertEqual(picked, "Run 1")
    }

    /// The row of the layer called `name` ("Run 1").
    private func layer(_ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS 'stitches'", name)).firstMatch
    }

    func testALayerSwipedToTheSideIsDeleted() {
        startDesign()
        app.buttons["Layers"].tap()
        // Two lines, drawn to the left of the panel.
        draw(from: CGVector(dx: 0.18, dy: 0.40), to: CGVector(dx: 0.50, dy: 0.44))
        let one = stitchCount
        draw(from: CGVector(dx: 0.18, dy: 0.56), to: CGVector(dx: 0.50, dy: 0.60))
        let both = stitchCount
        XCTAssertTrue(layer("Run 2").waitForExistence(timeout: 5))

        // Swiped a little, the layer offers to be deleted; tapped, it goes.
        layer("Run 2").swipeLeft(velocity: .slow)
        let delete = app.buttons["Delete"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5), "swiping the layer offers nothing")
        shoot("layer-swiped")
        delete.tap()
        XCTAssertTrue(layer("Run 2").waitForNonExistence(timeout: 5), "the layer is still listed")
        XCTAssertTrue(layer("Run 1").exists)
        XCTAssertEqual(stitchCount, one)

        // Undo brings it back.
        app.buttons["Undo"].tap()
        XCTAssertTrue(layer("Run 2").waitForExistence(timeout: 5))
        XCTAssertEqual(stitchCount, both)

        // The first one gone, the one left is first, and a new line doesn't take its name.
        layer("Run 1").swipeLeft(velocity: .slow)
        delete.tap()
        XCTAssertTrue(layer("Run 1").waitForNonExistence(timeout: 5))
        XCTAssertTrue(layer("Run 2").label.hasPrefix("1,"), layer("Run 2").label)
        draw(from: CGVector(dx: 0.18, dy: 0.48), to: CGVector(dx: 0.50, dy: 0.52))
        XCTAssertTrue(layer("Run 3").waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Run 2' AND label CONTAINS 'stitches'")).count, 1)

        // A locked layer stays.
        app.buttons["Lock Run 2"].tap()
        XCTAssertTrue(app.buttons["Unlock Run 2"].waitForExistence(timeout: 5))
        layer("Run 2").swipeLeft(velocity: .slow)
        XCTAssertFalse(delete.waitForExistence(timeout: 2), "a locked layer offers to be deleted")
        XCTAssertTrue(layer("Run 2").exists)

        // Swiped all the way across, a layer goes without the tap.
        let row = layer("Run 3")
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)))
        XCTAssertTrue(layer("Run 3").waitForNonExistence(timeout: 5), "a full swipe didn't delete the layer")
        XCTAssertTrue(layer("Run 2").exists)
    }

    func testALayerSwipedToTheSideCanBeCopied() {
        startDesign()
        app.buttons["Layers"].tap()
        draw(from: CGVector(dx: 0.18, dy: 0.40), to: CGVector(dx: 0.50, dy: 0.44))
        let one = stitchCount
        app.buttons["Satin stitch"].tap()
        draw(from: CGVector(dx: 0.18, dy: 0.56), to: CGVector(dx: 0.50, dy: 0.60))
        let both = stitchCount
        XCTAssertTrue(layer("Satin 1").waitForExistence(timeout: 5))

        // Swiped, the layer offers a copy beside the delete.
        layer("Run 1").swipeLeft(velocity: .slow)
        let (copy, delete) = (app.buttons["Copy"], app.buttons["Delete"])
        XCTAssertTrue(copy.waitForExistence(timeout: 5), "swiping the layer doesn't offer a copy")
        XCTAssertTrue(delete.exists)
        XCTAssertLessThan(copy.frame.maxX, delete.frame.minX + 1, "the copy isn't beside the delete")
        XCTAssertEqual(copy.frame.midY, delete.frame.midY, accuracy: 2)
        shoot("layer-swiped")

        // The copy is another running stitch, sewn right after the one it's
        // of, and picked.
        copy.tap()
        XCTAssertTrue(layer("Run 2").waitForExistence(timeout: 5), "there's no copy in the layers")
        XCTAssertEqual(stitchCount, both + one)
        XCTAssertTrue(layer("Run 1").label.hasPrefix("1,"), layer("Run 1").label)
        XCTAssertTrue(layer("Run 2").label.hasPrefix("2,"), layer("Run 2").label)
        XCTAssertTrue(layer("Satin 1").label.hasPrefix("3,"), layer("Satin 1").label)
        XCTAssertEqual(picked, "Run 2")
        shoot("layer-copied")

        // Undo takes it back.
        app.buttons["Undo"].tap()
        XCTAssertTrue(layer("Run 2").waitForNonExistence(timeout: 5))
        XCTAssertEqual(stitchCount, both)

        // A locked layer can be copied, though not deleted; its copy isn't locked.
        app.buttons["Lock Run 1"].tap()
        XCTAssertTrue(app.buttons["Unlock Run 1"].waitForExistence(timeout: 5))
        layer("Run 1").swipeLeft(velocity: .slow)
        XCTAssertTrue(copy.waitForExistence(timeout: 5))
        XCTAssertFalse(delete.exists)
        copy.tap()
        XCTAssertTrue(app.buttons["Lock Run 2"].waitForExistence(timeout: 5))
        XCTAssertEqual(stitchCount, both + one)
    }

    func testALayerHeldThenDraggedIsSewnElsewhereInTheOrder() {
        startDesign()
        app.buttons["Layers"].tap()
        // Three lines, drawn to the left of the panel.
        draw(from: CGVector(dx: 0.18, dy: 0.36), to: CGVector(dx: 0.50, dy: 0.38))
        draw(from: CGVector(dx: 0.18, dy: 0.48), to: CGVector(dx: 0.50, dy: 0.50))
        draw(from: CGVector(dx: 0.18, dy: 0.60), to: CGVector(dx: 0.50, dy: 0.62))
        XCTAssertTrue(layer("Run 3").waitForExistence(timeout: 5))
        let all = stitchCount
        /// The layers' names, from the top of the list down.
        func order() -> [String] {
            ["Run 1", "Run 2", "Run 3"].sorted { layer($0).frame.minY < layer($1).frame.minY }
        }
        /// Holds a layer, then drags it to another's row: `over`, how far
        /// down that row (its top, to go before it; its bottom, after).
        func hold(_ name: String, dragTo other: String, over: CGFloat) {
            layer(name).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(
                forDuration: 0.8, thenDragTo: layer(other).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: over)),
                withVelocity: .slow, thenHoldForDuration: 0.4
            )
        }
        XCTAssertEqual(order(), ["Run 1", "Run 2", "Run 3"])

        // The last, held and then dragged to the top, is sewn first.
        hold("Run 3", dragTo: "Run 1", over: 0.1)
        let first = expectation(for: NSPredicate { _, _ in self.layer("Run 3").label.hasPrefix("1,") }, evaluatedWith: nil)
        wait(for: [first], timeout: 5)
        XCTAssertEqual(order(), ["Run 3", "Run 1", "Run 2"])
        XCTAssertTrue(layer("Run 1").label.hasPrefix("2,"), layer("Run 1").label)
        XCTAssertTrue(layer("Run 2").label.hasPrefix("3,"), layer("Run 2").label)
        // (The same stitches, in another order.)
        XCTAssertEqual(stitchCount, all)
        shoot("layer-moved")
        // The sequence has them in that order too.
        app.buttons["Sequence"].tap()
        let sewnFirst = app.descendants(matching: .any).matching(identifier: "sequence-1").firstMatch
        XCTAssertTrue(sewnFirst.waitForExistence(timeout: 5))
        XCTAssertTrue(sewnFirst.label.contains("Run 3"), sewnFirst.label)
        app.buttons["Sequence"].tap()
        XCTAssertTrue(sewnFirst.waitForNonExistence(timeout: 5))
        usleep(500_000)

        // One change: Undo has them as they were.
        app.buttons["Undo"].tap()
        let back = expectation(for: NSPredicate { _, _ in self.layer("Run 3").label.hasPrefix("3,") }, evaluatedWith: nil)
        wait(for: [back], timeout: 5)
        XCTAssertEqual(order(), ["Run 1", "Run 2", "Run 3"])

        // And down: the first, dragged past the last, is sewn last.
        hold("Run 1", dragTo: "Run 3", over: 0.9)
        let last = expectation(for: NSPredicate { _, _ in self.layer("Run 1").label.hasPrefix("3,") }, evaluatedWith: nil)
        wait(for: [last], timeout: 5)
        XCTAssertEqual(order(), ["Run 2", "Run 3", "Run 1"])

        // A tap still picks a layer, its eye still hides it, and swiped
        // it still offers to be deleted.
        layer("Run 2").tap()
        XCTAssertEqual(picked, "Run 2")
        app.buttons["Hide Run 2"].tap()
        XCTAssertTrue(app.buttons["Show Run 2"].waitForExistence(timeout: 5))
        app.buttons["Show Run 2"].tap()
        layer("Run 3").swipeLeft(velocity: .slow)
        XCTAssertTrue(app.buttons["Delete"].waitForExistence(timeout: 5), "swiping the layer offers nothing")
        app.buttons["Delete"].tap()
        XCTAssertTrue(layer("Run 3").waitForNonExistence(timeout: 5))
        XCTAssertTrue(layer("Run 1").label.hasPrefix("2,"), layer("Run 1").label)
    }

    /// A place on the screen, in points.
    private func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y))
    }

    private func drag(from: CGPoint, to: CGPoint) {
        point(from.x, from.y).press(forDuration: 0.1, thenDragTo: point(to.x, to.y))
    }

    func testTheCornersOfThePickedObjectsFrameResizeItAndTheKnobTurnsIt() {
        startDesign()
        // A line, from `start` to `end` on the screen.
        let screen = app.windows.firstMatch.frame.size
        let start = CGPoint(x: 0.30 * screen.width, y: 0.40 * screen.height)
        let end = CGPoint(x: 0.60 * screen.width, y: 0.44 * screen.height)
        point(start.x, start.y).press(forDuration: 0.05, thenDragTo: point(end.x, end.y))
        let stitches = stitchCount
        /// The place `share` of the way from `a` to `b`.
        func along(_ a: CGPoint, _ b: CGPoint, _ share: CGFloat) -> CGPoint {
            CGPoint(x: a.x + (b.x - a.x) * share, y: a.y + (b.y - a.y) * share)
        }
        func picks(_ at: CGPoint) -> Bool {
            point(at.x, at.y).tap()
            return picked == "Run 1"
        }
        let beside = CGPoint(x: start.x, y: 0.75 * screen.height)

        app.buttons["Select"].tap()
        XCTAssertTrue(picks(along(start, end, 0.5)))
        shoot("handles")

        // Its frame stands a little off it; the corner at the bottom right,
        // pulled away from the one across from it, makes it half as big again.
        let margin: CGFloat = 8
        let corner = CGPoint(x: end.x + margin, y: end.y + margin)
        let bigger = along(start, end, 1.5)
        drag(from: corner, to: CGPoint(x: bigger.x + margin, y: bigger.y + margin))
        XCTAssertEqual(picked, "Run 1", "pulling a corner let go of the object")
        shoot("resized")
        // Longer, of stitches the length they were: about half as many again.
        XCTAssertEqual(Double(stitchCount), Double(stitches) * 1.5, accuracy: Double(stitches) * 0.2)
        let longer = stitchCount
        // It reaches where it didn't, and starts where it did.
        XCTAssertTrue(picks(beside) == false)
        XCTAssertTrue(picks(along(start, end, 1.4)), "it doesn't reach as far as it was pulled")
        XCTAssertTrue(picks(along(start, end, 0.05)), "the corner across didn't stay where it was")

        // Undo makes it the size it was.
        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount, stitches)
        _ = picks(beside)
        XCTAssertFalse(picks(along(start, end, 1.4)))
        XCTAssertTrue(picks(along(start, end, 0.5)))
        app.buttons["Redo"].tap()
        XCTAssertEqual(stitchCount, longer)
        XCTAssertTrue(picks(along(start, end, 1.4)))

        // The knob above the middle of the top, taken a quarter of the way
        // round the middle, stands the line on its end.
        let middle = along(start, end, 0.75)
        let top = start.y - margin
        let knob = CGPoint(x: middle.x, y: top - 34)
        drag(from: knob, to: CGPoint(x: middle.x + 200, y: middle.y))
        XCTAssertEqual(picked, "Run 1", "turning the knob let go of the object")
        shoot("turned")
        XCTAssertEqual(Double(stitchCount), Double(longer), accuracy: 2)
        // A quarter turn the way a clock's hands go takes (x, y) from the
        // middle to (-y, x).
        let half = CGVector(dx: bigger.x - middle.x, dy: bigger.y - middle.y)
        let foot = CGPoint(x: middle.x - half.dy * 0.8, y: middle.y + half.dx * 0.8)
        let head = CGPoint(x: middle.x + half.dy * 0.8, y: middle.y - half.dx * 0.8)
        _ = picks(beside)
        XCTAssertFalse(picks(along(start, end, 1.4)), "it's still lying where it was")
        XCTAssertTrue(picks(foot), "it isn't standing on its end")
        _ = picks(beside)
        XCTAssertTrue(picks(head), "it isn't standing on its end")

        // A locked object has no handles to take hold of.
        app.buttons["Undo"].tap()
        app.buttons["Layers"].tap()
        XCTAssertTrue(layer("Run 1").waitForExistence(timeout: 5))
        app.buttons["Lock Run 1"].tap()
        XCTAssertTrue(app.buttons["Unlock Run 1"].waitForExistence(timeout: 5))
        layer("Run 1").tap()
        XCTAssertEqual(picked, "Run 1")
        let locked = stitchCount
        drag(from: CGPoint(x: start.x - margin, y: start.y - margin), to: CGPoint(x: start.x - 120, y: start.y - 60))
        XCTAssertEqual(stitchCount, locked, "a locked object was resized")
    }

    func testTheDotsOnTheSidesOfTheFrameStretchItOneWayOnly() {
        startDesign()
        // A slanting line, from `start` to `end` on the screen.
        let screen = app.windows.firstMatch.frame.size
        let start = CGPoint(x: 0.30 * screen.width, y: 0.40 * screen.height)
        let end = CGPoint(x: 0.55 * screen.width, y: 0.50 * screen.height)
        let (wide, tall) = (end.x - start.x, end.y - start.y)
        point(start.x, start.y).press(forDuration: 0.05, thenDragTo: point(end.x, end.y))
        let stitches = stitchCount
        /// The place `share` of the way along a line from `start` that goes
        /// `x` times as far across and `y` times as far down as the one drawn.
        func on(_ share: CGFloat, across x: CGFloat = 1, down y: CGFloat = 1) -> CGPoint {
            CGPoint(x: start.x + wide * x * share, y: start.y + tall * y * share)
        }
        func picks(_ at: CGPoint) -> Bool {
            point(at.x, at.y).tap()
            return picked == "Run 1"
        }
        let beside = CGPoint(x: start.x, y: 0.80 * screen.height)
        let margin: CGFloat = 8

        app.buttons["Select"].tap()
        XCTAssertTrue(picks(on(0.5)))

        // The dot in the middle of the right side, pulled out (and a little
        // down, which counts for nothing), makes it half as wide again and
        // no taller.
        drag(
            from: CGPoint(x: end.x + margin, y: start.y + tall / 2),
            to: CGPoint(x: start.x + wide * 1.5 + margin, y: start.y + tall / 2 + 30)
        )
        XCTAssertEqual(picked, "Run 1", "pulling a side let go of the object")
        shoot("stretched-wide")
        XCTAssertGreaterThan(stitchCount, stitches)
        let wider = stitchCount
        _ = picks(beside)
        XCTAssertFalse(picks(on(0.9)), "it's still as wide as it was")
        XCTAssertTrue(picks(on(0.9, across: 1.5)), "it isn't half as wide again, or it got taller")

        // The dot in the middle of the bottom makes it twice as tall and no wider.
        drag(
            from: CGPoint(x: start.x + wide * 0.75, y: end.y + margin),
            to: CGPoint(x: start.x + wide * 0.75, y: start.y + tall * 2 + margin)
        )
        XCTAssertEqual(picked, "Run 1")
        shoot("stretched-tall")
        XCTAssertGreaterThan(stitchCount, wider)
        _ = picks(beside)
        XCTAssertFalse(picks(on(0.9, across: 1.5)), "it's still as tall as it was")
        XCTAssertTrue(picks(on(0.9, across: 1.5, down: 2)), "it isn't twice as tall, or it got wider")

        // Each was a change of its own to undo.
        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount, wider)
        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount, stitches)
        _ = picks(beside)
        XCTAssertTrue(picks(on(0.9)))
    }

    func testABoxDrawnWithTheArrowPicksEverythingItTakesIn() {
        startDesign()
        let screen = app.windows.firstMatch.frame.size
        /// A place on the screen, as shares of its width and height.
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: x * screen.width, y: y * screen.height)
        }
        func tap(_ place: CGPoint) {
            point(place.x, place.y).tap()
        }
        // Two lines, one under the other.
        drag(from: at(0.30, 0.40), to: at(0.55, 0.42))
        drag(from: at(0.30, 0.52), to: at(0.55, 0.54))
        let stitches = stitchCount
        let (first, second) = (at(0.425, 0.41), at(0.425, 0.53))

        app.buttons["Select"].tap()
        // A box round them both picks them both, and draws nothing.
        drag(from: at(0.22, 0.34), to: at(0.62, 0.60))
        XCTAssertEqual(picked, "Run 1, Run 2")
        XCTAssertEqual(stitchCount, stitches)
        shoot("picked-two")

        // One of them dragged, they both go: neither is where it was.
        drag(from: first, to: at(0.425, 0.56))
        XCTAssertEqual(picked, "Run 1, Run 2", "moving them let go of them")
        // (Bare cloth first: the frame's handles reach to where the second was.)
        tap(at(0.80, 0.80))
        XCTAssertEqual(picked, "")
        tap(second)
        XCTAssertEqual(picked, "", "the second line stayed where it was")
        tap(at(0.425, 0.68))
        XCTAssertEqual(picked, "Run 2", "the second line didn't go with the first")
        tap(at(0.425, 0.56))
        XCTAssertEqual(picked, "Run 1")
        // And it was one change to undo.
        app.buttons["Undo"].tap()
        tap(first)
        XCTAssertEqual(picked, "Run 1")
        tap(second)
        XCTAssertEqual(picked, "Run 2")

        // A box that takes in a part of one picks it; one over bare cloth picks nothing.
        drag(from: at(0.50, 0.36), to: at(0.62, 0.46))
        XCTAssertEqual(picked, "Run 1")
        drag(from: at(0.22, 0.70), to: at(0.50, 0.80))
        XCTAssertEqual(picked, "")

        // Picked together, they're resized together, by the frame round them both.
        drag(from: at(0.62, 0.60), to: at(0.22, 0.34))
        XCTAssertEqual(picked, "Run 1, Run 2")
        let margin: CGFloat = 8
        let (fixed, corner) = (at(0.30, 0.40), CGPoint(x: at(0.55, 0.54).x + margin, y: at(0.55, 0.54).y + margin))
        drag(from: corner, to: CGPoint(x: fixed.x + (corner.x - fixed.x) * 1.5, y: fixed.y + (corner.y - fixed.y) * 1.5))
        XCTAssertEqual(picked, "Run 1, Run 2", "resizing them let go of them")
        shoot("resized-two")
        XCTAssertEqual(Double(stitchCount), Double(stitches) * 1.5, accuracy: Double(stitches) * 0.2)
        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount, stitches)

        // Both are marked in the layers.
        app.buttons["Layers"].tap()
        XCTAssertTrue(layer("Run 1").waitForExistence(timeout: 5))
        XCTAssertTrue(layer("Run 1").isSelected)
        XCTAssertTrue(layer("Run 2").isSelected)
    }

    func testWithSomethingPickedABarAtTheBottomDeletesFlipsAndCopiesIt() {
        startDesign()
        let screen = app.windows.firstMatch.frame.size
        /// A place on the screen, as shares of its width and height.
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: x * screen.width, y: y * screen.height)
        }
        /// What a tap there picks.
        func picking(_ x: CGFloat, _ y: CGFloat) -> String {
            point(at(x, y).x, at(x, y).y).tap()
            return picked
        }
        /// Picks both lines, with a box round them.
        func pickBoth() {
            drag(from: at(0.22, 0.34), to: at(0.62, 0.60))
        }
        // A short line along the top, at the left, and a long one down the
        // right: turned over either way, they're somewhere else.
        drag(from: at(0.30, 0.40), to: at(0.38, 0.40))
        drag(from: at(0.55, 0.40), to: at(0.55, 0.52))
        let stitches = stitchCount
        let (delete, across, down, copy) = (
            app.buttons["Delete"], app.buttons["Flip horizontal"], app.buttons["Flip vertical"], app.buttons["Copy"]
        )

        // The arrow with nothing picked has no bar; with something picked it
        // has one, in the middle of the bottom of the screen.
        app.buttons["Select"].tap()
        XCTAssertFalse(across.exists)
        XCTAssertEqual(picking(0.34, 0.40), "Run 1")
        XCTAssertTrue(across.waitForExistence(timeout: 5), "picking an object brings up no bar")
        for button in [delete, across, down, copy] {
            XCTAssertTrue(button.exists)
            XCTAssertGreaterThan(button.frame.midY, 0.85 * screen.height)
        }
        // The nodes are first, then the copy; the delete last, at the
        // right.
        let nodes = app.buttons["Nodes"]
        XCTAssertLessThan(nodes.frame.midX, copy.frame.midX)
        XCTAssertLessThan(copy.frame.midX, across.frame.midX)
        XCTAssertLessThan(across.frame.midX, down.frame.midX)
        XCTAssertLessThan(down.frame.midX, delete.frame.midX)
        XCTAssertEqual((nodes.frame.minX + delete.frame.maxX) / 2, screen.width / 2, accuracy: 2)
        shoot("selection-bar")
        // It goes when nothing's picked, and with the arrow.
        XCTAssertEqual(picking(0.80, 0.80), "")
        XCTAssertTrue(across.waitForNonExistence(timeout: 5))
        pickBoth()
        XCTAssertTrue(across.waitForExistence(timeout: 5))
        app.buttons["Running stitch"].tap()
        XCTAssertTrue(across.waitForNonExistence(timeout: 5))
        app.buttons["Select"].tap()

        // Flipped left to right, the short line is at the right and the long
        // one at the left, as high as they were.
        pickBoth()
        across.tap()
        XCTAssertEqual(picked, "Run 1, Run 2", "flipping them let go of them")
        XCTAssertEqual(stitchCount, stitches)
        shoot("flipped-across")
        XCTAssertEqual(picking(0.80, 0.80), "")
        XCTAssertEqual(picking(0.34, 0.40), "", "the short line is where it was")
        XCTAssertEqual(picking(0.51, 0.40), "Run 1")
        XCTAssertEqual(picking(0.30, 0.46), "Run 2")

        // Flipped top to bottom as well, the short line is at the bottom.
        pickBoth()
        down.tap()
        XCTAssertEqual(picked, "Run 1, Run 2")
        XCTAssertEqual(stitchCount, stitches)
        XCTAssertEqual(picking(0.80, 0.80), "")
        XCTAssertEqual(picking(0.51, 0.40), "", "the short line is still at the top")
        XCTAssertEqual(picking(0.51, 0.52), "Run 1")
        XCTAssertEqual(picking(0.30, 0.46), "Run 2")
        // Each flip is a change to undo.
        app.buttons["Undo"].tap()
        XCTAssertEqual(picking(0.51, 0.40), "Run 1")

        // Copied, there are two more, and it's the copies that are picked.
        pickBoth()
        copy.tap()
        XCTAssertEqual(picked, "Run 3, Run 4")
        XCTAssertEqual(stitchCount, 2 * stitches)
        shoot("copied-two")

        // Deleted, they're gone, and so is the bar; undo brings them back.
        delete.tap()
        XCTAssertEqual(picked, "")
        XCTAssertEqual(stitchCount, stitches)
        XCTAssertTrue(across.waitForNonExistence(timeout: 5))
        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount, 2 * stitches)
    }

    func testTheBarCentersWhatsPickedAndTurnsItByQuartersAndByAnAngle() {
        startDesign()
        let screen = app.windows.firstMatch.frame.size
        let middle = CGPoint(x: screen.width / 2, y: screen.height / 2)
        /// What a tap that far from the middle of the screen picks.
        func picking(_ dx: CGFloat, _ dy: CGFloat) -> String {
            point(middle.x + dx, middle.y + dy).tap()
            return picked
        }
        // A line across, up and to the left of the middle of the hoop,
        // `reach` long each side of its own middle.
        let reach: CGFloat = 100
        drag(from: CGPoint(x: middle.x - 220, y: middle.y - 150), to: CGPoint(x: middle.x - 220 + 2 * reach, y: middle.y - 150))
        let stitches = stitchCount

        app.buttons["Select"].tap()
        XCTAssertEqual(picking(-220 + reach, -150), "Run 1")
        let (center, left, right, angle, delete) = (
            app.buttons["Center in hoop"], app.buttons["Turn left"], app.buttons["Turn right"],
            app.buttons["Angle"], app.buttons["Delete"]
        )
        // In groups, a line between one and the next: the copy and the
        // middle; the flips; what turns; and the delete, last of all.
        XCTAssertTrue(center.waitForExistence(timeout: 5))
        let (copy, across, down) = (app.buttons["Copy"], app.buttons["Flip horizontal"], app.buttons["Flip vertical"])
        let inOrder = [copy, center, across, down, left, right, angle, delete].map(\.frame)
        for (one, next) in zip(inOrder, inOrder.dropFirst()) {
            XCTAssertLessThan(one.maxX, next.minX + 1)
        }
        /// How far apart two buttons side by side are.
        func gap(_ one: XCUIElement, _ next: XCUIElement) -> CGFloat {
            next.frame.minX - one.frame.maxX
        }
        let within = gap(left, right)
        XCTAssertEqual(gap(copy, center), within, accuracy: 1)
        XCTAssertEqual(gap(across, down), within, accuracy: 1)
        for (one, next) in [(center, across), (down, left), (angle, delete)] {
            XCTAssertGreaterThan(gap(one, next), within + 4, "nothing sets \(next.label) apart from \(one.label)")
        }
        XCTAssertEqual(angle.value as? String, "0°")

        // Centered, its middle is the middle of the hoop.
        center.tap()
        XCTAssertEqual(picked, "Run 1", "centering it let go of it")
        XCTAssertEqual(picking(-250, 250), "")
        XCTAssertEqual(picking(-220 + reach, -150), "", "it's still where it was drawn")
        XCTAssertEqual(picking(-0.8 * reach, 0), "Run 1")
        XCTAssertEqual(picking(0.8 * reach, 0), "Run 1")

        // A quarter turn to the right stands it up; the angle says so.
        right.tap()
        XCTAssertEqual(angle.value as? String, "90°")
        XCTAssertEqual(Double(stitchCount), Double(stitches), accuracy: 1)
        shoot("turned-right")
        XCTAssertEqual(picking(-250, 250), "")
        XCTAssertEqual(picking(0.8 * reach, 0), "", "it's still lying across")
        XCTAssertEqual(picking(0, 0.8 * reach), "Run 1")
        // And two to the left turn it the other way.
        left.tap()
        XCTAssertEqual(angle.value as? String, "0°")
        left.tap()
        XCTAssertEqual(angle.value as? String, "-90°")
        app.buttons["Undo"].tap()
        XCTAssertEqual(angle.value as? String, "0°")
        XCTAssertEqual(picking(-250, 250), "")
        XCTAssertEqual(picking(0.8 * reach, 0), "Run 1")

        // The angle opens a slider; slid to the right, it turns the line the
        // way a clock's hands go, and however far it's slid is one change.
        angle.tap()
        let slider = app.sliders["Angle"]
        XCTAssertTrue(slider.waitForExistence(timeout: 5), "the angle opens no slider")
        shoot("angle-slider")
        slider.adjust(toNormalizedSliderPosition: 0.75)
        // Tapped away from, the slider goes.
        point(middle.x - 250, middle.y + 250).tap()
        XCTAssertTrue(slider.waitForNonExistence(timeout: 5))
        let turned = Double((angle.value as? String ?? "").dropLast()) ?? 0
        XCTAssertEqual(turned, 90, accuracy: 25, "three quarters along is about a quarter turn to the right")
        XCTAssertEqual(picked, "Run 1")
        app.buttons["Undo"].tap()
        XCTAssertEqual(angle.value as? String, "0°", "the slide was more than one change")
    }

    func testThePanelOfStitchesSewsWhatsPickedAsAnotherKind() {
        startDesign()
        // After the buttons for the layers and the sequence.
        let (stitches, layers) = (app.buttons["Stitches"], app.buttons["Layers"])
        XCTAssertEqual(stitches.frame.midY, layers.frame.midY, accuracy: 1)
        XCTAssertEqual(stitches.frame.minX, app.buttons["Sequence"].frame.maxX, accuracy: 12)

        // A line of running stitch, drawn to the left of where the panel goes.
        draw(from: CGVector(dx: 0.18, dy: 0.40), to: CGVector(dx: 0.50, dy: 0.44))
        let run = stitchCount
        stitches.tap()
        XCTAssertTrue(app.staticTexts["Stitch"].waitForExistence(timeout: 5), "the button opens no panel")
        // Down the right side of the screen, with the kinds there are.
        XCTAssertGreaterThan(app.staticTexts["Stitch"].frame.midX, app.windows.firstMatch.frame.midX)
        let kinds = [
            "Fill", "Satin", "Run", "Contour", "Blanket", "Appliqué",
            "Meander", "Ripple", "Cross-stitch", "Tartan", "Motif", "Manual",
        ]
        for kind in kinds {
            XCTAssertTrue(app.buttons[kind].exists, "no \(kind)")
        }
        // Four to a row, in their order.
        XCTAssertEqual(app.buttons["Fill"].frame.midY, app.buttons["Contour"].frame.midY, accuracy: 1)
        XCTAssertLessThan(app.buttons["Satin"].frame.midX, app.buttons["Run"].frame.midX)
        XCTAssertLessThan(app.buttons["Contour"].frame.midY, app.buttons["Blanket"].frame.midY)
        // (A satin has a "Satin" among its settings too: the kind comes first.)
        let (satin, running) = (app.buttons.matching(identifier: "Satin").firstMatch, app.buttons["Run"])

        // With nothing picked there's nothing to change.
        XCTAssertFalse(satin.isEnabled)
        XCTAssertTrue(app.staticTexts["Select an object to change its stitch."].exists)

        // Picked, the line shows as what it is, and a tap sews it as a satin.
        app.buttons["Select"].tap()
        tap(CGVector(dx: 0.34, dy: 0.42))
        XCTAssertEqual(picked, "Run 1")
        XCTAssertTrue(running.isSelected)
        XCTAssertFalse(satin.isSelected)
        XCTAssertTrue(satin.isEnabled)
        satin.tap()
        XCTAssertEqual(picked, "Satin 1", "it isn't named for what it is now")
        XCTAssertTrue(satin.isSelected)
        XCTAssertFalse(running.isSelected)
        XCTAssertGreaterThan(stitchCount, 3 * run, "a satin has many more stitches than a line")
        shoot("stitch-panel")
        // And back, by a tap or by undo.
        running.tap()
        XCTAssertEqual(picked, "Run 1")
        XCTAssertEqual(stitchCount, run)
        app.buttons["Undo"].tap()
        XCTAssertEqual(picked, "Satin 1")
        app.buttons["Undo"].tap()
        XCTAssertEqual(picked, "Run 1")
        XCTAssertEqual(stitchCount, run)

        // The other kinds that sew along a line: a blanket stitch stands a
        // prong off it every so far, and a manual one has a stitch at each
        // of its corners, of which a straight line has only its ends.
        app.buttons["Blanket"].tap()
        XCTAssertEqual(picked, "Blanket 1")
        XCTAssertGreaterThan(stitchCount, run)
        app.buttons["Manual"].tap()
        XCTAssertEqual(picked, "Manual 1")
        XCTAssertLessThan(stitchCount, 6)
        // A straight line goes round no area: there's nothing to fill.
        app.buttons["Fill"].tap()
        XCTAssertEqual(picked, "Manual 1")
        running.tap()
        XCTAssertEqual(picked, "Run 1")
        XCTAssertEqual(stitchCount, run)
        // Nor to repeat a motif over.
        XCTAssertTrue(app.buttons["Motif"].isEnabled)
        app.buttons["Motif"].tap()
        XCTAssertEqual(picked, "Run 1")
        XCTAssertEqual(stitchCount, run)

        // Open alone, it's as tall as there's room for under the bar at the
        // top. Upright, the bar of what's picked is too wide to be beside
        // it (it has the nodes in it): the panel ends just above the bar,
        // which stays in the middle.
        let (stitchPanel, layersPanel) = (app.otherElements["stitch-panel"], app.otherElements["layers-panel"])
        let (bar, delete) = (layers.frame, app.buttons["Delete"].frame)
        XCTAssertEqual(stitchPanel.frame.minY, bar.maxY, accuracy: 24)
        XCTAssertLessThanOrEqual(stitchPanel.frame.maxY, delete.minY)
        XCTAssertGreaterThan(stitchPanel.frame.maxY, delete.minY - 40)
        let whole = app.buttons["Nodes"].frame.union(delete)
        XCTAssertEqual(whole.midX, app.windows.firstMatch.frame.midX, accuracy: 2)
        let room = stitchPanel.frame

        // The layers open above it, and it stays: half of the room each.
        layers.tap()
        XCTAssertTrue(app.otherElements["layers-panel"].staticTexts["Layers"].waitForExistence(timeout: 5))
        XCTAssertTrue(satin.exists)
        XCTAssertLessThan(app.otherElements["layers-panel"].staticTexts["Layers"].frame.midY, app.staticTexts["Stitch"].frame.midY)
        XCTAssertEqual(layersPanel.frame.minY, room.minY, accuracy: 1)
        XCTAssertEqual(stitchPanel.frame.maxY, room.maxY, accuracy: 1)
        XCTAssertEqual(layersPanel.frame.height, stitchPanel.frame.height, accuracy: 1)
        XCTAssertEqual(layersPanel.frame.maxY, stitchPanel.frame.minY, accuracy: 16)
        XCTAssertLessThanOrEqual(layersPanel.frame.maxY, stitchPanel.frame.minY)
        shoot("stitch-and-layers")

        // And the layers alone have all of it, however few they are.
        app.buttons["Stitches"].tap()
        XCTAssertTrue(stitchPanel.waitForNonExistence(timeout: 5))
        XCTAssertEqual(layersPanel.frame.minY, room.minY, accuracy: 1)
        XCTAssertEqual(layersPanel.frame.maxY, room.maxY, accuracy: 1)
        shoot("layers-alone")

        // With no panel open the bar is back in the middle.
        app.buttons["Layers"].tap()
        XCTAssertTrue(layersPanel.waitForNonExistence(timeout: 5))
        let middle = app.buttons["Nodes"].frame.union(app.buttons["Delete"].frame)
        XCTAssertEqual(middle.midX, app.windows.firstMatch.frame.midX, accuracy: 2)

        // On its side there's room for the bar and a panel beside it: the
        // panel goes right down to the bottom of the screen, where the bar
        // ends, and the bar is in the middle or as near it as is clear.
        XCUIDevice.shared.orientation = .landscapeLeft
        // (Once it's done turning: a tap on the way round is lost.)
        var waits = 0
        while app.windows.firstMatch.frame.width < app.windows.firstMatch.frame.height, waits < 20 {
            usleep(250_000)
            waits += 1
        }
        usleep(700_000)
        app.buttons["Stitches"].tap()
        XCTAssertTrue(stitchPanel.waitForExistence(timeout: 5))
        let wide = app.windows.firstMatch.frame
        XCTAssertGreaterThan(wide.width, wide.height, "the iPad isn't on its side")
        // (The bar is as tall as its named button, the nodes.)
        XCTAssertEqual(stitchPanel.frame.maxY, app.buttons["Nodes"].frame.maxY, accuracy: 6)
        XCTAssertGreaterThan(stitchPanel.frame.maxY, wide.maxY - 48)
        XCTAssertLessThan(app.buttons["Delete"].frame.maxX, stitchPanel.frame.minX)
        let across = app.buttons["Nodes"].frame.union(app.buttons["Delete"].frame)
        XCTAssertEqual(across.midX, wide.midX, accuracy: 24)
        shoot("stitch-panel-landscape")
    }

    func testThePenToolPlacesAPathPointByPoint() {
        startDesign()
        // Under the satin and the fill, down the left side.
        let (pen, satin) = (app.buttons["Pen"], app.buttons["Satin stitch"])
        XCTAssertTrue(pen.exists, "no pen tool")
        XCTAssertEqual(pen.frame.midX, satin.frame.midX, accuracy: 1)
        XCTAssertEqual(pen.frame.minY, app.buttons["Fill stitch"].frame.maxY, accuracy: 12)
        pen.tap()
        XCTAssertTrue(pen.isSelected)
        let finish = app.buttons["Finish"]
        XCTAssertFalse(finish.exists, "nothing to finish before a point is placed")

        // Three taps: three corners, and nothing sewn until the path is ended.
        let corners = [CGVector(dx: 0.25, dy: 0.40), CGVector(dx: 0.50, dy: 0.40), CGVector(dx: 0.50, dy: 0.55)]
        tap(corners[0])
        XCTAssertTrue(finish.waitForExistence(timeout: 5))
        XCTAssertFalse(finish.isEnabled, "one point is no line")
        tap(corners[1])
        XCTAssertTrue(finish.isEnabled)
        tap(corners[2])
        XCTAssertEqual(stitchCount, 0)
        shoot("pen-path")

        // Undo takes the last point back; ended, what's left is a line of
        // running stitch from the first corner to the second.
        app.buttons["Undo"].tap()
        finish.tap()
        XCTAssertTrue(finish.waitForNonExistence(timeout: 5))
        let line = stitchCount
        XCTAssertGreaterThan(line, 8)
        app.buttons["Layers"].tap()
        XCTAssertTrue(layer("Run 1").waitForExistence(timeout: 5), "an open path isn't a line of running stitch")

        // All three corners, and a tap on the last ends it there: the line
        // goes round the corner, so it's longer.
        // (The first line is put down first: it's in the pen tool's hand,
        // and a tap on its end would go on with it.)
        app.buttons["Select"].tap()
        tap(CGVector(dx: 0.30, dy: 0.85))
        XCTAssertEqual(picked, "")
        pen.tap()
        corners.forEach(tap)
        XCTAssertTrue(finish.waitForExistence(timeout: 5))
        tap(corners[2])
        XCTAssertTrue(layer("Run 2").waitForExistence(timeout: 5), "a tap on the last point doesn't end the path")
        XCTAssertFalse(finish.exists)
        XCTAssertGreaterThan(Double(stitchCount - line), 1.4 * Double(line))
        let lines = stitchCount

        // A tap back on the first point closes it into a shape, which is filled.
        let shape = [CGVector(dx: 0.20, dy: 0.62), CGVector(dx: 0.45, dy: 0.62), CGVector(dx: 0.32, dy: 0.76)]
        shape.forEach(tap)
        tap(shape[0])
        XCTAssertTrue(layer("Fill 1").waitForExistence(timeout: 5), "a closed path isn't a filled shape")
        XCTAssertGreaterThan(stitchCount - lines, 20 * line)
        shoot("pen-shape")
        // One change, to undo.
        app.buttons["Undo"].tap()
        XCTAssertTrue(layer("Fill 1").waitForNonExistence(timeout: 5))
        XCTAssertEqual(stitchCount, lines)

        // A touch dragged is a point the line curves through: longer than
        // straight across.
        let (from, to) = (CGVector(dx: 0.20, dy: 0.66), CGVector(dx: 0.45, dy: 0.66))
        tap(from)
        tap(to)
        finish.tap()
        XCTAssertTrue(layer("Run 3").waitForExistence(timeout: 5))
        let straight = stitchCount - lines
        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount, lines)
        app.coordinate(withNormalizedOffset: from)
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.26, dy: 0.80)))
        tap(to)
        shoot("pen-curve")
        // Another tool taken up ends the path too.
        app.buttons["Select"].tap()
        XCTAssertTrue(layer("Run 3").waitForExistence(timeout: 5), "taking up another tool doesn't end the path")
        XCTAssertGreaterThan(Double(stitchCount - lines), 1.15 * Double(straight))

        // What the pen tool made is an object like any other: picked, and
        // sewn as another kind.
        // (Of the two lines that run along here, the one sewn last.)
        tap(CGVector(dx: 0.37, dy: 0.40))
        XCTAssertEqual(picked, "Run 2")
        // (The layers stay open beside the stitches: both are in place by
        // the time the kind is tapped.)
        app.buttons["Stitches"].tap()
        let kind = app.buttons["Satin"]
        XCTAssertTrue(kind.waitForExistence(timeout: 5))
        // The panel slides in: the kind is tapped once it's come to rest.
        var (was, tries) = (CGRect.null, 0)
        while kind.frame != was, tries < 20 {
            was = kind.frame
            tries += 1
            usleep(200_000)
        }
        kind.tap()
        XCTAssertTrue(layer("Satin 1").waitForExistence(timeout: 5))
        XCTAssertEqual(picked, "Satin 1")
    }

    func testTheTitleOpensTheDesignsDetailsToChange() {
        startDesign()
        draw(from: CGVector(dx: 0.35, dy: 0.42), to: CGVector(dx: 0.60, dy: 0.46))
        let drawn = stitchCount
        XCTAssertTrue(titled("Untitled"))

        // Its name, whose it is and the notes on it.
        title.tap()
        XCTAssertTrue(app.navigationBars["Details"].waitForExistence(timeout: 5))
        let name = app.textFields["design-name"]
        XCTAssertEqual(name.value as? String, "Untitled")
        name.tap()
        name.press(forDuration: 1.2)
        app.menuItems["Select All"].tap()
        name.typeText("Rosa")
        let author = app.textFields["design-author"]
        author.tap()
        author.typeText("Ana")
        let notes = app.textViews["design-notes"]
        XCTAssertTrue(app.staticTexts["0 / 2,000 characters"].exists)
        notes.tap()
        notes.typeText("For the red towel.")
        XCTAssertTrue(app.staticTexts["18 / 2,000 characters"].waitForExistence(timeout: 5))
        // (Its hoop and its cloth are the design's settings, not here.)
        XCTAssertFalse(app.textFields["Width"].exists)
        XCTAssertFalse(app.buttons["Pink"].exists)
        shoot("details")

        // Saved, it's what the design is; what was drawn is as it was.
        app.buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars["Details"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(titled("Rosa"), title.label)
        XCTAssertEqual(stitchCount, drawn)
        shoot("details-saved")

        // And it's what the details say the next time.
        title.tap()
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        XCTAssertEqual(name.value as? String, "Rosa")
        XCTAssertEqual(author.value as? String, "Ana")
        XCTAssertEqual(notes.value as? String, "For the red towel.")

        // Cancelled, nothing of what was changed is kept.
        author.tap()
        author.typeText(" Luz")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["Details"].waitForNonExistence(timeout: 5))
        title.tap()
        XCTAssertTrue(author.waitForExistence(timeout: 5))
        XCTAssertEqual(author.value as? String, "Ana")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["Details"].waitForNonExistence(timeout: 5))

        // The start screen has it by its new name.
        app.buttons["Designs"].tap()
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Rosa'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5))
    }

    func testTheDesignSettingsLayOutTheClothToWorkOn() {
        startDesign()
        draw(from: CGVector(dx: 0.35, dy: 0.42), to: CGVector(dx: 0.60, dy: 0.46))
        let drawn = stitchCount

        // The gear is at the end of the top right bar, past the stitches.
        let (gear, stitches) = (app.buttons["Design settings"], app.buttons["Stitches"])
        XCTAssertGreaterThanOrEqual(gear.frame.minX, stitches.frame.maxX)
        XCTAssertLessThan(gear.frame.minX, stitches.frame.maxX + 12)
        XCTAssertEqual(gear.frame.midY, stitches.frame.midY, accuracy: 2)
        gear.tap()
        XCTAssertTrue(app.staticTexts["For this design only."].waitForExistence(timeout: 5))

        // The grid: a centimetre apart to begin with; closer, or none.
        XCTAssertTrue(app.buttons["mm"].isSelected)
        for size in ["Off", "1 mm", "5 mm", "10 mm", "25 mm"] {
            XCTAssertTrue(app.buttons[size].exists, size)
        }
        XCTAssertTrue(app.buttons["10 mm"].isSelected)
        app.buttons["5 mm"].tap()
        XCTAssertTrue(app.buttons["5 mm"].isSelected)
        shoot("design-settings")

        // The hoop: one of the usual ones is set as it's tapped, and what
        // was drawn is as it was.
        let (usual, larger) = (app.buttons["100 × 100 mm"], app.buttons["130 × 180 mm"])
        XCTAssertTrue(usual.isSelected)
        larger.tap()
        XCTAssertTrue(titled("130 × 180 mm"), title.label)
        XCTAssertTrue(larger.isSelected)
        XCTAssertFalse(usual.isSelected)
        XCTAssertEqual(stitchCount, drawn)
        // Or its sides are typed, and applied: if it's a size a hoop can be.
        let (width, apply) = (app.textFields["Width"], app.buttons["Apply"])
        XCTAssertEqual(width.value as? String, "130")
        XCTAssertEqual(app.textFields["Height"].value as? String, "180")
        XCTAssertFalse(apply.isEnabled, "it's the hoop it has")
        width.tap()
        width.press(forDuration: 1.2)
        app.menuItems["Select All"].tap()
        width.typeText("5")
        XCTAssertFalse(apply.isEnabled, "5 mm is no hoop")
        width.typeText("0")
        XCTAssertTrue(apply.isEnabled)
        apply.tap()
        XCTAssertTrue(titled("50 × 180 mm"), title.label)
        XCTAssertFalse(larger.isSelected)

        // The cloth's color.
        let pink = app.buttons["Pink"]
        XCTAssertTrue(app.buttons["Natural"].isSelected)
        pink.tap()
        XCTAssertTrue(pink.isSelected)
        XCTAssertFalse(app.buttons["Natural"].isSelected)

        // In inches, everything's in inches: the grid too.
        app.buttons["inch"].tap()
        XCTAssertTrue(titled("2.0 × 7.1 in"), title.label)
        XCTAssertTrue(app.buttons["1/4 in"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["1/4 in"].isSelected)
        XCTAssertTrue(app.buttons["3.9 × 3.9 in"].exists)
        XCTAssertEqual(width.value as? String, "1.97")
        XCTAssertFalse(apply.isEnabled, "it's the hoop it has, in inches")
        shoot("design-settings-inch")

        // Tapped away from, it's gone; and it's all as it was left the
        // next time.
        tap(CGVector(dx: 0.3, dy: 0.6))
        XCTAssertTrue(app.staticTexts["For this design only."].waitForNonExistence(timeout: 5))
        shoot("design-settings-set")
        gear.tap()
        XCTAssertTrue(app.buttons["inch"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["inch"].isSelected)
        XCTAssertTrue(app.buttons["1/4 in"].isSelected)
        XCTAssertTrue(pink.isSelected)
        app.buttons["Off"].tap()
        app.buttons["mm"].tap()
        XCTAssertTrue(app.buttons["Off"].isSelected)
        XCTAssertTrue(titled("50 × 180 mm"), title.label)
    }

    func testTheDesignSettingsAreAllThereHoweverMuchRoomThereIs() {
        startDesign()
        let gear = app.buttons["Design settings"]
        let name = app.staticTexts["design-settings-title"]
        let last = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Custom hoops can be'")).firstMatch
        let window = { self.app.windows.firstMatch.frame }

        // Upright, there's room for all of them: from what they are, at
        // the top, to the last line.
        gear.tap()
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        XCTAssertTrue(name.isHittable, "what the settings are is cut off")
        XCTAssertGreaterThan(name.frame.minY, gear.frame.maxY)
        XCTAssertTrue(last.isHittable, "the last of the settings is cut off")
        XCTAssertLessThan(last.frame.maxY, window().maxY)
        shoot("design-settings-upright")
        tap(CGVector(dx: 0.2, dy: 0.9))
        XCTAssertTrue(name.waitForNonExistence(timeout: 5))

        // On its side there's less: what they are stays at the top, and
        // the rest is reached by scrolling.
        XCUIDevice.shared.orientation = .landscapeLeft
        var waits = 0
        while window().width < window().height, waits < 20 {
            usleep(250_000)
            waits += 1
        }
        usleep(700_000)
        gear.tap()
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        XCTAssertTrue(name.isHittable, "on its side, what the settings are is cut off")
        XCTAssertGreaterThan(name.frame.minY, gear.frame.maxY)
        XCTAssertTrue(app.buttons["mm"].isHittable)
        shoot("design-settings-landscape")
        var swipes = 0
        while !last.isHittable, swipes < 4 {
            // (From under what they are, up to it.)
            let from = name.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 12))
            from.press(forDuration: 0.05, thenDragTo: name.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 2)))
            swipes += 1
        }
        XCTAssertTrue(last.isHittable, "on its side, the last of the settings can't be reached")
        XCTAssertLessThan(last.frame.maxY, window().maxY)
        XCTAssertTrue(name.isHittable, "scrolled, what the settings are is gone")
        shoot("design-settings-landscape-end")
    }

    func testTheZoomBarShowsTheClothLargerAndSmaller() {
        startDesign()
        let level = app.staticTexts["zoom-level"]
        /// The number in "142 %".
        func percent() -> Int {
            Int((level.value as? String ?? "").filter(\.isNumber)) ?? -1
        }
        let (closer, further) = (app.buttons["Zoom in"], app.buttons["Zoom out"])
        let (whole, between) = (app.buttons["Fit hoop to screen"], app.buttons["Fit hoop between the panels"])
        let rulers = app.buttons["Rulers"]

        // Shut, it's one round button with an arrow, in the bottom left
        // corner, clear of the tools over it.
        app.buttons["Select"].tap()
        let window = app.windows.firstMatch.frame
        let toggle = app.buttons["zoom-toggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.label, "Show zoom bar")
        XCTAssertFalse(closer.exists)
        XCTAssertFalse(level.exists)
        XCTAssertLessThan(toggle.frame.minX, window.minX + 30)
        XCTAssertGreaterThan(toggle.frame.maxY, window.maxY - 60)
        XCTAssertEqual(toggle.frame.width, toggle.frame.height, accuracy: 1)
        XCTAssertGreaterThan(toggle.frame.minY, app.buttons["Thread color"].frame.maxY + 20)
        shoot("zoom-shut")

        // The arrow brings the bar out of it, to the right: in, how large,
        // out; then the whole hoop, on the screen or between what's over
        // it; and last of all, the rulers. The arrow stays where it was,
        // turned round.
        let corner = toggle.frame
        toggle.tap()
        XCTAssertTrue(closer.waitForExistence(timeout: 5), "the zoom bar didn't come out")
        usleep(500_000)
        XCTAssertEqual(toggle.label, "Hide zoom bar")
        XCTAssertEqual(toggle.frame, corner)
        let row = [toggle.frame, closer.frame, level.frame, further.frame, whole.frame, between.frame, rulers.frame]
        for (left, right) in zip(row, row.dropFirst()) {
            XCTAssertLessThanOrEqual(left.maxX, right.minX + 1)
            XCTAssertEqual(left.midY, right.midY, accuracy: 2)
        }
        XCTAssertLessThan(rulers.frame.maxX, window.midX)
        XCTAssertGreaterThan(closer.frame.minY, app.buttons["Thread color"].frame.maxY + 20, "it's over the tools")
        shoot("zoom-out-of-its-button")
        // Whatever the tool, it and the bar in the middle are clear of
        // each other: beside one another, or one over the other.
        for tool in ["Running stitch", "Satin stitch"] {
            app.buttons[tool].tap()
            let slider = app.sliders.firstMatch
            XCTAssertTrue(slider.waitForExistence(timeout: 5))
            usleep(500_000)
            let bar = toggle.frame.union(rulers.frame).insetBy(dx: -6, dy: -6)
            XCTAssertFalse(bar.intersects(slider.frame), tool)
            XCTAssertLessThan(toggle.frame.minX, window.minX + 30, tool)
            XCTAssertGreaterThan(closer.frame.minY, app.buttons["Thread color"].frame.maxY, tool)
            shoot("zoom-with-\(tool)")
        }
        // And the arrow puts it away again.
        toggle.tap()
        XCTAssertTrue(closer.waitForNonExistence(timeout: 5))
        XCTAssertEqual(toggle.label, "Show zoom bar")
        app.buttons["Running stitch"].tap()
        openZoom()

        // The hoop fitted to the screen is larger than life; a line across
        // the screen is so many stitches.
        let fit = percent()
        XCTAssertGreaterThan(fit, 100)
        XCTAssertLessThan(fit, 200)
        let (from, to) = (CGVector(dx: 0.30, dy: 0.50), CGVector(dx: 0.70, dy: 0.50))
        draw(from: from, to: to)
        let far = stitchCount
        app.buttons["Undo"].tap()

        // Closer, step by step: the same line across the screen is less
        // cloth, and fewer stitches.
        closer.tap()
        XCTAssertEqual(percent(), 150)
        closer.tap()
        XCTAssertEqual(percent(), 200)
        closer.tap()
        XCTAssertEqual(percent(), 300)
        shoot("zoomed-in")
        draw(from: from, to: to)
        let near = stitchCount
        XCTAssertLessThan(Double(near), 0.7 * Double(far))
        XCTAssertGreaterThan(near, 2)

        // And back out, a step, or all the way to the hoop.
        further.tap()
        XCTAssertEqual(percent(), 200)
        app.buttons["Fit hoop to screen"].tap()
        XCTAssertEqual(percent(), fit)

        // As far out as it goes, there's no further.
        var taps = 0
        while further.isEnabled, taps < 20 {
            further.tap()
            taps += 1
        }
        XCTAssertEqual(percent(), 20)
        XCTAssertFalse(further.isEnabled)
        XCTAssertTrue(closer.isEnabled)
        shoot("zoomed-out")

        // The whole hoop between the tools and the layers: smaller, to fit
        // there, and filling most of it.
        app.buttons["Layers"].tap()
        let panel = app.otherElements["layers-panel"]
        XCTAssertTrue(panel.waitForExistence(timeout: 5))
        usleep(500_000)
        between.tap()
        let narrow = percent()
        XCTAssertLessThan(narrow, fit)
        let room = panel.frame.minX - app.buttons["Select"].frame.maxX
        let hoop = 100 * Double(narrow) / 100 * 132 / 25.4
        XCTAssertLessThan(hoop, room)
        XCTAssertGreaterThan(hoop, 0.8 * room)
        shoot("fit-between")
        // On the whole screen, part of it is under the panel again.
        whole.tap()
        XCTAssertEqual(percent(), fit)
        // With no panel, between is nearly the whole screen.
        app.buttons["Layers"].tap()
        XCTAssertTrue(panel.waitForNonExistence(timeout: 5))
        between.tap()
        XCTAssertGreaterThan(percent(), narrow)
        shoot("fit-between-no-panel")
    }

    /// A ready shape where the Shapes button offers it ("heart"); among
    /// the ones added lately, above them; and in the gallery of them all.
    private func shape(_ name: String) -> XCUIElement {
        app.buttons["shape-\(name)"]
    }

    private func recent(_ name: String) -> XCUIElement {
        app.buttons["recent-\(name)"]
    }

    private func inGallery(_ name: String) -> XCUIElement {
        app.buttons["gallery-\(name)"]
    }

    private static let shapes = [
        "circle", "ellipse", "square", "rectangle", "triangle", "diamond", "pentagon", "hexagon",
        "star", "heart", "flower", "cloud", "drop", "moon", "arrow", "plus",
    ]

    /// The shapes only the gallery has, as it lays them out.
    private static let drawn = [
        "fire", "palm", "cactus", "tree", "cherry", "snowflake", "monstera", "clouds", "saturn",
        "whale", "whaleTail", "whaleLeaping", "beetle", "butterfly", "hummingbird",
        "bookmark", "banner", "bannerArch", "ribbon", "paperclip", "pinwheel", "openBook", "book",
    ]

    /// A shape's tile in the gallery, scrolled to. (Its tiles are made as
    /// they come into view.)
    private func found(_ name: String) -> XCUIElement {
        let tile = inGallery(name)
        var swipes = 0
        while !tile.exists || !tile.isHittable, swipes < 24 {
            app.scrollViews.firstMatch.swipeUp(velocity: .slow)
            swipes += 1
        }
        XCTAssertTrue(tile.exists, name)
        return tile
    }

    func testAReadyShapeIsAddedFromTheTools() {
        startDesign()
        // Under the pen tool, and over the thread.
        let shapes = app.buttons["Shapes"]
        XCTAssertGreaterThanOrEqual(shapes.frame.minY, app.buttons["Pen"].frame.maxY)
        XCTAssertLessThanOrEqual(shapes.frame.maxY, app.buttons["Thread color"].frame.minY)
        // The tools are clear of the zoom button under them.
        XCTAssertLessThan(app.buttons["Thread color"].frame.maxY, app.buttons["zoom-toggle"].frame.minY)

        shapes.tap()
        for name in Self.shapes {
            XCTAssertTrue(shape(name).waitForExistence(timeout: 5), name)
        }
        XCTAssertEqual(shape("heart").label, "Heart")
        // None added yet, there are none added lately.
        XCTAssertFalse(app.staticTexts["Recent"].exists)
        shoot("shapes")

        // One chosen is in the middle of the hoop, filled, and picked, with
        // the arrow: there to move, to size and to do things to.
        shape("heart").tap()
        XCTAssertTrue(shape("heart").waitForNonExistence(timeout: 5))
        XCTAssertEqual(picked, "Fill 1")
        XCTAssertTrue(app.buttons["Select"].isSelected)
        XCTAssertTrue(app.buttons["Delete"].waitForExistence(timeout: 5))
        let heart = stitchCount
        XCTAssertGreaterThan(heart, 300)
        shoot("shape-heart")

        // Adding it is one change.
        shapes.tap()
        shape("star").tap()
        XCTAssertTrue(shape("star").waitForNonExistence(timeout: 5))
        XCTAssertEqual(picked, "Fill 2")
        XCTAssertGreaterThan(stitchCount, heart)
        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount, heart)

        // It's an object like any other: sewn as a line round it, say.
        tap(CGVector(dx: 0.5, dy: 0.5))
        XCTAssertEqual(picked, "Fill 1")
        app.buttons["Stitches"].tap()
        let run = app.buttons["Run"]
        XCTAssertTrue(run.waitForExistence(timeout: 5))
        var (was, tries) = (CGRect.null, 0)
        while run.frame != was, tries < 20 {
            was = run.frame
            tries += 1
            usleep(200_000)
        }
        run.tap()
        XCTAssertTrue(app.buttons["Stitches"].exists)
        XCTAssertEqual(picked, "Run 1")
        XCTAssertLessThan(stitchCount, heart / 3)
        app.buttons["Stitches"].tap()
        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount, heart)

        // Every one of them is something to sew.
        var sewn = stitchCount
        for name in Self.shapes {
            shapes.tap()
            XCTAssertTrue(shape(name).waitForExistence(timeout: 5), name)
            shape(name).tap()
            XCTAssertTrue(shape(name).waitForNonExistence(timeout: 5), name)
            let now = stitchCount
            XCTAssertGreaterThan(now, sewn + 100, name)
            sewn = now
        }
    }

    func testTheShapesAddedLatelyComeFirstAndAGalleryHasThemAll() {
        startDesign()
        let shapes = app.buttons["Shapes"]
        func add(_ name: String) {
            shapes.tap()
            XCTAssertTrue(shape(name).waitForExistence(timeout: 5), name)
            shape(name).tap()
            XCTAssertTrue(shape(name).waitForNonExistence(timeout: 5), name)
        }

        // The ones added lately are above the rest, the latest first, with
        // a name of their own over them.
        add("heart")
        add("star")
        shapes.tap()
        XCTAssertTrue(recent("star").waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Recent"].exists)
        XCTAssertEqual(recent("star").label, "Star")
        XCTAssertLessThan(recent("star").frame.minX, recent("heart").frame.minX)
        XCTAssertLessThanOrEqual(recent("heart").frame.maxY, shape("circle").frame.minY)
        XCTAssertFalse(recent("circle").exists)
        // Under them all is the way to the gallery.
        let more = app.buttons["more-shapes"]
        XCTAssertGreaterThanOrEqual(more.frame.minY, shape("plus").frame.maxY)
        shoot("shapes-recent")

        // One of them added again is the latest; and it's added.
        let two = stitchCount
        recent("heart").tap()
        XCTAssertTrue(recent("heart").waitForNonExistence(timeout: 5))
        XCTAssertEqual(picked, "Fill 3")
        XCTAssertGreaterThan(stitchCount, two)
        shapes.tap()
        XCTAssertTrue(recent("heart").waitForExistence(timeout: 5))
        XCTAssertLessThan(recent("heart").frame.minX, recent("star").frame.minX)

        // The gallery: a page of its own with every shape, in groups.
        more.tap()
        XCTAssertTrue(app.navigationBars["Shapes"].waitForExistence(timeout: 5))
        for group in ["Basic", "Symbols", "Nature"] {
            XCTAssertTrue(app.staticTexts[group].exists, group)
        }
        let page = app.navigationBars["Shapes"].frame
        XCTAssertGreaterThan(page.width, 0.7 * app.windows.firstMatch.frame.width)
        shoot("shape-gallery")
        // (The plain ones in the order the gallery has them, then the rest:
        // further down each time.)
        let plain = [
            "circle", "ellipse", "square", "rectangle", "triangle", "diamond", "pentagon", "hexagon",
            "star", "heart", "arrow", "plus", "flower", "cloud", "drop", "moon",
        ]
        for name in plain + Self.drawn {
            found(name)
        }
        XCTAssertEqual(inGallery("whaleTail").label, "Whale tail")
        for group in ["Animals", "Objects"] {
            XCTAssertTrue(app.staticTexts[group].exists, group)
        }
        shoot("shape-gallery-end")
        // Left without choosing, nothing's added.
        let three = stitchCount
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["Shapes"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(stitchCount, three)

        // One chosen there is added as any other, and is the latest too.
        shapes.tap()
        more.tap()
        XCTAssertTrue(inGallery("moon").waitForExistence(timeout: 5))
        inGallery("moon").tap()
        XCTAssertTrue(app.navigationBars["Shapes"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(picked, "Fill 4")
        XCTAssertGreaterThan(stitchCount, three)

        // No more than a row of them is kept.
        add("drop")
        add("plus")
        shapes.tap()
        XCTAssertTrue(recent("plus").waitForExistence(timeout: 5))
        let row = ["plus", "drop", "moon", "heart"].map { recent($0).frame }
        for (left, right) in zip(row, row.dropFirst()) {
            XCTAssertLessThan(left.minX, right.minX)
            XCTAssertEqual(left.midY, right.midY, accuracy: 1)
        }
        XCTAssertFalse(recent("star").exists)
    }

    /// The ready shapes and their groups are the engine's, named in the
    /// language the app is in.
    func testTheReadyShapesAreNamedInTheAppsLanguage() {
        app.terminate()
        var arguments = app.launchArguments
        arguments[arguments.firstIndex(of: "(en)")!] = "(pt-BR)"
        arguments[arguments.firstIndex(of: "en_US")!] = "pt_BR"
        app.launchArguments = arguments
        app.launch()
        app.buttons["new-design-center"].tap()
        app.buttons["Criar"].tap()
        let shapes = app.buttons["Formas"]
        XCTAssertTrue(shapes.waitForExistence(timeout: 5), "the editor didn't open")

        // The usual ones, beside the tools.
        shapes.tap()
        XCTAssertTrue(shape("circle").waitForExistence(timeout: 5))
        XCTAssertEqual(shape("circle").label, "Círculo")
        XCTAssertEqual(shape("moon").label, "Lua")
        XCTAssertEqual(Self.shapes.filter { shape($0).exists }.count, 16)
        shoot("shapes-pt")

        // The gallery of them all, by groups.
        app.buttons["more-shapes"].tap()
        XCTAssertTrue(inGallery("circle").waitForExistence(timeout: 5))
        for group in ["Básicas", "Símbolos", "Natureza"] {
            XCTAssertTrue(app.staticTexts[group].exists, group)
        }
        shoot("shape-gallery-pt")
        XCTAssertEqual(found("whaleTail").label, "Cauda de baleia")
        XCTAssertEqual(found("label-3").label, "Etiqueta 3")
        XCTAssertTrue(app.staticTexts["Etiquetas"].exists)
        found("label-3").tap()
        XCTAssertTrue(inGallery("label-3").waitForNonExistence(timeout: 5))
        XCTAssertGreaterThan(stitchCount, 100)
    }

    func testEveryDrawnShapeIsSomethingToSew() {
        startDesign()
        var sewn = 0
        for name in Self.drawn {
            app.buttons["Shapes"].tap()
            let more = app.buttons["more-shapes"]
            XCTAssertTrue(more.waitForExistence(timeout: 5), name)
            more.tap()
            XCTAssertTrue(app.navigationBars["Shapes"].waitForExistence(timeout: 5), name)
            found(name).tap()
            XCTAssertTrue(app.navigationBars["Shapes"].waitForNonExistence(timeout: 5), name)
            let now = stitchCount
            XCTAssertGreaterThan(now, sewn + 50, name)
            sewn = now
            if name == "hummingbird" {
                shoot("shape-hummingbird")
            }
            // (One at a time on the cloth: the next isn't sewn over it.)
            app.buttons["Delete"].tap()
            sewn = stitchCount
        }
    }

    /// A catalog of shapes as the repository's is, for the app to read
    /// instead: a whale (which the app has), a crown and a tent (which it
    /// hasn't), the tent in a group the app doesn't know.
    private static let catalog = """
        {"version": 1,
         "groups": [{"id": "animals", "title": {"en": "Animals", "pt-BR": "Animais"}},
                    {"id": "objects", "title": {"en": "Objects", "pt-BR": "Objetos"}},
                    {"id": "camping", "title": {"en": "Camping", "pt-BR": "Acampamento"}}],
         "shapes": [
          {"id": "whale", "file": "animals/whale.svg", "group": "animals", "title": {"en": "Whale", "pt-BR": "Baleia"},
           "outline": "-5000,-3000 5000,-3000 5000,3000 -5000,3000"},
          {"id": "crown", "file": "objects/crown.svg", "group": "objects", "title": {"en": "Crown", "pt-BR": "Coroa"},
           "outline": "-5000,-5000 -2500,0 0,-5000 2500,0 5000,-5000 5000,5000 -5000,5000"},
          {"id": "tent", "file": "camping/tent.svg", "group": "camping", "title": {"en": "Tent", "pt-BR": "Barraca"},
           "outline": "0,-5000 5000,5000 -5000,5000"}]}
        """

    func testShapesNotInTheAppAreDownloadedFromTheCatalogIntoTheGallery() {
        app.terminate()
        // (In base64: an argument loses its quotes on the way to the app.)
        app.launchArguments += ["-shapeCatalog", Data(Self.catalog.utf8).base64EncodedString()]
        app.launch()
        startDesign()
        let shapes = app.buttons["Shapes"]
        func gallery() {
            shapes.tap()
            let more = app.buttons["more-shapes"]
            XCTAssertTrue(more.waitForExistence(timeout: 5))
            more.tap()
            XCTAssertTrue(app.navigationBars["Shapes"].waitForExistence(timeout: 5))
        }

        // Beside the plus, in the gallery's corner.
        gallery()
        let get = app.buttons["shape-catalog"]
        let plus = app.buttons["Add a shape"]
        XCTAssertTrue(get.waitForExistence(timeout: 5))
        XCTAssertEqual(get.frame.midY, plus.frame.midY, accuracy: 2)
        XCTAssertLessThan(abs(get.frame.midX - plus.frame.midX), 70)
        XCTAssertFalse(app.staticTexts["Downloaded"].exists)

        // On the whole screen: the new ones first, the one the app has
        // not among them.
        get.tap()
        XCTAssertTrue(app.navigationBars["Get shapes"].waitForExistence(timeout: 5))
        let (crown, tent, whale) = (app.buttons["catalog-crown"], app.buttons["catalog-tent"], app.buttons["catalog-whale"])
        XCTAssertTrue(crown.waitForExistence(timeout: 5), "the crown isn't in the catalog")
        XCTAssertEqual(crown.label, "Crown")
        XCTAssertEqual(crown.value as? String ?? "", "")
        XCTAssertTrue(tent.exists)
        XCTAssertTrue(app.staticTexts["Camping"].exists, "a group the app doesn't know isn't shown")
        XCTAssertFalse(whale.exists)
        let window = app.windows.firstMatch.frame
        XCTAssertGreaterThan(app.navigationBars["Get shapes"].frame.width, 0.9 * window.width, "not on the whole screen")
        shoot("catalog-new")
        // All of them: the whale is in the app.
        app.buttons["All shapes"].tap()
        XCTAssertTrue(whale.waitForExistence(timeout: 5))
        XCTAssertEqual(whale.value as? String, "In the app")
        // Searched for.
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("ten")
        XCTAssertTrue(crown.waitForNonExistence(timeout: 5))
        XCTAssertTrue(tent.exists)
        search.buttons["Clear text"].tap()
        XCTAssertTrue(crown.waitForExistence(timeout: 5))

        // Tapped, it's downloaded.
        crown.tap()
        XCTAssertEqual(crown.value as? String, "Downloaded")
        shoot("catalog-downloaded")
        app.buttons["catalog-done"].tap()
        XCTAssertTrue(app.navigationBars["Get shapes"].waitForNonExistence(timeout: 5))

        // In the gallery among the ones downloaded, and added like any
        // other shape.
        XCTAssertTrue(app.staticTexts["Downloaded"].waitForExistence(timeout: 5))
        let got = inGallery("crown")
        XCTAssertEqual(got.label, "Crown")
        XCTAssertLessThan(got.frame.maxY, inGallery("circle").frame.minY)
        shoot("gallery-downloaded")
        got.tap()
        XCTAssertTrue(app.navigationBars["Shapes"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(picked, "Fill 1")
        XCTAssertGreaterThan(stitchCount, 300)
        // And among the ones added lately.
        shapes.tap()
        XCTAssertTrue(app.buttons["recent-crown"].waitForExistence(timeout: 5))
        app.buttons["more-shapes"].tap()
        XCTAssertTrue(app.navigationBars["Shapes"].waitForExistence(timeout: 5))
        app.buttons["Cancel"].tap()

        // Kept from one launch to the next; and, deleted, gone from the
        // gallery.
        app.terminate()
        if let flag = app.launchArguments.firstIndex(of: "-downloadedShapes") {
            app.launchArguments.removeSubrange(flag...(flag + 1))
        }
        app.launch()
        startDesign()
        gallery()
        XCTAssertTrue(inGallery("crown").waitForExistence(timeout: 5))
        inGallery("crown").press(forDuration: 1)
        app.buttons["Delete"].tap()
        XCTAssertTrue(inGallery("crown").waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Downloaded"].exists)
        app.buttons["Cancel"].tap()

        // Where it can't be got, it says so, and offers to try again.
        app.terminate()
        if let flag = app.launchArguments.firstIndex(of: "-shapeCatalog") {
            app.launchArguments[flag + 1] = Data("<html>not a catalog</html>".utf8).base64EncodedString()
        }
        app.launch()
        startDesign()
        gallery()
        app.buttons["shape-catalog"].tap()
        XCTAssertTrue(app.staticTexts["Couldn't load the shapes"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["catalog-retry"].exists)
        shoot("catalog-failed")
        app.buttons["catalog-done"].tap()
        XCTAssertTrue(app.navigationBars["Get shapes"].waitForNonExistence(timeout: 5))
    }

    func testTheGalleryHasShapesFromSheetsAndOnesOfThePersonsOwn() {
        // A drawing with two things in it, read as a file chosen with the
        // plus would be: a square, and a disc in another color.
        app.terminate()
        // (In base64: an argument loses its quotes on the way to the app.)
        let drawing = "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 200 100'>"
            + "<rect x='10' y='20' width='60' height='60'/>"
            + "<g transform='translate(100 0)'><path d='M50 20 a30 30 0 1 0 0.1 0 z' fill='#c22'/></g></svg>"
        app.launchArguments += ["-addShape", Data(drawing.utf8).base64EncodedString()]
        app.launch()
        startDesign()
        let shapes = app.buttons["Shapes"]
        func gallery() {
            shapes.tap()
            let more = app.buttons["more-shapes"]
            XCTAssertTrue(more.waitForExistence(timeout: 5))
            more.tap()
            XCTAssertTrue(app.navigationBars["Shapes"].waitForExistence(timeout: 5))
        }

        // The person's own come first, named for the file, each thing in it
        // a shape; and the plus that adds them is in the top right corner.
        gallery()
        XCTAssertTrue(app.staticTexts["My shapes"].waitForExistence(timeout: 5))
        let (square, disc) = (app.buttons["Test 1"], app.buttons["Test 2"])
        XCTAssertTrue(square.exists)
        XCTAssertTrue(disc.exists)
        XCTAssertLessThan(square.frame.minX, disc.frame.minX)
        XCTAssertLessThan(disc.frame.maxY, inGallery("circle").frame.minY)
        let plus = app.buttons["Add a shape"]
        XCTAssertTrue(plus.exists)
        let bar = app.navigationBars["Shapes"].frame
        XCTAssertGreaterThan(plus.frame.midX, bar.midX + 0.3 * bar.width)
        XCTAssertEqual(plus.frame.midY, bar.midY, accuracy: 12)
        shoot("gallery-own")

        // One of them is added like any other shape: a disc is about three
        // quarters of the square it fits in.
        disc.tap()
        XCTAssertTrue(app.navigationBars["Shapes"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(picked, "Fill 1")
        let round = stitchCount
        XCTAssertGreaterThan(round, 300)
        app.buttons["Delete"].tap()
        gallery()
        square.tap()
        XCTAssertTrue(app.navigationBars["Shapes"].waitForNonExistence(timeout: 5))
        let boxed = stitchCount
        XCTAssertGreaterThan(Double(boxed), 1.1 * Double(round))
        XCTAssertLessThan(Double(boxed), 1.6 * Double(round))
        app.buttons["Delete"].tap()
        // And is among the ones added lately.
        shapes.tap()
        XCTAssertTrue(app.staticTexts["Recent"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Test 1"].exists)
        XCTAssertTrue(app.buttons["Test 2"].exists)

        // The shapes from the sheets, in groups of their own: one of each
        // kind is something to sew.
        app.buttons["more-shapes"].tap()
        XCTAssertTrue(app.navigationBars["Shapes"].waitForExistence(timeout: 5))
        XCTAssertEqual(found("lightning-1").label, "Lightning")
        XCTAssertEqual(found("label-15").label, "Label 15")
        XCTAssertTrue(app.staticTexts["Labels"].exists)
        XCTAssertEqual(found("abstract-32").label, "Abstract 32")
        shoot("gallery-sheets")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["Shapes"].waitForNonExistence(timeout: 5))
        for name in ["lightning-1", "star-8", "flower-9", "badge-5", "label-1", "blob-3", "abstract-19"] {
            gallery()
            found(name).tap()
            XCTAssertTrue(app.navigationBars["Shapes"].waitForNonExistence(timeout: 5), name)
            XCTAssertGreaterThan(stitchCount, 100, name)
            if name == "badge-5" {
                shoot("shape-badge")
            }
            app.buttons["Delete"].tap()
        }

        // One of the person's own held down can be deleted. (Once the
        // page has come to rest: held while it's still settling, a tile
        // takes it as a tap.)
        gallery()
        sleep(2)
        square.press(forDuration: 1.2)
        let delete = app.buttons["Delete"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        delete.tap()
        XCTAssertTrue(square.waitForNonExistence(timeout: 5))
        XCTAssertTrue(disc.exists)
    }

    func testTheRulersButtonShowsRulersAlongTheHoop() {
        startDesign()
        // Last in the zoom bar, after the ways to fit the hoop.
        openZoom()
        let rulers = app.buttons["Rulers"]
        let fit = app.buttons["Fit hoop between the panels"]
        XCTAssertGreaterThanOrEqual(rulers.frame.minX, fit.frame.maxX - 1)
        XCTAssertEqual(rulers.frame.midY, fit.frame.midY, accuracy: 2)
        XCTAssertGreaterThan(rulers.frame.maxY, app.windows.firstMatch.frame.maxY - 60)
        XCTAssertFalse(rulers.isSelected)
        shoot("rulers-off")

        // On, and off again; drawing goes on as before with them there.
        rulers.tap()
        XCTAssertTrue(rulers.isSelected)
        shoot("rulers-on")
        draw(from: CGVector(dx: 0.35, dy: 0.42), to: CGVector(dx: 0.60, dy: 0.46))
        XCTAssertGreaterThan(stitchCount, 8)

        // They're ruled as the grid is, in the design's unit: closer, and
        // in inches.
        app.buttons["Design settings"].tap()
        XCTAssertTrue(app.buttons["5 mm"].waitForExistence(timeout: 5))
        app.buttons["5 mm"].tap()
        tap(CGVector(dx: 0.3, dy: 0.7))
        XCTAssertTrue(app.buttons["5 mm"].waitForNonExistence(timeout: 5))
        shoot("rulers-5mm")
        app.buttons["Design settings"].tap()
        XCTAssertTrue(app.buttons["inch"].waitForExistence(timeout: 5))
        app.buttons["inch"].tap()
        tap(CGVector(dx: 0.3, dy: 0.7))
        XCTAssertTrue(app.buttons["inch"].waitForNonExistence(timeout: 5))
        shoot("rulers-inch")

        // Zoomed in till the hoop's edges are out of sight, they stay in
        // sight.
        for _ in 0..<3 {
            app.buttons["Zoom in"].tap()
        }
        shoot("rulers-zoomed")
        XCTAssertTrue(rulers.isSelected)
        rulers.tap()
        XCTAssertFalse(rulers.isSelected)
    }

    func testTheThreadsPopoverHasTheOnesChosenLatelyAndTheMakersCharts() {
        startDesign()
        let thread = app.buttons["Thread color"]
        let chart = app.buttons["thread-chart"]
        func recent(_ place: Int) -> XCUIElement {
            app.buttons["recent-thread-\(place)"]
        }
        func swatch(_ known: String) -> XCUIElement {
            app.buttons["thread-\(known)"]
        }

        // The app's own few colors to begin with, and none chosen lately.
        thread.tap()
        XCTAssertTrue(chart.waitForExistence(timeout: 5))
        XCTAssertTrue(chart.label.contains("Basic"), chart.label)
        XCTAssertFalse(app.staticTexts["Recent"].exists)
        XCTAssertTrue(swatch("Navy").isSelected)
        swatch("Red").tap()
        XCTAssertTrue(chart.waitForNonExistence(timeout: 5))
        XCTAssertEqual(thread.value as? String, "Red")

        // One chosen is the first of the ones chosen lately, above the
        // chart.
        thread.tap()
        XCTAssertTrue(recent(0).waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Recent"].exists)
        XCTAssertEqual(recent(0).label, "Red")
        XCTAssertTrue(recent(0).isSelected)
        XCTAssertLessThan(recent(0).frame.maxY, chart.frame.minY)
        XCTAssertLessThan(chart.frame.maxY, swatch("Black").frame.minY)
        shoot("threads-basic")

        // The makers' charts, from the list: Madeira's is by number.
        chart.tap()
        let charts = ["Basic", "Madeira Polyneon", "Sulky Rayon", "Brother", "Isacord Polyester", "Robison-Anton Rayon", "Janome"]
        for name in charts {
            XCTAssertTrue(app.buttons[name].waitForExistence(timeout: 5), name)
        }
        shoot("threads-charts")
        // (The list is as wide for a long name as for a short one: it
        // doesn't have to grow to show it.)
        let listed = chart.frame
        app.buttons["Madeira Polyneon"].tap()
        XCTAssertTrue(swatch("1500").waitForExistence(timeout: 5))
        XCTAssertTrue(chart.label.contains("Madeira Polyneon"), chart.label)
        XCTAssertEqual(chart.frame.width, listed.width, accuracy: 1)
        XCTAssertEqual(chart.frame.minX, listed.minX, accuracy: 1)
        XCTAssertGreaterThan(chart.frame.width, 250)
        XCTAssertFalse(swatch("Red").exists)
        shoot("threads-madeira")
        // A chart is long: searched, it's the threads whose number has
        // what's typed in it.
        let search = app.textFields["thread-search"]
        search.tap()
        search.typeText("162")
        XCTAssertTrue(swatch("1624").waitForExistence(timeout: 5))
        XCTAssertTrue(swatch("1620").exists)
        XCTAssertFalse(swatch("1500").exists)
        shoot("threads-search")
        search.typeText("999")
        XCTAssertTrue(app.staticTexts["No threads found"].waitForExistence(timeout: 5))
        app.buttons["Clear"].tap()
        XCTAssertTrue(swatch("1500").waitForExistence(timeout: 5))
        swatch("1508").tap()
        XCTAssertTrue(chart.waitForNonExistence(timeout: 5))
        XCTAssertEqual(thread.value as? String, "Madeira Polyneon 1508")
        // It's sewn with like any other.
        draw(from: CGVector(dx: 0.35, dy: 0.42), to: CGVector(dx: 0.60, dy: 0.46))
        XCTAssertGreaterThan(stitchCount, 8)

        // The chart is the one it was left at; the latest chosen comes
        // first.
        thread.tap()
        XCTAssertTrue(chart.waitForExistence(timeout: 5))
        XCTAssertTrue(chart.label.contains("Madeira Polyneon"), chart.label)
        XCTAssertTrue(swatch("1508").isSelected)
        XCTAssertEqual(recent(0).label, "Madeira Polyneon 1508")
        XCTAssertEqual(recent(1).label, "Red")
        XCTAssertLessThan(recent(0).frame.minX, recent(1).frame.minX)

        // Another maker's has names as well as numbers.
        chart.tap()
        app.buttons["Brother"].tap()
        XCTAssertTrue(swatch("800").waitForExistence(timeout: 5))
        XCTAssertEqual(swatch("800").label, "800 Red")
        swatch("800").tap()
        XCTAssertEqual(thread.value as? String, "Brother 800 Red")

        // One of the ones chosen lately, chosen again, is the latest.
        thread.tap()
        XCTAssertEqual(recent(2).label, "Red")
        recent(2).tap()
        XCTAssertTrue(chart.waitForNonExistence(timeout: 5))
        XCTAssertEqual(thread.value as? String, "Red")
        thread.tap()
        XCTAssertEqual(recent(0).label, "Red")
        XCTAssertEqual(recent(1).label, "Brother 800 Red")
        XCTAssertEqual(recent(2).label, "Madeira Polyneon 1508")

        // The other makers', by name as well: searched by it.
        chart.tap()
        app.buttons["Sulky Rayon"].tap()
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("xmas")
        XCTAssertTrue(swatch("1147").waitForExistence(timeout: 5))
        XCTAssertEqual(swatch("1147").label, "1147 Xmas Red")
        chart.tap()
        app.buttons["Isacord Polyester"].tap()
        XCTAssertTrue(swatch("0020").waitForExistence(timeout: 5))
        chart.tap()
        app.buttons["Robison-Anton Rayon"].tap()
        XCTAssertTrue(swatch("2228").waitForExistence(timeout: 5))
    }

    func testTheAppsOwnColorsAreRoundAndTheFirstAddsOneOfThePersonsOwn() {
        startDesign()
        let thread = app.buttons["Thread color"]
        thread.tap()
        // Round, with their names; the first is the way to add one. No
        // searching among so few.
        let add = app.buttons["thread-add"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        let (black, gray) = (app.buttons["thread-Black"], app.buttons["thread-Gray"])
        XCTAssertLessThan(add.frame.minX, black.frame.minX)
        XCTAssertEqual(add.frame.midY, black.frame.midY, accuracy: 2)
        XCTAssertLessThan(black.frame.minX, gray.frame.minX)
        XCTAssertFalse(app.textFields["thread-search"].exists)
        XCTAssertTrue(app.staticTexts["Add"].exists)
        shoot("threads-round")

        // A color of one's own, typed as its hex code: it's the one to sew
        // with, and it's kept, first after the way to add one.
        add.tap()
        XCTAssertTrue(app.navigationBars["New color"].waitForExistence(timeout: 5))
        let hex = app.textFields["color-hex"]
        XCTAssertEqual(hex.value as? String, "999999")
        hex.tap()
        hex.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8))
        XCTAssertFalse(app.buttons["Add"].isEnabled, "a color is six digits")
        hex.typeText("c81e3a")
        XCTAssertEqual(hex.value as? String, "C81E3A")
        shoot("new-color")
        app.buttons["Add"].tap()
        XCTAssertTrue(app.navigationBars["New color"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(thread.value as? String, "#C81E3A")
        draw(from: CGVector(dx: 0.35, dy: 0.42), to: CGVector(dx: 0.60, dy: 0.46))
        XCTAssertGreaterThan(stitchCount, 8)
        thread.tap()
        let own = app.buttons["thread-#C81E3A"]
        XCTAssertTrue(own.waitForExistence(timeout: 5))
        XCTAssertTrue(own.isSelected)
        XCTAssertGreaterThan(own.frame.minX, add.frame.maxX - 1)
        XCTAssertLessThan(own.frame.minX, black.frame.minX)
        XCTAssertEqual(app.buttons["recent-thread-0"].label, "#C81E3A")
        shoot("threads-own")

        // Left without adding, there's no new color.
        add.tap()
        XCTAssertTrue(app.navigationBars["New color"].waitForExistence(timeout: 5))
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["New color"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(thread.value as? String, "#C81E3A")

        // Held down, one of the person's own can be deleted; the app's
        // can't.
        thread.tap()
        XCTAssertTrue(own.waitForExistence(timeout: 5))
        own.press(forDuration: 1.2)
        let delete = app.buttons["Delete"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        delete.tap()
        XCTAssertTrue(own.waitForNonExistence(timeout: 5))
        XCTAssertTrue(black.exists)
    }

    func testThePenToolGoesOnWithWhatItHasInHand() {
        startDesign()
        let (pen, arrow, finish) = (app.buttons["Pen"], app.buttons["Select"], app.buttons["Finish"])
        let (first, second, third) = (CGVector(dx: 0.25, dy: 0.34), CGVector(dx: 0.50, dy: 0.34), CGVector(dx: 0.50, dy: 0.26))
        pen.tap()
        tap(first)
        tap(second)
        // Ended by taking up the arrow, the line is there, and picked.
        arrow.tap()
        XCTAssertEqual(picked, "Run 1")
        let short = stitchCount
        XCTAssertGreaterThan(short, 8)

        // The pen tool taken up again has it in hand: its points show, with
        // no path being placed yet. A tap on its end goes on from there.
        pen.tap()
        XCTAssertFalse(finish.exists, "no path is being placed until an end is tapped")
        shoot("pen-in-hand")
        tap(second)
        XCTAssertTrue(finish.waitForExistence(timeout: 5), "a tap on its end doesn't go on with it")
        tap(third)
        XCTAssertEqual(stitchCount, short, "it's sewn again once the path ends")
        finish.tap()
        XCTAssertTrue(finish.waitForNonExistence(timeout: 5))
        let longer = stitchCount
        XCTAssertGreaterThan(Double(longer), 1.2 * Double(short))
        app.buttons["Layers"].tap()
        XCTAssertTrue(layer("Run 1").waitForExistence(timeout: 5))
        XCTAssertFalse(layer("Run 2").exists, "it's another object, not the one gone on with")
        // Going on with it is one change.
        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount, short)
        app.buttons["Redo"].tap()
        XCTAssertEqual(stitchCount, longer)

        // Ended, it's still in hand: gone on with from its other end too.
        tap(first)
        XCTAssertTrue(finish.waitForExistence(timeout: 5), "a tap on its start doesn't go on with it")
        tap(CGVector(dx: 0.25, dy: 0.26))
        finish.tap()
        XCTAssertTrue(finish.waitForNonExistence(timeout: 5))
        let longest = stitchCount
        XCTAssertGreaterThan(longest, longer)
        XCTAssertFalse(layer("Run 2").exists)

        // A tap on a point of it takes the point away: without that corner
        // the line cuts across. A tap on its outline adds one: on a
        // straight stretch that changes nothing to sew.
        tap(second)
        XCTAssertLessThan(stitchCount, longest)
        XCTAssertFalse(finish.exists)
        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount, longest)
        tap(CGVector(dx: 0.37, dy: 0.34))
        XCTAssertEqual(Double(stitchCount), Double(longest), accuracy: 2)
        XCTAssertFalse(finish.exists)
        shoot("pen-point-added")

        // A tap anywhere else begins a new path, of its own.
        tap(CGVector(dx: 0.22, dy: 0.46))
        XCTAssertTrue(finish.waitForExistence(timeout: 5))
        tap(CGVector(dx: 0.44, dy: 0.46))
        finish.tap()
        XCTAssertTrue(layer("Run 2").waitForExistence(timeout: 5))
        let lines = stitchCount

        // A shape in hand shows its points too: there's no end to go on
        // from, but a corner tapped goes, and less of it is filled.
        let corners = [
            CGVector(dx: 0.22, dy: 0.54), CGVector(dx: 0.44, dy: 0.54),
            CGVector(dx: 0.44, dy: 0.66), CGVector(dx: 0.22, dy: 0.66),
        ]
        corners.forEach(tap)
        tap(corners[0])
        XCTAssertTrue(layer("Fill 1").waitForExistence(timeout: 5))
        let filled = stitchCount - lines
        shoot("pen-shape-in-hand")
        tap(corners[2])
        XCTAssertFalse(finish.exists)
        XCTAssertLessThan(Double(stitchCount - lines), 0.75 * Double(filled))
        XCTAssertFalse(layer("Fill 2").exists)
        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount - lines, filled)

        // What wasn't placed point by point comes to hand as well: a line
        // drawn by hand, picked, is gone on with from its end.
        app.buttons["Running stitch"].tap()
        draw(from: CGVector(dx: 0.20, dy: 0.80), to: CGVector(dx: 0.44, dy: 0.80))
        XCTAssertTrue(layer("Run 3").waitForExistence(timeout: 5))
        let drawn = stitchCount
        arrow.tap()
        tap(CGVector(dx: 0.32, dy: 0.80))
        XCTAssertEqual(picked, "Run 3")
        pen.tap()
        XCTAssertFalse(finish.exists)
        shoot("pen-drawn-in-hand")
        tap(CGVector(dx: 0.44, dy: 0.80))
        XCTAssertTrue(finish.waitForExistence(timeout: 5), "a line drawn by hand isn't gone on with")
        tap(CGVector(dx: 0.44, dy: 0.72))
        finish.tap()
        XCTAssertGreaterThan(stitchCount, drawn + 4)
        XCTAssertFalse(layer("Run 4").exists)

        // With the pen tool in hand, a layer picked is the one in hand.
        layer("Run 1").tap()
        tap(third)
        XCTAssertTrue(finish.waitForExistence(timeout: 5), "a layer picked isn't in hand")
        finish.tap()
    }

    func testAReadyShapeComesToThePenToolsHand() {
        startDesign()
        // A square, 40 mm a side in the middle of the hoop, is picked as
        // it's added.
        app.buttons["Shapes"].tap()
        XCTAssertTrue(shape("square").waitForExistence(timeout: 5))
        shape("square").tap()
        XCTAssertTrue(shape("square").waitForNonExistence(timeout: 5))
        XCTAssertEqual(picked, "Fill 1")
        let square = stitchCount
        // The pen tool has its four corners: one tapped goes, and half of
        // it is left.
        app.buttons["Pen"].tap()
        shoot("pen-square-in-hand")
        let window = app.windows.firstMatch.frame
        // (How large the cloth is shown is said in the zoom bar, once
        // it's out of its button.)
        openZoom()
        let side = 40 * Double(Int((app.staticTexts["zoom-level"].value as? String ?? "").filter(\.isNumber)) ?? 142) / 100 * 132 / 25.4
        tap(CGVector(dx: 0.5 - side / 2 / window.width, dy: 0.5 - side / 2 / window.height))
        XCTAssertFalse(app.buttons["Finish"].exists)
        XCTAssertLessThan(Double(stitchCount), 0.7 * Double(square))
        XCTAssertGreaterThan(Double(stitchCount), 0.3 * Double(square))
        shoot("pen-square-corner-gone")
        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount, square)
    }

    func testTheCurvatureToolIsBehindThePenToolAndCurvesThroughItsPoints() {
        startDesign()
        let (pen, finish) = (app.buttons["Pen"], app.buttons["Finish"])
        let corners = [CGVector(dx: 0.25, dy: 0.50), CGVector(dx: 0.40, dy: 0.36), CGVector(dx: 0.55, dy: 0.50)]

        // With the pen tool, three corners closed are a triangle.
        pen.tap()
        corners.forEach(tap)
        tap(corners[0])
        XCTAssertEqual(picked, "Fill 1")
        let triangle = stitchCount
        XCTAssertGreaterThan(triangle, 100)
        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount, 0)

        // The pen tool held down offers the tools behind it; the curvature
        // tool chosen takes its place, in hand.
        pen.press(forDuration: 0.9)
        let offered = app.buttons["tool-curvature"]
        XCTAssertTrue(offered.waitForExistence(timeout: 5), "holding the pen tool down offers nothing")
        XCTAssertTrue(app.buttons["tool-pen"].exists)
        XCTAssertEqual(offered.label, "Curvature")
        shoot("path-tools")
        offered.tap()
        let curvature = app.buttons["Curvature"]
        XCTAssertTrue(curvature.waitForExistence(timeout: 5))
        XCTAssertTrue(offered.waitForNonExistence(timeout: 5))
        XCTAssertTrue(curvature.isSelected)
        XCTAssertFalse(pen.exists, "the curvature tool is where the pen tool was")
        XCTAssertEqual(curvature.frame.midX, app.buttons["Satin stitch"].frame.midX, accuracy: 1)

        // The same three points, closed: the curve goes round through them,
        // and there's a good deal more to fill than the triangle.
        corners.forEach(tap)
        XCTAssertTrue(finish.waitForExistence(timeout: 5))
        XCTAssertEqual(stitchCount, 0)
        shoot("curvature-path")
        tap(corners[0])
        XCTAssertTrue(finish.waitForNonExistence(timeout: 5), "a tap on the first of three points doesn't close it")
        XCTAssertEqual(picked, "Fill 1")
        let round = stitchCount
        XCTAssertGreaterThan(Double(round), 1.5 * Double(triangle))
        shoot("curvature-shape")
        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount, 0)

        // A point tapped turns to a corner: with the middle one a corner,
        // less of a round. Undo takes the last point back.
        corners.forEach(tap)
        tap(CGVector(dx: 0.60, dy: 0.70))
        app.buttons["Undo"].tap()
        tap(corners[1])
        XCTAssertTrue(finish.exists, "turning a point doesn't end the path")
        tap(corners[0])
        XCTAssertTrue(finish.waitForNonExistence(timeout: 5))
        let cornered = stitchCount
        XCTAssertLessThan(Double(cornered), 0.95 * Double(round))
        XCTAssertGreaterThan(cornered, triangle)
        app.buttons["Undo"].tap()

        // Two points and Finish: a line of running stitch. A point dragged
        // is moved, and the line is as long as that makes it.
        tap(corners[0])
        tap(corners[1])
        finish.tap()
        XCTAssertEqual(picked, "Run 1")
        let line = stitchCount
        app.buttons["Undo"].tap()
        tap(corners[0])
        tap(corners[1])
        app.coordinate(withNormalizedOffset: corners[1])
            .press(forDuration: 0.2, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.60, dy: 0.20)))
        XCTAssertTrue(finish.exists)
        finish.tap()
        XCTAssertGreaterThan(Double(stitchCount), 1.5 * Double(line))
        let longer = stitchCount

        // Ended, it's in hand: its end tapped goes on with it, and the
        // curve runs on through the new point.
        XCTAssertFalse(finish.exists)
        tap(CGVector(dx: 0.60, dy: 0.20))
        XCTAssertTrue(finish.waitForExistence(timeout: 5), "a tap on its end doesn't go on with it")
        tap(CGVector(dx: 0.70, dy: 0.36))
        finish.tap()
        XCTAssertGreaterThan(stitchCount, longer + 4)
        XCTAssertEqual(picked, "Run 1")

        // The pen tool is still behind it, to take back.
        curvature.press(forDuration: 0.9)
        XCTAssertTrue(app.buttons["tool-pen"].waitForExistence(timeout: 5))
        XCTAssertTrue(offered.isSelected)
        app.buttons["tool-pen"].tap()
        XCTAssertTrue(pen.waitForExistence(timeout: 5))
        XCTAssertTrue(pen.isSelected)
        XCTAssertFalse(curvature.exists)
    }

    func testTheToolsAreLaidOutInTwoColumnsAndPutBackInOne() {
        startDesign()
        /// A tool's button (or the thread's), by what it's called.
        func tool(_ name: String) -> XCUIElement {
            app.buttons[name]
        }
        // Over the arrow, at the head of the tools: the arrows that lay
        // them out in two columns.
        let columns = app.buttons["tools-columns"]
        XCTAssertTrue(columns.waitForExistence(timeout: 5), "no arrows over the tools")
        XCTAssertEqual(columns.label, "Show the tools in two columns")
        XCTAssertLessThanOrEqual(columns.frame.maxY, tool("Select").frame.minY + 1)
        XCTAssertEqual(columns.frame.midX, tool("Select").frame.midX, accuracy: 1)
        // In one column, each is under the last, and the thread under
        // them all; the tools that share a place are behind the one in it.
        let one = ["Select", "Running stitch", "Satin stitch", "Fill stitch", "Pen", "Eraser", "Shapes", "Type", "Thread color"]
        /// The tools are in one column, top to bottom, the thread last.
        func inOne(_ listed: [String], _ when: String) {
            for (over, under) in zip(listed, listed.dropFirst()) {
                XCTAssertTrue(tool(under).exists, "no \(under), \(when)")
                XCTAssertLessThanOrEqual(tool(over).frame.maxY, tool(under).frame.minY + 1, "\(under) isn't under \(over), \(when)")
                XCTAssertEqual(tool(over).frame.midX, tool(under).frame.midX, accuracy: 1, "\(under), \(when)")
            }
        }
        inOne(one, "to begin with")
        let behind = ["Line", "Border", "Satin Column", "Blob Brush", "Curvature", "Scissors"]
        for name in behind {
            XCTAssertFalse(tool(name).exists, "\(name) isn't behind another")
        }
        let narrow = tool("Select").frame
        /// All of the tools are on the screen, under the bar at the top
        /// and over the buttons in the corner.
        func fits(_ when: String) {
            let window = app.windows.firstMatch.frame
            XCTAssertGreaterThanOrEqual(columns.frame.minY, app.buttons["Designs"].frame.maxY, when)
            XCTAssertLessThanOrEqual(tool("Thread color").frame.maxY, app.buttons["Show view options"].frame.minY, when)
            XCTAssertGreaterThanOrEqual(tool("Select").frame.minX, window.minX, when)
            XCTAssertLessThanOrEqual(tool("Thread color").frame.maxY, window.maxY, when)
        }
        fits("in one column, upright")
        shoot("tools-one-column")

        // Tapped, they're in two: every tool there, two to a row, in the
        // order of their places, and the thread still under them all.
        columns.tap()
        XCTAssertTrue(tool("Line").waitForExistence(timeout: 5), "the arrows didn't lay the tools out in two columns")
        usleep(500_000)
        XCTAssertEqual(columns.label, "Show the tools in one column")
        let two = [
            ("Select", "Running stitch"), ("Line", "Border"), ("Satin stitch", "Satin Column"), ("Fill stitch", "Blob Brush"),
            ("Pen", "Curvature"), ("Eraser", "Scissors"), ("Shapes", "Type"),
        ]
        /// The tools are two to a row, a row under the last, the thread
        /// under them all and the arrows over them.
        func inTwo(_ when: String) {
            for (left, right) in two {
                XCTAssertTrue(tool(left).exists && tool(right).exists, "no \(left) or no \(right), \(when)")
                XCTAssertEqual(tool(left).frame.midY, tool(right).frame.midY, accuracy: 1, "\(right) isn't beside \(left), \(when)")
                XCTAssertLessThanOrEqual(tool(left).frame.maxX, tool(right).frame.minX + 1, "\(right), \(when)")
                XCTAssertEqual(tool(left).frame.size, narrow.size, "\(left), \(when)")
            }
            for (over, under) in zip(two, two.dropFirst()) {
                XCTAssertLessThanOrEqual(tool(over.0).frame.maxY, tool(under.0).frame.minY + 1, "\(under.0), \(when)")
                XCTAssertEqual(tool(over.0).frame.midX, tool(under.0).frame.midX, accuracy: 1, "\(under.0), \(when)")
            }
            XCTAssertLessThanOrEqual(columns.frame.maxY, tool("Select").frame.minY + 1, when)
            XCTAssertLessThanOrEqual(tool("Shapes").frame.maxY, tool("Thread color").frame.minY + 1, when)
            let across = tool("Shapes").frame.union(tool("Type").frame)
            XCTAssertEqual(tool("Thread color").frame.midX, across.midX, accuracy: 1, when)
            XCTAssertEqual(columns.frame.midX, across.midX, accuracy: 1, when)
        }
        inTwo("upright")
        XCTAssertEqual(tool("Select").frame.minX, narrow.minX, accuracy: 1)
        fits("in two columns, upright")
        shoot("tools-two-columns")
        // None is behind another: held down, one offers nothing.
        XCTAssertTrue(tool("Running stitch").isSelected)
        tool("Running stitch").press(forDuration: 0.9)
        usleep(500_000)
        XCTAssertFalse(app.buttons["tool-line"].exists, "in two columns a tool still has others behind it")
        // Each is taken in hand where it is.
        tool("Line").tap()
        XCTAssertTrue(tool("Line").isSelected)
        XCTAssertFalse(tool("Running stitch").isSelected)
        draw(from: CGVector(dx: 0.30, dy: 0.40), to: CGVector(dx: 0.60, dy: 0.50))
        XCTAssertGreaterThan(stitchCount, 10, "the line tool, taken from the second column, drew nothing")
        // The shapes open beside their button, and the threads beside theirs.
        tool("Shapes").tap()
        XCTAssertTrue(app.buttons["more-shapes"].waitForExistence(timeout: 5), "the shapes don't open from the two columns")
        tap(CGVector(dx: 0.70, dy: 0.90))
        XCTAssertTrue(app.buttons["more-shapes"].waitForNonExistence(timeout: 5))

        // On its side they fit too, in two columns and in one.
        XCUIDevice.shared.orientation = .landscapeLeft
        var waits = 0
        while app.windows.firstMatch.frame.width < app.windows.firstMatch.frame.height, waits < 20 {
            usleep(250_000)
            waits += 1
        }
        usleep(700_000)
        inTwo("on its side")
        fits("in two columns, on its side")
        shoot("tools-two-columns-landscape")
        columns.tap()
        XCTAssertTrue(tool("Running stitch").waitForNonExistence(timeout: 5), "the arrows didn't put the tools back in one column")
        usleep(500_000)
        // Back in one, a place shows the tool last taken of those that
        // share it: the line, where the running stitch was.
        let back = ["Select", "Line", "Satin stitch", "Fill stitch", "Pen", "Eraser", "Shapes", "Type", "Thread color"]
        inOne(back, "on its side")
        XCTAssertTrue(tool("Line").isSelected)
        XCTAssertEqual(columns.label, "Show the tools in two columns")
        shoot("tools-one-column-landscape")
        fits("in one column, on its side")
        XCUIDevice.shared.orientation = .portrait
        waits = 0
        while app.windows.firstMatch.frame.width > app.windows.firstMatch.frame.height, waits < 20 {
            usleep(250_000)
            waits += 1
        }
        usleep(700_000)
        inOne(back, "upright again")
        XCTAssertEqual(tool("Select").frame.midY, narrow.midY, accuracy: 1)
        // And held down, it offers the others again.
        tool("Line").press(forDuration: 0.9)
        let offered = app.buttons["tool-running"]
        XCTAssertTrue(offered.waitForExistence(timeout: 5), "back in one column, holding a tool down offers nothing")
        offered.tap()
        XCTAssertTrue(tool("Running stitch").waitForExistence(timeout: 5))
        XCTAssertFalse(tool("Line").exists)

        // In two columns again, and the app closed: they're in two the
        // next time it's opened.
        columns.tap()
        XCTAssertTrue(tool("Line").waitForExistence(timeout: 5))
        sleep(3)
        app.terminate()
        if let flag = app.launchArguments.firstIndex(of: "-toolsInTwoColumns") {
            app.launchArguments.removeSubrange(flag...(flag + 1))
        }
        app.launchArguments.removeAll { $0 == "-freshDesigns" }
        app.launch()
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Untitled'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), "the design is gone, the app closed and opened")
        card.tap()
        XCTAssertTrue(tool("Select").waitForExistence(timeout: 5), "the design kept didn't open")
        XCTAssertEqual(columns.label, "Show the tools in one column", "the two columns weren't remembered")
        inTwo("the app opened again")
        // (Put back, for whoever uses this tablet next.)
        columns.tap()
        XCTAssertTrue(tool("Line").waitForNonExistence(timeout: 5))
        XCTAssertEqual(columns.label, "Show the tools in two columns")
    }

    func testTheRunHasTheLineToolBehindItWhichDrawsItStraight() {
        startDesign()
        app.buttons["Layers"].tap()
        // The running stitch is marked as having more behind it: held
        // down, it offers itself and the line tool.
        let run = app.buttons["Running stitch"]
        XCTAssertTrue(run.isSelected)
        XCTAssertFalse(app.buttons["Line"].exists)
        let place = run.frame
        run.press(forDuration: 0.9)
        let offered = app.buttons["tool-line"]
        XCTAssertTrue(offered.waitForExistence(timeout: 5), "holding the run down offers nothing")
        XCTAssertTrue(app.buttons["tool-running"].exists)
        XCTAssertFalse(app.buttons["tool-column"].exists)
        XCTAssertEqual(offered.label, "Line")
        shoot("run-tools")
        offered.tap()
        XCTAssertTrue(offered.waitForNonExistence(timeout: 5))

        // The line tool takes its place, between the arrow and the satin,
        // with the same to set: how long a stitch is.
        let line = app.buttons["Line"]
        XCTAssertTrue(line.isSelected)
        XCTAssertFalse(run.exists, "the line tool is where the run was")
        XCTAssertEqual(line.frame.midY, place.midY, accuracy: 1)
        XCTAssertEqual(line.frame.midX, place.midX, accuracy: 1)
        XCTAssertGreaterThanOrEqual(line.frame.minY, app.buttons["Select"].frame.maxY)
        XCTAssertLessThanOrEqual(line.frame.maxY, app.buttons["Satin stitch"].frame.minY)
        XCTAssertEqual(setting("Stitch length"), 2.5, accuracy: 0.001)

        // A tap is no line.
        tap(CGVector(dx: 0.30, dy: 0.60))
        XCTAssertEqual(stitchCount, 0)
        // A drag is one, from where it began to where it ended: a line of
        // running stitch, as many stitches as its length takes. (246 by
        // 118 points, at 7.4 a mm: 36.9 mm, of stitches 2.5 mm long.)
        draw(from: CGVector(dx: 0.20, dy: 0.40), to: CGVector(dx: 0.50, dy: 0.50))
        XCTAssertTrue(layer("Run 1").waitForExistence(timeout: 5), "the line drawn isn't a run")
        let drawn = stitchCount
        XCTAssertGreaterThanOrEqual(drawn, 15)
        XCTAssertLessThanOrEqual(drawn, 17)
        shoot("line-tool")
        // Longer stitches, fewer of them in the next.
        app.sliders["Stitch length"].adjust(toNormalizedSliderPosition: 1)
        draw(from: CGVector(dx: 0.20, dy: 0.56), to: CGVector(dx: 0.50, dy: 0.66))
        XCTAssertTrue(layer("Run 2").waitForExistence(timeout: 5))
        XCTAssertLessThan(stitchCount - drawn, drawn)
        XCTAssertGreaterThan(stitchCount, drawn)
        // One change each.
        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount, drawn)
        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount, 0)
        app.buttons["Redo"].tap()
        XCTAssertEqual(stitchCount, drawn)

        // It's an object like any other: the arrow picks it.
        app.buttons["Select"].tap()
        tap(CGVector(dx: 0.35, dy: 0.45))
        XCTAssertEqual(picked, "Run 1")
        shoot("line-picked")

        // Another tool taken up and put down, it's still the line that
        // has the place; held down, it gives it back to the run.
        app.buttons["Satin stitch"].tap()
        XCTAssertTrue(line.exists)
        XCTAssertFalse(line.isSelected)
        line.press(forDuration: 0.9)
        XCTAssertTrue(app.buttons["tool-running"].waitForExistence(timeout: 5))
        app.buttons["tool-running"].tap()
        XCTAssertTrue(run.waitForExistence(timeout: 5))
        XCTAssertTrue(run.isSelected)
        XCTAssertFalse(line.exists)
    }

    func testTheFillToolHasTheBlobBrushBehindItWhichPaintsAFill() {
        startDesign()
        app.buttons["Layers"].tap()
        // The fill has a place among the tools, under the satin and over
        // the pen tool: which way its rows run, and how far apart.
        let (satin, fill) = (app.buttons["Satin stitch"], app.buttons["Fill stitch"])
        XCTAssertGreaterThanOrEqual(fill.frame.minY, satin.frame.maxY)
        XCTAssertLessThanOrEqual(fill.frame.maxY, app.buttons["Pen"].frame.minY)
        XCTAssertEqual(fill.frame.midX, satin.frame.midX, accuracy: 1)
        fill.tap()
        XCTAssertTrue(fill.isSelected)
        XCTAssertEqual(setting("Angle"), 0, accuracy: 0.001)
        XCTAssertEqual(setting("Spacing"), 0.25, accuracy: 0.001)
        shoot("fill-tool")
        // What's drawn is closed and filled; a line that goes round
        // nothing fills nothing, and leaves nothing.
        draw(from: CGVector(dx: 0.22, dy: 0.34), to: CGVector(dx: 0.50, dy: 0.38))
        XCTAssertEqual(stitchCount, 0)
        XCTAssertFalse(layer("Fill 1").exists)

        // (The satin has the satin column tool behind it, not the brush.)
        satin.press(forDuration: 0.9)
        XCTAssertTrue(app.buttons["tool-column"].waitForExistence(timeout: 5), "holding the satin down offers nothing")
        XCTAssertTrue(app.buttons["tool-satin"].exists)
        XCTAssertFalse(app.buttons["tool-blob"].exists)
        XCTAssertEqual(app.buttons["tool-column"].label, "Satin Column")
        shoot("satin-tools")
        app.buttons["tool-satin"].tap()
        XCTAssertTrue(app.buttons["tool-column"].waitForNonExistence(timeout: 5))

        // Held down, the fill offers the blob brush, which takes its
        // place: how wide it paints, and how smooth.
        fill.press(forDuration: 0.9)
        let offered = app.buttons["tool-blob"]
        XCTAssertTrue(offered.waitForExistence(timeout: 5), "holding the fill down offers nothing")
        XCTAssertTrue(app.buttons["tool-fill"].exists)
        shoot("fill-tools")
        offered.tap()
        let blob = app.buttons["Blob Brush"]
        XCTAssertTrue(offered.waitForNonExistence(timeout: 5))
        XCTAssertTrue(blob.isSelected)
        XCTAssertFalse(fill.exists, "the blob brush is where the fill was")
        XCTAssertEqual(setting("Size"), 4, accuracy: 0.001)
        XCTAssertTrue(app.sliders["Smoothness"].exists)
        XCTAssertFalse(app.sliders["Angle"].exists)
        XCTAssertFalse(app.buttons["Brush"].exists, "there's no brush among the tools any more")

        // What it paints is filled: a band as wide as the brush.
        draw(from: CGVector(dx: 0.22, dy: 0.56), to: CGVector(dx: 0.50, dy: 0.56))
        XCTAssertTrue(layer("Fill 1").waitForExistence(timeout: 5), "the blob brush's paint isn't a fill")
        let band = stitchCount
        XCTAssertGreaterThan(band, 100)
        shoot("blob")
        // More paint that touches it is more of it, not another.
        draw(from: CGVector(dx: 0.36, dy: 0.50), to: CGVector(dx: 0.36, dy: 0.64))
        XCTAssertGreaterThan(Double(stitchCount), 1.15 * Double(band))
        XCTAssertFalse(layer("Fill 2").exists, "paint that touches a fill is another fill")
        let cross = stitchCount
        // One change.
        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount, band)
        app.buttons["Redo"].tap()
        XCTAssertEqual(stitchCount, cross)

        // A tap is a dab; paint apart from the rest is a fill of its own.
        tap(CGVector(dx: 0.24, dy: 0.74))
        XCTAssertTrue(layer("Fill 2").waitForExistence(timeout: 5), "a dab apart from the rest isn't a fill of its own")
        let dabbed = stitchCount
        XCTAssertGreaterThan(dabbed, cross)
        // Paint from one to the other joins the two: one fill left.
        draw(from: CGVector(dx: 0.24, dy: 0.56), to: CGVector(dx: 0.24, dy: 0.74))
        XCTAssertTrue(layer("Fill 1").waitForNonExistence(timeout: 5), "paint across two fills leaves them two")
        XCTAssertTrue(layer("Fill 2").exists)
        XCTAssertGreaterThan(stitchCount, dabbed)
        shoot("blob-joined")

        // In another thread, it's a fill of its own though it touches.
        let joined = stitchCount
        app.buttons["Thread color"].tap()
        app.buttons["thread-Red"].tap()
        draw(from: CGVector(dx: 0.44, dy: 0.50), to: CGVector(dx: 0.44, dy: 0.64))
        XCTAssertTrue(layer("Fill 3").waitForExistence(timeout: 5), "paint in another thread joins a fill")
        XCTAssertGreaterThan(stitchCount, joined)

        // The fill is still behind it, to take back.
        blob.press(forDuration: 0.9)
        XCTAssertTrue(app.buttons["tool-fill"].waitForExistence(timeout: 5))
        XCTAssertTrue(offered.isSelected)
        app.buttons["tool-fill"].tap()
        XCTAssertTrue(fill.waitForExistence(timeout: 5))
        XCTAssertTrue(fill.isSelected)
        XCTAssertFalse(blob.exists)
    }

    func testAMotifFillRepeatsASmallDrawingOverAShape() {
        // A round fill in the middle of the hoop, 32 mm by 24.
        app.terminate()
        app.launchArguments.append("-demoFill")
        app.launch()
        XCTAssertTrue(app.buttons["Select"].waitForExistence(timeout: 5), "the editor didn't open")
        app.buttons["Select"].tap()
        tap(CGVector(dx: 0.5, dy: 0.5))
        XCTAssertEqual(picked, "Fill 1")
        let filled = stitchCount
        app.buttons["Stitches"].tap()
        let motif = app.buttons["Motif"]
        XCTAssertTrue(motif.waitForExistence(timeout: 5))
        XCTAssertTrue(motif.isEnabled, "there's no sewing a motif")
        XCTAssertFalse(app.buttons["use-as-motif"].exists)

        // Sewn as a motif fill: a zigzag over and over, in rows of running
        // stitch. Open, with far fewer stitches than the fill.
        motif.tap()
        XCTAssertEqual(picked, "Motif 1")
        XCTAssertTrue(motif.isSelected)
        let zigzag = stitchCount
        XCTAssertGreaterThan(zigzag, 100)
        XCTAssertLessThan(zigzag * 2, filled)
        // What there is to set of it: a picture of it, its size, how far
        // apart its copies are and how they're laid out, and its stitches.
        XCTAssertTrue(app.descendants(matching: .any)["motif-preview"].exists)
        XCTAssertEqual(setting("Size"), 4, accuracy: 0.001)
        XCTAssertEqual(setting("Tile width"), 4, accuracy: 0.001)
        XCTAssertEqual(setting("Tile height"), 2, accuracy: 0.001)
        XCTAssertEqual(setting("Length"), 2.5, accuracy: 0.001)
        XCTAssertTrue(app.staticTexts["Layout"].exists)
        XCTAssertFalse(app.buttons["motif-fit"].exists)
        shoot("motif")

        // Its rows further apart, there are fewer of them; Fit has its
        // copies touch again.
        app.sliders["Tile height"].adjust(toNormalizedSliderPosition: 0.3)
        XCTAssertGreaterThan(setting("Tile height"), 5)
        XCTAssertLessThan(Double(stitchCount), 0.7 * Double(zigzag))
        shoot("motif-apart")
        let fit = app.buttons["motif-fit"]
        XCTAssertTrue(fit.waitForExistence(timeout: 5), "no way back to its copies touching")
        fit.tap()
        XCTAssertEqual(setting("Tile height"), 2, accuracy: 0.001)
        XCTAssertEqual(stitchCount, zigzag)
        XCTAssertTrue(fit.waitForNonExistence(timeout: 5))
        // Larger, there are fewer copies of it.
        app.sliders["Size"].adjust(toNormalizedSliderPosition: 0.4)
        XCTAssertGreaterThan(setting("Size"), 6)
        XCTAssertGreaterThan(setting("Tile width"), 6, "its copies aren't as far apart as it's wide now")
        XCTAssertLessThan(stitchCount, zigzag)
        // Laid out as a grid.
        app.buttons["motif-layout"].tap()
        XCTAssertTrue(app.buttons["Grid"].waitForExistence(timeout: 5), "no layouts to choose from")
        XCTAssertTrue(app.buttons["Hexagon (columns)"].exists)
        app.buttons["Grid"].tap()
        XCTAssertGreaterThan(stitchCount, 10)
        shoot("motif-grid")
        // Set back as it's usual, it's the zigzag still, as large as it was
        // made: its copies touching, laid as bricks.
        app.buttons["Reset to Defaults"].tap()
        XCTAssertEqual(picked, "Motif 1")
        XCTAssertEqual(setting("Tile width"), setting("Size"), accuracy: 0.11)
        XCTAssertGreaterThan(stitchCount, 10)
        app.buttons["Stitches"].tap()

        // A drawing of the person's own: a small line, beside the shape.
        app.buttons["Running stitch"].tap()
        draw(from: CGVector(dx: 0.20, dy: 0.25), to: CGVector(dx: 0.26, dy: 0.22))
        app.buttons["Select"].tap()
        // Picked with the shape, there's Use as Motif.
        let cloth = app.windows.firstMatch
        cloth.coordinate(withNormalizedOffset: CGVector(dx: 0.14, dy: 0.18))
            .press(forDuration: 0.1, thenDragTo: cloth.coordinate(withNormalizedOffset: CGVector(dx: 0.80, dy: 0.64)))
        XCTAssertEqual(picked, "Motif 1, Run 1")
        let both = stitchCount
        app.buttons["Stitches"].tap()
        let use = app.buttons["use-as-motif"]
        XCTAssertTrue(use.waitForExistence(timeout: 5), "a line picked with a shape can't be its motif")
        shoot("motif-use")
        use.tap()
        // The line is the shape's motif, and gone; the shape stays picked,
        // with the motif as large as the line was drawn.
        XCTAssertEqual(picked, "Motif 1")
        XCTAssertTrue(use.waitForNonExistence(timeout: 5))
        XCTAssertGreaterThan(setting("Size"), 5)
        XCTAssertLessThan(setting("Size"), 9)
        XCTAssertGreaterThan(stitchCount, 20)
        XCTAssertNotEqual(stitchCount, both)
        shoot("motif-own")
        // One change.
        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount, both)
        app.buttons["Redo"].tap()
        XCTAssertEqual(picked, "Motif 1")
    }

    func testTheEraserHasTheScissorsBehindItWhichCutALineInTwo() {
        // A round fill in the middle of the hoop, and a line over it.
        app.terminate()
        app.launchArguments.append("-demoFill")
        app.launch()
        XCTAssertTrue(app.buttons["Running stitch"].waitForExistence(timeout: 5), "the editor didn't open")
        app.buttons["Running stitch"].tap()
        app.buttons["Layers"].tap()
        let filled = stitchCount
        draw(from: CGVector(dx: 0.20, dy: 0.30), to: CGVector(dx: 0.50, dy: 0.30))
        XCTAssertTrue(layer("Run 1").waitForExistence(timeout: 5))
        let whole = stitchCount

        // Held down, the eraser offers the scissors, which take its place.
        let eraser = app.buttons["Eraser"]
        let place = eraser.frame
        eraser.press(forDuration: 0.9)
        let offered = app.buttons["tool-scissors"]
        XCTAssertTrue(offered.waitForExistence(timeout: 5), "holding the eraser down offers nothing")
        XCTAssertTrue(app.buttons["tool-eraser"].exists)
        XCTAssertEqual(offered.label, "Scissors")
        shoot("eraser-tools")
        offered.tap()
        XCTAssertTrue(offered.waitForNonExistence(timeout: 5))
        let scissors = app.buttons["Scissors"]
        XCTAssertTrue(scissors.isSelected)
        XCTAssertFalse(eraser.exists, "the scissors are where the eraser was")
        XCTAssertEqual(scissors.frame.midY, place.midY, accuracy: 1)
        // What they do is said along the bottom; there's nothing to set.
        XCTAssertTrue(app.staticTexts["scissors-hint"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.sliders["Size"].exists)

        // Beside the line, and at an end of it, there's nothing to cut.
        tap(CGVector(dx: 0.35, dy: 0.22))
        tap(CGVector(dx: 0.20, dy: 0.30))
        XCTAssertFalse(layer("Run 2").exists)
        XCTAssertEqual(stitchCount, whole)
        XCTAssertEqual(picked, "")
        // On it, it's cut in two there: two lines, both picked, the second
        // sewn straight after the first, with as many stitches between
        // them as it had (and the one they both have at the cut).
        tap(CGVector(dx: 0.32, dy: 0.30))
        XCTAssertTrue(layer("Run 2").waitForExistence(timeout: 5), "the scissors cut nothing")
        XCTAssertEqual(picked, "Run 1, Run 2")
        XCTAssertGreaterThanOrEqual(stitchCount, whole)
        XCTAssertLessThanOrEqual(stitchCount, whole + 3)
        shoot("scissors-cut")
        // One change.
        app.buttons["Undo"].tap()
        XCTAssertTrue(layer("Run 2").waitForNonExistence(timeout: 5))
        XCTAssertEqual(stitchCount, whole)
        app.buttons["Redo"].tap()
        XCTAssertTrue(layer("Run 2").waitForExistence(timeout: 5))
        let cut = stitchCount
        // A piece is a line like any other: cut again.
        tap(CGVector(dx: 0.42, dy: 0.30))
        XCTAssertTrue(layer("Run 3").waitForExistence(timeout: 5), "a piece can't be cut again")

        // A shape's outline is opened where it's tapped: the same object,
        // one still, begun and ended there. (The top of the round, 12 mm
        // above the middle of the hoop.)
        let lines = stitchCount - filled
        tap(CGVector(dx: 0.5, dy: 0.5 - 12 * 7.4 / 1180))
        XCTAssertEqual(picked, "Fill 1", "the scissors didn't open the shape")
        XCTAssertFalse(layer("Fill 2").exists)
        XCTAssertEqual(Double(stitchCount - lines), Double(filled), accuracy: 0.15 * Double(filled))
        XCTAssertGreaterThan(stitchCount, cut)
        shoot("scissors-opened")
        // Inside it, away from its outline, nothing is cut.
        tap(CGVector(dx: 0.5, dy: 0.5))
        XCTAssertFalse(layer("Fill 2").exists)

        // Held down, the scissors give the place back to the eraser.
        scissors.press(forDuration: 0.9)
        XCTAssertTrue(app.buttons["tool-eraser"].waitForExistence(timeout: 5))
        app.buttons["tool-eraser"].tap()
        XCTAssertTrue(eraser.waitForExistence(timeout: 5))
        XCTAssertTrue(eraser.isSelected)
        XCTAssertTrue(app.sliders["Size"].waitForExistence(timeout: 5))
    }

    func testWhatTheFillToolGoesRoundIsClosedAndFilled() {
        // A design with a round drawn by the fill tool, not quite closed:
        // a drag here is a straight line, which goes round nothing.
        app.terminate()
        app.launchArguments.append("-demoFill")
        app.launch()
        let fill = app.buttons["Fill stitch"]
        XCTAssertTrue(fill.waitForExistence(timeout: 5), "the editor didn't open")
        XCTAssertTrue(fill.isSelected)
        app.buttons["Layers"].tap()
        XCTAssertTrue(layer("Fill 1").waitForExistence(timeout: 5), "what the fill tool drew isn't a fill")
        // Rows across the whole of it: 32 mm by 24.
        XCTAssertGreaterThan(stitchCount, 300)
        XCTAssertEqual(setting("Angle"), 0, accuracy: 0.001)
        shoot("fill-drawn")
        // It's an object like any other.
        app.buttons["Select"].tap()
        layer("Fill 1").tap()
        XCTAssertEqual(picked, "Fill 1")
    }

    func testAFillsRowsGoStraightOrAlongALineLaidOrBentAcrossIt() {
        // A design with a round fill in the middle of the hoop, 32 mm by 24.
        app.terminate()
        app.launchArguments.append("-demoFill")
        app.launch()
        XCTAssertTrue(app.buttons["Select"].waitForExistence(timeout: 5), "the editor didn't open")
        app.buttons["Select"].tap()
        app.buttons["Layers"].tap()
        XCTAssertTrue(layer("Fill 1").waitForExistence(timeout: 5))
        layer("Fill 1").tap()
        XCTAssertEqual(picked, "Fill 1")
        app.buttons["Layers"].tap()
        app.buttons["Stitches"].tap()

        // Over its angle, the ways its rows can go: straight to begin with.
        let (straight, arc, peak, wave) = (app.buttons["Sew Straight"], app.buttons["Arc"], app.buttons["Peak"], app.buttons["Wave"])
        let angle = app.sliders["Angle"]
        XCTAssertTrue(straight.waitForExistence(timeout: 5), "no ways for a fill's rows to go")
        XCTAssertTrue(angle.exists)
        for (index, way) in [straight, arc, peak, wave].enumerated() {
            XCTAssertTrue(way.exists)
            XCTAssertEqual(way.isSelected, index == 0)
            XCTAssertEqual(way.frame.midY, straight.frame.midY, accuracy: 1)
            XCTAssertLessThanOrEqual(way.frame.maxY, angle.frame.minY)
        }
        XCTAssertLessThan(straight.frame.maxX, arc.frame.minX + 1)
        XCTAssertLessThan(arc.frame.maxX, peak.frame.minX + 1)
        XCTAssertLessThan(peak.frame.maxX, wave.frame.minX + 1)
        let level = stitchCount
        shoot("fill-rows-straight")

        // Each lays a line across the fill for its rows to follow; again,
        // the other way up. The angle stays what it was.
        var counts: [Int] = []
        for way in [arc, peak, wave] {
            way.tap()
            XCTAssertTrue(way.isSelected, "\(way.label) isn't how its rows go")
            XCTAssertFalse(straight.isSelected)
            XCTAssertEqual([arc, peak, wave].filter(\.isSelected).count, 1)
            XCTAssertEqual(setting("Angle"), 0, accuracy: 0.001)
            XCTAssertGreaterThan(stitchCount, level / 2)
            counts.append(stitchCount)
            shoot("fill-rows-\(way.label)")
            way.tap()
            XCTAssertTrue(way.isSelected, "\(way.label), the other way up, isn't one any more")
        }
        XCTAssertNotEqual(Set(counts + [level]).count, 1, "its rows are sewn the same whichever way they go")
        // One change each.
        app.buttons["Undo"].tap()
        XCTAssertTrue(wave.isSelected)
        app.buttons["Undo"].tap()
        XCTAssertTrue(peak.isSelected)
        app.buttons["Redo"].tap()
        app.buttons["Redo"].tap()
        XCTAssertTrue(wave.isSelected)
        // The line goes round with the angle: a wave still.
        // (Somewhere up its slider: a short one, to set just so.)
        angle.adjust(toNormalizedSliderPosition: 0.75)
        let turned = setting("Angle")
        XCTAssertGreaterThan(turned, 10)
        XCTAssertTrue(wave.isSelected, "turned, the wave isn't one any more")
        // And straight again.
        straight.tap()
        XCTAssertTrue(straight.isSelected)
        XCTAssertFalse(wave.isSelected)

        // The tool after them, in their row: a drag across the fill is the
        // way its rows run.
        let tool = app.buttons["Fill Angle"]
        XCTAssertTrue(tool.exists)
        XCTAssertFalse(tool.isSelected)
        XCTAssertGreaterThanOrEqual(tool.frame.minX, wave.frame.maxX)
        XCTAssertLessThan(tool.frame.minX, wave.frame.maxX + 16)
        XCTAssertEqual(tool.frame.midY, wave.frame.midY, accuracy: 1)
        tool.tap()
        XCTAssertTrue(tool.isSelected)
        XCTAssertTrue(app.buttons["angle-done"].waitForExistence(timeout: 5), "nothing to say what the tool does")
        shoot("fill-angle-tool")
        // (98 points across and 142 up: 55° up from level.)
        draw(from: CGVector(dx: 0.36, dy: 0.56), to: CGVector(dx: 0.48, dy: 0.44))
        XCTAssertEqual(setting("Angle"), -55, accuracy: 3)
        XCTAssertTrue(straight.isSelected)
        let leaning = stitchCount
        app.buttons["Undo"].tap()
        XCTAssertEqual(setting("Angle"), turned, accuracy: 0.001)
        app.buttons["Redo"].tap()
        XCTAssertEqual(setting("Angle"), -55, accuracy: 3)
        // The line across the fill shows; its middle point, dragged, bends
        // it: a line of the fill's own, none of the ones laid for it.
        draw(from: CGVector(dx: 0.5, dy: 0.5), to: CGVector(dx: 0.44, dy: 0.47))
        XCTAssertFalse(straight.isSelected, "the line bent isn't the fill's")
        XCTAssertEqual([arc, peak, wave].filter(\.isSelected).count, 0)
        XCTAssertGreaterThan(stitchCount, leaning / 2)
        shoot("fill-angle-bent")
        app.buttons["Undo"].tap()
        XCTAssertTrue(straight.isSelected)
        XCTAssertEqual(stitchCount, leaning)
        app.buttons["Redo"].tap()
        XCTAssertFalse(straight.isSelected)

        // Done, it's the arrow again.
        app.buttons["angle-done"].tap()
        XCTAssertTrue(app.buttons["Select"].isSelected)
        XCTAssertFalse(tool.isSelected)
        XCTAssertFalse(app.buttons["angle-done"].exists)
        XCTAssertEqual(picked, "Fill 1")
        straight.tap()
        XCTAssertTrue(straight.isSelected)
        XCTAssertEqual(stitchCount, leaning)
    }

    /// Where the thread on the cloth is, in the middle part of the screen:
    /// how far the middle of all of it is from the middle of the box
    /// round it, as parts of that box (to the right and down are more
    /// than none). An L has its stem to the left and its foot at the
    /// bottom: to the left, and down.
    private func threadLeaning() -> CGVector {
        guard let image = XCUIScreen.main.screenshot().image.cgImage else { return .zero }
        let (width, height) = (image.width, image.height)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(
            data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return .zero }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        var (sumX, sumY, count) = (0.0, 0.0, 0.0)
        var (minX, minY, maxX, maxY) = (Double.infinity, Double.infinity, -Double.infinity, -Double.infinity)
        for y in Int(Double(height) * 0.38)..<Int(Double(height) * 0.62) {
            for x in Int(Double(width) * 0.25)..<Int(Double(width) * 0.75) {
                let at = (y * width + x) * 4
                let (r, g, b) = (Int(pixels[at]), Int(pixels[at + 1]), Int(pixels[at + 2]))
                // The navy thread: dark, and blue (the frame round what's
                // picked is a brighter blue).
                guard b > r + 20, max(r, g, b) < 170 else { continue }
                (sumX, sumY, count) = (sumX + Double(x), sumY + Double(y), count + 1)
                (minX, minY, maxX, maxY) = (min(minX, Double(x)), min(minY, Double(y)), max(maxX, Double(x)), max(maxY, Double(y)))
            }
        }
        guard count > 200, maxX > minX, maxY > minY else { return .zero }
        return CGVector(
            dx: (sumX / count - (minX + maxX) / 2) / (maxX - minX),
            dy: (sumY / count - (minY + maxY) / 2) / (maxY - minY)
        )
    }

    func testATextCopiedIsATextStill() {
        startDesign()
        app.buttons["Type"].tap()
        let field = app.descendants(matching: .any)["lettering-text"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "no lettering panel")
        // An L, in the middle of the hoop.
        app.buttons["Add to Design"].tap()
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        // (Once the keyboard is there to type on.)
        _ = app.keyboards.firstMatch.waitForExistence(timeout: 5)
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4))
        field.typeText("L")
        XCTAssertEqual(picked, "L")
        app.sliders["Height"].adjust(toNormalizedSliderPosition: 0.6)
        tap(CGVector(dx: 0.30, dy: 0.70))
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "still typing")
        app.buttons["Select"].tap()
        XCTAssertEqual(picked, "L")
        let stitches = stitchCount

        // Copied, there are two of it, and the copy is the one picked:
        // called what it says, as lettering is.
        app.buttons["Copy"].tap()
        XCTAssertEqual(stitchCount, 2 * stitches)
        XCTAssertEqual(picked, "L", "the copy of a text isn't called what it says")
        app.buttons["Layers"].tap()
        let eyes = app.buttons.matching(NSPredicate(format: "label == 'Hide L'"))
        XCTAssertTrue(eyes.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(eyes.count, 2)
        // (The first out of sight: what's on the cloth is the copy.)
        eyes.element(boundBy: 0).tap()
        app.buttons["Layers"].tap()
        XCTAssertEqual(picked, "L")
        var leaning = threadLeaning()
        XCTAssertLessThan(leaning.dx, -0.05, "an L with no stem to its left")
        XCTAssertGreaterThan(leaning.dy, 0.05)
        shoot("text-copy")
        // It's a text still: flipped, its letters are set again, and it
        // reads as in a mirror.
        app.buttons["Flip horizontal"].tap()
        leaning = threadLeaning()
        XCTAssertGreaterThan(leaning.dx, 0.05, "flipped across, the copy is as it was")
        XCTAssertGreaterThan(leaning.dy, 0.05)
        XCTAssertEqual(picked, "L")
        shoot("text-copy-flipped")
        // And the type tool has it in hand, to say something else.
        app.buttons["Type"].tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "L", "the type tool doesn't take the copy for a text")
    }

    func testATextFlippedReadsAsInAMirror() {
        startDesign()
        app.buttons["Type"].tap()
        let field = app.descendants(matching: .any)["lettering-text"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "no lettering panel")
        // An L, in the middle of the hoop: its stem to the left, its foot
        // at the bottom.
        app.buttons["Add to Design"].tap()
        XCTAssertEqual(picked, "Text")
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4) + "L")
        XCTAssertEqual(picked, "L")
        app.sliders["Height"].adjust(toNormalizedSliderPosition: 0.6)
        tap(CGVector(dx: 0.30, dy: 0.70))
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "still typing")

        // With the arrow, it's still the one picked, and can be flipped.
        app.buttons["Select"].tap()
        XCTAssertEqual(picked, "L")
        let (across, down) = (app.buttons["Flip horizontal"], app.buttons["Flip vertical"])
        XCTAssertTrue(across.waitForExistence(timeout: 5))
        let stitches = stitchCount
        var leaning = threadLeaning()
        XCTAssertLessThan(leaning.dx, -0.05, "an L with no stem to its left")
        XCTAssertGreaterThan(leaning.dy, 0.05, "an L with no foot at the bottom")
        shoot("text-plain")

        // Flipped left to right, its stem is to the right: it reads as in
        // a mirror. As many stitches, where it was, and still a text.
        across.tap()
        leaning = threadLeaning()
        XCTAssertGreaterThan(leaning.dx, 0.05, "flipped across, the L is as it was")
        XCTAssertGreaterThan(leaning.dy, 0.05)
        XCTAssertEqual(stitchCount, stitches)
        XCTAssertEqual(picked, "L")
        shoot("text-flipped-across")
        // Top to bottom as well, its foot is at the top.
        down.tap()
        leaning = threadLeaning()
        XCTAssertGreaterThan(leaning.dx, 0.05)
        XCTAssertLessThan(leaning.dy, -0.05, "flipped down, the L's foot is at the bottom still")
        XCTAssertEqual(stitchCount, stitches)
        shoot("text-flipped-both")
        // Each flip a change to undo.
        app.buttons["Undo"].tap()
        leaning = threadLeaning()
        XCTAssertGreaterThan(leaning.dx, 0.05)
        XCTAssertGreaterThan(leaning.dy, 0.05)
        // Across again, it's as it was typed.
        across.tap()
        leaning = threadLeaning()
        XCTAssertLessThan(leaning.dx, -0.05, "flipped across twice, the L isn't as it was")
        XCTAssertGreaterThan(leaning.dy, 0.05)

        // Flipped, it's a text still: set otherwise, it stays flipped.
        across.tap()
        app.buttons["Type"].tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "L")
        app.buttons["Bold"].tap()
        XCTAssertNotEqual(stitchCount, stitches)
        app.buttons["Select"].tap()
        XCTAssertGreaterThan(threadLeaning().dx, 0.05, "set otherwise, the text flipped is as it was typed")
        shoot("text-flipped-lighter")
    }

    func testTheTypeToolSetsTextWithTheLetteringPanel() {
        startDesign()
        // A line, for a text to go along later.
        draw(from: CGVector(dx: 0.20, dy: 0.30), to: CGVector(dx: 0.50, dy: 0.30))
        let line = stitchCount
        XCTAssertGreaterThan(line, 5)

        // Under the shapes among the tools; with it comes the lettering
        // panel, down the right side.
        let type = app.buttons["Type"]
        XCTAssertGreaterThanOrEqual(type.frame.minY, app.buttons["Shapes"].frame.maxY)
        XCTAssertEqual(type.frame.midX, app.buttons["Shapes"].frame.midX, accuracy: 1)
        XCTAssertFalse(app.staticTexts["Lettering"].exists)
        type.tap()
        XCTAssertTrue(type.isSelected)
        let field = app.descendants(matching: .any)["lettering-text"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "no lettering panel")
        XCTAssertTrue(app.staticTexts["Lettering"].exists)
        XCTAssertGreaterThan(field.frame.minX, app.windows.firstMatch.frame.midX)
        XCTAssertEqual(field.value as? String, "Text")
        // All there is to set of a text.
        for name in ["Height", "Tracking", "Kern"] {
            XCTAssertTrue(app.sliders[name].exists, "no \(name)")
        }
        for name in ["Font", "Bold", "Italic", "Thread color", "Align Left", "Align Center", "Align Right", "Add to Design"] {
            XCTAssertTrue(app.buttons[name].exists, "no \(name)")
        }
        let (baseline, stitch) = (app.buttons["lettering-baseline"], app.segmentedControls["lettering-stitch"])
        XCTAssertTrue(baseline.exists)
        XCTAssertTrue(stitch.buttons["Satin"].isSelected)
        // (Each row says what it sets.)
        for name in ["Text", "Font", "Style", "Height", "Tracking", "Kern", "Pair", "Align", "Baseline", "Stitch"] {
            XCTAssertTrue(app.staticTexts[name].exists, "nothing says which is the \(name)")
        }
        XCTAssertTrue(app.buttons["Bold"].isSelected)
        XCTAssertTrue(app.buttons["Align Center"].isSelected)
        XCTAssertFalse(app.buttons["lettering-path"].exists, "no text yet to put on a path")
        shoot("lettering-panel")

        // Put on the cloth from the panel: in the middle of the hoop, and
        // in hand.
        app.buttons["Add to Design"].tap()
        XCTAssertEqual(picked, "Text")
        let plain = stitchCount - line
        XCTAssertGreaterThan(plain, 200)
        XCTAssertFalse(app.buttons["Add to Design"].exists, "it's the text in hand that's set now")
        shoot("lettering-text")
        // What's typed is what it says, sewn as it's typed.
        // (After what's there: a tap at the end of the field.)
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        field.typeText("o")
        XCTAssertEqual(picked, "Texto")
        XCTAssertGreaterThan(stitchCount - line, plain)
        var word = stitchCount - line
        // A tap on the cloth is done typing: the keyboard goes, and no
        // other text is put there.
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        tap(CGVector(dx: 0.30, dy: 0.50))
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "still typing")
        XCTAssertEqual(stitchCount - line, word)
        XCTAssertEqual(picked, "Texto")

        // Lighter, it has fewer stitches; taller, more.
        app.buttons["Bold"].tap()
        XCTAssertFalse(app.buttons["Bold"].isSelected)
        XCTAssertNotEqual(stitchCount - line, word)
        app.buttons["Bold"].tap()
        XCTAssertEqual(stitchCount - line, word)
        app.sliders["Height"].adjust(toNormalizedSliderPosition: 0.6)
        XCTAssertGreaterThan(stitchCount - line, word)
        word = stitchCount - line
        // On an arc, there's its radius to set.
        XCTAssertFalse(app.sliders["Radius"].exists)
        baseline.tap()
        app.buttons["Arc Over"].tap()
        XCTAssertTrue(app.sliders["Radius"].waitForExistence(timeout: 5))
        XCTAssertNotEqual(stitchCount - line, word)
        shoot("lettering-arc")
        baseline.tap()
        app.buttons["Straight"].tap()
        XCTAssertTrue(app.sliders["Radius"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(stitchCount - line, word)
        // As a fill, or a line round its letters.
        stitch.buttons["Run"].tap()
        XCTAssertLessThan(stitchCount - line, word / 2)
        XCTAssertEqual(picked, "Texto", "it's called what it says, however it's sewn")
        stitch.buttons["Satin"].tap()
        XCTAssertEqual(stitchCount - line, word)

        // A font is found by its name; one made for embroidery is drawn in
        // single lines, and sewn as a running stitch.
        app.buttons["Font"].tap()
        let search = app.textFields["font-search"]
        XCTAssertTrue(search.waitForExistence(timeout: 5), "no fonts to pick")
        // All of them, to begin with; or only the ones made for
        // embroidery, or only the others.
        let kinds = app.segmentedControls["font-kinds"]
        XCTAssertTrue(kinds.buttons["All"].isSelected)
        XCTAssertGreaterThanOrEqual(kinds.frame.minY, search.frame.maxY)
        shoot("font-kinds")
        let (bebas, allure) = (app.buttons["font-Bebas Neue"], app.buttons["font-EMS Allure"])
        kinds.buttons["Run"].tap()
        XCTAssertTrue(kinds.buttons["Run"].isSelected)
        XCTAssertTrue(allure.waitForExistence(timeout: 5), "no EMS Allure among the run fonts")
        XCTAssertTrue(app.buttons["font-Hershey Sans"].exists)
        XCTAssertTrue(app.buttons["font-Relief SingleLine"].exists)
        XCTAssertFalse(bebas.exists)
        shoot("font-kinds-run")
        // What's typed is looked for among those of the kind only.
        search.tap()
        search.typeText("bebas")
        XCTAssertTrue(allure.waitForNonExistence(timeout: 5))
        XCTAssertFalse(bebas.exists, "a font not made for embroidery among the run ones")
        kinds.buttons["Satin"].tap()
        XCTAssertTrue(bebas.waitForExistence(timeout: 5), "no Bebas Neue among the satin fonts")
        search.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 5))
        search.typeText("hershey")
        XCTAssertTrue(bebas.waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.buttons["font-Hershey Sans"].exists, "a font made for embroidery among the satin ones")
        shoot("font-kinds-satin")
        kinds.buttons["All"].tap()
        let hershey = app.buttons["font-Hershey Sans"]
        XCTAssertTrue(hershey.waitForExistence(timeout: 5), "no Hershey Sans among the fonts")
        XCTAssertFalse(app.buttons["font-Oswald"].exists)
        hershey.tap()
        XCTAssertTrue(search.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        XCTAssertEqual(app.buttons["Font"].value as? String, "Hershey Sans")
        XCTAssertTrue(stitch.buttons["Run"].isSelected)
        let inLines = stitchCount - line
        XCTAssertLessThan(inLines, word / 2)
        shoot("lettering-font")
        // Back in a font of outlines, picked among the satin ones, it's
        // sewn as satin again; and from there on, a run that's asked for
        // stays, whichever of them it's set in.
        func set(in font: String, of kind: String) {
            app.buttons["Font"].tap()
            XCTAssertTrue(kinds.buttons[kind].waitForExistence(timeout: 5), "no fonts to pick")
            kinds.buttons[kind].tap()
            // (Looked for by its name: the list is longer than what shows.)
            search.tap()
            search.typeText(font)
            let named = app.buttons["font-\(font)"]
            XCTAssertTrue(named.waitForExistence(timeout: 5), "no \(font) among the \(kind) fonts")
            named.tap()
            XCTAssertTrue(named.waitForNonExistence(timeout: 5))
            XCTAssertEqual(app.buttons["Font"].value as? String, font)
        }
        set(in: "Bebas Neue", of: "Satin")
        XCTAssertTrue(stitch.buttons["Satin"].isSelected, "a satin font, sewn as a run")
        XCTAssertGreaterThan(stitchCount - line, inLines * 2)
        stitch.buttons["Run"].tap()
        set(in: "Oswald", of: "Satin")
        XCTAssertTrue(stitch.buttons["Run"].isSelected, "the run that was asked for is gone")
        set(in: "Hershey Sans", of: "Run")
        XCTAssertTrue(stitch.buttons["Run"].isSelected)
        XCTAssertEqual(stitchCount - line, inLines)

        // Put on a path: the next thing tapped. The line isn't sewn any
        // more; the text goes along it, and can be taken off again.
        let onPath = app.buttons["lettering-path"]
        XCTAssertTrue(onPath.exists)
        onPath.tap()
        tap(CGVector(dx: 0.35, dy: 0.30))
        XCTAssertTrue(app.buttons["Straighten"].waitForExistence(timeout: 5), "the text isn't on the line")
        XCTAssertTrue(app.staticTexts["On a path"].exists)
        XCTAssertTrue(app.sliders["Start"].exists)
        XCTAssertTrue(app.sliders["End"].exists)
        XCTAssertFalse(baseline.exists)
        XCTAssertEqual(picked, "Texto")
        shoot("lettering-path")
        app.buttons["Straighten"].tap()
        XCTAssertTrue(baseline.waitForExistence(timeout: 5))
        XCTAssertFalse(app.sliders["Start"].exists)

        // A tap on the cloth puts another text there, set as the last was
        // (in its font, a line of stitches): "Text", until it's typed over.
        let before = stitchCount
        tap(CGVector(dx: 0.30, dy: 0.72))
        XCTAssertGreaterThan(stitchCount, before)
        XCTAssertLessThan(stitchCount - before, word / 2)
        XCTAssertEqual(picked, "Text")
        XCTAssertEqual(app.buttons["Font"].value as? String, "Hershey Sans")
        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount, before)

        // Closed, the panel goes, and the arrow is in hand: the text is
        // an object like any other, to move.
        app.buttons["Close"].tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Select"].isSelected)
        tap(CGVector(dx: 0.5, dy: 0.5))
        XCTAssertEqual(picked, "Texto")
        draw(from: CGVector(dx: 0.5, dy: 0.5), to: CGVector(dx: 0.5, dy: 0.62))
        XCTAssertEqual(stitchCount, before)
        XCTAssertEqual(picked, "Texto")
        // (Moved, it's text still: the same letters, sewn the same.)
        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount, before)
        app.buttons["Redo"].tap()
        XCTAssertEqual(picked, "Texto")
        // With the type tool again, it's the text in hand, as it was set.
        type.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "Texto")
        XCTAssertEqual(app.buttons["Font"].value as? String, "Hershey Sans")
    }

    func testTheClothIsShownAsShapesThreadOrStitchLines() {
        // A design with a few strokes in it, and a text.
        app.terminate()
        app.launchArguments.append("-demo")
        app.launch()
        XCTAssertTrue(app.buttons["Select"].waitForExistence(timeout: 5), "the editor didn't open")
        app.buttons["Type"].tap()
        app.buttons["Add to Design"].tap()
        app.buttons["Close"].tap()
        let sewn = stitchCount
        let window = app.windows.firstMatch.frame

        // What the design is is on the left, in the bar the way back is
        // in: right after redo, past the line between them, and as tall as
        // the bar of named buttons on the right.
        // (Clearing the design is there too, after redo: before the line.)
        let clear = app.buttons["Clear design"]
        XCTAssertGreaterThanOrEqual(clear.frame.minX, app.buttons["Redo"].frame.maxX)
        XCTAssertLessThan(clear.frame.minX, app.buttons["Redo"].frame.maxX + 12)
        XCTAssertEqual(clear.frame.midY, app.buttons["Redo"].frame.midY, accuracy: 2)
        XCTAssertTrue(clear.isEnabled)
        XCTAssertGreaterThanOrEqual(title.frame.minX, clear.frame.maxX)
        XCTAssertLessThan(title.frame.minX, clear.frame.maxX + 20)
        XCTAssertLessThan(title.frame.maxX, window.midX + 40)
        XCTAssertEqual(title.frame.midY, app.buttons["Redo"].frame.midY, accuracy: 2)
        XCTAssertEqual(title.frame.midY, app.buttons["Layers"].frame.midY, accuracy: 2)
        XCTAssertEqual(title.frame.height, app.buttons["Layers"].frame.height, accuracy: 1)

        // In the middle at the top, how the cloth is shown: as thread, to
        // begin with.
        let (shapes, thread, lines) = (app.buttons["view-shapes"], app.buttons["view-thread"], app.buttons["view-lines"])
        for (view, name) in [(shapes, "Shapes view"), (thread, "Thread view"), (lines, "Stitch Lines view")] {
            XCTAssertTrue(view.exists, "no \(name)")
            XCTAssertEqual(view.label, name)
            XCTAssertEqual(view.frame.midY, thread.frame.midY, accuracy: 1)
        }
        XCTAssertLessThanOrEqual(shapes.frame.maxX, thread.frame.minX + 1)
        XCTAssertLessThanOrEqual(thread.frame.maxX, lines.frame.minX + 1)
        XCTAssertEqual(shapes.frame.union(app.buttons["view-player"].frame).midX, window.midX, accuracy: 2)
        // (Upright, there's no room for it between the bars: under them,
        // and over the hoop.)
        XCTAssertGreaterThanOrEqual(thread.frame.minY, title.frame.maxY)
        XCTAssertLessThan(thread.frame.maxY, window.minY + 150)
        XCTAssertTrue(thread.isSelected)
        XCTAssertFalse(shapes.isSelected)
        XCTAssertFalse(lines.isSelected)
        shoot("view-thread")

        // One at a time; what's sewn is the same, however it's shown.
        shapes.tap()
        XCTAssertTrue(shapes.isSelected)
        XCTAssertFalse(thread.isSelected)
        XCTAssertEqual(stitchCount, sewn)
        shoot("view-shapes")
        lines.tap()
        XCTAssertTrue(lines.isSelected)
        XCTAssertFalse(shapes.isSelected)
        XCTAssertEqual(stitchCount, sewn)
        shoot("view-lines")
        // What's drawn then is shown that way too, and picked as ever.
        app.buttons["Running stitch"].tap()
        draw(from: CGVector(dx: 0.22, dy: 0.74), to: CGVector(dx: 0.50, dy: 0.76))
        XCTAssertGreaterThan(stitchCount, sewn)
        app.buttons["Select"].tap()
        tap(CGVector(dx: 0.36, dy: 0.75))
        XCTAssertEqual(picked, "Run 2")
        shapes.tap()
        tap(CGVector(dx: 0.20, dy: 0.20))
        XCTAssertEqual(picked, "")
        tap(CGVector(dx: 0.36, dy: 0.75))
        XCTAssertEqual(picked, "Run 2")

        // With a panel open down the right side, it's clear of it.
        app.buttons["Layers"].tap()
        let panel = app.descendants(matching: .any)["layers-panel"]
        XCTAssertTrue(panel.waitForExistence(timeout: 5))
        var waits = 0
        while lines.frame.maxX > panel.frame.minX, waits < 20 {
            usleep(100_000)
            waits += 1
        }
        XCTAssertLessThanOrEqual(lines.frame.maxX, panel.frame.minX)
        shoot("view-bar-beside-panel")
        thread.tap()
        XCTAssertTrue(thread.isSelected)

        // On its side, the tablet has room for the bar in the middle
        // between the two at the top: in a row with them, in the middle
        // still, and clear of both (what the design is cut short for it,
        // if it must be).
        app.buttons["Layers"].tap()
        XCTAssertTrue(panel.waitForNonExistence(timeout: 5))
        XCUIDevice.shared.orientation = .landscapeLeft
        var turns = 0
        while app.windows.firstMatch.frame.width < app.windows.firstMatch.frame.height, turns < 20 {
            usleep(250_000)
            turns += 1
        }
        usleep(900_000)
        let wide = app.windows.firstMatch.frame
        XCTAssertGreaterThan(wide.width, wide.height, "the iPad isn't on its side")
        let viewer = app.buttons["view-player"]
        XCTAssertEqual(thread.frame.midY, app.buttons["Layers"].frame.midY, accuracy: 6, "the bar in the middle is under the others")
        XCTAssertEqual(shapes.frame.union(viewer.frame).midX, wide.midX, accuracy: 2)
        XCTAssertLessThan(title.frame.maxX, shapes.frame.minX)
        XCTAssertGreaterThan(app.buttons["Draw with finger"].frame.minX, viewer.frame.maxX)
        shoot("view-bar-landscape")
        XCUIDevice.shared.orientation = .portrait
        turns = 0
        while app.windows.firstMatch.frame.width > app.windows.firstMatch.frame.height, turns < 20 {
            usleep(250_000)
            turns += 1
        }
        usleep(900_000)

        // Clearing takes everything off the cloth, once it's said to be
        // meant; with nothing there, there's nothing to clear.
        let all = stitchCount
        // (A question, answered yes or no: no leaves it all.)
        clear.tap()
        let asked = app.alerts["Clear the whole design?"]
        XCTAssertTrue(asked.waitForExistence(timeout: 5))
        XCTAssertTrue(asked.buttons["Yes"].exists)
        asked.buttons["No"].tap()
        XCTAssertTrue(asked.waitForNonExistence(timeout: 5))
        XCTAssertEqual(stitchCount, all)
        shoot("clear-asked-before")
        clear.tap()
        XCTAssertTrue(asked.waitForExistence(timeout: 5))
        shoot("clear-asked")
        asked.buttons["Yes"].tap()
        XCTAssertTrue(titled("0 stitches"))
        XCTAssertFalse(clear.isEnabled)
        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount, all)
        XCTAssertTrue(clear.isEnabled)
    }

    func testTheEraserRubsOutWhatItsDrawnOver() {
        // A design with a round fill in the middle of the hoop, 32 mm by 24.
        app.terminate()
        app.launchArguments.append("-demoFill")
        app.launch()
        // Under the pen tool, over the shapes: how wide it rubs out.
        let eraser = app.buttons["Eraser"]
        XCTAssertTrue(eraser.waitForExistence(timeout: 5), "no eraser among the tools")
        XCTAssertGreaterThanOrEqual(eraser.frame.minY, app.buttons["Pen"].frame.maxY)
        XCTAssertLessThanOrEqual(eraser.frame.maxY, app.buttons["Shapes"].frame.minY)
        XCTAssertEqual(eraser.frame.midX, app.buttons["Pen"].frame.midX, accuracy: 1)
        eraser.tap()
        XCTAssertTrue(eraser.isSelected)
        XCTAssertEqual(setting("Size"), 3, accuracy: 0.001)
        app.buttons["Layers"].tap()
        XCTAssertTrue(layer("Fill 1").waitForExistence(timeout: 5))
        let whole = stitchCount

        // Rubbed beside the fill, nothing's rubbed out: no change to undo.
        draw(from: CGVector(dx: 0.20, dy: 0.25), to: CGVector(dx: 0.45, dy: 0.25))
        XCTAssertEqual(stitchCount, whole)
        XCTAssertFalse(app.buttons["Undo"].isEnabled)

        // A dab in the middle of it: a hole there, in the one fill.
        tap(CGVector(dx: 0.5, dy: 0.5))
        XCTAssertNotEqual(stitchCount, whole)
        XCTAssertFalse(layer("Fill 2").exists)
        app.buttons["view-shapes"].tap()
        shoot("eraser-hole")
        app.buttons["view-thread"].tap()
        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount, whole)

        // Rubbed right across it: two fills, with a gap between them.
        draw(from: CGVector(dx: 0.5, dy: 0.36), to: CGVector(dx: 0.5, dy: 0.64))
        XCTAssertTrue(layer("Fill 2").waitForExistence(timeout: 5), "the fill rubbed across is still one")
        XCTAssertTrue(layer("Fill 1").exists)
        XCTAssertFalse(layer("Fill 3").exists)
        // (Each sewn as a fill of its own: about half the stitches each.)
        let halves = stitchCount
        XCTAssertNotEqual(halves, whole)
        XCTAssertGreaterThan(halves, whole / 2)
        XCTAssertLessThan(halves, 2 * whole)
        shoot("eraser-across")
        // One change.
        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount, whole)
        XCTAssertFalse(layer("Fill 2").exists)
        app.buttons["Redo"].tap()
        XCTAssertEqual(stitchCount, halves)

        // A line is cut where the eraser passes over it: two lines.
        app.buttons["Running stitch"].tap()
        draw(from: CGVector(dx: 0.20, dy: 0.72), to: CGVector(dx: 0.50, dy: 0.72))
        XCTAssertTrue(layer("Run 1").waitForExistence(timeout: 5))
        let lined = stitchCount
        eraser.tap()
        draw(from: CGVector(dx: 0.35, dy: 0.69), to: CGVector(dx: 0.35, dy: 0.75))
        XCTAssertTrue(layer("Run 2").waitForExistence(timeout: 5), "the line rubbed across is still one")
        XCTAssertLessThan(stitchCount, lined + 2)
        let cut = stitchCount
        shoot("eraser-line")

        // After its size, past a line, what it rubs out as it goes: a
        // disc to begin with, or a square.
        let (square, disc) = (app.buttons["Square eraser"], app.buttons["Round eraser"])
        XCTAssertTrue(square.exists)
        XCTAssertTrue(disc.isSelected)
        XCTAssertFalse(square.isSelected)
        XCTAssertGreaterThan(square.frame.minX, app.sliders["Size"].frame.maxX)
        XCTAssertGreaterThanOrEqual(disc.frame.minX, square.frame.maxX)
        XCTAssertEqual(disc.frame.midY, square.frame.midY, accuracy: 1)
        square.tap()
        XCTAssertTrue(square.isSelected)
        XCTAssertFalse(disc.isSelected)
        // A dab of the square on a half of the fill: a square hole in it.
        let before = stitchCount
        tap(CGVector(dx: 0.44, dy: 0.5))
        XCTAssertNotEqual(stitchCount, before)
        XCTAssertFalse(layer("Fill 3").exists)
        app.buttons["view-shapes"].tap()
        shoot("eraser-square")
        app.buttons["view-thread"].tap()
        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount, before)
        disc.tap()
        XCTAssertTrue(disc.isSelected)

        // With something picked, it's only that it rubs out.
        layer("Fill 1").tap()
        draw(from: CGVector(dx: 0.27, dy: 0.69), to: CGVector(dx: 0.27, dy: 0.75))
        XCTAssertEqual(stitchCount, cut)
        XCTAssertFalse(layer("Run 3").exists)
        // (With nothing picked, anything.)
        app.buttons["Select"].tap()
        tap(CGVector(dx: 0.20, dy: 0.20))
        XCTAssertEqual(picked, "")
        eraser.tap()
        draw(from: CGVector(dx: 0.27, dy: 0.69), to: CGVector(dx: 0.27, dy: 0.75))
        XCTAssertTrue(layer("Run 3").waitForExistence(timeout: 5))
    }

    func testNodesReshapeWhatsPickedByItsPoints() {
        startDesign()
        // A square, 40 mm a side in the middle of the hoop, picked as it's
        // added: 296 points a side on the screen.
        app.buttons["Shapes"].tap()
        XCTAssertTrue(shape("square").waitForExistence(timeout: 5))
        shape("square").tap()
        XCTAssertTrue(shape("square").waitForNonExistence(timeout: 5))
        XCTAssertEqual(picked, "Fill 1")
        app.buttons["Select"].tap()
        let square = stitchCount
        let window = app.windows.firstMatch.frame
        let half = (x: 148 / window.width, y: 148 / window.height)

        // In the bar of what's picked, first: off to begin with, the frame
        // resizes the square, and it stays one.
        let nodes = app.buttons["Nodes"]
        XCTAssertTrue(nodes.waitForExistence(timeout: 5), "no nodes in the bar of what's picked")
        XCTAssertFalse(nodes.isSelected)
        XCTAssertLessThan(nodes.frame.maxX, app.buttons["Copy"].frame.minX + 1)
        XCTAssertEqual(nodes.frame.midY, app.buttons["Copy"].frame.midY, accuracy: 2)
        shoot("nodes-off")
        nodes.tap()
        XCTAssertTrue(nodes.isSelected)
        shoot("nodes-on")

        // A corner dragged out goes alone: the square's no square, and
        // larger by a corner.
        let corner = CGVector(dx: 0.5 - half.x, dy: 0.5 - half.y)
        draw(from: corner, to: CGVector(dx: corner.dx - 0.06, dy: corner.dy - 0.04))
        XCTAssertEqual(picked, "Fill 1")
        let pulled = stitchCount
        XCTAssertGreaterThan(Double(pulled), 1.03 * Double(square))
        XCTAssertLessThan(Double(pulled), 1.4 * Double(square))
        app.buttons["view-shapes"].tap()
        shoot("nodes-corner")
        app.buttons["view-thread"].tap()
        // One change.
        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount, square)
        app.buttons["Redo"].tap()
        XCTAssertEqual(stitchCount, pulled)
        app.buttons["Undo"].tap()

        // A side dragged by its middle bends into a curve: the corners
        // stay, and it's larger by the bulge.
        draw(from: CGVector(dx: 0.5, dy: 0.5 + half.y), to: CGVector(dx: 0.5, dy: 0.5 + half.y + 0.06))
        XCTAssertEqual(picked, "Fill 1")
        let bulged = stitchCount
        XCTAssertGreaterThan(Double(bulged), 1.05 * Double(square))
        app.buttons["view-shapes"].tap()
        shoot("nodes-bent")
        app.buttons["view-thread"].tap()
        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount, square)

        // A corner tapped is the one picked: it has a handle either side,
        // a third of the way along each of its sides, with a ball at its
        // end. A ball dragged off its side sets the way that side leaves
        // the corner: a curve, the other sides as they were.
        tap(corner)
        XCTAssertEqual(stitchCount, square)
        shoot("nodes-handles")
        let ball = CGVector(dx: corner.dx + 2 * half.x / 3, dy: corner.dy)
        draw(from: ball, to: CGVector(dx: ball.dx, dy: ball.dy - 0.06))
        XCTAssertEqual(picked, "Fill 1")
        let curved = stitchCount
        XCTAssertGreaterThan(Double(curved), 1.02 * Double(square))
        XCTAssertLessThan(Double(curved), Double(bulged))
        app.buttons["view-shapes"].tap()
        shoot("nodes-handle-pulled")
        app.buttons["view-thread"].tap()
        // (The handle is where it was left: dragged again, from there.)
        draw(from: CGVector(dx: ball.dx, dy: ball.dy - 0.06), to: CGVector(dx: ball.dx, dy: ball.dy - 0.10))
        XCTAssertGreaterThan(stitchCount, curved)
        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount, curved)
        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount, square)

        // A point tapped twice goes: three corners left, half the square.
        app.coordinate(withNormalizedOffset: corner).doubleTap()
        XCTAssertEqual(picked, "Fill 1")
        let triangle = stitchCount
        XCTAssertLessThan(Double(triangle), 0.7 * Double(square))
        XCTAssertGreaterThan(Double(triangle), 0.3 * Double(square))
        app.buttons["view-shapes"].tap()
        shoot("nodes-point-gone")
        app.buttons["view-thread"].tap()
        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount, square)
        // The outline tapped twice anywhere else gets a point there: one
        // it goes smoothly through (a ball, not a square), with a handle
        // either side. The shape's the same until something's moved.
        // (There's it to split, as there isn't a corner.)
        let split = app.buttons["Split"]
        XCTAssertTrue(split.exists)
        XCTAssertFalse(split.isEnabled, "a corner's picked: nothing to split")
        let side = CGVector(dx: 0.5 + half.x, dy: 0.5)
        app.coordinate(withNormalizedOffset: side).doubleTap()
        XCTAssertEqual(stitchCount, square)
        XCTAssertTrue(split.isEnabled, "the point added isn't one to split")
        shoot("nodes-point-added")
        // Its handles turn together: one pulled out, the other goes in,
        // and the outline bulges one side of the point and dips the
        // other. No larger for it, or hardly.
        let arm = CGVector(dx: side.dx, dy: side.dy - 2 * half.y / 3 / 2)
        let armOut = CGVector(dx: arm.dx + 0.07, dy: arm.dy)
        draw(from: arm, to: armOut)
        XCTAssertEqual(picked, "Fill 1")
        let linked = stitchCount
        XCTAssertEqual(Double(linked), Double(square), accuracy: 0.035 * Double(square))
        XCTAssertNotEqual(linked, square)
        app.buttons["view-shapes"].tap()
        shoot("nodes-smooth-handle")
        app.buttons["view-thread"].tap()
        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount, square)

        // Split, it's a corner: a square, its handles each their own way.
        // The same handle pulled out bulges its own side only: larger.
        XCTAssertTrue(split.isEnabled)
        split.tap()
        XCTAssertFalse(split.isEnabled)
        XCTAssertEqual(stitchCount, square)
        shoot("nodes-split")
        draw(from: arm, to: armOut)
        XCTAssertGreaterThan(Double(stitchCount), 1.015 * Double(square))
        XCTAssertGreaterThan(stitchCount, linked)
        app.buttons["view-shapes"].tap()
        shoot("nodes-split-handle")
        app.buttons["view-thread"].tap()
        // (Each of them one change: the pull, the split, the point.)
        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount, square)
        app.buttons["Undo"].tap()
        XCTAssertTrue(split.isEnabled, "split undone, it's a point to split again")
        // The point itself dragged out: the square has a round bump.
        draw(from: side, to: CGVector(dx: side.dx + 0.07, dy: side.dy))
        XCTAssertGreaterThan(Double(stitchCount), 1.05 * Double(square))
        app.buttons["Undo"].tap()
        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount, square)
        XCTAssertFalse(split.isEnabled)

        // By its middle, it moves, as ever.
        draw(from: CGVector(dx: 0.5, dy: 0.5), to: CGVector(dx: 0.45, dy: 0.47))
        XCTAssertEqual(stitchCount, square)
        XCTAssertEqual(picked, "Fill 1")
        app.buttons["Undo"].tap()
        // Off again, a corner dragged resizes it all: a square still. (And
        // there's nothing to split.)
        nodes.tap()
        XCTAssertFalse(nodes.isSelected)
        XCTAssertFalse(split.exists)
    }

    func testTheSequenceShowsTheSewingAColorAtATime() {
        // A design of three strokes, each in a thread of its own.
        app.terminate()
        app.launchArguments.append("-demo")
        app.launch()
        XCTAssertTrue(app.buttons["Select"].waitForExistence(timeout: 5), "the editor didn't open")
        // Beside the layers, in the bar at the top right.
        let (sequence, layers) = (app.buttons["Sequence"], app.buttons["Layers"])
        XCTAssertTrue(sequence.exists, "no sequence beside the layers")
        XCTAssertGreaterThanOrEqual(sequence.frame.minX, layers.frame.maxX)
        XCTAssertLessThan(sequence.frame.minX, layers.frame.maxX + 12)
        XCTAssertEqual(sequence.frame.midY, layers.frame.midY, accuracy: 2)
        XCTAssertLessThanOrEqual(sequence.frame.maxX, app.buttons["Stitches"].frame.minX)
        // A fourth, in the thread of the third: sewn with it, in one block.
        app.buttons["Running stitch"].tap()
        draw(from: CGVector(dx: 0.22, dy: 0.74), to: CGVector(dx: 0.50, dy: 0.76))
        let all = stitchCount

        // It opens down the right side, as the layers do.
        let panel = app.descendants(matching: .any)["sequence-panel"]
        XCTAssertFalse(panel.exists)
        XCTAssertFalse(sequence.isSelected)
        sequence.tap()
        XCTAssertTrue(panel.waitForExistence(timeout: 5), "the sequence didn't open")
        XCTAssertTrue(sequence.isSelected)
        XCTAssertTrue(panel.staticTexts["Sequence"].exists)
        let window = app.windows.firstMatch.frame
        XCTAssertGreaterThan(panel.frame.minX, window.midX)
        XCTAssertGreaterThan(panel.frame.maxX, window.maxX - 30)
        XCTAssertGreaterThan(panel.frame.minY, sequence.frame.maxY)
        // (With the layers open too, each has half of the side.)
        layers.tap()
        let layersPanel = app.descendants(matching: .any)["layers-panel"]
        XCTAssertTrue(layersPanel.waitForExistence(timeout: 5))
        usleep(500_000)
        XCTAssertEqual(layersPanel.frame.minX, panel.frame.minX, accuracy: 1)
        XCTAssertLessThanOrEqual(layersPanel.frame.maxY, panel.frame.minY)
        XCTAssertEqual(layersPanel.frame.height, panel.frame.height, accuracy: 4)
        layers.tap()
        XCTAssertTrue(layersPanel.waitForNonExistence(timeout: 5))
        usleep(500_000)
        func block(_ number: String) -> XCUIElement {
            app.descendants(matching: .any)["sequence-block-\(number)"]
        }
        func row(_ number: Int) -> XCUIElement {
            app.descendants(matching: .any).matching(identifier: "sequence-\(number)").firstMatch
        }
        // Three colors, the stitches there are, and about how long.
        let summary = app.descendants(matching: .any)["sequence-summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        XCTAssertTrue(summary.label.contains("3 colors"), summary.label)
        XCTAssertTrue(summary.label.contains("stitches") && summary.label.contains("min"), summary.label)
        // A bar for each, numbered as the machine counts them, with its
        // thread and its stitches; under it, what it sews.
        shoot("sequence")
        for number in ["1", "2", "3"] {
            XCTAssertTrue(block(number).exists, "no bar for block \(number)")
            XCTAssertTrue(block(number).label.hasPrefix(number) && block(number).label.contains("stitches"), block(number).label)
        }
        XCTAssertFalse(block("4").exists)
        for number in 1...4 {
            XCTAssertTrue(row(number).exists, "no row \(number)")
        }
        XCTAssertLessThan(block("1").frame.minY, block("2").frame.minY)
        XCTAssertLessThan(block("2").frame.minY, block("3").frame.minY)
        XCTAssertLessThan(block("3").frame.maxY, row(4).frame.maxY)
        shoot("sequence")

        // What's last dragged to the top is sewn first: a block of its
        // own there, and its thread comes round twice.
        let handles = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Reorder'"))
        XCTAssertEqual(handles.count, 4)
        // (Dropped on the first of them: before it.)
        let top = block("1").coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.2))
        handles.element(boundBy: 3).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.6, thenDragTo: top)
        XCTAssertTrue(block("4").waitForExistence(timeout: 5), "dragged to the top, it's sewn where it was")
        XCTAssertTrue(summary.label.contains("4 colors"), summary.label)
        shoot("sequence-reordered")
        // The same stitches, in another order; one change, and the panel
        // says what there is as it changes.
        XCTAssertEqual(stitchCount, all)
        app.buttons["Undo"].tap()
        XCTAssertTrue(block("4").waitForNonExistence(timeout: 5))
        XCTAssertTrue(summary.label.contains("3 colors"), summary.label)
        // Closed, it's gone.
        panel.buttons["Close"].tap()
        XCTAssertTrue(panel.waitForNonExistence(timeout: 5))
        XCTAssertFalse(sequence.isSelected)
    }

    func testTheThreadShownIsWhatsPickedsAndWhatsPickedIsSewnInTheOneChosen() {
        startDesign()
        let color = app.buttons["Thread color"]
        func choose(_ name: String) {
            color.tap()
            XCTAssertTrue(app.buttons["thread-\(name)"].waitForExistence(timeout: 5), "no \(name) to choose")
            app.buttons["thread-\(name)"].tap()
            XCTAssertTrue(app.buttons["thread-\(name)"].waitForNonExistence(timeout: 5))
        }
        func block(_ number: String) -> XCUIElement {
            app.descendants(matching: .any)["sequence-block-\(number)"]
        }
        // A line in the thread there is to begin with, and one in red.
        let first = color.value as? String ?? ""
        XCTAssertFalse(first.isEmpty)
        draw(from: CGVector(dx: 0.20, dy: 0.34), to: CGVector(dx: 0.50, dy: 0.34))
        choose("Red")
        XCTAssertEqual(color.value as? String, "Red")
        draw(from: CGVector(dx: 0.20, dy: 0.46), to: CGVector(dx: 0.50, dy: 0.46))
        let sewn = stitchCount
        app.buttons["Sequence"].tap()
        XCTAssertTrue(block("1").waitForExistence(timeout: 5))
        XCTAssertTrue(block("1").label.contains(first), block("1").label)
        XCTAssertTrue(block("2").label.contains("Red"), block("2").label)

        // Picked, the first line's thread is the one shown, not the one
        // in hand.
        app.buttons["Select"].tap()
        tap(CGVector(dx: 0.35, dy: 0.34))
        XCTAssertEqual(picked, "Run 1")
        XCTAssertEqual(color.value as? String, first)
        tap(CGVector(dx: 0.35, dy: 0.46))
        XCTAssertEqual(picked, "Run 2")
        XCTAssertEqual(color.value as? String, "Red")
        // Another thread chosen then is what it's sewn in: the same
        // stitches, in green. The other line stays as it was.
        choose("Green")
        XCTAssertEqual(picked, "Run 2")
        XCTAssertEqual(color.value as? String, "Green")
        XCTAssertEqual(stitchCount, sewn)
        XCTAssertTrue(block("2").label.contains("Green"), block("2").label)
        XCTAssertTrue(block("1").label.contains(first), block("1").label)
        shoot("thread-of-picked")
        // One change.
        app.buttons["Undo"].tap()
        XCTAssertTrue(block("2").label.contains("Red"), block("2").label)
        XCTAssertEqual(color.value as? String, "Red")
        app.buttons["Redo"].tap()
        XCTAssertTrue(block("2").label.contains("Green"), block("2").label)

        // With nothing picked, it's the thread in hand that's shown: the
        // one last chosen, which the next line is sewn in.
        tap(CGVector(dx: 0.35, dy: 0.60))
        XCTAssertEqual(picked, "")
        XCTAssertEqual(color.value as? String, "Green")
        // (Both picked and one thread chosen: both are sewn in it, one block.)
        tap(CGVector(dx: 0.35, dy: 0.34))
        XCTAssertEqual(color.value as? String, first)
        choose("Green")
        XCTAssertTrue(block("2").waitForNonExistence(timeout: 5), "two lines in one thread are two blocks")
        XCTAssertTrue(block("1").label.contains("Green"), block("1").label)
    }

    func testADesignIsExportedAsFilesToShare() {
        startDesign()
        // At the end of the bar at the top right, after the design's settings.
        let (export, gear) = (app.buttons["Export"], app.buttons["Design settings"])
        XCTAssertTrue(export.exists, "no export in the bar at the top")
        XCTAssertGreaterThanOrEqual(export.frame.minX, gear.frame.maxX)
        XCTAssertLessThan(export.frame.minX, gear.frame.maxX + 12)
        XCTAssertEqual(export.frame.midY, gear.frame.midY, accuracy: 2)
        func tile(_ format: String) -> XCUIElement {
            app.buttons["export-\(format)"]
        }
        let files = app.buttons["export-files"]

        // The files machines read, a picture, and the drawing itself as
        // a design is kept. A DST to begin with; with nothing drawn,
        // there's nothing to export.
        export.tap()
        XCTAssertTrue(app.navigationBars["Export"].waitForExistence(timeout: 5), "the export didn't open")
        for format in ["dst", "exp", "exp+inf", "pes", "jef", "vp3", "png", "svg"] {
            XCTAssertTrue(tile(format).exists, "no .\(format) to export as")
            XCTAssertEqual(tile(format).isSelected, format == "dst", format)
        }
        XCTAssertTrue(tile("svg").label.contains("Broidy design"), tile("svg").label)
        XCTAssertEqual(files.label, "Export 1 file")
        XCTAssertFalse(files.isEnabled)
        XCTAssertTrue(app.staticTexts["Nothing drawn yet."].exists)
        app.buttons["Close"].tap()
        XCTAssertTrue(app.navigationBars["Export"].waitForNonExistence(timeout: 5))

        // Something drawn: as many kinds as are picked, and as many files
        // as that is (an EXP for a BERNINA comes with its threads beside it).
        draw(from: CGVector(dx: 0.25, dy: 0.40), to: CGVector(dx: 0.60, dy: 0.44))
        export.tap()
        XCTAssertTrue(files.waitForExistence(timeout: 5))
        XCTAssertTrue(files.isEnabled)
        tile("svg").tap()
        XCTAssertTrue(tile("svg").isSelected)
        XCTAssertEqual(files.label, "Export 2 files")
        tile("exp+inf").tap()
        XCTAssertEqual(files.label, "Export 4 files")
        tile("png").tap()
        XCTAssertEqual(files.label, "Export 5 files")
        tile("dst").tap()
        XCTAssertFalse(tile("dst").isSelected)
        XCTAssertEqual(files.label, "Export 4 files")
        shoot("export")

        // Exported, they're there to share: to the Files app, or anywhere.
        files.tap()
        let shared = app.otherElements["ActivityListView"]
        XCTAssertTrue(shared.waitForExistence(timeout: 10), "nothing to share the files by")
        shoot("export-sharing")
    }

    func testThePlayerSewsTheDesignAStitchAtATime() {
        // A design of three strokes, each in a thread of its own.
        app.terminate()
        app.launchArguments.append("-demo")
        app.launch()
        XCTAssertTrue(app.buttons["Select"].waitForExistence(timeout: 5), "the editor didn't open")
        // (And a fourth, in the thread of the third: the thread's cut
        // between them, and it's the same thread that sews on.)
        app.buttons["Running stitch"].tap()
        draw(from: CGVector(dx: 0.22, dy: 0.78), to: CGVector(dx: 0.50, dy: 0.80))
        let total = stitchCount
        let window = app.windows.firstMatch.frame
        // After the stitch lines, in the bar of how the cloth is shown.
        let (player, lines) = (app.buttons["view-player"], app.buttons["view-lines"])
        XCTAssertTrue(player.exists, "no player beside the stitch lines")
        XCTAssertEqual(player.label, "Player")
        XCTAssertGreaterThanOrEqual(player.frame.minX, lines.frame.maxX - 1)
        XCTAssertEqual(player.frame.midY, lines.frame.midY, accuracy: 1)
        XCTAssertFalse(player.isSelected)
        let bar = app.descendants(matching: .any)["player-bar"]
        XCTAssertFalse(bar.exists)

        // It opens a bar along the bottom, and begins to sew from the start.
        // It's stitches it sews: opened with the cloth shown as shapes,
        // the cloth is shown as thread, and there's no showing it as
        // shapes while it's open.
        let (shapes, thread) = (app.buttons["view-shapes"], app.buttons["view-thread"])
        shapes.tap()
        XCTAssertTrue(shapes.isSelected)
        player.tap()
        XCTAssertTrue(bar.waitForExistence(timeout: 5), "the player didn't open")
        XCTAssertTrue(player.isSelected)
        XCTAssertTrue(thread.isSelected, "opened from shapes, the cloth isn't shown as thread")
        XCTAssertFalse(shapes.isSelected)
        XCTAssertFalse(shapes.isEnabled)
        // (Opened with stitch lines showing, it's those it sews: shapes
        // can't be shown then either.)
        lines.tap()
        XCTAssertTrue(lines.isSelected)
        XCTAssertFalse(shapes.isEnabled)
        thread.tap()
        XCTAssertTrue(thread.isSelected)
        let (play, back, on, next, close) = (
            app.buttons["player-play"], app.buttons["Previous stitch"], app.buttons["Next stitch"],
            app.buttons["Next color"], app.buttons["Close player"]
        )
        let previous = app.buttons["Previous color"]
        XCTAssertTrue(previous.exists, "no way back to the thread before")
        XCTAssertLessThan(previous.frame.maxX, back.frame.minX + 1)
        let stitch = app.staticTexts["player-stitch"]
        /// How many stitches it has sewn, of how many.
        func sewn() -> (at: Int, of: Int) {
            let said = (stitch.value as? String ?? "").components(separatedBy: " / ").map { Int($0) ?? -1 }
            return said.count == 2 ? (said[0], said[1]) : (-1, -1)
        }
        for control in [play, back, on, next, close] {
            XCTAssertTrue(control.exists)
        }
        XCTAssertTrue(app.sliders["Speed"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["player-timeline"].exists)
        XCTAssertEqual(play.label, "Pause", "it isn't playing as it opens")
        XCTAssertEqual(sewn().of, total)
        usleep(900_000)
        XCTAssertGreaterThan(bar.frame.maxY, window.maxY - 60)
        let begun = sewn().at
        XCTAssertGreaterThan(begun, 0, "it's playing, and nothing's sewn")
        XCTAssertLessThan(begun, total)
        shoot("player-playing")

        // Paused, it waits; a stitch on and a stitch back, one at a time.
        play.tap()
        XCTAssertEqual(play.label, "Play")
        let paused = sewn().at
        usleep(500_000)
        XCTAssertEqual(sewn().at, paused)
        on.tap()
        XCTAssertEqual(sewn().at, paused + 1)
        back.tap()
        back.tap()
        XCTAssertEqual(sewn().at, paused - 1)
        // (While it's open, the pen draws nothing.)
        draw(from: CGVector(dx: 0.22, dy: 0.74), to: CGVector(dx: 0.50, dy: 0.76))
        XCTAssertEqual(stitchCount, total)
        XCTAssertEqual(sewn().of, total)

        // On to the next thread: where the second begins, then the third,
        // then the end, where there's no further to go.
        let timeline = app.descendants(matching: .any)["player-timeline"]
        timeline.coordinate(withNormalizedOffset: CGVector(dx: 0.0, dy: 0.5)).tap()
        XCTAssertLessThan(sewn().at, 12)
        next.tap()
        let second = sewn().at
        XCTAssertGreaterThan(second, 100)
        XCTAssertLessThan(second, total)
        next.tap()
        let third = sewn().at
        XCTAssertGreaterThan(third, second)
        XCTAssertLessThan(third, total)
        shoot("player-third-thread")

        // What else there is to see as it's sewn, each on or off: nothing
        // of it to begin with.
        let shows = ["Jump stitches", "Trims", "Stops", "Color changes"].map { app.buttons[$0] }
        for show in shows {
            XCTAssertTrue(show.exists, "no \(show.label) to show")
            XCTAssertFalse(show.isSelected)
            XCTAssertGreaterThan(show.frame.minY, play.frame.maxY - 1)
        }
        func marks(_ kind: String) -> Int {
            app.images.matching(identifier: "player-mark-\(kind)").count
        }
        XCTAssertEqual(marks("color") + marks("trim") + marks("stop"), 0)
        // Along the bar: where another thread begins (twice), where the
        // thread's cut (after each object but the last: three times, two
        // of them before another thread), where the machine stops (never,
        // in this design).
        shows[3].tap()
        XCTAssertTrue(shows[3].isSelected)
        XCTAssertEqual(marks("color"), 2)
        XCTAssertEqual(marks("trim"), 0)
        shows[1].tap()
        XCTAssertEqual(marks("trim"), 3)
        shows[2].tap()
        XCTAssertTrue(shows[2].isSelected)
        XCTAssertEqual(marks("stop"), 0)
        // (Each over the place it happens at: the threads' in order, each
        // with the cut that ends the thread before it just to its left;
        // and the last cut after them, in the third thread.)
        let changes = app.images.matching(identifier: "player-mark-color")
        let cuts = app.images.matching(identifier: "player-mark-trim")
        XCTAssertLessThan(changes.element(boundBy: 0).frame.midX, changes.element(boundBy: 1).frame.midX)
        for change in 0..<2 {
            let (cut, drop) = (cuts.element(boundBy: change).frame, changes.element(boundBy: change).frame)
            XCTAssertEqual(cut.midX, drop.midX - 14, accuracy: 1, "the cut isn't beside the thread it ends")
            XCTAssertEqual(cut.midY, drop.midY, accuracy: 1)
        }
        XCTAssertGreaterThan(cuts.element(boundBy: 2).frame.midX, changes.element(boundBy: 1).frame.midX + 20)
        // On the cloth: the way the needle goes from one piece of thread
        // to the next.
        shows[0].tap()
        XCTAssertTrue(shows[0].isSelected)
        shoot("player-showing")
        // Off again, they're gone.
        shows[3].tap()
        XCTAssertFalse(shows[3].isSelected)
        XCTAssertEqual(marks("color"), 0)
        XCTAssertEqual(marks("trim"), 3)
        // (Alone at its place, a cut is right over it.)
        XCTAssertGreaterThan(cuts.element(boundBy: 1).frame.midX, cuts.element(boundBy: 0).frame.midX + 20)

        next.tap()
        XCTAssertEqual(sewn().at, total)
        XCTAssertFalse(next.isEnabled)
        XCTAssertFalse(on.isEnabled)
        XCTAssertEqual(play.label, "Play")
        // And back, a thread at a time: to where the one being sewn
        // begins, and from there to where the one before does.
        previous.tap()
        XCTAssertEqual(sewn().at, third)
        previous.tap()
        XCTAssertEqual(sewn().at, second)
        on.tap()
        on.tap()
        previous.tap()
        XCTAssertEqual(sewn().at, second, "in the middle of a thread, back is to where it begins")
        previous.tap()
        XCTAssertEqual(sewn().at, 0)
        XCTAssertFalse(previous.isEnabled)
        XCTAssertFalse(back.isEnabled)
        next.tap()
        next.tap()
        next.tap()
        XCTAssertEqual(sewn().at, total)

        // Played at the end, it sews again from the start; as fast as it
        // goes, it's soon done, and stops.
        app.sliders["Speed"].adjust(toNormalizedSliderPosition: 1)
        play.tap()
        XCTAssertEqual(play.label, "Pause")
        var waits = 0
        while play.label == "Pause", waits < 40 {
            usleep(250_000)
            waits += 1
        }
        XCTAssertEqual(play.label, "Play", "at the end, it's still playing")
        XCTAssertEqual(sewn().at, total)

        // Closed, the bar's gone and the design is all there.
        close.tap()
        XCTAssertTrue(bar.waitForNonExistence(timeout: 5))
        XCTAssertFalse(player.isSelected)
        XCTAssertEqual(stitchCount, total)
        // (And shapes can be shown again.)
        XCTAssertTrue(shapes.isEnabled)
        XCTAssertTrue(thread.isSelected)
    }

    func testThePlayerGoesBackToTheStartAndPutsAwayWhatsRoundTheCloth() {
        // A design of three strokes, each in a thread of its own.
        app.terminate()
        app.launchArguments.append("-demo")
        app.launch()
        XCTAssertTrue(app.buttons["Select"].waitForExistence(timeout: 5), "the editor didn't open")
        // With the layers open down the side.
        app.buttons["Layers"].tap()
        let layersPanel = app.descendants(matching: .any)["layers-panel"]
        XCTAssertTrue(layersPanel.waitForExistence(timeout: 5))
        let viewer = app.buttons["view-player"]
        viewer.tap()
        let bar = app.descendants(matching: .any)["player-bar"]
        XCTAssertTrue(bar.waitForExistence(timeout: 5), "the player didn't open")
        usleep(600_000)
        let (restart, hide) = (app.buttons["player-restart"], app.buttons["player-hide-panels"])
        let (play, previous, next, close) = (
            app.buttons["player-play"], app.buttons["Previous color"], app.buttons["Next color"], app.buttons["Close player"]
        )
        let stitch = app.staticTexts["player-stitch"]
        /// How many stitches it has sewn.
        func sewn() -> Int {
            Int((stitch.value as? String ?? "").components(separatedBy: " / ").first ?? "") ?? -1
        }
        // Two more buttons in its bar: one back to the start, before the
        // one back a thread; one that hides the panels, before the one
        // that closes it.
        XCTAssertTrue(restart.exists, "no way back to the start")
        XCTAssertEqual(restart.label, "Back to start")
        XCTAssertLessThan(restart.frame.maxX, previous.frame.minX + 1)
        XCTAssertEqual(restart.frame.midY, previous.frame.midY, accuracy: 1)
        XCTAssertTrue(hide.exists, "no way to hide the panels")
        XCTAssertEqual(hide.label, "Hide panels")
        XCTAssertFalse(hide.isSelected)
        XCTAssertLessThan(hide.frame.maxX, close.frame.minX + 1)
        XCTAssertGreaterThan(hide.frame.minX, app.sliders["Speed"].frame.maxX)
        XCTAssertEqual(hide.frame.midY, close.frame.midY, accuracy: 1)
        /// All of the bar is on the screen, and all its buttons in it.
        func fits(_ when: String) {
            let window = app.windows.firstMatch.frame
            XCTAssertGreaterThanOrEqual(bar.frame.minX, window.minX, when)
            XCTAssertLessThanOrEqual(bar.frame.maxX, window.maxX, when)
            for control in [restart, previous, play, next, hide, close, app.sliders["Speed"]] {
                XCTAssertGreaterThanOrEqual(control.frame.minX, bar.frame.minX, "\(control.label), \(when)")
                XCTAssertLessThanOrEqual(control.frame.maxX, bar.frame.maxX, "\(control.label), \(when)")
            }
            XCTAssertLessThanOrEqual(restart.frame.maxX, previous.frame.minX + 1, when)
            XCTAssertLessThanOrEqual(hide.frame.maxX, close.frame.minX + 1, when)
        }
        fits("upright")
        shoot("player-buttons")

        // Back to the start: the first stitch, from wherever it's got
        // to, and it waits there.
        if play.label == "Pause" {
            play.tap()
        }
        next.tap()
        next.tap()
        XCTAssertGreaterThan(sewn(), 100)
        XCTAssertTrue(restart.isEnabled)
        restart.tap()
        XCTAssertEqual(sewn(), 0)
        XCTAssertEqual(play.label, "Play")
        XCTAssertFalse(restart.isEnabled, "at the start, there's no going back to it")
        // (Played from there, it sews from the first stitch.)
        next.tap()
        play.tap()
        XCTAssertEqual(play.label, "Pause")
        restart.tap()
        XCTAssertEqual(sewn(), 0)
        XCTAssertEqual(play.label, "Play")
        next.tap()

        // The panels hidden: the bars at the top, the tools, the panel at
        // the side and the buttons in the corner are gone; the cloth and
        // the player are all there is.
        let window = app.windows.firstMatch.frame
        let panel = layersPanel.frame
        // (What's blue among them, to see whether they're there: the
        // arrow among the tools, which is the one in hand, and the
        // button that adds to the layers. Each a little in from its left.)
        let (tool, add) = (app.buttons["Select"].frame, app.buttons["layers-add"].frame)
        let blues = [
            CGVector(dx: (tool.minX + 10) / window.width, dy: (tool.minY + 10) / window.height),
            CGVector(dx: (add.minX + 8) / window.width, dy: add.midY / window.height),
        ]
        /// How many of them are to be seen.
        func seen() -> Int {
            blues.map { color(at: $0) }.count { $0.b > $0.r + 60 }
        }
        XCTAssertEqual(seen(), 2, "the tools and the layers aren't there to begin with")
        hide.tap()
        XCTAssertTrue(hide.isSelected, "with the panels hidden, the button isn't on")
        XCTAssertEqual(hide.label, "Show panels")
        usleep(600_000)
        XCTAssertEqual(seen(), 0, "the tools or the layers are still to be seen")
        XCTAssertTrue(bar.exists && canvas.exists)
        shoot("player-panels-hidden")
        // (Where a button was, there's nothing to tap: the layers aren't
        // closed by it, nor the design by the one that goes back.)
        let (layersButton, designs) = (app.buttons["Layers"].frame, app.buttons["Designs"].frame)
        point(layersButton.midX, layersButton.midY).tap()
        point(designs.midX, designs.midY).tap()
        XCTAssertTrue(bar.exists)
        // (It still plays, and is still stepped.)
        let at = sewn()
        app.buttons["Next stitch"].tap()
        XCTAssertEqual(sewn(), at + 1)
        // And with the tablet on its side.
        XCUIDevice.shared.orientation = .landscapeLeft
        usleep(900_000)
        fits("on its side, the panels hidden")
        XCTAssertTrue(hide.isSelected)
        shoot("player-panels-hidden-landscape")
        XCUIDevice.shared.orientation = .portrait
        usleep(900_000)

        // Tapped again, they're back as they were: the layers open.
        hide.tap()
        XCTAssertFalse(hide.isSelected)
        XCTAssertEqual(hide.label, "Hide panels")
        usleep(600_000)
        XCTAssertEqual(seen(), 2, "the tools and the layers didn't come back")
        XCTAssertTrue(app.buttons["Layers"].isSelected)
        XCTAssertEqual(layersPanel.frame.minX, panel.minX, accuracy: 1)
        XCTAssertFalse(app.buttons["Sequence"].isSelected)

        // Hidden, and the player closed: they're back too, and the next
        // time the player's opened they're not hidden.
        hide.tap()
        usleep(600_000)
        XCTAssertEqual(seen(), 0)
        close.tap()
        XCTAssertTrue(bar.waitForNonExistence(timeout: 5))
        usleep(600_000)
        XCTAssertEqual(seen(), 2, "the tools and the layers didn't come back with the player closed")
        XCTAssertTrue(app.buttons["Layers"].isSelected)
        shoot("player-closed-panels-back")
        viewer.tap()
        XCTAssertTrue(bar.waitForExistence(timeout: 5))
        usleep(600_000)
        XCTAssertFalse(hide.isSelected)
        XCTAssertEqual(seen(), 2)
        // (On its side, with them showing: the bar still fits.)
        XCUIDevice.shared.orientation = .landscapeLeft
        usleep(900_000)
        fits("on its side")
        shoot("player-buttons-landscape")
    }

    func testTheRunHasTheBorderToolBehindItWhichSewsRoundWhatItTaps() {
        // A round fill in the middle of the hoop, 32 mm by 24.
        app.terminate()
        app.launchArguments.append("-demoFill")
        app.launch()
        XCTAssertTrue(app.buttons["Select"].waitForExistence(timeout: 5), "the editor didn't open")
        let filled = stitchCount
        XCTAssertGreaterThan(filled, 500)
        app.buttons["Layers"].tap()
        XCTAssertTrue(layer("Fill 1").waitForExistence(timeout: 5))

        // Behind the running stitch, with the line tool: the border.
        let run = app.buttons["Running stitch"]
        let place = run.frame
        run.press(forDuration: 0.9)
        let offered = app.buttons["tool-border"]
        XCTAssertTrue(offered.waitForExistence(timeout: 5), "holding the run down offers no border")
        XCTAssertTrue(app.buttons["tool-running"].exists)
        XCTAssertTrue(app.buttons["tool-line"].exists)
        XCTAssertEqual(offered.label, "Border")
        shoot("border-tools")
        offered.tap()
        XCTAssertTrue(offered.waitForNonExistence(timeout: 5))
        // It takes the run's place, and says what it does.
        let border = app.buttons["Border"]
        XCTAssertTrue(border.isSelected)
        XCTAssertFalse(run.exists, "the border tool is where the run was")
        XCTAssertEqual(border.frame.midY, place.midY, accuracy: 1)
        XCTAssertTrue(app.staticTexts["border-hint"].waitForExistence(timeout: 5), "nothing says what the border tool does")

        // A tap on the bare cloth is nothing, and neither is a drag.
        tap(CGVector(dx: 0.30, dy: 0.25))
        draw(from: CGVector(dx: 0.20, dy: 0.70), to: CGVector(dx: 0.50, dy: 0.75))
        XCTAssertEqual(stitchCount, filled)
        // A tap on the fill: a border round it, an object of its own,
        // picked. Some 86 mm round, in stitches of 2.4 mm at most (shorter
        // where it curves most), each sewn twice.
        tap(CGVector(dx: 0.5, dy: 0.5))
        XCTAssertTrue(layer("Border 1").waitForExistence(timeout: 5), "no border among the layers")
        XCTAssertTrue(layer("Fill 1").exists, "the fill it goes round is gone")
        XCTAssertEqual(picked, "Border 1")
        let twice = stitchCount - filled
        XCTAssertGreaterThanOrEqual(twice, 72)
        XCTAssertLessThanOrEqual(twice, 100)
        XCTAssertTrue(border.isSelected, "the border tool was put down")
        shoot("border")
        // The fill tapped again has its border already: that's picked.
        tap(CGVector(dx: 0.5, dy: 0.5))
        XCTAssertEqual(stitchCount, filled + twice)
        XCTAssertFalse(layer("Border 2").exists)
        XCTAssertEqual(picked, "Border 1")

        // How it's sewn is set as a running stitch's is: its length (2.4
        // mm, until it's said) and how often it goes over it (twice).
        app.buttons["Layers"].tap()
        app.buttons["Stitches"].tap()
        XCTAssertEqual(setting("Length"), 2.4, accuracy: 0.001)
        let (single, double, triple) = (app.buttons["Single"], app.buttons["Double"], app.buttons["Triple"])
        XCTAssertTrue(double.waitForExistence(timeout: 5), "no going over it twice")
        XCTAssertTrue(double.isSelected)
        shoot("border-settings")
        // Once round: half the stitches, and the one that closes it.
        single.tap()
        XCTAssertTrue(single.isSelected)
        XCTAssertEqual(stitchCount - filled, twice / 2 + 1)
        // Three times: half as many again as twice.
        triple.tap()
        XCTAssertEqual(stitchCount - filled, twice / 2 * 3)
        // Longer stitches, fewer of them.
        app.sliders["Length"].adjust(toNormalizedSliderPosition: 1)
        XCTAssertGreaterThan(setting("Length"), 4)
        XCTAssertLessThan(stitchCount - filled, twice / 2 * 3)
        // As it came, again.
        app.buttons["Reset to Defaults"].tap()
        XCTAssertEqual(setting("Length"), 2.4, accuracy: 0.001)
        XCTAssertTrue(double.isSelected)
        XCTAssertEqual(stitchCount - filled, twice)

        // Sewn as a plain running stitch instead, it's a run round the
        // fill; and each of those is one change, as the border was.
        app.buttons["Run"].tap()
        XCTAssertEqual(picked, "Run 1")
        for _ in 0..<5 {
            app.buttons["Undo"].tap()
        }
        XCTAssertEqual(picked, "Border 1")
        XCTAssertEqual(stitchCount - filled, twice)
        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount, filled)
        app.buttons["Stitches"].tap()
        app.buttons["Layers"].tap()
        XCTAssertTrue(layer("Fill 1").waitForExistence(timeout: 5))
        XCTAssertFalse(layer("Border 1").exists)
    }

    func testABorderGoesRoundASatinAndEachLetterOfATextButNotALine() {
        // A satin wave across the top of the hoop, a spiral of running
        // stitch to the left, and a text in the middle.
        app.terminate()
        app.launchArguments.append("-demo")
        app.launch()
        XCTAssertTrue(app.buttons["Type"].waitForExistence(timeout: 5), "the editor didn't open")
        app.buttons["Type"].tap()
        XCTAssertTrue(app.buttons["Add to Design"].waitForExistence(timeout: 5), "no lettering panel")
        app.buttons["Add to Design"].tap()
        XCTAssertEqual(picked, "Text")
        let before = stitchCount

        let run = app.buttons["Running stitch"]
        run.press(forDuration: 0.9)
        XCTAssertTrue(app.buttons["tool-border"].waitForExistence(timeout: 5), "holding the run down offers no border")
        app.buttons["tool-border"].tap()
        XCTAssertTrue(app.buttons["Border"].waitForExistence(timeout: 5))

        // The satin (its middle is 22 mm above the hoop's): round its
        // column, from one edge to the other. 76 mm along and back.
        tap(CGVector(dx: 0.5, dy: 0.5 - 22 * 7.4 / 1180))
        XCTAssertEqual(picked, "Border 1")
        let roundSatin = stitchCount - before
        XCTAssertGreaterThan(roundSatin, 120)
        XCTAssertLessThan(roundSatin, 260)
        // The spiral is a line: there's nothing round it. (Its end is 36
        // mm to the left of the middle, 16 below.)
        tap(CGVector(dx: 0.5 - 36 * 7.4 / 820, dy: 0.5 + 16 * 7.4 / 1180))
        XCTAssertEqual(stitchCount, before + roundSatin)
        XCTAssertEqual(picked, "Border 1")
        // The text: round each of its letters, and inside the one that's
        // hollow, all one border.
        tap(CGVector(dx: 0.5, dy: 0.5))
        XCTAssertEqual(picked, "Border 2")
        let roundText = stitchCount - before - roundSatin
        XCTAssertGreaterThan(roundText, 120)
        shoot("border-text")
        app.buttons["Layers"].tap()
        XCTAssertTrue(layer("Border 1").waitForExistence(timeout: 5))
        XCTAssertTrue(layer("Border 2").exists)
        XCTAssertFalse(layer("Border 3").exists)
        // One change, the text's border.
        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount, before + roundSatin)
        XCTAssertFalse(layer("Border 2").exists)
    }

    func testAFillIsSewnAsASashikoPatternChosenFromASheet() {
        // A round fill in the middle of the hoop, 32 mm by 24.
        app.terminate()
        app.launchArguments.append("-demoFill")
        app.launch()
        XCTAssertTrue(app.buttons["Select"].waitForExistence(timeout: 5), "the editor didn't open")
        app.buttons["Select"].tap()
        tap(CGVector(dx: 0.5, dy: 0.5))
        XCTAssertEqual(picked, "Fill 1")
        let filled = stitchCount
        app.buttons["Stitches"].tap()

        // Among what there is to set of a fill: the patterns of sashiko.
        let open = app.buttons["sashiko-button"]
        XCTAssertTrue(open.waitForExistence(timeout: 5), "no sashiko for a fill")
        XCTAssertTrue(open.label.contains("Sashiko"))
        open.tap()
        let sheet = app.navigationBars["Sashiko"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 5), "the patterns didn't come out")
        let names = ["Asanoha", "Uroko", "Kikko", "Igeta", "Sayagata", "Seigaiha", "Amime", "Shippo", "Yabane", "Tatewaku"]
        func pattern(_ name: String) -> XCUIElement { app.buttons["sashiko-\(name.lowercased())"] }
        for name in names {
            XCTAssertTrue(pattern(name).exists, "no \(name) to choose")
            XCTAssertEqual(pattern(name).label, name)
        }
        // The hemp leaf, to begin with: in a running stitch 2.5 mm long,
        // 8 mm large, as it lies.
        XCTAssertTrue(pattern("Asanoha").isSelected)
        XCTAssertFalse(pattern("Uroko").isSelected)
        XCTAssertTrue(app.buttons["Running Stitch"].isSelected)
        XCTAssertEqual(setting("Scale"), 8, accuracy: 0.001)
        XCTAssertEqual(setting("Stitch length"), 2.5, accuracy: 0.001)
        // (The fill has an angle of its own, in the panel behind.)
        let angle = app.sliders.matching(identifier: "Angle").allElementsBoundByIndex.first { $0.isHittable }
        XCTAssertEqual(angle?.value as? String, "0°")
        // How many stitches that takes, a moment after it's shown.
        let said = app.descendants(matching: .any)["sashiko-stitches"]
        func counted() -> Int {
            Int((said.label.components(separatedBy: " stitches").first ?? "").filter(\.isNumber)) ?? -1
        }
        func wait(_ what: String, until met: @escaping () -> Bool) {
            let done = expectation(for: NSPredicate { _, _ in met() }, evaluatedWith: nil)
            let waited = XCTWaiter().wait(for: [done], timeout: 10)
            XCTAssertEqual(waited, .completed, "\(what): it says \(said.label)")
        }
        XCTAssertTrue(said.waitForExistence(timeout: 5))
        wait("the hemp leaf isn't counted") { counted() > 100 }
        let leaf = counted()
        shoot("sashiko-sheet")
        // Triangles alone are fewer stitches.
        pattern("Uroko").tap()
        XCTAssertTrue(pattern("Uroko").isSelected)
        XCTAssertFalse(pattern("Asanoha").isSelected)
        wait("triangles are as many stitches as the hemp leaf") { counted() > 50 && counted() < leaf * 3 / 4 }
        let scales = counted()
        // A bean stitch sews each of them three times.
        app.buttons["Bean Stitch"].tap()
        wait("a bean stitch isn't three times the stitches") { counted() == 3 * (scales - 1) + 1 }
        app.buttons["Running Stitch"].tap()
        wait("a running stitch again isn't what it was") { counted() == scales }
        // A fine run is shorter stitches, and more of them.
        app.buttons["Fine Run"].tap()
        XCTAssertEqual(setting("Stitch length"), 1.5, accuracy: 0.001)
        wait("a fine run isn't more stitches") { counted() > scales * 5 / 4 }
        app.buttons["Running Stitch"].tap()
        XCTAssertEqual(setting("Stitch length"), 2.5, accuracy: 0.001)
        // Larger, there's less of it.
        app.sliders["Scale"].adjust(toNormalizedSliderPosition: 1)
        XCTAssertGreaterThan(setting("Scale"), 15)
        wait("a larger pattern isn't fewer stitches") { counted() > 0 && counted() < scales * 2 / 3 }

        // Cancelled, the fill is as it was.
        app.buttons["Cancel"].tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        XCTAssertEqual(picked, "Fill 1")
        XCTAssertEqual(stitchCount, filled)

        // Each of the patterns, applied: the fill is a sashiko, sewn in
        // the stitches the sheet said, and says which pattern it's in.
        for (index, name) in names.enumerated() {
            open.tap()
            XCTAssertTrue(sheet.waitForExistence(timeout: 5))
            pattern(name).tap()
            XCTAssertTrue(pattern(name).isSelected)
            // (Counted for this pattern: the others take another number.)
            usleep(600_000)
            wait("\(name) isn't counted") { counted() > 40 }
            let shown = counted()
            app.buttons["sashiko-apply"].tap()
            XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
            XCTAssertEqual(picked, "Sashiko 1", "\(name)")
            XCTAssertEqual(stitchCount, shown, "\(name) isn't sewn in the stitches it was shown with")
            XCTAssertNotEqual(stitchCount, filled)
            XCTAssertTrue(open.label.contains(name), "it doesn't say it's \(name): \(open.label)")
            shoot("sashiko-\(index)-\(name.lowercased())")
        }
        // The one it's in is the one chosen, the next time.
        open.tap()
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        XCTAssertTrue(pattern("Tatewaku").isSelected)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        // Each a change: the first of them back, it's a fill again.
        for _ in names {
            app.buttons["Undo"].tap()
        }
        XCTAssertEqual(picked, "Fill 1")
        XCTAssertEqual(stitchCount, filled)
        // And sewn as a fill from a sashiko, with the tile for it.
        app.buttons["Redo"].tap()
        XCTAssertEqual(picked, "Sashiko 1")
        app.buttons["Fill"].tap()
        XCTAssertEqual(picked, "Fill 1")
        XCTAssertEqual(stitchCount, filled)
    }

    func testAPhotoIsAddedFromTheLayersAndSewnByItsLightAndDark() {
        // (The tests can't choose among the tablet's photos or files: the
        // app is told a picture's been chosen, a dark disc to the left of
        // a light ground; and a drawing, a box.)
        let drawing = """
        <svg xmlns="http://www.w3.org/2000/svg" width="100mm" height="100mm" viewBox="0 0 100 100">
        <rect id="box" x="40" y="42" width="20" height="16" fill="#c8102e"/>
        </svg>
        """
        app.terminate()
        app.launchArguments += ["-pickPhoto", "-pickFile", Data(drawing.utf8).base64EncodedString()]
        app.launch()
        startDesign()
        app.buttons["Layers"].tap()
        // Beside the button that closes the layers: one that adds to them.
        let add = app.buttons["layers-add"]
        XCTAssertTrue(add.waitForExistence(timeout: 5), "nothing to add with")
        XCTAssertEqual(add.label, "Add")
        let close = app.buttons.matching(NSPredicate(format: "label == 'Close'")).firstMatch
        XCTAssertLessThan(add.frame.maxX, close.frame.minX + 1)
        XCTAssertEqual(add.frame.midY, close.frame.midY, accuracy: 2)
        let panel = app.descendants(matching: .any)["layers-panel"]
        XCTAssertGreaterThan(add.frame.minX, panel.staticTexts["Layers"].firstMatch.frame.maxX)
        add.tap()
        // A photo, or a file.
        let photoItem = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Photo…'")).firstMatch
        let fileItem = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'File…'")).firstMatch
        XCTAssertTrue(photoItem.waitForExistence(timeout: 5), "no photo to add")
        XCTAssertTrue(fileItem.exists, "no file to add")
        shoot("layers-add")
        photoItem.tap()

        // The picture chosen, as it will be sewn, and how.
        XCTAssertTrue(app.navigationBars["Photo"].waitForExistence(timeout: 5), "the photo isn't shown to be set")
        let said = app.descendants(matching: .any)["photo-stitches"]
        func sewn() -> Int {
            // ("2,345 stitches · 80.0 mm × 53.3 mm")
            Int((said.label.components(separatedBy: " stitches").first ?? "").filter(\.isNumber)) ?? -1
        }
        XCTAssertTrue(said.waitForExistence(timeout: 5))
        // (It's sewn a moment after it's shown.)
        let done = expectation(for: NSPredicate { _, _ in sewn() > 0 }, evaluatedWith: nil)
        wait(for: [done], timeout: 10)
        let first = sewn()
        XCTAssertGreaterThan(first, 500)
        // Four fifths of the hoop wide, and two thirds of that tall.
        XCTAssertTrue(said.label.contains("80.0 mm × 53.3 mm"), said.label)
        for name in ["Width", "Angle", "Spacing", "Contrast"] {
            XCTAssertTrue(app.sliders[name].exists, "no \(name) to set")
        }
        XCTAssertEqual(setting("Spacing"), 1.6, accuracy: 0.001)
        XCTAssertTrue(app.switches["photo-background"].exists)
        XCTAssertFalse(app.sliders["Tolerance"].exists)
        shoot("photo-sheet")
        // Its rows closer together: more stitches.
        // (A slider goes about where it's sent, not to the mm.)
        app.sliders["Spacing"].adjust(toNormalizedSliderPosition: 0)
        XCTAssertLessThan(setting("Spacing"), 1.58)
        let closer = expectation(for: NSPredicate { _, _ in sewn() > first }, evaluatedWith: nil)
        wait(for: [closer], timeout: 10)
        // The picture itself, to look at beside its stitches.
        let preview = app.descendants(matching: .any)["photo-preview"]
        XCTAssertEqual(preview.label, "Stitched")
        app.buttons["Original"].tap()
        XCTAssertEqual(preview.label, "Original")
        shoot("photo-sheet-original")
        app.buttons["Stitched"].tap()
        let asShown = sewn()

        // Placed, it's an object: in the middle of the hoop, picked, called
        // a photo, with the stitches it was shown with.
        app.buttons["photo-place"].tap()
        XCTAssertTrue(app.navigationBars["Photo"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(layer("Photo 1").waitForExistence(timeout: 5), "no photo among the layers")
        XCTAssertEqual(picked, "Photo 1")
        XCTAssertEqual(stitchCount, asShown)
        app.buttons["Layers"].tap()
        // Its dark is where the thread is: to the left.
        XCTAssertLessThan(threadLeaning().dx, -0.05, "the dark of the picture isn't where its thread is")
        shoot("photo-placed")
        // Turned over, to the right: it's sewn again over its frame.
        app.buttons["Flip horizontal"].tap()
        XCTAssertGreaterThan(threadLeaning().dx, 0.05, "turned over, it's as it was")
        XCTAssertEqual(Double(stitchCount), Double(asShown), accuracy: Double(asShown) * 0.05)
        XCTAssertEqual(picked, "Photo 1")
        app.buttons["Undo"].tap()
        XCTAssertLessThan(threadLeaning().dx, -0.05)

        // In the panel of stitches it's set as a photo is, and it's sewn as
        // nothing else.
        app.buttons["Stitches"].tap()
        XCTAssertTrue(app.sliders["Contrast"].waitForExistence(timeout: 5), "a photo's settings aren't there")
        XCTAssertEqual(setting("Spacing"), setting("Spacing"), accuracy: 0.001)
        XCTAssertFalse(app.buttons["Fill"].isEnabled, "a photo, filled")
        XCTAssertFalse(app.buttons["Satin"].isEnabled)
        app.buttons["Fill"].tap()
        XCTAssertEqual(picked, "Photo 1")
        XCTAssertEqual(stitchCount, asShown)
        // For dark cloth, the thread is the picture's light: its ground,
        // which is most of it.
        app.buttons["Dark"].tap()
        XCTAssertGreaterThan(stitchCount, asShown * 3 / 2)
        shoot("photo-dark")
        app.buttons["Light"].tap()
        XCTAssertEqual(stitchCount, asShown)
        // With its background left bare, only the disc is sewn.
        let bare = app.switches.matching(NSPredicate(format: "label == 'Remove background'")).firstMatch
        XCTAssertTrue(bare.exists)
        bare.switches.firstMatch.exists ? bare.switches.firstMatch.tap() : bare.tap()
        XCTAssertTrue(app.sliders["Tolerance"].waitForExistence(timeout: 5))
        XCTAssertLessThan(stitchCount, asShown * 9 / 10)
        XCTAssertGreaterThan(stitchCount, 100)
        shoot("photo-bare")
        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount, asShown)
        app.buttons["Stitches"].tap()

        // A file: a drawing's shapes come in beside what's there, picked.
        app.buttons["Layers"].tap()
        add.tap()
        XCTAssertTrue(fileItem.waitForExistence(timeout: 5))
        fileItem.tap()
        XCTAssertTrue(layer("box").waitForExistence(timeout: 5), "the drawing's box isn't in the design")
        XCTAssertTrue(layer("Photo 1").exists)
        XCTAssertEqual(picked, "box")
        XCTAssertGreaterThan(stitchCount, asShown + 100)
        shoot("photo-and-drawing")
        // One change, to undo.
        app.buttons["Undo"].tap()
        XCTAssertFalse(layer("box").exists)
        XCTAssertEqual(stitchCount, asShown)
    }

    func testAPhotoIsSewnAsReefFromItsSheetAndSetBackToFlashInThePanel() {
        // (The app is told a picture's been chosen: a dark disc to the
        // left of a light ground.)
        app.terminate()
        app.launchArguments += ["-pickPhoto"]
        app.launch()
        startDesign()
        app.buttons["Layers"].tap()
        let add = app.buttons["layers-add"]
        XCTAssertTrue(add.waitForExistence(timeout: 5), "nothing to add with")
        add.tap()
        let photoItem = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Photo…'")).firstMatch
        XCTAssertTrue(photoItem.waitForExistence(timeout: 5), "no photo to add")
        photoItem.tap()
        XCTAssertTrue(app.navigationBars["Photo"].waitForExistence(timeout: 5), "the photo isn't shown to be set")
        let said = app.descendants(matching: .any)["photo-stitches"]
        func sewn() -> Int {
            Int((said.label.components(separatedBy: " stitches").first ?? "").filter(\.isNumber)) ?? -1
        }
        func hold(_ what: String, until so: @escaping () -> Bool) {
            let done = expectation(for: NSPredicate { _, _ in so() }, evaluatedWith: nil)
            wait(for: [done], timeout: 15)
            XCTAssertTrue(so(), what)
        }
        XCTAssertTrue(said.waitForExistence(timeout: 5))
        hold("it's never sewn") { sewn() > 0 }
        let rows = sewn()

        // The way it's sewn: Flash's rows as it comes, or Reef's one
        // wandering line, which has its own things to set where Flash has
        // its rows' angle.
        let style = app.segmentedControls["photo-style"]
        XCTAssertTrue(style.waitForExistence(timeout: 5), "no style to choose")
        XCTAssertTrue(style.buttons["Flash"].isSelected)
        XCTAssertFalse(app.segmentedControls["photo-line"].exists)
        style.buttons["Reef"].tap()
        hold("it's sewn in rows still") { sewn() > 0 && sewn() != rows }
        let coral = sewn()
        let line = app.segmentedControls["photo-line"]
        XCTAssertTrue(line.waitForExistence(timeout: 5), "no line to choose")
        XCTAssertTrue(line.buttons["Coral"].isSelected)
        for name in ["Width", "Spacing", "Detail", "Contrast"] {
            XCTAssertTrue(app.sliders[name].exists, "no \(name) to set")
        }
        XCTAssertFalse(app.sliders["Angle"].exists, "an angle, of a line that wanders")
        // (Its loops as far apart as Reef's first are, not as Flash's rows.)
        XCTAssertEqual(setting("Spacing"), 0.8, accuracy: 0.001)
        shoot("photo-sheet-reef")
        // In long winding passages it's another line.
        line.buttons["Maze"].tap()
        hold("the same line") { sewn() > 0 && sewn() != coral }
        let maze = sewn()
        shoot("photo-sheet-reef-maze")
        // Back to Flash and to Reef again, each is as it was left.
        style.buttons["Flash"].tap()
        hold("its rows aren't as they were") { sewn() == rows }
        XCTAssertEqual(setting("Spacing"), 1.6, accuracy: 0.001)
        XCTAssertTrue(app.sliders["Angle"].exists)
        style.buttons["Reef"].tap()
        hold("its line isn't as it was") { sewn() == maze }
        XCTAssertTrue(app.segmentedControls["photo-line"].buttons["Maze"].isSelected)

        // Placed, it's sewn as that line.
        app.buttons["photo-place"].tap()
        XCTAssertTrue(app.navigationBars["Photo"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(layer("Photo 1").waitForExistence(timeout: 5), "no photo among the layers")
        XCTAssertEqual(stitchCount, maze)
        app.buttons["Layers"].tap()
        shoot("photo-placed-reef")

        // The panel of stitches has the same Style, and Reef's rows under
        // it: set to Flash there it's sewn in rows as Flash first comes,
        // one change to undo.
        app.buttons["Stitches"].tap()
        XCTAssertTrue(app.sliders["Detail"].waitForExistence(timeout: 5), "Reef's settings aren't there")
        XCTAssertTrue(app.buttons["Maze"].exists && app.buttons["Coral"].exists)
        XCTAssertFalse(app.sliders["Angle"].exists)
        shoot("photo-panel-reef")
        app.buttons["Flash"].tap()
        XCTAssertTrue(app.sliders["Angle"].waitForExistence(timeout: 5), "Flash's settings aren't there")
        XCTAssertFalse(app.sliders["Detail"].exists)
        XCTAssertEqual(setting("Spacing"), 1.6, accuracy: 0.001)
        XCTAssertEqual(stitchCount, rows)
        app.buttons["Undo"].tap()
        XCTAssertTrue(app.sliders["Detail"].waitForExistence(timeout: 5))
        XCTAssertEqual(stitchCount, maze)
        // Its line in short twigs again: the line the sheet first showed.
        app.buttons["Coral"].tap()
        XCTAssertEqual(stitchCount, coral)
    }

    /// The color on the screen at a place (as shares of its width and
    /// height), a few pixels there taken together: red, green and blue,
    /// each 0 to 255.
    private func color(at place: CGVector) -> (r: Int, g: Int, b: Int) {
        guard let image = XCUIScreen.main.screenshot().image.cgImage else { return (0, 0, 0) }
        let side = 6
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let context = CGContext(
            data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return (0, 0, 0) }
        // (Drawn so those pixels, and no others, are the ones kept.)
        let (x, y) = (CGFloat(image.width) * place.dx - CGFloat(side) / 2, CGFloat(image.height) * place.dy - CGFloat(side) / 2)
        context.draw(image, in: CGRect(x: -x, y: -(CGFloat(image.height) - y - CGFloat(side)), width: CGFloat(image.width), height: CGFloat(image.height)))
        var sums = (0, 0, 0)
        for at in stride(from: 0, to: pixels.count, by: 4) {
            sums = (sums.0 + Int(pixels[at]), sums.1 + Int(pixels[at + 1]), sums.2 + Int(pixels[at + 2]))
        }
        let count = side * side
        return (sums.0 / count, sums.1 / count, sums.2 / count)
    }

    func testAReferenceImageIsLaidUnderTheDesignToDrawOverAndIsntSewn() {
        // (The tests can't choose among the tablet's photos or files: the
        // app is told a picture's been chosen, a dark blue ring and a
        // cross through it on a light ground.)
        app.terminate()
        app.launchArguments.append("-pickReference")
        app.launch()
        startDesign()
        app.buttons["Layers"].tap()
        let add = app.buttons["layers-add"]
        XCTAssertTrue(add.waitForExistence(timeout: 5), "nothing to add with")
        add.tap()
        // After the photo and the file: a picture to draw over.
        let photoItem = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Photo…'")).firstMatch
        let fileItem = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'File…'")).firstMatch
        let item = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Reference Image…'")).firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5), "no reference image to add")
        XCTAssertTrue(item.label.contains("A picture to draw over"), item.label)
        XCTAssertTrue(photoItem.exists && fileItem.exists)
        shoot("layers-add-reference")
        item.tap()
        // From the library, or from the tablet's folders.
        let (fromPhotos, fromFiles) = (app.buttons["Photo Library"].firstMatch, app.buttons["Files"].firstMatch)
        XCTAssertTrue(fromPhotos.waitForExistence(timeout: 5), "it isn't asked where the picture is")
        XCTAssertTrue(fromFiles.exists)
        shoot("reference-from")
        fromPhotos.tap()

        // It's among the layers, with how strongly it shows, and nothing
        // of it is sewn.
        let row = app.descendants(matching: .any).matching(identifier: "reference-1").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "the picture isn't among the layers")
        XCTAssertTrue(row.label.contains("Reference 1") && row.label.contains("50%"), row.label)
        XCTAssertFalse(app.staticTexts["Nothing drawn yet."].exists)
        XCTAssertEqual(stitchCount, 0)
        /// How strongly its row says it shows: the 50 of "50%".
        func strength() -> Int {
            Int((row.label.components(separatedBy: ", ").last ?? "").filter(\.isNumber)) ?? -1
        }
        // On the cloth, in the middle of the hoop: its cross is there,
        // pale (a little off the very middle, where the grid has a line).
        let (middle, beside) = (CGVector(dx: 0.512, dy: 0.508), CGVector(dx: 0.30, dy: 0.27))
        let cloth = color(at: beside)
        XCTAssertLessThan(abs(cloth.b - cloth.r), 16, "\(cloth)")
        let pale = color(at: middle)
        XCTAssertGreaterThan(pale.b, pale.r + 30, "the picture isn't on the cloth: \(pale)")
        XCTAssertGreaterThan(pale.r, 100, "it's as strong as it is, not pale: \(pale)")
        shoot("reference-laid")

        // Drawn over, it's under what's sewn; and what's sewn is listed
        // over it, numbered as if it weren't there.
        draw(from: CGVector(dx: 0.18, dy: 0.50), to: CGVector(dx: 0.52, dy: 0.50))
        XCTAssertTrue(layer("Run 1").waitForExistence(timeout: 5))
        XCTAssertTrue(layer("Run 1").label.hasPrefix("1,"), layer("Run 1").label)
        XCTAssertLessThan(layer("Run 1").frame.maxY, row.frame.minY + 1, "the picture isn't under the layers sewn")
        let sewn = stitchCount
        XCTAssertGreaterThan(sewn, 10)
        shoot("reference-drawn-over")
        // It's not in the sequence: there's the line, and no more.
        app.buttons["Sequence"].tap()
        let summary = app.descendants(matching: .any)["sequence-summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        XCTAssertTrue(summary.label.contains("1 color") && summary.label.contains("\(sewn) stitches"), summary.label)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "sequence-1").firstMatch.exists)
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "sequence-2").firstMatch.exists)
        app.buttons["Sequence"].tap()
        XCTAssertTrue(summary.waitForNonExistence(timeout: 5))
        usleep(500_000)
        // Held and dragged, it stays under them: it isn't sewn anywhere
        // in the order.
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5)).press(
            forDuration: 0.8, thenDragTo: layer("Run 1").coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.1)),
            withVelocity: .slow, thenHoldForDuration: 0.4
        )
        usleep(500_000)
        XCTAssertLessThan(layer("Run 1").frame.maxY, row.frame.minY + 1)
        XCTAssertTrue(layer("Run 1").label.hasPrefix("1,"), layer("Run 1").label)
        app.buttons["Undo"].tap()
        XCTAssertTrue(layer("Run 1").waitForNonExistence(timeout: 5))
        XCTAssertTrue(row.exists, "taking the line back took the picture too")

        // A button in its row sets how strongly it shows: a slider, and
        // the picture on the cloth changes with it.
        let opacity = app.buttons["reference-opacity-1"]
        XCTAssertTrue(opacity.exists, "no button for how strongly it shows")
        XCTAssertEqual(opacity.frame.midY, row.frame.midY, accuracy: 2)
        opacity.tap()
        let slider = app.sliders["reference-opacity-slider"]
        XCTAssertTrue(slider.waitForExistence(timeout: 5), "the button shows no slider")
        shoot("reference-opacity")
        slider.adjust(toNormalizedSliderPosition: 1)
        // (As near the end as the slider is let go: not to the percent.)
        let most = strength()
        XCTAssertGreaterThan(most, 75)
        let strong = color(at: middle)
        XCTAssertLessThan(strong.r, pale.r - 40, "stronger, it's no darker on the cloth: \(strong), from \(pale)")
        shoot("reference-strong")
        // However far it's dragged, one change to undo.
        tap(beside)
        XCTAssertTrue(slider.waitForNonExistence(timeout: 5))
        app.buttons["Undo"].tap()
        XCTAssertEqual(strength(), 50)
        app.buttons["Redo"].tap()
        XCTAssertEqual(strength(), most)
        // To nothing, it doesn't show at all.
        opacity.tap()
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        slider.adjust(toNormalizedSliderPosition: 0)
        // (As near nothing as the slider is let go: not to the percent.)
        XCTAssertLessThan(strength(), 20)
        let gone = color(at: middle)
        XCTAssertGreaterThan(gone.r, pale.r + 30, "\(gone)")
        tap(beside)
        XCTAssertTrue(slider.waitForNonExistence(timeout: 5))
        app.buttons["Undo"].tap()
        XCTAssertEqual(strength(), most)

        // Its eye takes it off the cloth, and puts it back: a change each.
        let hide = app.buttons["Hide Reference 1"]
        XCTAssertTrue(hide.exists, "the picture has no eye")
        XCTAssertLessThan(hide.frame.maxX, opacity.frame.minX + 1)
        hide.tap()
        XCTAssertTrue(app.buttons["Show Reference 1"].waitForExistence(timeout: 5))
        let hidden = color(at: middle)
        XCTAssertLessThan(abs(hidden.b - hidden.r), 16, "hidden, it's still on the cloth: \(hidden)")
        shoot("reference-hidden")
        app.buttons["Undo"].tap()
        XCTAssertTrue(hide.waitForExistence(timeout: 5))
        XCTAssertLessThan(color(at: middle).r, pale.r - 40)

        // Swiped to the side it's deleted, as a layer is; Undo brings it
        // back.
        row.swipeLeft(velocity: .slow)
        let delete = app.buttons["Delete"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5), "swiping the picture offers nothing")
        XCTAssertFalse(app.buttons["Copy"].exists)
        delete.tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 5), "the picture is still listed")
        XCTAssertTrue(app.staticTexts["Nothing drawn yet."].waitForExistence(timeout: 5))
        let bare = color(at: middle)
        XCTAssertLessThan(abs(bare.b - bare.r), 16, "\(bare)")
        app.buttons["Undo"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertEqual(strength(), most)

        // Kept with the design: the app closed and opened again, it's
        // there as it was, under a line drawn over it.
        draw(from: CGVector(dx: 0.18, dy: 0.40), to: CGVector(dx: 0.52, dy: 0.40))
        XCTAssertTrue(layer("Run 1").waitForExistence(timeout: 5))
        let drawn = stitchCount
        sleep(3)
        app.terminate()
        app.launchArguments.removeAll { $0 == "-pickReference" || $0 == "-freshDesigns" }
        app.launch()
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Untitled'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), "the design is gone, the app closed and opened")
        card.tap()
        XCTAssertTrue(app.buttons["Select"].waitForExistence(timeout: 5), "the design kept didn't open")
        XCTAssertEqual(stitchCount, drawn)
        app.buttons["Layers"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5), "the picture wasn't kept with the design")
        XCTAssertTrue(row.label.contains("Reference 1"), row.label)
        XCTAssertEqual(strength(), most)
        XCTAssertTrue(layer("Run 1").exists)
        let kept = color(at: middle)
        XCTAssertGreaterThan(kept.b, kept.r + 30, "kept, the picture isn't on the cloth: \(kept)")
        shoot("reference-kept")
    }

    func testTheAppsMarkOnTheStartScreenSaysWhatThereIsToKnowOfIt() {
        // The mark and the name, at the left of the bar at the top.
        let mark = app.buttons["about-app"]
        XCTAssertTrue(mark.waitForExistence(timeout: 5), "the app's mark isn't to be tapped")
        XCTAssertEqual(mark.label, "About Broidy")
        XCTAssertLessThan(mark.frame.maxX, app.buttons["Settings"].frame.minX)
        mark.tap()
        let about = app.navigationBars["About Broidy"]
        XCTAssertTrue(about.waitForExistence(timeout: 5), "tapped, it opens nothing")
        func row(_ identifier: String) -> String {
            let found = app.descendants(matching: .any)[identifier]
            XCTAssertTrue(found.exists, "no \(identifier)")
            return found.label
        }
        // Which version this is: of the app, of the engine it sews with,
        // and of the system it's on.
        XCTAssertNotNil(row("about-version").range(of: #"Version.*\d+\.\d+.*\(\d+\)"#, options: .regularExpression), row("about-version"))
        XCTAssertNotNil(row("about-engine").range(of: #"Engine.*Broidy \d+\.\d+\.\d+ \([0-9a-f]{7}\+?\)"#, options: .regularExpression), row("about-engine"))
        XCTAssertNotNil(row("about-system").range(of: #"System.*\d+"#, options: .regularExpression), row("about-system"))
        XCTAssertTrue(app.staticTexts["Draw embroidery on an iPad."].exists)
        // Where there's help: the app's home.
        XCTAssertTrue(row("about-app-github").contains("Broidy on GitHub"), row("about-app-github"))
        // And its thanks, with the way to whom they're for.
        XCTAssertTrue(row("about-thanks").hasPrefix("With thanks to ZigZag"), row("about-thanks"))
        XCTAssertTrue(row("about-zigzag-github").contains("ZigZag on GitHub"), row("about-zigzag-github"))
        shoot("about")
        app.buttons["Done"].tap()
        XCTAssertTrue(about.waitForNonExistence(timeout: 5))
        XCTAssertTrue(mark.exists)
    }

    func testThePlugOnTheStartScreenIsTheServerAnAgentDrawsThrough() {
        // A design with something in it, and its stitches counted.
        app.terminate()
        app.launchArguments += ["-demo", "-mcpCode", "uitestcode123456"]
        app.launch()
        XCTAssertTrue(app.buttons["Designs"].waitForExistence(timeout: 5), "the editor didn't open")
        let drawn = stitchCount
        app.buttons["Designs"].tap()

        // The plug, beside the settings and as plain: it says the server
        // is off.
        let plug = app.buttons["mcp-server"]
        XCTAssertTrue(plug.waitForExistence(timeout: 5), "no plug on the start screen")
        XCTAssertEqual(plug.label, "MCP Server")
        XCTAssertEqual(plug.value as? String, "Stopped")
        XCTAssertFalse(plug.isSelected)
        XCTAssertEqual(plug.frame.size.width, app.buttons["Settings"].frame.size.width, accuracy: 1)
        XCTAssertLessThanOrEqual(plug.frame.maxX, app.buttons["Settings"].frame.minX + 1)
        XCTAssertEqual(plug.frame.midY, app.buttons["Settings"].frame.midY, accuracy: 1)
        shoot("home-plug")
        plug.tap()
        let sheet = app.navigationBars["MCP Server"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 5), "tapped, it opens nothing")
        let state = app.staticTexts["mcp-state"]
        XCTAssertEqual(state.label, "Stopped")
        let address = app.staticTexts["mcp-address"]
        XCTAssertFalse(address.exists, "an address, with the server off")
        // The tools an agent is offered are there to read, on or off.
        let tools = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Tools ('")).firstMatch
        XCTAssertTrue(tools.exists, "nothing says how many tools there are")
        shoot("mcp-off")

        // On: where it's reached, and how to have an agent connect.
        app.switches["mcp-on"].switches.firstMatch.tap()
        XCTAssertTrue(address.waitForExistence(timeout: 5), "on, and no address")
        XCTAssertNotNil(
            address.label.range(of: #"^http://\d+\.\d+\.\d+\.\d+:7265/mcp/uitestcode123456$"#, options: .regularExpression),
            address.label
        )
        XCTAssertTrue(state.waitForLabel("Running"), state.label)
        XCTAssertEqual(app.staticTexts["mcp-claude-code"].label, "claude mcp add --transport http broidy \(address.label)")
        XCTAssertTrue(app.staticTexts["mcp-entry"].label.contains("\"url\": \"\(address.label)\""))
        XCTAssertTrue(app.buttons["mcp-address-copy"].exists)
        XCTAssertTrue(reach(app.staticTexts["No agent has connected since Broidy opened."]).exists)
        XCTAssertTrue(reach(app.staticTexts["No tool calls yet."]).exists)
        shoot("mcp-on")

        // An agent, as one on this network: it's answered at that address
        // and nowhere else.
        func call(_ tool: String, _ arguments: [String: Any]) -> [String: Any] {
            let message: [String: Any] = [
                "jsonrpc": "2.0", "id": 2, "method": "tools/call", "params": ["name": tool, "arguments": arguments],
            ]
            let answer = ask(message)
            XCTAssertEqual(answer.status, 200)
            let result = answer.said["result"] as? [String: Any] ?? [:]
            let blocks = result["content"] as? [[String: Any]] ?? []
            let text = blocks.first { $0["type"] as? String == "text" }?["text"] as? String ?? ""
            XCTAssertEqual(result["isError"] as? Bool, false, "\(tool): \(text)")
            return (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] ?? [:]
        }
        let greeted = ask(hello)
        XCTAssertEqual(greeted.status, 200)
        let server = (greeted.said["result"] as? [String: Any])?["serverInfo"] as? [String: Any]
        XCTAssertEqual(server?["name"] as? String, "broidy")
        let elsewhere = ask(hello, at: "someothercode1234")
        XCTAssertEqual(elsewhere.status, 404)

        // It's told of the design there is, and draws in it.
        let designs = call("list_designs", [:])["designs"] as? [[String: Any]] ?? []
        XCTAssertEqual(designs.count, 1)
        XCTAssertEqual(designs.first?["name"] as? String, "Demo")
        XCTAssertEqual(designs.first?["objects"] as? Int, 3)
        let added = call("add_shape", [
            "design": "Demo", "shape": ["kind": "circle", "radius": 8, "center": [0, 0]],
            "stitch": ["kind": "fill"], "thread": "#c8102e", "name": "dot",
        ])
        let objects = added["objects"] as? [[String: Any]] ?? []
        XCTAssertEqual(objects.first?["kind"] as? String, "fill")
        let seen = call("get_design", ["design": "Demo"])
        XCTAssertEqual((seen["objects"] as? [[String: Any]])?.count, 4)

        // Who called, and what they did, is there to see.
        let client = app.descendants(matching: .any)["mcp-client"]
        XCTAssertTrue(reach(client).label.contains("ui-test 1"), client.label)
        let calls = app.descendants(matching: .any).matching(identifier: "mcp-call")
        XCTAssertTrue(reach(calls.firstMatch).exists)
        XCTAssertEqual(calls.count, 3)
        XCTAssertTrue(calls.element(boundBy: 0).label.contains("get_design"), calls.element(boundBy: 0).label)
        XCTAssertTrue(calls.element(boundBy: 1).label.contains("add_shape"))
        XCTAssertTrue(calls.element(boundBy: 1).label.contains("Demo"))
        let counts = app.staticTexts["mcp-counts"]
        XCTAssertTrue(counts.label.contains("3 calls"), counts.label)
        XCTAssertTrue(counts.label.contains("4 requests"), counts.label)
        shoot("mcp-activity")
        reach(tools).tap()
        XCTAssertTrue(reach(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'list_designs'")).firstMatch).exists)
        shoot("mcp-tools")
        app.buttons["Done"].tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        XCTAssertEqual(plug.value as? String, "Running", "the plug doesn't say the server is running")
        XCTAssertFalse(plug.isSelected, "the plug is lit: the buttons beside it never are")

        // What the agent drew is in the design: one change, to undo.
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Demo'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        card.tap()
        XCTAssertTrue(app.buttons["Layers"].waitForExistence(timeout: 5), "the editor didn't open")
        XCTAssertGreaterThan(stitchCount, drawn + 100)
        app.buttons["Layers"].tap()
        XCTAssertTrue(layer("dot").waitForExistence(timeout: 5), "no dot among the objects")
        app.buttons["Layers"].tap()
        shoot("mcp-drawn")
        // And with the design in front, what it does next shows at once.
        _ = call("remove_objects", ["design": "Demo", "ids": [(objects.first?["id"] as? Int) ?? 0]])
        XCTAssertEqual(stitchCount, drawn)
        app.buttons["Undo"].tap()
        XCTAssertGreaterThan(stitchCount, drawn + 100)
        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount, drawn)

        // Another code, when the address got to someone it shouldn't
        // have: asked first, and nothing changes for a no.
        app.buttons["Designs"].tap()
        plug.tap()
        XCTAssertTrue(address.waitForExistence(timeout: 5))
        let was = address.label
        app.buttons["mcp-new-code"].tap()
        XCTAssertTrue(app.alerts["Change the address's code?"].waitForExistence(timeout: 5), "it isn't asked first")
        app.alerts.buttons["No"].tap()
        XCTAssertEqual(address.label, was)
        app.buttons["mcp-new-code"].tap()
        app.alerts.buttons["Yes"].tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForNonExistence(timeout: 5))
        let code = address.label.components(separatedBy: "/mcp/").last ?? ""
        XCTAssertNotNil(code.range(of: #"^[a-z0-9]{16}$"#, options: .regularExpression), address.label)
        XCTAssertNotEqual(code, "uitestcode123456")
        XCTAssertTrue(address.label.hasPrefix(was.replacingOccurrences(of: "uitestcode123456", with: "")), address.label)
        XCTAssertEqual(app.staticTexts["mcp-claude-code"].label, "claude mcp add --transport http broidy \(address.label)")
        shoot("mcp-new-code")
        // The address there was reaches nothing; the new one, the server.
        XCTAssertEqual(ask(hello).status, 404, "answered at the address there was")
        XCTAssertEqual(ask(hello, at: code).status, 200)

        // Off again: nobody is answered.
        app.switches["mcp-on"].switches.firstMatch.tap()
        XCTAssertTrue(state.waitForLabel("Stopped"), state.label)
        XCTAssertFalse(address.exists)
        app.buttons["Done"].tap()
        XCTAssertFalse(plug.isSelected)
        XCTAssertEqual(ask(hello, at: code).status, 0, "answered, with the server off")
    }

    /// What an agent says first: who it is.
    private var hello: [String: Any] {
        [
            "jsonrpc": "2.0", "id": 1, "method": "initialize",
            "params": [
                "protocolVersion": "2025-06-18", "capabilities": [String: Any](),
                "clientInfo": ["name": "ui-test", "version": "1"],
            ],
        ]
    }

    /// An agent's message to the app's server, as from this network, and
    /// what it's answered. (Asked and waited for: the test goes on when
    /// it's answered. Status 0: nobody answered.)
    private func ask(_ message: [String: Any], at code: String = "uitestcode123456") -> (status: Int, said: [String: Any]) {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:7265/mcp/\(code)")!)
        request.httpMethod = "POST"
        request.httpBody = try? JSONSerialization.data(withJSONObject: message)
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("ui-test/1", forHTTPHeaderField: "User-Agent")
        let answered = Answered()
        let done = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: request) { data, response, _ in
            answered.status = (response as? HTTPURLResponse)?.statusCode ?? 0
            answered.body = data ?? Data()
            done.signal()
        }.resume()
        done.wait()
        let said = (try? JSONSerialization.jsonObject(with: answered.body)) as? [String: Any] ?? [:]
        return (answered.status, said)
    }

    func testTheSparkleOnTheStartScreenSaysHowEachAgentConnects() {
        app.terminate()
        app.launchArguments += ["-mcpCode", "uitestcode123456"]
        app.launch()

        // The sparkle, on the start screen: beside the plug, to its left,
        // and a button as plain as it and the settings' are.
        let sparkle = app.buttons["agent-connect"]
        let plug = app.buttons["mcp-server"]
        XCTAssertTrue(sparkle.waitForExistence(timeout: 5), "no button for the agents")
        XCTAssertEqual(sparkle.label, "AI Agents")
        XCTAssertFalse(sparkle.isSelected)
        XCTAssertEqual(sparkle.frame.midY, plug.frame.midY, accuracy: 1)
        XCTAssertEqual(sparkle.frame.size.width, plug.frame.size.width, accuracy: 1)
        XCTAssertLessThanOrEqual(sparkle.frame.maxX, plug.frame.minX + 1)
        XCTAssertGreaterThan(sparkle.frame.maxX, plug.frame.minX - 30, "the sparkle isn't beside the plug")
        XCTAssertEqual(plug.value as? String, "Stopped")
        shoot("agent-button")
        // It opens a wide popup: with the server off, how to turn it on.
        sparkle.tap()
        let title = app.staticTexts["agent-connect-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5), "tapped, it opens nothing")
        XCTAssertEqual(title.label, "Connect an AI Agent")
        let state = app.staticTexts["agent-connect-state"]
        XCTAssertEqual(state.label, "Stopped")
        let agents = ["claude", "codex", "antigravity"].map { app.buttons["agent-\($0)"] }
        XCTAssertFalse(agents[0].exists, "an agent to connect, with the server off")
        shoot("agent-connect-off")

        // On: the three agents, each with what connects it.
        let toggle = app.switches["agent-connect-on"]
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        XCTAssertTrue(state.waitForLabel("Running"), state.label)
        XCTAssertTrue(agents[0].waitForExistence(timeout: 5), "on, and no agent to connect")
        XCTAssertTrue(agents[1].exists && agents[2].exists)
        XCTAssertLessThan(agents[0].frame.midY, agents[1].frame.midY)
        XCTAssertLessThan(agents[1].frame.midY, agents[2].frame.midY)
        for name in ["Claude Code", "Codex", "Antigravity"] {
            XCTAssertTrue(app.staticTexts[name].exists, "no \(name)")
        }
        XCTAssertGreaterThan(agents[0].frame.maxX - title.frame.minX, 480, "the popup isn't wide")
        // Claude Code and Codex: a command to run.
        agents[0].tap()
        let claude = app.staticTexts["agent-claude-step"]
        XCTAssertTrue(claude.waitForExistence(timeout: 5), "nothing says how Claude Code connects")
        let command = "claude mcp add --transport http broidy "
        XCTAssertTrue(claude.label.hasPrefix(command), claude.label)
        let address = String(claude.label.dropFirst(command.count))
        XCTAssertNotNil(
            address.range(of: #"^http://\d+\.\d+\.\d+\.\d+:7265/mcp/uitestcode123456$"#, options: .regularExpression), address
        )
        XCTAssertEqual(agents[0].label, "Hide")
        XCTAssertTrue(app.buttons["agent-claude-copy"].exists)
        shoot("agent-connect-claude")
        // (One at a time.)
        agents[1].tap()
        let codex = app.staticTexts["agent-codex-step"]
        XCTAssertTrue(codex.waitForExistence(timeout: 5))
        XCTAssertEqual(codex.label, "codex mcp add broidy --url \(address)")
        XCTAssertTrue(claude.waitForNonExistence(timeout: 5))
        // Antigravity: an entry in a file of its settings.
        agents[2].tap()
        let antigravity = app.staticTexts["agent-antigravity-step"]
        XCTAssertTrue(antigravity.waitForExistence(timeout: 5))
        XCTAssertTrue(antigravity.label.contains("\"serverUrl\": \"\(address)\""), antigravity.label)
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS '~/.gemini/config/mcp_config.json'")).firstMatch.exists,
            "nothing says which file"
        )
        shoot("agent-connect-antigravity")
        agents[2].tap()
        XCTAssertTrue(antigravity.waitForNonExistence(timeout: 5))

        // An agent that calls at that address is said to have connected.
        let clients = app.staticTexts["agent-connect-clients"]
        XCTAssertEqual(clients.label, "No agent has connected since Broidy opened.")
        XCTAssertEqual(ask(hello).status, 200)
        XCTAssertTrue(clients.waitForLabel("Connected: ui-test 1"), clients.label)
        shoot("agent-connect-connected")

        // Put away, the plug beside it says the server runs (neither is
        // lit); and off again, that it doesn't.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()
        XCTAssertTrue(title.waitForNonExistence(timeout: 5), "tapped beside it, the popup stays")
        XCTAssertEqual(plug.value as? String, "Running")
        XCTAssertFalse(sparkle.isSelected)
        XCTAssertFalse(plug.isSelected)
        shoot("agent-button-running")
        sparkle.tap()
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        XCTAssertTrue(state.waitForLabel("Stopped"), state.label)
        XCTAssertFalse(agents[0].exists)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()
        XCTAssertTrue(title.waitForNonExistence(timeout: 5))
        XCTAssertEqual(plug.value as? String, "Stopped")
        XCTAssertEqual(ask(hello).status, 0, "answered, with the server off")

        // In a design, there's no sparkle: the corner over the zoom bar's
        // arrow is for how the cloth is looked at.
        startDesign()
        XCTAssertTrue(app.buttons["look-toggle"].waitForExistence(timeout: 5))
        XCTAssertFalse(sparkle.exists, "the sparkle is still in the editor")
    }

    func testTheEyeOverTheZoomBarsArrowSetsHowTheClothIsLookedAt() {
        app.terminate()
        app.launchArguments.append("-demo")
        app.launch()
        XCTAssertTrue(app.buttons["Designs"].waitForExistence(timeout: 5), "the editor didn't open")

        // The eye, in the corner on the left: just over the zoom bar's
        // arrow, and as large. The tools down the side are clear of it.
        let eye = app.buttons["look-toggle"]
        let arrow = app.buttons["zoom-toggle"]
        XCTAssertTrue(eye.waitForExistence(timeout: 5), "no button for how the cloth is looked at")
        XCTAssertEqual(eye.label, "Show view options")
        XCTAssertEqual(eye.frame.midX, arrow.frame.midX, accuracy: 1)
        XCTAssertEqual(eye.frame.width, arrow.frame.width, accuracy: 1)
        XCTAssertLessThan(eye.frame.maxY, arrow.frame.minY)
        XCTAssertGreaterThan(eye.frame.maxY, arrow.frame.minY - 40)
        let lowest = app.buttons["Scissors"].exists ? app.buttons["Scissors"] : app.buttons["Eraser"]
        if lowest.exists {
            XCTAssertLessThan(lowest.frame.maxY, eye.frame.minY, "the tools are over the eye")
        }
        let grid = app.buttons["look-grid"]
        XCTAssertFalse(grid.exists, "shut, and its buttons are out")
        shoot("look-shut")

        // It brings its bar out to the right, as the arrow under it does
        // its own: the grid, the needle points, the jumps, thread as
        // thread; then what the design is previewed on, a color and a
        // fabric. The eye stays at the left where it was (and goes up
        // over the bar at the bottom, with no room left beside that).
        let corner = eye.frame
        eye.tap()
        XCTAssertTrue(grid.waitForExistence(timeout: 5), "tapped, it brings nothing out")
        XCTAssertEqual(eye.label, "Hide view options")
        XCTAssertEqual(eye.frame.midX, corner.midX, accuracy: 1)
        XCTAssertLessThanOrEqual(eye.frame.midY, corner.midY + 1)
        let (needles, jumps, realistic) = (app.buttons["look-needle-points"], app.buttons["look-jumps"], app.buttons["look-realistic"])
        let on = app.staticTexts["Preview on"]
        let color = app.descendants(matching: .any)["look-fabric-color"].firstMatch
        let fabric = app.buttons["look-fabric"]
        XCTAssertEqual([grid.label, needles.label, jumps.label, realistic.label], ["Grid", "Needle points", "Jump stitches", "Realistic thread"])
        XCTAssertTrue(on.exists, "nothing says what the color and the fabric are of")
        XCTAssertTrue(color.exists, "no color for the cloth")
        XCTAssertEqual(fabric.label, "Preview fabric")
        var last = eye.frame.maxX
        for (name, next) in [("grid", grid), ("needle points", needles), ("jumps", jumps), ("thread", realistic), ("preview on", on), ("color", color), ("fabric", fabric)] {
            XCTAssertGreaterThanOrEqual(next.frame.minX, last - 1, "\(name) isn't to the right of what's before it")
            XCTAssertEqual(next.frame.midY, eye.frame.midY, accuracy: 3, "\(name) isn't in the bar")
            last = next.frame.maxX
        }
        XCTAssertLessThan(fabric.frame.maxX, app.windows.firstMatch.frame.maxX - 10, "the bar runs off the screen")
        // (And clear of the bar at the bottom, which makes way for it.)
        let preset = app.buttons["Satin 2 mm"]
        XCTAssertTrue(preset.waitForExistence(timeout: 5), "no bar at the bottom")
        XCTAssertFalse(
            preset.frame.insetBy(dx: -8, dy: -8).intersects(eye.frame.union(fabric.frame)), "the bar at the bottom is under the eye's"
        )
        // As a design is to begin with: a grid, no dots, no jumps, thread
        // as a line, and a cloth with no weave.
        XCTAssertEqual([grid.isSelected, needles.isSelected, jumps.isSelected, realistic.isSelected], [true, false, false, false])
        XCTAssertEqual(fabric.value as? String, "No Fabric")
        shoot("look-open")

        // Each of the four is on or off at a tap, and none changes what's
        // sewn.
        let sewn = stitchCount
        grid.tap()
        XCTAssertFalse(grid.isSelected)
        shoot("look-no-grid")
        grid.tap()
        XCTAssertTrue(grid.isSelected)
        needles.tap()
        jumps.tap()
        XCTAssertTrue(needles.isSelected && jumps.isSelected)
        // (Seen from closer: the zoom bar's own buttons.)
        arrow.tap()
        XCTAssertTrue(app.buttons["Zoom in"].waitForExistence(timeout: 5))
        for _ in 0..<3 {
            app.buttons["Zoom in"].tap()
        }
        shoot("look-needles-jumps")
        needles.tap()
        jumps.tap()
        shoot("look-thread-as-a-line")
        // Realistic: thread as yarn, each stitch round and lit.
        realistic.tap()
        XCTAssertTrue(realistic.isSelected)
        shoot("look-realistic-thread")
        app.buttons["Zoom in"].tap()
        app.buttons["Zoom in"].tap()
        shoot("look-realistic-thread-closer")
        app.buttons["Fit hoop to screen"].tap()
        shoot("look-realistic-thread-whole")
        for _ in 0..<3 {
            app.buttons["Zoom in"].tap()
        }
        realistic.tap()
        XCTAssertEqual([grid.isSelected, needles.isSelected, jumps.isSelected, realistic.isSelected], [true, false, false, false])
        XCTAssertEqual(stitchCount, sewn)

        // The fabric opens the ones there are: none, and seventeen, each
        // a picture with its name. None is the one it's on.
        fabric.tap()
        let title = app.staticTexts["fabric-picker-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5), "tapped, the fabric opens nothing")
        XCTAssertEqual(title.label, "Preview fabric")
        let none = app.buttons["fabric-none"]
        let kinds = [
            "jersey": "T-shirt", "pique": "Polo", "mesh": "Mesh", "fleece": "Sweatshirt", "sweater": "Sweater", "rib": "Beanie",
            "denim": "Denim", "corduroy": "Corduroy", "twill": "Twill", "canvas": "Canvas", "linen": "Linen", "wool": "Wool",
            "felt": "Felt", "ripstop": "Nylon", "satin": "Satin", "leather": "Leather", "terry": "Towel",
        ]
        XCTAssertEqual(none.label, "No Fabric")
        XCTAssertTrue(none.isSelected)
        for (key, name) in kinds {
            let tile = app.buttons["fabric-\(key)"]
            XCTAssertTrue(tile.exists, "no \(name)")
            XCTAssertEqual(tile.label, name)
            XCTAssertFalse(tile.isSelected)
        }
        // (Four to a row, none first.)
        XCTAssertEqual(none.frame.midY, app.buttons["fabric-mesh"].frame.midY, accuracy: 1)
        XCTAssertLessThan(none.frame.midY, app.buttons["fabric-fleece"].frame.midY - 20)
        XCTAssertLessThan(none.frame.midX, app.buttons["fabric-jersey"].frame.midX)
        shoot("look-fabrics")

        // One chosen is the one the cloth is shown as, there and then;
        // and nothing sewn is sewn any other way.
        let denim = app.buttons["fabric-denim"]
        denim.tap()
        XCTAssertTrue(denim.isSelected)
        XCTAssertFalse(none.isSelected)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.2)).tap()
        XCTAssertTrue(title.waitForNonExistence(timeout: 5), "tapped beside it, the fabrics stay")
        XCTAssertEqual(fabric.value as? String, "Denim")
        XCTAssertEqual(stitchCount, sewn)
        shoot("look-denim-close")
        app.buttons["Fit hoop to screen"].tap()
        shoot("look-denim")
        realistic.tap()
        shoot("look-denim-realistic")
        realistic.tap()
        // And none again takes it off.
        fabric.tap()
        XCTAssertTrue(none.waitForExistence(timeout: 5))
        XCTAssertTrue(denim.isSelected)
        none.tap()
        XCTAssertTrue(none.isSelected)
        denim.tap()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.2)).tap()
        XCTAssertTrue(title.waitForNonExistence(timeout: 5))
        XCTAssertEqual(fabric.value as? String, "Denim")

        // It's the design's: still its fabric the next time the app is
        // opened.
        app.buttons["Designs"].tap()
        XCTAssertTrue(app.buttons["mcp-server"].waitForExistence(timeout: 5))
        sleep(3)
        app.terminate()
        app.launchArguments.removeAll { $0 == "-demo" || $0 == "-freshDesigns" }
        app.launch()
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Demo'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), "the design isn't there")
        card.tap()
        XCTAssertTrue(eye.waitForExistence(timeout: 5), "the design didn't open")
        eye.tap()
        XCTAssertTrue(fabric.waitForExistence(timeout: 5))
        XCTAssertEqual(fabric.value as? String, "Denim")

        // The picture exported has the fabric behind the stitches: the
        // export says so, and writes it.
        app.buttons["Export"].tap()
        XCTAssertTrue(app.navigationBars["Export"].waitForExistence(timeout: 5), "the export didn't open")
        let picture = app.buttons["export-png"]
        XCTAssertTrue(picture.label.contains("Preview on its fabric"), picture.label)
        picture.tap()
        let files = app.buttons["export-files"]
        XCTAssertEqual(files.label, "Export 2 files")
        files.tap()
        XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 10), "nothing to share the files by")
    }

    func testADesignIsStillThereTheNextTimeTheAppIsOpened() {
        // A round fill in the middle of the hoop, sewn as a sashiko of
        // tortoise shells.
        app.terminate()
        app.launchArguments.append("-demoFill")
        app.launch()
        XCTAssertTrue(app.buttons["Select"].waitForExistence(timeout: 5), "the editor didn't open")
        app.buttons["Select"].tap()
        tap(CGVector(dx: 0.5, dy: 0.5))
        XCTAssertEqual(picked, "Fill 1")
        app.buttons["Stitches"].tap()
        XCTAssertTrue(app.buttons["sashiko-button"].waitForExistence(timeout: 5))
        app.buttons["sashiko-button"].tap()
        XCTAssertTrue(app.navigationBars["Sashiko"].waitForExistence(timeout: 5))
        app.buttons["sashiko-kikko"].tap()
        app.buttons["sashiko-apply"].tap()
        XCTAssertTrue(app.navigationBars["Sashiko"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(picked, "Sashiko 1")
        app.buttons["Stitches"].tap()
        let sewn = stitchCount
        XCTAssertGreaterThan(sewn, 50)

        // Left alone a moment, it's kept. The app closed without a word
        // (as when the tablet wants its memory back), and opened again
        // as anyone would open it…
        sleep(3)
        app.terminate()
        app.launchArguments.removeAll { $0 == "-demoFill" || $0 == "-freshDesigns" }
        app.launch()
        // …it's there on the start screen, and opens as it was left.
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Demo'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), "the design is gone, the app closed and opened")
        XCTAssertTrue(card.label.contains("100 × 100 mm"), card.label)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '1 design ·'")).firstMatch.exists)
        shoot("kept-start")
        card.tap()
        XCTAssertTrue(app.buttons["Select"].waitForExistence(timeout: 5), "the design kept didn't open")
        XCTAssertEqual(stitchCount, sewn)
        // Still a sashiko, to set otherwise: not just the stitches it was.
        // (Picked among the layers: the middle of a tortoise shell is
        // bare, with nothing there to tap.)
        app.buttons["Layers"].tap()
        XCTAssertTrue(layer("Sashiko 1").waitForExistence(timeout: 5), "it isn't called what it was")
        layer("Sashiko 1").tap()
        XCTAssertEqual(picked, "Sashiko 1")
        app.buttons["Layers"].tap()
        app.buttons["Stitches"].tap()
        let pattern = app.buttons["sashiko-button"]
        XCTAssertTrue(pattern.waitForExistence(timeout: 5), "what was a sashiko is one no more")
        XCTAssertTrue(pattern.label.contains("Kikko"), pattern.label)
        app.buttons["Stitches"].tap()
        shoot("kept-design")

        // What's changed just as the app is put away is kept too, with
        // no moment to be left alone in: a satin drawn under the sashiko.
        app.buttons["Satin stitch"].tap()
        draw(from: CGVector(dx: 0.30, dy: 0.70), to: CGVector(dx: 0.65, dy: 0.72))
        XCUIDevice.shared.press(.home)
        app.terminate()
        app.launch()
        XCTAssertTrue(card.waitForExistence(timeout: 10), "the design is gone, put away and opened")
        card.tap()
        XCTAssertTrue(app.buttons["Select"].waitForExistence(timeout: 5))
        XCTAssertGreaterThan(stitchCount, sewn + 50, "the satin drawn last wasn't kept")

        // Deleted, it's gone for good.
        app.buttons["Designs"].tap()
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        // (Once the start screen has come to rest: held while it's still
        // settling, a design takes it as a tap.)
        sleep(2)
        card.press(forDuration: 1.2)
        XCTAssertTrue(app.buttons["Delete"].waitForExistence(timeout: 5), "held down, a design offers nothing")
        app.buttons["Delete"].tap()
        let asked = app.alerts.firstMatch
        XCTAssertTrue(asked.waitForExistence(timeout: 5))
        asked.buttons["Yes"].tap()
        XCTAssertTrue(card.waitForNonExistence(timeout: 5))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["new-design-center"].waitForExistence(timeout: 10), "a design deleted is back, the app opened again")
        XCTAssertFalse(card.exists)
    }

    func testATextAndAPhotoKeptAreATextAndAPhotoStill() {
        app.terminate()
        app.launchArguments.append("-pickPhoto")
        app.launch()
        startDesign()
        // A text, as the type tool first has it, in the middle of the hoop.
        app.buttons["Type"].tap()
        let field = app.descendants(matching: .any)["lettering-text"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "no lettering panel")
        app.buttons["Add to Design"].tap()
        let says = picked
        XCTAssertFalse(says.isEmpty, "no text was added")
        let lettered = stitchCount
        XCTAssertGreaterThan(lettered, 50)
        // And a photo, from the layers.
        app.buttons["Select"].tap()
        app.buttons["Layers"].tap()
        XCTAssertTrue(app.buttons["layers-add"].waitForExistence(timeout: 5))
        app.buttons["layers-add"].tap()
        let photoItem = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Photo…'")).firstMatch
        XCTAssertTrue(photoItem.waitForExistence(timeout: 5), "no photo to add")
        photoItem.tap()
        XCTAssertTrue(app.navigationBars["Photo"].waitForExistence(timeout: 5), "the photo isn't shown to be set")
        let said = app.descendants(matching: .any)["photo-stitches"]
        XCTAssertTrue(said.waitForExistence(timeout: 5))
        let done = expectation(
            for: NSPredicate { _, _ in (said.label.components(separatedBy: " stitches").first ?? "").contains(where: \.isNumber) },
            evaluatedWith: nil
        )
        wait(for: [done], timeout: 10)
        app.buttons["photo-place"].tap()
        XCTAssertTrue(app.navigationBars["Photo"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(layer("Photo 1").waitForExistence(timeout: 5), "no photo among the layers")
        app.buttons["Layers"].tap()
        let both = stitchCount
        XCTAssertGreaterThan(both, lettered + 500)

        // Kept, the app closed, and opened again: all of it is there.
        sleep(3)
        app.terminate()
        app.launchArguments.removeAll { $0 == "-pickPhoto" || $0 == "-freshDesigns" }
        app.launch()
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Untitled'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), "the design is gone, the app closed and opened")
        card.tap()
        XCTAssertTrue(app.buttons["Select"].waitForExistence(timeout: 5), "the design kept didn't open")
        XCTAssertEqual(stitchCount, both)
        shoot("kept-text-photo")

        // The photo is a photo still: set as one is, and sewn again from
        // its picture (for dark cloth, in the light of it: most of it).
        app.buttons["Select"].tap()
        app.buttons["Layers"].tap()
        XCTAssertTrue(layer("Photo 1").waitForExistence(timeout: 5), "the photo isn't called what it was")
        layer("Photo 1").tap()
        XCTAssertEqual(picked, "Photo 1")
        app.buttons["Layers"].tap()
        app.buttons["Stitches"].tap()
        XCTAssertTrue(app.sliders["Contrast"].waitForExistence(timeout: 5), "what was a photo isn't set as one")
        app.buttons["Dark"].tap()
        XCTAssertGreaterThan(stitchCount, both + 200, "a photo kept isn't sewn again from its picture")
        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount, both)
        app.buttons["Stitches"].tap()

        // And the text a text: the type tool has it in hand, to say
        // something else.
        app.buttons["Layers"].tap()
        XCTAssertTrue(layer(says).waitForExistence(timeout: 5), "the text isn't called what it says")
        layer(says).tap()
        XCTAssertEqual(picked, says)
        app.buttons["Layers"].tap()
        app.buttons["Type"].tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, says, "the type tool doesn't take what was a text for one")
    }

    func testADrawingIsOpenedAsADesignAndADesignHeldDownIsDeleted() {
        // On the start screen, beside the way to a new design: the way to
        // open a drawing from among the tablet's files.
        let (open, new) = (app.buttons["open-design"], app.buttons["new-design-bar"])
        XCTAssertTrue(open.waitForExistence(timeout: 5), "no way to open a drawing")
        XCTAssertEqual(open.label, "Open")
        XCTAssertLessThanOrEqual(open.frame.maxX, new.frame.minX)
        XCTAssertGreaterThan(open.frame.maxX, new.frame.minX - 24)
        XCTAssertEqual(open.frame.midY, new.frame.midY, accuracy: 2)
        // And beside the settings, the way to export a design: with none
        // yet, there's nothing to export.
        let (exportDesign, settings) = (app.buttons["export-design"], app.buttons["Settings"])
        XCTAssertTrue(exportDesign.exists, "no way to export a design from the start screen")
        XCTAssertEqual(exportDesign.label, "Export")
        XCTAssertGreaterThanOrEqual(exportDesign.frame.minX, settings.frame.maxX - 1)
        XCTAssertLessThan(exportDesign.frame.minX, settings.frame.maxX + 24)
        XCTAssertLessThanOrEqual(exportDesign.frame.maxX, open.frame.minX)
        XCTAssertFalse(exportDesign.isEnabled)

        // A drawing, opened as one chosen there would be: a filled box, a
        // thin line and a ring drawn a mm wide. (The tests can't choose a
        // file: the app is handed it as it starts.)
        let drawing = """
        <svg xmlns="http://www.w3.org/2000/svg" width="100mm" height="100mm" viewBox="0 0 100 100">
        <rect id="box" x="20" y="20" width="30" height="20" fill="#c8102e"/>
        <path id="stem" d="M10 70 L80 70" fill="none" stroke="#1d2f5f" stroke-width="0.5"/>
        <circle id="ring" cx="70" cy="30" r="8" fill="none" stroke="#2e8b57" stroke-width="1"/>
        </svg>
        """
        app.terminate()
        app.launchArguments += ["-openDesign", Data(drawing.utf8).base64EncodedString()]
        app.launch()
        // It's a design, open in the editor: called what the file is, on a
        // hoop it fits in, each thing drawn an object sewn as such things
        // are, in its own color.
        XCTAssertTrue(app.buttons["Select"].waitForExistence(timeout: 10), "the drawing didn't open")
        XCTAssertTrue(titled("Opened"))
        XCTAssertTrue(titled("100 × 100 mm"))
        XCTAssertGreaterThan(stitchCount, 300)
        app.buttons["Sequence"].tap()
        let summary = app.descendants(matching: .any)["sequence-summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        XCTAssertTrue(summary.label.contains("3 colors"), summary.label)
        // (Each thread known by its name, where its color is one of the
        // basic threads': the box's is the red.)
        let first = app.descendants(matching: .any)["sequence-block-1"]
        XCTAssertTrue(first.label.contains("Red"), first.label)
        shoot("opened-drawing")
        app.buttons["Sequence"].tap()
        app.buttons["Layers"].tap()
        for name in ["box", "stem", "ring"] {
            XCTAssertTrue(layer(name).waitForExistence(timeout: 5), "no \(name) in the design")
        }
        // (The box is a fill, to set as one.)
        app.buttons["Layers"].tap()
        app.buttons["Select"].tap()
        tap(CGVector(dx: 0.36, dy: 0.42))
        XCTAssertEqual(picked, "box")
        app.buttons["Stitches"].tap()
        XCTAssertTrue(app.buttons["Fill"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Fill"].isSelected)
        app.buttons["Stitches"].tap()

        // Back on the start screen, it's one of the designs. Held down, it
        // offers to be deleted, once that's said to be meant.
        app.buttons["Designs"].tap()
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Opened'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5), "the design opened isn't among the designs")
        // The only design there is, is the one the bar at the top exports:
        // the editor's own export, without opening it.
        XCTAssertTrue(exportDesign.isEnabled)
        exportDesign.tap()
        XCTAssertTrue(app.navigationBars["Export"].waitForExistence(timeout: 5), "the export didn't open from the bar")
        XCTAssertTrue(app.buttons["export-files"].isEnabled)
        app.buttons["Close"].tap()
        XCTAssertTrue(app.navigationBars["Export"].waitForNonExistence(timeout: 5))
        // With another, it asks which: the one last in hand first.
        new.tap()
        app.buttons["Create"].tap()
        XCTAssertTrue(app.buttons["Designs"].waitForExistence(timeout: 5))
        app.buttons["Designs"].tap()
        XCTAssertTrue(exportDesign.waitForExistence(timeout: 5))
        exportDesign.tap()
        let (latest, earlier) = (app.buttons["export-choice-1"], app.buttons["export-choice-2"])
        XCTAssertTrue(earlier.waitForExistence(timeout: 5), "with two designs, it doesn't ask which to export")
        XCTAssertTrue(app.staticTexts["Export which design?"].exists)
        XCTAssertTrue(latest.label.contains("Untitled"), latest.label)
        XCTAssertTrue(earlier.label.contains("Opened"), earlier.label)
        XCTAssertFalse(app.navigationBars["Export"].exists)
        shoot("export-choice")
        earlier.tap()
        XCTAssertTrue(app.navigationBars["Export"].waitForExistence(timeout: 5), "the design chosen isn't exported")
        // (The one with something drawn: there's something to export.)
        XCTAssertTrue(app.buttons["export-files"].isEnabled)
        app.buttons["Close"].tap()
        XCTAssertTrue(app.navigationBars["Export"].waitForNonExistence(timeout: 5))

        card.press(forDuration: 1.2)
        XCTAssertTrue(app.buttons["Delete"].waitForExistence(timeout: 5), "held down, a design offers nothing")
        // And to be exported, before that: the editor's own export, of
        // this design, without opening it.
        // (Not the one in the bar at the top, which is called the same.)
        let export = app.buttons.matching(NSPredicate(format: "label == 'Export' AND identifier != 'export-design'")).firstMatch
        XCTAssertTrue(export.exists, "held down, a design doesn't offer to be exported")
        XCTAssertLessThan(export.frame.midY, app.buttons["Delete"].frame.midY)
        shoot("design-held")
        export.tap()
        XCTAssertTrue(app.navigationBars["Export"].waitForExistence(timeout: 5), "the export didn't open")
        XCTAssertTrue(app.buttons["export-dst"].exists)
        XCTAssertTrue(app.buttons["export-files"].isEnabled)
        XCTAssertFalse(app.buttons["Select"].exists, "exporting a design from the start screen opens it")
        shoot("design-export")
        app.buttons["Close"].tap()
        XCTAssertTrue(app.navigationBars["Export"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(card.exists)
        card.press(forDuration: 1.2)
        XCTAssertTrue(app.buttons["Delete"].waitForExistence(timeout: 5))
        app.buttons["Delete"].tap()
        let asked = app.alerts.firstMatch
        XCTAssertTrue(asked.waitForExistence(timeout: 5))
        XCTAssertTrue(asked.label.contains("Opened") || asked.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Opened'")).firstMatch.exists)
        asked.buttons["No"].tap()
        XCTAssertTrue(asked.waitForNonExistence(timeout: 5))
        XCTAssertTrue(card.exists, "not meant, it's deleted all the same")
        card.press(forDuration: 1.2)
        XCTAssertTrue(app.buttons["Delete"].waitForExistence(timeout: 5))
        app.buttons["Delete"].tap()
        XCTAssertTrue(asked.waitForExistence(timeout: 5))
        asked.buttons["Yes"].tap()
        XCTAssertTrue(card.waitForNonExistence(timeout: 5), "deleted, it's still among the designs")
        // (The other design is there still, the one the bar exports now.)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Untitled'")).firstMatch.exists)
        XCTAssertTrue(exportDesign.isEnabled)
    }

    func testWhatTheThreadDoesAfterAnObjectIsSaidInTheSequence() {
        // A design of three strokes, each in a thread of its own; and a
        // fourth, in the thread of the third, some way from it.
        app.terminate()
        app.launchArguments.append("-demo")
        app.launch()
        XCTAssertTrue(app.buttons["Select"].waitForExistence(timeout: 5), "the editor didn't open")
        app.buttons["Running stitch"].tap()
        draw(from: CGVector(dx: 0.22, dy: 0.78), to: CGVector(dx: 0.50, dy: 0.80))
        let sewn = stitchCount
        app.buttons["Sequence"].tap()
        let panel = app.descendants(matching: .any)["sequence-panel"]
        XCTAssertTrue(panel.waitForExistence(timeout: 5))
        func block(_ number: String) -> XCUIElement {
            app.descendants(matching: .any)["sequence-block-\(number)"]
        }
        func after(_ number: Int) -> XCUIElement {
            app.buttons["after-\(number)"]
        }
        /// Says what the thread does after the object sewn `number`th.
        func say(_ way: String, after number: Int) {
            after(number).tap()
            XCTAssertTrue(app.buttons[way].waitForExistence(timeout: 5), "no \(way) to say")
            app.buttons[way].tap()
            XCTAssertTrue(app.buttons["Jump to Next"].waitForNonExistence(timeout: 5))
        }

        // Each object but the last has it to say, between its name and
        // the handle it's dragged by: cut, to begin with.
        for number in 1...3 {
            XCTAssertTrue(after(number).exists, "nothing to say of what follows object \(number)")
            XCTAssertEqual(after(number).value as? String, "Trim After")
            XCTAssertGreaterThan(after(number).frame.midX, panel.frame.midX)
        }
        XCTAssertFalse(after(4).exists, "nothing follows the last")
        XCTAssertFalse(block("4").exists)

        // Tapped, it offers the four: the one it is marked.
        after(3).tap()
        for way in ["Trim After", "Jump to Next", "Run to Next", "Stop"] {
            XCTAssertTrue(app.buttons[way].waitForExistence(timeout: 5), "no \(way) to say")
        }
        XCTAssertTrue(app.buttons["Trim After"].isSelected)
        XCTAssertFalse(app.buttons["Stop"].isSelected)
        shoot("sequence-after")
        // The machine stopped after the third: the fourth, in the same
        // thread, is a color block of its own, and says it's after a stop.
        app.buttons["Stop"].tap()
        XCTAssertTrue(block("4").waitForExistence(timeout: 5), "stopped, the thread sews on in the same block")
        XCTAssertTrue(block("4").label.contains("Stop"), block("4").label)
        XCTAssertEqual(after(3).value as? String, "Stop")
        XCTAssertEqual(stitchCount, sewn)
        // Sewn on to the fourth: one block again, and the stitches of the
        // way between them more.
        say("Run to Next", after: 3)
        XCTAssertTrue(block("4").waitForNonExistence(timeout: 5))
        XCTAssertEqual(after(3).value as? String, "Run to Next")
        let run = stitchCount
        XCTAssertGreaterThan(run, sewn + 3)
        shoot("sequence-run-to-next")
        // Carried there: no stitches for it.
        say("Jump to Next", after: 3)
        XCTAssertEqual(after(3).value as? String, "Jump to Next")
        XCTAssertEqual(stitchCount, sewn)
        // Each of them one change.
        app.buttons["Undo"].tap()
        XCTAssertEqual(after(3).value as? String, "Run to Next")
        XCTAssertEqual(stitchCount, run)
        app.buttons["Redo"].tap()
        XCTAssertEqual(after(3).value as? String, "Jump to Next")

        // In the player, the thread isn't cut where it's carried over:
        // no cut to show along the bar there, as there is where it is cut
        // (after the first and the second, each before another thread).
        app.buttons["view-player"].tap()
        XCTAssertTrue(app.buttons["player-play"].waitForExistence(timeout: 5))
        app.buttons["player-play"].tap()
        app.buttons["Trims"].tap()
        XCTAssertEqual(app.images.matching(identifier: "player-mark-trim").count, 2)
        app.buttons["Close player"].tap()
        say("Trim After", after: 3)
        app.buttons["view-player"].tap()
        XCTAssertTrue(app.buttons["player-play"].waitForExistence(timeout: 5))
        app.buttons["player-play"].tap()
        XCTAssertTrue(app.buttons["Trims"].isSelected)
        XCTAssertEqual(app.images.matching(identifier: "player-mark-trim").count, 3)
        // And a stop is shown where the machine stops, before another
        // thread too: in place of the cut there was after the first.
        app.buttons["Close player"].tap()
        say("Stop", after: 1)
        app.buttons["view-player"].tap()
        XCTAssertTrue(app.buttons["player-play"].waitForExistence(timeout: 5))
        app.buttons["player-play"].tap()
        XCTAssertEqual(app.images.matching(identifier: "player-mark-stop").count, 0, "stops shown, and not asked for")
        app.buttons["Stops"].tap()
        XCTAssertEqual(app.images.matching(identifier: "player-mark-stop").count, 1)
        XCTAssertEqual(app.images.matching(identifier: "player-mark-trim").count, 2)
        XCTAssertLessThan(
            app.images["player-mark-stop"].frame.midX, app.images.matching(identifier: "player-mark-trim").firstMatch.frame.midX
        )
        shoot("player-stop-before-another-thread")
    }

    func testAsManyRecentThreadsAsAreKeptFitAcrossTheChart() {
        startDesign()
        let color = app.buttons["Thread color"]
        // Eight threads chosen, one after another: as many as are kept.
        let chosen = ["Black", "Gray", "Red", "Orange", "Yellow", "Green", "Teal", "Blue"]
        for name in chosen {
            color.tap()
            XCTAssertTrue(app.buttons["thread-\(name)"].waitForExistence(timeout: 5), "no \(name) to choose")
            app.buttons["thread-\(name)"].tap()
            XCTAssertTrue(app.buttons["thread-\(name)"].waitForNonExistence(timeout: 5))
        }
        color.tap()
        let recents = (0..<8).map { app.buttons["recent-thread-\($0)"] }
        XCTAssertTrue(recents[7].waitForExistence(timeout: 5), "eight threads chosen aren't the eight recent")
        XCTAssertFalse(app.buttons["recent-thread-8"].exists)
        // In a row, the latest first, none over another; and all of them
        // across the chart under them, no wider than it: the threads of
        // the chart reach as far to the right as the box they're in lets
        // them, as they do to the left.
        XCTAssertEqual(recents[0].label, "Blue")
        for (one, next) in zip(recents, recents.dropFirst()) {
            XCTAssertLessThanOrEqual(one.frame.maxX, next.frame.minX + 1)
            XCTAssertEqual(one.frame.midY, next.frame.midY, accuracy: 1)
        }
        let chart = ["Black", "Gray", "White", "Red", "Orange", "Yellow", "Green", "Teal", "Blue", "Navy", "Purple", "Pink", "Brown"]
            .map { app.buttons["thread-\($0)"].frame }
        let (left, right) = (chart.map(\.minX).min() ?? 0, chart.map(\.maxX).max() ?? 0)
        XCTAssertGreaterThanOrEqual(recents[0].frame.minX, left - 6)
        XCTAssertLessThanOrEqual(recents[7].frame.maxX, right + 6, "the recent threads are wider than the chart")
        // (The box is as far from the chart on the right as on the left.)
        let box = app.staticTexts["Thread color"].frame.minX
        let title = app.staticTexts["Recent"].frame.minX
        XCTAssertEqual(box, title, accuracy: 1)
        XCTAssertEqual(left - title, 0, accuracy: 12)
        shoot("threads-eight-recent")
    }

    func testALayersCheckPicksItWithTheOthersChecked() {
        startDesign()
        app.buttons["Layers"].tap()
        draw(from: CGVector(dx: 0.18, dy: 0.40), to: CGVector(dx: 0.50, dy: 0.44))
        draw(from: CGVector(dx: 0.18, dy: 0.55), to: CGVector(dx: 0.50, dy: 0.59))
        draw(from: CGVector(dx: 0.18, dy: 0.70), to: CGVector(dx: 0.50, dy: 0.74))
        XCTAssertTrue(layer("Run 3").waitForExistence(timeout: 5))
        func check(_ number: Int) -> XCUIElement {
            app.buttons["layer-check-\(number)"]
        }
        // Every layer has a check, after its name and before its eye: off,
        // with nothing picked.
        for number in 1...3 {
            XCTAssertTrue(check(number).exists, "layer \(number) has no check")
            XCTAssertFalse(check(number).isSelected)
            XCTAssertEqual(check(number).label, "Select Run \(number)")
            XCTAssertLessThan(check(number).frame.maxX, app.buttons["Hide Run \(number)"].frame.minX + 1)
        }
        XCTAssertEqual(picked, "")
        shoot("layer-checks")

        // Checked, it's picked; another checked, both are; unchecked, it's
        // let go, and the other stays.
        check(1).tap()
        XCTAssertTrue(check(1).isSelected)
        XCTAssertEqual(check(1).label, "Deselect Run 1")
        XCTAssertEqual(picked, "Run 1")
        check(3).tap()
        XCTAssertTrue(check(1).isSelected)
        XCTAssertTrue(check(3).isSelected)
        XCTAssertFalse(check(2).isSelected)
        XCTAssertEqual(picked, "Run 1, Run 3")
        shoot("layer-checks-two")
        // (What's done to what's picked is done to both: both deleted, one
        // layer left.)
        app.buttons["Select"].tap()
        XCTAssertTrue(app.buttons["Delete"].waitForExistence(timeout: 5))
        check(1).tap()
        XCTAssertFalse(check(1).isSelected)
        XCTAssertEqual(picked, "Run 3")
        check(1).tap()
        XCTAssertEqual(picked, "Run 1, Run 3")
        // A tap on a layer's name picks it alone, as ever.
        layer("Run 2").tap()
        XCTAssertEqual(picked, "Run 2")
        XCTAssertTrue(check(2).isSelected)
        XCTAssertFalse(check(1).isSelected)
        XCTAssertFalse(check(3).isSelected)
        check(2).tap()
        XCTAssertEqual(picked, "")
        check(1).tap()
        check(3).tap()
        app.buttons["Delete"].tap()
        XCTAssertTrue(layer("Run 1").waitForNonExistence(timeout: 5))
        XCTAssertFalse(layer("Run 3").exists)
        XCTAssertTrue(layer("Run 2").exists)
    }

    func testALayerTappedTwiceIsGivenAnotherName() {
        startDesign()
        app.buttons["Layers"].tap()
        draw(from: CGVector(dx: 0.18, dy: 0.40), to: CGVector(dx: 0.50, dy: 0.44))
        draw(from: CGVector(dx: 0.18, dy: 0.55), to: CGVector(dx: 0.50, dy: 0.59))
        XCTAssertTrue(layer("Run 2").waitForExistence(timeout: 5))
        let field = app.textFields["layer-name"]
        XCTAssertFalse(field.exists)

        // Tapped twice, a layer has its name in a field beside it, to type
        // another: kept as the field is left.
        layer("Run 1").doubleTap()
        XCTAssertTrue(field.waitForExistence(timeout: 5), "tapped twice, a layer has no name to type")
        XCTAssertEqual(field.value as? String, "Run 1")
        shoot("layer-name")
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 5) + "Stem\n")
        XCTAssertTrue(field.waitForNonExistence(timeout: 5))
        XCTAssertTrue(layer("Stem").waitForExistence(timeout: 5), "the name typed isn't the layer's")
        XCTAssertFalse(layer("Run 1").exists)
        XCTAssertTrue(layer("Run 2").exists, "the other layer's name went too")
        // (It's the one picked, as a tap picks it: by its new name.)
        XCTAssertEqual(picked, "Stem")
        // One change.
        app.buttons["Undo"].tap()
        XCTAssertTrue(layer("Run 1").waitForExistence(timeout: 5))
        app.buttons["Redo"].tap()
        XCTAssertTrue(layer("Stem").waitForExistence(timeout: 5))

        // The button beside the field keeps it too; nothing typed, and
        // the layer's called what it was.
        layer("Run 2").doubleTap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 5))
        app.buttons["layer-name-done"].tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 5))
        XCTAssertTrue(layer("Run 2").exists)
        layer("Run 2").doubleTap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText(" leaf")
        app.buttons["layer-name-done"].tap()
        XCTAssertTrue(layer("Run 2 leaf").waitForExistence(timeout: 5))
    }

    func testTheSatinToolHasSatinsReadyToPick() {
        startDesign()
        app.buttons["Satin stitch"].tap()
        // In a row over the width and the spacing, in the same bar. Set
        // as none of them to begin with: 4 mm wide.
        let presets = ["Satin 2 mm", "Satin 3 mm", "Satin 5 mm", "Open Zigzag"].map { app.buttons[$0] }
        let width = app.sliders["Width"]
        XCTAssertTrue(presets[0].waitForExistence(timeout: 5), "no satins ready to pick")
        for (index, preset) in presets.enumerated() {
            XCTAssertTrue(preset.exists, "no \(preset)")
            XCTAssertFalse(preset.isSelected)
            XCTAssertEqual(preset.frame.midY, presets[0].frame.midY, accuracy: 1)
            XCTAssertLessThanOrEqual(preset.frame.maxY, width.frame.minY)
            if index > 0 {
                XCTAssertGreaterThanOrEqual(preset.frame.minX, presets[index - 1].frame.maxX)
            }
        }
        XCTAssertEqual(setting("Width"), 4, accuracy: 0.001)
        // What the pencil at the end of the bar is for is under it: it's
        // on to begin with, and a tap turns it off.
        let pressure = app.buttons["Pressure sets width"]
        // (Half way up the bar, beside both of its rows: taller than it's
        // wide by the name under it.)
        XCTAssertEqual(pressure.frame.midY, (presets[0].frame.minY + width.frame.maxY) / 2, accuracy: 6)
        XCTAssertGreaterThan(pressure.frame.height, 50, "no room for a name under the pencil")
        XCTAssertGreaterThanOrEqual(pressure.frame.minX, app.sliders["Spacing"].frame.maxX)
        XCTAssertTrue(pressure.isSelected)
        pressure.tap()
        XCTAssertFalse(pressure.isSelected)
        pressure.tap()
        XCTAssertTrue(pressure.isSelected)
        shoot("satin-presets")

        // One sets how wide and how far apart, and is marked.
        presets[0].tap()
        XCTAssertTrue(presets[0].isSelected)
        XCTAssertEqual(setting("Width"), 2, accuracy: 0.001)
        XCTAssertEqual(setting("Spacing"), 0.4, accuracy: 0.001)
        draw(from: CGVector(dx: 0.22, dy: 0.32), to: CGVector(dx: 0.50, dy: 0.32))
        let narrow = stitchCount
        XCTAssertGreaterThan(narrow, 50)
        presets[2].tap()
        XCTAssertTrue(presets[2].isSelected)
        XCTAssertFalse(presets[0].isSelected)
        XCTAssertEqual(setting("Width"), 5, accuracy: 0.001)

        // The open zigzag is a column with far fewer stitches across it.
        presets[3].tap()
        XCTAssertTrue(presets[3].isSelected)
        XCTAssertEqual(setting("Width"), 3, accuracy: 0.001)
        XCTAssertEqual(setting("Spacing"), 0.65, accuracy: 0.001)
        draw(from: CGVector(dx: 0.22, dy: 0.42), to: CGVector(dx: 0.50, dy: 0.42))
        let open = stitchCount - narrow
        XCTAssertGreaterThan(open, 10)
        XCTAssertLessThan(open, narrow / 2)
        shoot("satin-preset-zigzag")
        // Set to another width, the tool is none of them any more.
        width.adjust(toNormalizedSliderPosition: 1)
        XCTAssertEqual(setting("Width"), 8, accuracy: 0.6)
        XCTAssertFalse(presets[3].isSelected)
        // And a satin again, solid.
        presets[1].tap()
        XCTAssertTrue(presets[1].isSelected)
        XCTAssertEqual(setting("Width"), 3, accuracy: 0.001)
        draw(from: CGVector(dx: 0.22, dy: 0.52), to: CGVector(dx: 0.50, dy: 0.52))
        XCTAssertGreaterThan(stitchCount - narrow - open, 2 * open)

        // What was drawn as the open zigzag is a satin sewn as a zigzag.
        app.buttons["Select"].tap()
        tap(CGVector(dx: 0.36, dy: 0.42))
        XCTAssertEqual(picked, "Satin 2")
        app.buttons["Stitches"].tap()
        XCTAssertTrue(app.buttons["Zig-zag"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Zig-zag"].isSelected)
        XCTAssertEqual(setting("Width"), 3, accuracy: 0.01)
        XCTAssertEqual(setting("Density"), 0.65, accuracy: 0.001)
    }

    func testTheSatinColumnToolPlacesAColumnAsALadder() {
        startDesign()
        app.buttons["Layers"].tap()
        let (satin, finish) = (app.buttons["Satin stitch"], app.buttons["Finish"])
        satin.press(forDuration: 0.9)
        XCTAssertTrue(app.buttons["tool-column"].waitForExistence(timeout: 5))
        app.buttons["tool-column"].tap()
        let column = app.buttons["Satin Column"]
        XCTAssertTrue(column.waitForExistence(timeout: 5))
        XCTAssertTrue(column.isSelected)
        XCTAssertFalse(finish.exists)

        // A point on one edge, then one on the other: a pair is a stitch
        // across the column, and two pairs are a column.
        let ladder = [
            CGVector(dx: 0.22, dy: 0.32), CGVector(dx: 0.22, dy: 0.38),
            CGVector(dx: 0.50, dy: 0.32), CGVector(dx: 0.50, dy: 0.38),
        ]
        tap(ladder[0])
        XCTAssertTrue(finish.waitForExistence(timeout: 5))
        XCTAssertFalse(finish.isEnabled, "one point is no column")
        tap(ladder[1])
        tap(ladder[2])
        XCTAssertFalse(finish.isEnabled, "a pair and a half is no column")
        tap(ladder[3])
        XCTAssertTrue(finish.isEnabled)
        XCTAssertEqual(stitchCount, 0, "it's sewn once it's ended")
        shoot("column-ladder")
        // Undo takes the last point back.
        app.buttons["Undo"].tap()
        XCTAssertFalse(finish.isEnabled)
        tap(ladder[3])
        finish.tap()
        XCTAssertTrue(layer("Satin 1").waitForExistence(timeout: 5), "the column isn't a satin")
        XCTAssertFalse(finish.exists)
        let narrow = stitchCount
        XCTAssertGreaterThan(narrow, 60)
        shoot("column")
        // One change.
        app.buttons["Undo"].tap()
        XCTAssertEqual(stitchCount, 0)

        // The edges can be placed either way round: a pair the other way
        // is the same column. And a point dragged is moved: twice as wide,
        // the column has stitches twice as long, and as many.
        tap(ladder[0])
        tap(ladder[1])
        tap(ladder[3])
        tap(ladder[2])
        finish.tap()
        XCTAssertEqual(Double(stitchCount), Double(narrow), accuracy: 0.1 * Double(narrow))
        app.buttons["Undo"].tap()
        [ladder[0], ladder[1], ladder[2], ladder[3]].forEach(tap)
        app.coordinate(withNormalizedOffset: ladder[1])
            .press(forDuration: 0.2, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.22, dy: 0.44)))
        app.coordinate(withNormalizedOffset: ladder[3])
            .press(forDuration: 0.2, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.44)))
        XCTAssertTrue(finish.isEnabled)
        finish.tap()
        XCTAssertTrue(layer("Satin 1").waitForExistence(timeout: 5))
        let wide = stitchCount
        XCTAssertGreaterThan(wide, 60)
        XCTAssertLessThan(Double(wide), 1.5 * Double(narrow))
        shoot("column-wide")

        // Taking up another tool ends the column being placed; less than
        // two pairs is dropped.
        let more = [
            CGVector(dx: 0.22, dy: 0.60), CGVector(dx: 0.22, dy: 0.66),
            CGVector(dx: 0.36, dy: 0.56), CGVector(dx: 0.36, dy: 0.62),
            CGVector(dx: 0.50, dy: 0.60), CGVector(dx: 0.50, dy: 0.66),
        ]
        more.forEach(tap)
        app.buttons["Select"].tap()
        XCTAssertTrue(layer("Satin 2").waitForExistence(timeout: 5), "taking up another tool doesn't end the column")
        XCTAssertGreaterThan(stitchCount, wide + 60)
        let both = stitchCount
        // It's an object like any other: picked, and moved.
        tap(CGVector(dx: 0.36, dy: 0.61))
        XCTAssertEqual(picked, "Satin 2")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.36, dy: 0.61))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.36, dy: 0.72)))
        XCTAssertEqual(picked, "Satin 2")
        XCTAssertEqual(Double(stitchCount), Double(both), accuracy: 6)
        column.tap()
        tap(CGVector(dx: 0.22, dy: 0.84))
        tap(CGVector(dx: 0.22, dy: 0.88))
        app.buttons["Select"].tap()
        XCTAssertFalse(layer("Satin 3").exists, "one pair is no column")
    }
}

/// What a request was answered with, kept for the test that waits for it.
private final class Answered: @unchecked Sendable {
    var status = 0
    var body = Data()
}

private extension XCUIElement {
    /// Waits for it to say `label`: whether it did, in a few seconds.
    func waitForLabel(_ label: String) -> Bool {
        let says = NSPredicate(format: "label == %@", label)
        return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: says, object: self)], timeout: 5) == .completed
    }
}
