import AppKit
import SwiftUI

/// Local responder bridge for the quick panel. It never receives other apps' events.
struct PanelKeyboardBridge: NSViewRepresentable {
    let searchFocused: Bool
    let handle: @MainActor (NSEvent, NSWindow) -> Bool

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSView {
        PanelTextInputWarmup.prepare()
        let view = PanelCardFocusView()
        view.prefersCardFocus = !searchFocused
        context.coordinator.view = view
        context.coordinator.handle = handle
        context.coordinator.token = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak coordinator = context.coordinator] event in
            let consumed = MainActor.assumeIsolated {
                guard let coordinator, let window = coordinator.view?.window,
                      window.isKeyWindow, (event.window == nil || event.window === window) else { return false }
                return coordinator.handle?(event, window) == true
            }
            return consumed ? nil : event
        }
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {
        context.coordinator.handle = handle
        (view as? PanelCardFocusView)?.prefersCardFocus = !searchFocused
    }
    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        (view as? PanelCardFocusView)?.stopObserving()
        if let token = coordinator.token { NSEvent.removeMonitor(token) }
        coordinator.token = nil
    }
    @MainActor final class Coordinator {
        weak var view: NSView?
        var token: Any?
        var handle: (@MainActor (NSEvent, NSWindow) -> Bool)?
    }
}

/// A stable responder avoids AppKit choosing the first search field after a
/// popover closes. The preference follows explicit SwiftUI search focus.
@MainActor final class PanelCardFocusView: NSView {
    var prefersCardFocus = true
    private var keyObserver: NSObjectProtocol?
    override var acceptsFirstResponder: Bool { true }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stopObserving()
        guard let window else { return }
        if prefersCardFocus { window.initialFirstResponder = self }
        keyObserver = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification,
            object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.prefersCardFocus else { return }
                    self.window?.makeFirstResponder(self)
                }
            }
    }
    func stopObserving() {
        if let keyObserver { NotificationCenter.default.removeObserver(keyObserver) }
        keyObserver = nil
    }
}

/// macOS lazily loads its text-input UI on first field editing. Prepare it once
/// during panel construction, before any visible focus/width animation. This
/// offscreen window never becomes key, activates the app or receives input.
@MainActor enum PanelTextInputWarmup {
    private static var prepared = false
    static func prepare() {
        guard !prepared else { return }
        prepared = true
        let field = NSTextField(string: "")
        field.frame = NSRect(x: 0, y: 0, width: 240, height: 24)
        let window = NSWindow(contentRect: field.frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = field
        window.makeFirstResponder(field)
        field.currentEditor()?.inputContext?.invalidateCharacterCoordinates()
        window.makeFirstResponder(nil)
        window.contentView = nil
    }
}
