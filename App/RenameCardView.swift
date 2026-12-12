import SwiftUI
import R1Core

struct RenameCardView: View {
    @ObservedObject var history: HistoryStore
    let entryID: UUID
    let onClose: () -> Void
    @State private var name: String
    @FocusState private var focused: Bool

    init(history: HistoryStore, entry: ClipboardEntry, onClose: @escaping () -> Void) {
        self.history = history; entryID = entry.id; self.onClose = onClose
        let fallback = entry.kind == .link
            ? URL(string: entry.text.trimmingCharacters(in: .whitespacesAndNewlines))?.host
            : entry.text.components(separatedBy: .newlines).first
        _name = State(initialValue: entry.displayTitle ?? CardTitle.normalize(fallback) ?? "")
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("卡片名称").font(.headline)
            TextField("输入名称", text: $name).textFieldStyle(.roundedBorder).font(.system(size: 14))
                .focused($focused).accessibilityIdentifier("rename.name")
                .onChange(of: name) { _, value in if value.count > 200 { name = String(value.prefix(200)) } }
                .onSubmit(save)
            Text("只更改显示名称，复制的内容不变。留空恢复默认名称。")
                .font(.callout).foregroundStyle(.secondary)
            if let error = history.errorMessage { Text(error).font(.caption).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("取消", action: onClose).keyboardShortcut(.cancelAction)
                Button("保存", action: save).keyboardShortcut(.defaultAction)
                    .disabled(!history.entries.contains { $0.id == entryID })
                    .accessibilityIdentifier("rename.save")
            }
        }.padding(24).frame(width: 460).onAppear { focused = true }.onExitCommand(perform: onClose)
    }
    private func save() { if history.rename(entryID, title: name) { onClose() } }
}
