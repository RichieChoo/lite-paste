import AppKit
import SwiftUI
import R1Core

struct ApplicationFilterView: View {
    @Binding var selection: ClipboardApplicationFilter
    @Binding var presented: Bool
    let options: [ClipboardApplicationOption]
    let totalCount: Int
    let cycleType: (Int) -> Void
    let cycleApplication: () -> Void
    let clearApplication: () -> Void
    @State private var query = ""

    private var selectedOption: ClipboardApplicationOption? { options.first { $0.id == selection } }
    private var title: String { selection == .all ? "全部应用" : selectedOption?.title ?? "所选应用" }
    private var matchingOptions: [ClipboardApplicationOption] {
        options.filter { query.isEmpty || $0.title.localizedStandardContains(query) || ($0.source?.bundleIdentifier?.localizedStandardContains(query) ?? false) }
    }

    var body: some View {
        Button { query = ""; presented.toggle() } label: {
            ClipboardSourceIcon(source: selectedOption?.source)
                .frame(width: 19, height: 19)
                .frame(width: 30, height: 30).contentShape(Capsule())
        }.buttonStyle(.plain).modifier(ClipboardControlGlass())
            .overlay { Capsule().strokeBorder(selection == .all ? .clear : Color.accentColor.opacity(0.75), lineWidth: 1.5) }
            .help("按应用筛选 · " + title + " · ⌘⇧G 切换 · ⌥⇧G 清除").accessibilityLabel("按应用筛选")
            .accessibilityValue(title).accessibilityIdentifier("quick.applications")
            .popover(isPresented: $presented, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("来源应用").font(.headline)
                        Spacer()
                        Text("⌘⇧G").font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
                        if selection != .all {
                            Button("清除") { select(.all) }.buttonStyle(.plain).foregroundStyle(Color.accentColor)
                                .help("清除来源筛选 · ⌥⇧G")
                                .accessibilityIdentifier("quick.application.clear")
                        }
                    }
                    TextField("搜索应用", text: $query).textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("quick.application.search")
                    row(title: "全部应用", source: nil, filter: .all, count: totalCount)
                    Divider()
                    ClipboardScrollView(axis: .vertical, resetToken: query, cardWidth: 34,
                                        accessibilityTitle: "来源应用浏览位置") {
                        LazyVStack(spacing: 2) {
                            ForEach(matchingOptions) { option in
                                row(title: option.title, source: option.source, filter: option.id, count: option.count)
                            }
                        }.padding(.trailing, 10)
                    }
                    .frame(height: min(260, CGFloat(matchingOptions.count) * 34))
                }.font(.system(size: 13)).padding(14).frame(width: 260)
                    .background {
                        PanelKeyboardBridge(searchFocused: true) { event, window in
                            if (window.firstResponder as? NSTextView)?.hasMarkedText() == true { return false }
                            let flags = event.modifierFlags
                            let action = CardShortcut.resolve(keyCode: Int(event.keyCode), character: event.charactersIgnoringModifiers,
                                command: flags.contains(.command), shift: flags.contains(.shift), option: flags.contains(.option),
                                control: flags.contains(.control), editingSearch: true)
                            switch action {
                            case .cycleApplication:
                                presented = false; cycleApplication(); return true
                            case .clearApplication:
                                presented = false; clearApplication(); return true
                            case .cycleType(let direction):
                                presented = false; cycleType(direction); return true
                            default: return false
                            }
                        }.frame(width: 0, height: 0)
                    }
            }
    }
    private func row(title: String, source: ClipboardSource?, filter: ClipboardApplicationFilter, count: Int) -> some View {
        Button { select(filter) } label: {
            HStack(spacing: 9) {
                ClipboardSourceIcon(source: source, fallback: filter == .all ? "square.stack" : "app.dashed")
                    .frame(width: 20, height: 20)
                Text(title).lineLimit(1)
                Spacer(minLength: 4)
                Text("\(count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Image(systemName: "checkmark").foregroundStyle(Color.accentColor).opacity(selection == filter ? 1 : 0)
            }.padding(.horizontal, 7).padding(.vertical, 6).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("quick.application." + filter.identifier)
            .accessibilityAddTraits(selection == filter ? .isSelected : [])
    }
    private func select(_ filter: ClipboardApplicationFilter) { selection = filter; presented = false }
}
