import Foundation
import R1Core
import UniformTypeIdentifiers

/// A bounded display model, independent of the full clipboard payload. Copy,
/// paste, export and search always continue to use the complete original entry.
struct ClipboardCardPreview: Sendable {
    let text: String
    let heading: String?
    let label: String
    let symbol: String
    let time: String

    static func prepare(_ entry: ClipboardEntry) -> Self {
        precondition(!Thread.isMainThread)
        let label: String
        let symbol: String
        switch entry.kind {
        case .image: label = "图片"; symbol = "photo"
        case .link: label = "链接"; symbol = "link"
        case .file:
            let type = entry.mediaContent?.fileURLs.first.flatMap { UTType(filenameExtension: $0.pathExtension) }
            if type?.conforms(to: .audio) == true { label = "音频"; symbol = "waveform" }
            else if type?.conforms(to: .movie) == true { label = "视频"; symbol = "film" }
            else if type?.conforms(to: .image) == true { label = "图片文件"; symbol = "photo" }
            else { label = "文件"; symbol = "doc" }
        case .text:
            let code = ["CREATE TABLE", "SELECT ", "struct ", "func ", "import ", "```"].contains { entry.text.contains($0) }
            label = code ? "代码" : "文本"
            symbol = code ? "chevron.left.forwardslash.chevron.right" : "text.alignleft"
        }
        let heading = entry.displayTitle ?? (entry.kind == .link
            ? URL(string: entry.text.trimmingCharacters(in: .whitespacesAndNewlines))?.host ?? "链接" : nil)
        return Self(text: String(entry.text.prefix(512)), heading: heading.map { String($0.prefix(128)) },
                    label: label, symbol: symbol, time: entry.capturedAt.formatted(date: .omitted, time: .shortened))
    }
}
