import SwiftUI
import AppKit

/// Native interaction and highlights, with a visible outline on pale backgrounds.
struct ClipboardControlGlass: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ViewBuilder func body(content: Content) -> some View {
        Group {
            if reduceTransparency {
                content.background(Color(nsColor: .controlBackgroundColor), in: Capsule())
            } else if #available(macOS 26.0, *) {
                content.glassEffect(.regular.interactive(), in: Capsule())
            } else {
                content.background(.regularMaterial, in: Capsule())
            }
        }.overlay { Capsule().strokeBorder(.primary.opacity(0.16), lineWidth: 0.75) }
    }
}

struct ClipboardPanelGlass: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme
    private let outline = UnevenRoundedRectangle(topLeadingRadius: 24, bottomLeadingRadius: 0,
                                                  bottomTrailingRadius: 0, topTrailingRadius: 24, style: .continuous)
    var body: some View {
        if reduceTransparency {
            Color(nsColor: .windowBackgroundColor)
        } else {
            ZStack {
                FrostedPanelBackdrop()
                // Separate white cards and controls from bright windows underneath.
                (colorScheme == .dark ? Color(red: 0.10, green: 0.12, blue: 0.16)
                                     : Color(red: 0.94, green: 0.96, blue: 0.99)).opacity(0.34)
                if #available(macOS 26.0, *) {
                    Color.clear.glassEffect(.regular.tint(.white.opacity(0.06)), in: outline)
                }
            }
        }
    }
}

private struct FrostedPanelBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
