import Foundation

/// Screen dimensions are logical points; Retina pixel density must not enlarge UI.
public struct QuickPanelLayout: Equatable, Sendable {
    public let cardWidth: Double
    public let cardHeight: Double
    public let panelHeight: Double

    public init(screenWidth: Double, screenHeight: Double) {
        let valid = screenWidth.isFinite && screenHeight.isFinite && screenWidth > 0 && screenHeight > 0
        let scale = valid ? min(1.2, max(1, min(screenWidth / 1600, screenHeight / 1000))) : 1
        cardWidth = (230 * scale).rounded()
        cardHeight = (175 * scale).rounded()
        panelHeight = cardHeight + 70
    }
}
