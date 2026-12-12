import SwiftUI

private struct ClipboardScrollRequest: Equatable {
    let selectedID: UUID?
    let resetToken: String
}

/// Keep the newer draggable indicator on macOS 15+, and use the native
/// scroll view on Sonoma. Keyboard selection stays visible on both paths.
struct ClipboardScrollView<Content: View>: View {
    var axis: Axis = .horizontal
    var selectedID: UUID? = nil
    var selectedIndex: Int? = nil
    var followsSelection = true
    var resetToken = ""
    var presentationSelectionID: UUID?
    var cardWidth: CGFloat
    var accessibilityTitle = "片段浏览位置"
    @ViewBuilder var content: () -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lastLegacyRequest: ClipboardScrollRequest?
    @State private var legacyPositionID: UUID?

    var body: some View {
        if #available(macOS 15.0, *) {
            ModernClipboardScrollView(axis: axis, selectedID: selectedID, selectedIndex: selectedIndex,
                followsSelection: followsSelection, resetToken: resetToken,
                presentationSelectionID: presentationSelectionID, cardWidth: cardWidth, accessibilityTitle: accessibilityTitle, content: content)
        } else if axis == .horizontal {
            ScrollViewReader { proxy in
                ScrollView(.horizontal) { content().id("r1.scroll.start") }
                    .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                    .scrollPosition(id: $legacyPositionID, anchor: .center)
                    .task(id: ClipboardScrollRequest(selectedID: selectedID, resetToken: resetToken)) {
                        let request = ClipboardScrollRequest(selectedID: selectedID, resetToken: resetToken)
                        let previous = lastLegacyRequest
                        lastLegacyRequest = request
                        let reset = previous.map { $0.resetToken != request.resetToken } ?? false
                        if reset || (followsSelection && selectedIndex == 0) {
                            // Clear the old target before the lazy layout updates. A newer
                            // request cancels this update, so it cannot undo navigation.
                            legacyPositionID = nil
                            await Task.yield()
                            guard !Task.isCancelled else { return }
                            var transaction = Transaction(animation: nil)
                            transaction.disablesAnimations = true
                            withTransaction(transaction) {
                                let target = reset ? presentationSelectionID : request.selectedID
                                if followsSelection, let target {
                                    legacyPositionID = target
                                } else {
                                    proxy.scrollTo("r1.scroll.start", anchor: .topLeading)
                                }
                            }
                            return
                        }
                        await Task.yield()
                        guard !Task.isCancelled, followsSelection, let id = request.selectedID else { return }
                        withAnimation(reduceMotion || previous == nil || previous?.selectedID == id ? nil : .easeOut(duration: 0.18)) {
                            legacyPositionID = id
                        }
                    }
            }
        } else {
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    content().id("r1.scroll.start")
                }
                .scrollBounceBehavior(.basedOnSize, axes: .vertical)
                .onChange(of: selectedID, initial: true) { previous, id in
                    guard followsSelection, let id else { return }
                    withAnimation(reduceMotion || previous == id ? nil : .easeOut(duration: 0.18)) {
                        proxy.scrollTo(id, anchor: .center)
                    }
                }
                .onChange(of: resetToken) { _, _ in
                    if followsSelection, let selectedID { proxy.scrollTo(selectedID, anchor: .center) }
                    else { proxy.scrollTo("r1.scroll.start", anchor: .topLeading) }
                }
            }
        }
    }
}

@available(macOS 15.0, *)
private struct ModernClipboardScrollView<Content: View>: View {
    let axis: Axis
    let selectedID: UUID?
    let selectedIndex: Int?
    let followsSelection: Bool
    let resetToken: String
    let presentationSelectionID: UUID?
    let cardWidth: CGFloat
    let accessibilityTitle: String
    @ViewBuilder var content: () -> Content
    @State private var position = ScrollPosition(idType: UUID.self)
    @State private var metrics = ClipboardScrollState()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView(axis == .horizontal ? .horizontal : .vertical) { content() }
            .scrollIndicators(.never)
            .scrollPosition($position)
            .scrollBounceBehavior(.basedOnSize, axes: axis == .horizontal ? .horizontal : .vertical)
            .onScrollGeometryChange(for: ClipboardScrollState.Metrics.self) { geometry in
                let horizontal = axis == .horizontal
                let leading = horizontal ? geometry.contentInsets.leading : geometry.contentInsets.top
                let trailing = horizontal ? geometry.contentInsets.trailing : geometry.contentInsets.bottom
                let content = (horizontal ? geometry.contentSize.width : geometry.contentSize.height) + leading + trailing
                let viewport = horizontal ? geometry.containerSize.width : geometry.containerSize.height
                let offset = (horizontal ? geometry.contentOffset.x : geometry.contentOffset.y) + leading
                return .init(contentWidth: content, viewportWidth: viewport,
                             offset: max(0, min(offset, content - viewport)), leadingInset: leading)
            } action: { _, value in metrics.value = value }
            .overlay(alignment: axis == .horizontal ? .bottom : .trailing) {
                ClipboardScrollIndicator(state: metrics, position: $position, cardWidth: cardWidth,
                                         axis: axis, accessibilityTitle: accessibilityTitle)
            }
            .onChange(of: ClipboardScrollRequest(selectedID: selectedID, resetToken: resetToken), initial: true) { previous, request in
                let reset = previous.resetToken != request.resetToken
                if axis == .horizontal && (reset || (followsSelection && selectedIndex == 0)) {
                    var transaction = Transaction(animation: nil)
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        if reset, followsSelection, let id = presentationSelectionID {
                            position.scrollTo(id: id, anchor: .center)
                        } else {
                            position.scrollTo(edge: .leading)
                        }
                    }
                    return
                }
                if reset {
                    if followsSelection, let id = request.selectedID { position.scrollTo(id: id, anchor: .center) }
                    else { position.scrollTo(y: 0) }
                    return
                }
                guard followsSelection, let id = request.selectedID else { return }
                if axis == .horizontal, let selectedIndex, metrics.value.viewportWidth > 0 {
                    let leading = 20 + CGFloat(selectedIndex) * (cardWidth + 16)
                    let viewport = metrics.value
                    if leading >= viewport.offset + 20 && leading + cardWidth <= viewport.offset + viewport.viewportWidth - 20 {
                        return // Selecting an already visible card must not pan the strip.
                    }
                }
                withAnimation(reduceMotion || previous.selectedID == id ? nil : .easeOut(duration: 0.18)) {
                    position.scrollTo(id: id, anchor: .center)
                }
            }
    }
}
