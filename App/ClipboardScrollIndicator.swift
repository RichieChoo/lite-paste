import SwiftUI
import Combine

/// Only the indicator observes pixel-by-pixel geometry. The panel retains this
/// object with @State so scrolling does not refilter history or rebuild cards.
@MainActor final class ClipboardScrollState: ObservableObject {
    struct Metrics: Equatable {
        var contentWidth: CGFloat = 0
        var viewportWidth: CGFloat = 0
        var offset: CGFloat = 0
        var leadingInset: CGFloat = 0
    }
    @Published var value = Metrics()
}

@available(macOS 15.0, *)
struct ClipboardScrollIndicator: View {
    @ObservedObject var state: ClipboardScrollState
    @Binding var position: ScrollPosition
    let cardWidth: CGFloat
    var axis: Axis = .horizontal
    var accessibilityTitle: String = "片段浏览位置"

    var body: some View {
        GeometryReader { geometry in
            let metrics = state.value
            if metrics.contentWidth > metrics.viewportWidth + 1 {
                let horizontal = axis == .horizontal
                let inset: CGFloat = horizontal ? 20 : 0
                let track = max(1, (horizontal ? geometry.size.width : geometry.size.height) - inset * 2)
                let thumb = min(track, max(36, track * metrics.viewportWidth / metrics.contentWidth))
                let range = max(1, metrics.contentWidth - metrics.viewportWidth)
                let progress = min(1, max(0, metrics.offset / range))
                ZStack(alignment: horizontal ? .leading : .top) {
                    Capsule().fill(.primary.opacity(0.045))
                        .frame(width: horizontal ? track : 2, height: horizontal ? 2 : track)
                    Capsule().fill(.primary.opacity(0.25))
                        .frame(width: horizontal ? thumb : 2, height: horizontal ? 2 : thumb)
                        .offset(x: horizontal ? progress * (track - thumb) : 0,
                                y: horizontal ? 0 : progress * (track - thumb))
                }
                .frame(width: horizontal ? track : 10, height: horizontal ? 10 : track)
                .padding(horizontal ? .horizontal : .vertical, inset)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                    let location = horizontal ? value.location.x : value.location.y
                    let next = max(0, min(1, (location - inset - thumb / 2) / max(1, track - thumb)))
                    scroll(to: next * range)
                })
                .accessibilityElement().accessibilityLabel(accessibilityTitle)
                .accessibilityValue("\(Int(progress * 100))%")
                .accessibilityAdjustableAction { direction in
                    scroll(to: max(0, min(range, metrics.offset + (direction == .increment ? cardWidth : -cardWidth))))
                }
            }
        }.frame(width: axis == .vertical ? 10 : nil, height: axis == .horizontal ? 10 : nil)
            .transaction { $0.animation = nil }
    }

    private func scroll(to offset: CGFloat) {
        // Displayed progress includes the native leading gutter.
        let contentOffset = offset - state.value.leadingInset
        if axis == .horizontal { position.scrollTo(x: contentOffset) }
        else { position.scrollTo(y: contentOffset) }
    }
}
