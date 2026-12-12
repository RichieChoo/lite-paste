import SwiftUI
import AppKit
import R1Core

/// Card appearance is independent of selection commands and clipboard effects.
struct ClipboardCardFace: View {
    let entry: ClipboardEntry
    let title: String
    let symbol: String
    let code: Bool
    let selected: Bool
    let quickNumber: Int?
    let layout: QuickPanelLayout
    var contentRevision: ObjectIdentifier? = nil
    @State private var preview: ClipboardCardPreview?
    private struct PreviewKey: Hashable {
        let id: UUID
        let revision: ObjectIdentifier?
        let capturedAt: Date
        let title: String?
        let webTitle: String?
    }
    private var currentPreviewKey: PreviewKey {
        PreviewKey(id: entry.id, revision: contentRevision, capturedAt: entry.capturedAt,
                   title: entry.customTitle, webTitle: entry.webTitle)
    }
    @State private var loadedPreviewKey: PreviewKey?
    @State private var loadedSourceIdentifier: String?
    @State private var sourcePresentation: ClipboardSourcePresentation?
    @Environment(\.colorScheme) private var colorScheme

    private func color(_ rgb: IconRGB) -> Color { Color(.sRGB, red: rgb.red, green: rgb.green, blue: rgb.blue) }
    var body: some View {
        let preparedPreview = loadedPreviewKey == currentPreviewKey ? preview : nil
        let previewText = preparedPreview?.text ?? String(entry.text.prefix(160))
        let previewHeading = preparedPreview?.heading ?? entry.displayTitle.map { String($0.prefix(160)) }
        let previewSymbol = preparedPreview?.symbol ?? symbol
        let presentation = (loadedSourceIdentifier == entry.source?.normalized?.bundleIdentifier ? sourcePresentation : nil)
            ?? ClipboardSourceIcons.presentation(for: entry.source)
        let base = presentation?.palette.header ?? IconRGB(0.65, 0.66, 0.68)
        let knownSource = entry.source != nil
        // Preserve the icon's actual RGB shade while making every header quiet.
        // Black becomes light grey; distinct blues keep their relative hue.
        let tint = colorScheme == .dark
            ? IconRGB(0.13 + base.red * 0.12, 0.14 + base.green * 0.12, 0.16 + base.blue * 0.12)
            : IconRGB(0.86 + base.red * 0.14, 0.86 + base.green * 0.14, 0.86 + base.blue * 0.14)
        let headerForeground: Color = .primary
        let headerColor = knownSource ? color(tint) : (colorScheme == .dark ? Color(red: 0.15, green: 0.16, blue: 0.18) : .white)
        let bodyColor = colorScheme == .dark
            ? Color(red: 0.13, green: 0.14, blue: 0.16)
            : .white
        let foreground: Color = .primary
        return VStack(spacing: 0) {
                HStack(spacing: 9) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Image(systemName: previewSymbol).foregroundStyle(.secondary)
                            Text(preparedPreview?.label ?? title)
                        }.font(.system(size: 12, weight: .medium))
                        if let source = entry.source {
                            Text(source.name).font(.system(size: 11)).lineLimit(1)
                                .accessibilityIdentifier("quick.source-\(entry.id.uuidString)")
                        }
                    }
                    Spacer(minLength: 4)
                    if let presentation {
                        Image(nsImage: presentation.icon).resizable().interpolation(.high).frame(width: 28, height: 28)
                            .accessibilityHidden(true)
                    }
                }.foregroundStyle(headerForeground).padding(.horizontal, 14).frame(height: 44)
                    .frame(maxWidth: .infinity, alignment: .leading).background(headerColor)
                    .help(entry.source.map { "复制来源：\($0.name)" } ?? "")
                VStack(alignment: .leading, spacing: 7) {
                if entry.kind != .link, let name = previewHeading {
                    Text(name).font(.system(size: 14, weight: .semibold)).lineLimit(2)
                }
                if entry.kind == .image {
                    ClipboardImagePreview(entry: entry)
                } else if entry.kind == .file {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: previewSymbol).font(.system(size: 26)).foregroundStyle(.secondary)
                        Text(previewText).font(.system(size: 14)).lineLimit(5)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                } else if entry.kind == .link {
                    Text(previewHeading ?? "链接")
                        .font(.system(size: 14, weight: .semibold)).lineLimit(2)
                    Text(previewText).font(.system(size: 14)).foregroundStyle(foreground.opacity(0.7)).lineLimit(3)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                } else {
                    Text(previewText).font(.system(size: 14)).lineLimit(5)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                HStack {
                    Text(preparedPreview?.time ?? "")
                    Spacer()
                    if entry.isFavorite { Image(systemName: "star.fill").foregroundStyle(.orange) }
                    if let quickNumber {
                        Text("⌘\(quickNumber)").monospacedDigit()
                    }
                }.font(.system(size: 11)).foregroundStyle(foreground.opacity(0.55))
                }.foregroundStyle(foreground).multilineTextAlignment(.leading)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(bodyColor)
            }.frame(width: layout.cardWidth, height: layout.cardHeight)
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(selected ? Color.accentColor : foreground.opacity(0.10), lineWidth: selected ? 2 : 0.75) }
                .shadow(color: .black.opacity(0.055), radius: 8, y: 3)
                .contentShape(RoundedRectangle(cornerRadius: 18))
                .task(id: currentPreviewKey) {
                    let key = currentPreviewKey
                    guard let prepared = try? await ClipboardResourceWorker.prepare({ ClipboardCardPreview.prepare(entry) }) else { return }
                    guard !Task.isCancelled else { return }
                    preview = prepared
                    loadedPreviewKey = key
                }
                .task(id: entry.source?.normalized?.bundleIdentifier) {
                    let prepared = await ClipboardSourceIcons.load(for: entry.source)
                    guard !Task.isCancelled else { return }
                    sourcePresentation = prepared
                    loadedSourceIdentifier = entry.source?.normalized?.bundleIdentifier
                }
    }
}
