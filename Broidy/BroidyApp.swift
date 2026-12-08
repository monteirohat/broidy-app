import SwiftUI

@main
struct BroidyApp: App {
    @State private var library = Library()
    @State private var settings = AppSettings()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            Group {
                if let design = library.open {
                    EditorView(model: design, settings: settings) { library.open = nil }
                } else {
                    HomeView(library: library, settings: settings)
                }
            }
            .tint(.broidy)
            .preferredColorScheme(settings.appearance.scheme)
            // The whole screen is the app's: no clock or battery over it.
            .statusBarHidden()
            // Put away (another app in front, the screen off), it may be
            // closed without a word: what's changed is kept now.
            .onChange(of: phase) { _, phase in
                if phase != .active {
                    library.keepAll()
                }
            }
            #if DEBUG
            .task {
                // Something to look at, for screenshots (`-demo` on the command line).
                let arguments = ProcessInfo.processInfo.arguments
                if arguments.contains("-demo"), library.designs.isEmpty {
                    library.create(name: "Demo", hoop: Hoop.usual, unit: .mm).addDemo()
                }
                // A round drawn with the fill tool (`-demoFill`): for the
                // tests, which can't draw one.
                if arguments.contains("-demoFill"), library.designs.isEmpty {
                    library.create(name: "Demo", hoop: Hoop.usual, unit: .mm).addDemoFill()
                }
                // A drawing to open as a design, as one chosen among the
                // tablet's files would be (`-openDesign` and the file in
                // base64): for the tests, which can't choose a file.
                if let flag = arguments.firstIndex(of: "-openDesign"), arguments.indices.contains(flag + 1),
                   let file = Data(base64Encoded: arguments[flag + 1]), library.designs.isEmpty {
                    library.open(svg: String(decoding: file, as: UTF8.self), name: "Opened", unit: .mm)
                }
                // A drawing to read shapes out of, as one chosen from a file
                // would be (`-addShape` and the file in base64): for the
                // tests, which can't choose a file.
                if let flag = arguments.firstIndex(of: "-addShape"), arguments.indices.contains(flag + 1),
                   let file = Data(base64Encoded: arguments[flag + 1]), settings.ownShapes.isEmpty {
                    settings.add(OwnShape.named("Test", ShapeImport.outlines(in: file)))
                }
            }
            #endif
        }
    }
}

extension Color {
    /// The app's own color: the blue of the thread its icon is sewn in.
    static let broidy = Color("Accent")
}
