import AppKit
import SwiftUI

@main
struct WiFiPulseApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var app = AppState.makeShared()

    var body: some Scene {
        // A single `Window` (not `WindowGroup`): one window only, and closing it quits the app.
        Window("WiFi Pulse", id: "main") {
            RootView()
                .environment(app)
        }
        .defaultSize(width: 1180, height: 840)
        .windowResizability(.contentMinSize)
        .windowToolbarStyle(.unified)
        .commands { AppCommands(app: app) }

        Settings {
            SettingsView()
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    private var clickMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // macOS keeps a text field focused when you click empty space. End editing on any click
        // outside the field being edited, which commits it, as people expect.
        clickMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
            MainActor.assumeIsolated {
                guard let window = event.window,
                      let editor = window.firstResponder as? NSTextView, editor.isFieldEditor,
                      let field = editor.delegate as? NSView else { return }
                let point = field.convert(event.locationInWindow, from: nil)
                if !field.bounds.contains(point) { window.makeFirstResponder(nil) }
            }
            return event
        }
        #if DEBUG
        // `-lifecycleSelfTest YES`: minimise → wait → restore, so pause/resume can be verified
        // from the command line (sampling and pings should stop while minimised).
        if UserDefaults.standard.bool(forKey: "lifecycleSelfTest") {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(8))
                let window = NSApp.windows.first { $0.isVisible && $0.canBecomeMain }
                window?.miniaturize(nil)
                try? await Task.sleep(for: .seconds(8))
                window?.deminiaturize(nil)
            }
        }
        // `-portfolioShots YES` (use with `-demoMode YES`): every page at one size, with the
        // window shadow, into the container's tmp/portfolio folder.
        if UserDefaults.standard.bool(forKey: "portfolioShots") {
            Task { @MainActor in await Self.capturePortfolio() }
        }
        // `-actionsSelfTest YES`: run a scan and a speed test, to check they work in the sandbox.
        if UserDefaults.standard.bool(forKey: "actionsSelfTest") {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(5))
                AppState.current?.startScan()
                try? await Task.sleep(for: .seconds(8))
                AppState.current?.startSpeedTest()
            }
        }
        // `-layoutSnapshots <dir>`: resize through common window sizes and save what the window
        // draws at each, for checking responsive layout without screen-recording permission.
        // Sandboxed, so snapshots go to the container's tmp folder (the argument just switches it on).
        if UserDefaults.standard.string(forKey: "layoutSnapshots") != nil {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("layout-snapshots").path
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(6))
                guard let window = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }) else { return }
                // The explainer lives in a popover (its own window), so render one sample directly.
                let card = MetricExplainer(term: .loadedLatency, value: 279)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .environment(\.colorScheme, .dark)
                let renderer = ImageRenderer(content: card)
                renderer.scale = 2
                if let image = renderer.nsImage, let tiff = image.tiffRepresentation,
                   let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                    try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("explainer.png"))
                }
                if let section = UserDefaults.standard.string(forKey: "snapshotSection").flatMap(AppSection.init(rawValue:)) {
                    AppState.current?.section = section
                    if section == .nearby {
                        // Capture the radar mid-scan, then let the scan finish for the map.
                        AppState.current?.startScan()
                        try? await Task.sleep(for: .milliseconds(700))
                        Self.snapshot(window, to: URL(fileURLWithPath: dir).appendingPathComponent("radar.png"))
                        try? await Task.sleep(for: .seconds(5))
                    }
                }
                for size in [CGSize(width: 1440, height: 900), CGSize(width: 1100, height: 760),
                             CGSize(width: 900, height: 700), CGSize(width: 760, height: 560)] {
                    window.setContentSize(size)
                    try? await Task.sleep(for: .seconds(2.5))
                    let name = "layout-\(Int(size.width))x\(Int(size.height))"
                    Self.snapshot(window, to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
                    // Also capture the bottom of the scrolled page, to check nothing is cut off.
                    Self.scrollAllToBottom(window.contentView)
                    try? await Task.sleep(for: .seconds(1))
                    Self.snapshot(window, to: URL(fileURLWithPath: dir).appendingPathComponent(name + "-bottom.png"))
                    Self.scrollAllToTop(window.contentView)
                }
                NSApp.terminate(nil)
            }
        }
        #endif
    }

    #if DEBUG
    /// Captures this app's own window as the compositor draws it (glass included). An app may
    /// image its own windows without screen-recording permission. The API is deprecated, so it's
    /// looked up dynamically and used for debug snapshots only.
    @MainActor private static func snapshot(_ window: NSWindow, to url: URL, withShadow: Bool = false) {
        typealias Fn = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return }
        let fn = unsafeBitCast(sym, to: Fn.self)
        // kCGWindowListOptionIncludingWindow = 8; image option 0 keeps the shadow, 1 crops to the window.
        guard let image = fn(.null, 8, UInt32(window.windowNumber), withShadow ? 0 : 1)?.takeRetainedValue() else { return }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
    }

    @MainActor private static func capturePortfolio() async {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("portfolio")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? await Task.sleep(for: .seconds(4))
        guard let window = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }),
              let app = AppState.current else { return }
        NSApp.activate()
        // Float above other apps so the window counts as visible (otherwise it rightly pauses).
        window.level = .floating
        window.orderFrontRegardless()
        window.makeKeyAndOrderFront(nil)
        window.setContentSize(CGSize(width: 1440, height: 900))
        window.center()

        // Capture between ticks: wait for the next once-a-second update, then for its number roll
        // to finish, so no digits are caught mid-animation.
        func shot(_ name: String) async {
            let last = app.latestThroughput?.id
            for _ in 0..<30 where app.latestThroughput?.id == last { try? await Task.sleep(for: .milliseconds(50)) }
            try? await Task.sleep(for: .milliseconds(500))
            snapshot(window, to: dir.appendingPathComponent(name + ".png"), withShadow: true)
        }
        func go(_ section: AppSection, settle: Double = 3) async {
            app.section = section
            try? await Task.sleep(for: .seconds(settle))
        }
        func bottom(_ name: String) async {
            scrollAllToBottom(window.contentView)
            try? await Task.sleep(for: .seconds(1.2))
            await shot(name)
            scrollAllToTop(window.contentView)
            try? await Task.sleep(for: .seconds(0.6))
        }

        await go(.dashboard, settle: 3.5); await shot("01-overview"); await bottom("02-overview-bottom")
        await go(.speedTest, settle: 2)
        app.startSpeedTest()
        try? await Task.sleep(for: .seconds(2.6)); await shot("03-speed-test-running")
        try? await Task.sleep(for: .seconds(7)); await shot("04-speed-test-result")
        await bottom("05-leaderboard")
        await go(.nearby, settle: 1)
        app.startScan()
        try? await Task.sleep(for: .seconds(0.9)); await shot("06-radar")
        try? await Task.sleep(for: .seconds(3)); await shot("07-channel-map")
        await go(.history); await shot("08-history")
        await go(.events); await shot("09-events")

        NSApp.appearance = NSAppearance(named: .aqua)
        await go(.dashboard, settle: 3); await shot("10-overview-light")
        NSApp.appearance = nil

        let card = MetricExplainer(term: .loadedLatency, value: 64)
            .background(Color(nsColor: .windowBackgroundColor))
            .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 2
        if let tiff = renderer.nsImage?.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: dir.appendingPathComponent("11-explainer.png"))
        }
        NSApp.terminate(nil)
    }

    @MainActor private static func scrollViews(in view: NSView?) -> [NSScrollView] {
        guard let view else { return [] }
        return (view as? NSScrollView).map { [$0] } ?? [] + view.subviews.flatMap { scrollViews(in: $0) }
    }

    @MainActor private static func scrollAllToBottom(_ root: NSView?) {
        for sv in scrollViews(in: root) {
            guard let doc = sv.documentView else { continue }
            let y = doc.isFlipped ? max(0, doc.bounds.height - sv.contentView.bounds.height) : 0
            sv.contentView.scroll(to: NSPoint(x: 0, y: y)); sv.reflectScrolledClipView(sv.contentView)
        }
    }

    @MainActor private static func scrollAllToTop(_ root: NSView?) {
        for sv in scrollViews(in: root) {
            guard let doc = sv.documentView else { continue }
            let y = doc.isFlipped ? 0 : max(0, doc.bounds.height - sv.contentView.bounds.height)
            sv.contentView.scroll(to: NSPoint(x: 0, y: y)); sv.reflectScrolledClipView(sv.contentView)
        }
    }
    #endif

    func applicationWillTerminate(_ notification: Notification) {
        // Never leave a `networkQuality` child process running after we quit.
        ProcessRunner.terminateAll()
    }
}

struct AppCommands: Commands {
    let app: AppState
    @AppStorage(SettingsKey.speedUnit) private var unit: SpeedUnit = .megabits

    var body: some Commands {
        CommandGroup(replacing: .newItem) {}
        CommandGroup(before: .toolbar) {
            ForEach(AppSection.allCases) { section in
                Button(section.title) { app.section = section }
                    .keyboardShortcut(section.shortcut, modifiers: .command)
            }
            Divider()
        }
        CommandMenu("Network") {
            Button(app.speedTest.isRunning ? "Stop Speed Test" : "Run Speed Test") {
                app.speedTest.isRunning ? app.cancelSpeedTest() : app.startSpeedTest()
            }
            .keyboardShortcut("t", modifiers: [.command, .shift])

            Button("Scan Nearby Networks") { app.startScan() }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(app.scan == .scanning)

            Divider()

            Button("Show Speeds in \(unit.toggled.rawValue)") { unit = unit.toggled }
                .keyboardShortcut("u", modifiers: [.command, .shift])
        }
    }
}
