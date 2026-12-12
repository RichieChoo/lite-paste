import AppKit
import R1Core

/// File grants are requested from the selected card, not from app settings.
@MainActor enum StoreFileAccess {
    static func authorizeFiles(_ entry: ClipboardEntry, history: HistoryStore) {
        let panel = NSOpenPanel()
        panel.title = "重新选择此卡片中的文件"
        panel.message = "仅为你选择的文件保存只读授权，不获取全磁盘访问权限。"
        panel.allowsMultipleSelection = true; panel.canChooseDirectories = true
        guard panel.runModal() == .OK else { return }
        let access = ScopedClipboardFileAccess()
        let bookmarks = panel.urls.compactMap { access.bookmark($0) }
        guard !bookmarks.isEmpty, bookmarks.count == panel.urls.count,
              history.authorizeFiles(for: entry.id, urls: panel.urls, bookmarks: bookmarks) else {
            let alert = NSAlert(); alert.messageText = "无法保存文件授权"
            alert.informativeText = "请选择仍可访问的文件后重试，卡片未更改。"; alert.runModal(); return
        }
    }
}
