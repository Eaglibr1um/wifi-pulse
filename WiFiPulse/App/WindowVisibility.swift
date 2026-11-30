import AppKit
import SwiftUI

/// Reports whether the hosting window is actually visible on screen:
/// not minimised, not fully covered (occlusion), and the app not hidden.
struct WindowVisibilityReader: NSViewRepresentable {
    var onChange: (Bool) -> Void

    func makeNSView(context: Context) -> ObserverView {
        let view = ObserverView()
        view.onChange = onChange
        return view
    }

    func updateNSView(_ view: ObserverView, context: Context) {
        view.onChange = onChange
    }

    final class ObserverView: NSView {
        var onChange: ((Bool) -> Void)?
        private var tokens: [NSObjectProtocol] = []
        private var lastReported: Bool?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let center = NotificationCenter.default
            tokens.forEach(center.removeObserver)
            tokens.removeAll()

            guard let window else {
                report(false)
                return
            }
            // SwiftUI's min frame isn't always honoured by window tiling/resizing; pin it on the window.
            let minimum = WindowMetrics.minContentSize
            window.contentMinSize = minimum
            // A frame restored from an earlier session (or a tiling layout) may be smaller: grow it.
            let current = window.contentLayoutRect.size
            if current.width < minimum.width || current.height < minimum.height {
                window.setContentSize(CGSize(width: max(current.width, minimum.width), height: max(current.height, minimum.height)))
            }

            let windowNames: [Notification.Name] = [
                NSWindow.didChangeOcclusionStateNotification,
                NSWindow.didMiniaturizeNotification,
                NSWindow.didDeminiaturizeNotification,
            ]
            let appNames: [Notification.Name] = [
                NSApplication.didHideNotification,
                NSApplication.didUnhideNotification,
            ]
            for name in windowNames {
                tokens.append(center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.evaluate() }
                })
            }
            for name in appNames {
                tokens.append(center.addObserver(forName: name, object: NSApp, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.evaluate() }
                })
            }
            evaluate()
        }

        private func evaluate() {
            guard let window else { return report(false) }
            let visible = window.occlusionState.contains(.visible) && !window.isMiniaturized && !NSApp.isHidden
            report(visible)
        }

        private func report(_ visible: Bool) {
            guard visible != lastReported else { return }
            lastReported = visible
            onChange?(visible)
        }
    }
}
