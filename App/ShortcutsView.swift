import SwiftUI

struct ShortcutsView: View {
    let onClose: () -> Void
    private let shortcuts: [(String, String)] = [
        ("打开 / 关闭剪贴板", "⌘ ⇧ V"),
        ("设置与权限", "⌘ ,"),
        ("快捷键说明", "⌘ ?"),
        ("带格式粘贴", "Return / 单击"),
        ("纯文本粘贴", "⇧ Return"),
        ("面板内快速粘贴第 1–9 张", "⌘ 1–9"),
        ("快速纯文本粘贴", "⌘ ⇧ 1–9"),
        ("复制单张卡片", "⌘ C"),
        ("重命名单张卡片", "⌘ R"),
        ("收藏 / 取消收藏", "⌘ D"),
        ("切换收藏筛选", "⌘ ⇧ D"),
        ("选择上一张 / 下一张", "← / →"),
        ("选择首张 / 末张", "⌘ ↑ / ⌘ ↓"),
        ("连续多选", "⇧ ← / ⇧ →"),
        ("全选当前结果", "⌘ A"),
        ("离散 / 连续多选", "⌘ 点击 / ⇧ 点击"),
        ("删除选中卡片", "⌫"),
        ("搜索 / 展开筛选", "⌘ F"),
        ("下一类型 / 上一类型", "Tab / ⇧ Tab"),
        ("切换来源应用", "⌘ ⇧ G"),
        ("清除来源应用筛选", "⌥ ⇧ G"),
        ("从搜索回到卡片", "↓"),
        ("关闭面板", "Esc")
    ]
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Label("快捷键", systemImage: "keyboard").font(.title2.bold())
            Text("授权后，取用卡片自动复制并粘贴到原应用。").foregroundStyle(.secondary)
            ScrollView {
                HStack(alignment: .top, spacing: 28) {
                    let middle = (shortcuts.count + 1) / 2
                    shortcutColumn(0..<middle)
                    shortcutColumn(middle..<shortcuts.count)
                }
                .textSelection(.enabled)
            }
            Text("卡片操作按键仅在面板内生效；收起后重复粘贴用 ⌘V。Tab 清除来源和收藏，⌘⇧G 退出收藏。多选可收藏或删除，最多 20 张文字或链接卡片可整理成摘录。无法转纯文本时保留原格式。搜索框内 ⌘A、⌘C 和删除键保留文字编辑功能。")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack { Spacer(); Button("完成", action: onClose).keyboardShortcut(.defaultAction) }
        }.padding(28).frame(minWidth: 820).onExitCommand(perform: onClose)
    }
    private func shortcutColumn(_ indices: Range<Int>) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 14) {
            ForEach(indices, id: \.self) { index in
                GridRow {
                    Text(shortcuts[index].0).font(.system(size: 14)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(shortcuts[index].1).font(.system(size: 14, design: .monospaced))
                        .fixedSize().frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
