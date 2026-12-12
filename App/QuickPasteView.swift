import SwiftUI
import AppKit
import R1Core
import UniformTypeIdentifiers

struct QuickPasteView: View {
    @ObservedObject var history: HistoryStore
    @ObservedObject var monitor: ClipboardMonitor
    let isolatedDemo: Bool
    let shortcutMessage: String?
    let layout: QuickPanelLayout
    let compactTypeTabs: Bool
    let initialSelectionID: UUID?
    let requestRename: (ClipboardEntry) -> Void
    let requestTitleRefresh: (ClipboardEntry) -> Void
    let requestClear: () -> Void
    let pasteEntry: (ClipboardEntry, ClipboardPasteStyle) -> Void
    let dismiss: () -> Void
    var requestFileAccess: ((ClipboardEntry) -> Void)? = nil
    var presentationID = 0
    var requestShortcuts: () -> Void = {}
    var requestExcerptDraft: (([ClipboardExcerpt]) -> Void)? = nil
    @State private var query = ""
    @State private var filtersPresented = false
    @State private var favoritesOnly = false
    @State private var typeFilter = ClipboardTypeFilter.all
    @State private var applicationFilter = ClipboardApplicationFilter.all
    @State private var applicationFilterPresented = false
    @State private var selection: UUID?
    @State private var selectedIDs: Set<UUID> = []
    @State private var selectionAnchor: UUID?
    @State private var isTakingCard = false
    @State private var copyFailure: String?
    @FocusState private var searchFocused: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var results: ClipboardHistoryResults {
        history.results(query: query, favoritesOnly: favoritesOnly, kind: typeFilter.kind, application: applicationFilter)
    }
    private var items: [ClipboardEntry] { results.entries }
    private var selected: ClipboardEntry? {
        guard selectedIDs.count == 1 else { return nil }
        guard let id = selectedIDs.first, let index = results.positions[id] else { return nil }
        return items[index]
    }
    private var allSelectedAreFavorites: Bool {
        !selectedIDs.isEmpty && selectedIDs.allSatisfy { id in
            results.positions[id].map { items[$0].isFavorite } ?? false
        }
    }
    private var canComposeExcerpt: Bool {
        guard requestExcerptDraft != nil, (1...ClipboardExcerpt.maximumCount).contains(selectedIDs.count) else { return false }
        return selectedIDs.allSatisfy { id in
            guard let index = results.positions[id] else { return false }
            let entry = items[index]
            return entry.kind == .text || entry.kind == .link
        }
    }
    private var resultContext: [String] {
        [query, typeFilter.rawValue, applicationFilter.identifier, favoritesOnly ? "favorites" : "all"]
    }
    private var visibleSelection: UUID? {
        guard !selectedIDs.isEmpty else { return nil }
        if let selection, selectedIDs.contains(selection), results.positions[selection] != nil { return selection }
        return results.ids.first(where: selectedIDs.contains)
    }

    var panelError: String? {
        if let error = history.errorMessage { return error }
        if let copyFailure { return copyFailure }
        if !isolatedDemo, let status = monitor.captureIssue { return status }
        return shortcutMessage
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if items.isEmpty {
                emptyResults
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle()).onTapGesture { searchFocused = true }
            } else {
                ClipboardResultStrip(results: results, selectedID: visibleSelection,
                    selectedIDs: selectedIDs, followsSelection: !isTakingCard,
                    hasFooter: panelError != nil || AppDistribution.isStore,
                    presentationID: presentationID, presentationSelectionID: initialSelectionID,
                    layout: layout, context: resultContext) { entry, number in
                        AnyView(card(entry, quickNumber: number))
                    }.equatable()
                .simultaneousGesture(TapGesture().onEnded { focusCards() })
                .accessibilityIdentifier("quick.cardStrip")
            }
            if let message = panelError {
                Text(message).font(.caption).foregroundStyle(.red)
                    .lineLimit(items.isEmpty ? 2 : 1).padding(.horizontal, 20).padding(.bottom, 3)
                    .layoutPriority(1)
            } else if AppDistribution.isStore {
                Text("单击或 Return 自动复制并粘贴；首次使用请在“设置与权限”中授权。")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1).padding(.bottom, 3)
                    .accessibilityIdentifier("store.pasteHint")
            }
        }
        .background {
            ClipboardPanelGlass().ignoresSafeArea().contentShape(Rectangle())
                .onTapGesture { if items.isEmpty { searchFocused = true } else { focusCards() } }
        }
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 24, bottomLeadingRadius: 0,
                                         bottomTrailingRadius: 0, topTrailingRadius: 24, style: .continuous))
        .background {
            PanelKeyboardBridge(searchFocused: searchFocused) { event, window in
                let editor = window.firstResponder as? NSTextView
                let editingSearch = searchFocused || editor?.isFieldEditor == true
                // Return/arrows/Tab belong to the input method while composing.
                // Autofocus must never paste a card instead of committing text.
                if editor?.hasMarkedText() == true { return false }
                let flags = event.modifierFlags
                guard let action = CardShortcut.resolve(keyCode: Int(event.keyCode),
                    character: event.charactersIgnoringModifiers, command: flags.contains(.command),
                    shift: flags.contains(.shift), option: flags.contains(.option),
                    control: flags.contains(.control), editingSearch: editingSearch,
                    searchIsEmpty: query.isEmpty && (editor?.string.isEmpty ?? true),
                    hasFilters: typeFilter != .all || applicationFilter != .all || favoritesOnly) else { return false }
                switch action {
                case .dismiss: dismiss()
                case .shortcuts: requestShortcuts()
                case .search:
                    if editingSearch { filtersPresented = true } else { focusSearch(in: window) }
                case .cycleType(let direction):
                    cycleType(direction)
                case .cycleApplication: cycleApplication()
                case .clearApplication: clearApplication()
                case .clearFilters:
                    typeFilter = .all; applicationFilter = .all; favoritesOnly = false
                    filtersPresented = false; applicationFilterPresented = false
                    searchFocused = true
                case .focusCards:
                    if !items.isEmpty { focusCards(in: window) }
                case .first:
                    focusForNavigation(in: window); if let first = items.first { chooseSingle(first) }
                case .last:
                    focusForNavigation(in: window); if let last = items.last { chooseSingle(last) }
                case .selectAll:
                    selectedIDs = Set(results.ids)
                    reconcileSelection()
                case .copy: copySelected()
                case .favorite: toggleFavorites(selectedIDs)
                case .rename: if let selected { requestRename(selected) }
                case .toggleFavorites:
                    favoritesOnly.toggle()
                    filtersPresented = false
                    searchFocused = true
                case .delete:
                    // The first deletion can immediately select a different card.
                    if !event.isARepeat { deleteCards(selectedIDs) }
                case .paste(let style):
                    if editor?.isFieldEditor != true || editor?.string == query { pasteSelected(style: style) }
                case .quickPaste(let index, let style):
                    if editor?.isFieldEditor == true, editor?.string != query { return true }
                    if selectedIDs.count <= 1, items.indices.contains(index) {
                        take(items[index], style: style)
                    }
                case .move(let direction, let extending):
                    guard !items.isEmpty else { return false }
                    guard !editingSearch || query.isEmpty || editor != nil else { return false }
                    let range = editor?.selectedRange() ?? NSRange(location: 0, length: 0)
                    guard QuickAccessSelection.arrowNavigatesCards(direction: direction, isEditingText: editingSearch,
                        textLength: (editor?.string ?? query).utf16.count, caret: range.location, selectionLength: range.length) else { return false }
                    focusForNavigation(in: window); move(direction, extending: extending)
                }
                return true
            }.frame(width: 0, height: 0)
        }
        .frame(minWidth: 800, minHeight: 230)
         .onChange(of: presentationID, initial: true) { _, _ in
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                query = ""
                filtersPresented = false
                favoritesOnly = false
                typeFilter = .all
                applicationFilter = .all
                applicationFilterPresented = false
                isTakingCard = false
                copyFailure = nil
                selection = nil
                selectedIDs = []
                selectionAnchor = nil
                if let first = history.entries.first(where: { $0.id == initialSelectionID }) ?? history.entries.first { chooseSingle(first) }
                searchFocused = true
            }
        }
        .onChange(of: ObjectIdentifier(results)) { _, _ in
            selectedIDs.formIntersection(results.ids)
            if selectedIDs.isEmpty, let first = items.first { chooseSingle(first) }
            else { reconcileSelection() }
            if items.isEmpty { searchFocused = true }
        }
        .onChange(of: query) { _, value in
            // Normal searches select the first match. An explicit selection
            // restored after rename/file authorization may survive clearing.
            if value.isEmpty, let initialSelectionID, selection == initialSelectionID { return }
            if let first = items.first { chooseSingle(first) }
            else { selection = nil; selectedIDs = []; selectionAnchor = nil }
        }
        .onChange(of: selectedIDs) { _, _ in copyFailure = nil }
        .onChange(of: applicationFilter) { _, _ in searchFocused = true }
        .onChange(of: favoritesOnly) { _, _ in searchFocused = true }
        .onExitCommand { dismiss() }
    }

    @ViewBuilder private var emptyResults: some View {
        if favoritesOnly {
            ContentUnavailableView("没有匹配的收藏", systemImage: "star",
                description: Text("点击工具栏的星标或按 ⌘⇧D，关闭「只看收藏」。"))
        } else if history.entries.isEmpty {
            if history.errorMessage != nil {
                ContentUnavailableView("历史记录暂不可用", systemImage: "rectangle.stack")
            } else if !isolatedDemo && !monitor.isMonitoring {
                ContentUnavailableView("采集未开启", systemImage: "rectangle.stack")
            } else {
                ContentUnavailableView("还没有片段", systemImage: "rectangle.stack",
                    description: Text("复制内容后会显示在这里。"))
            }
        } else {
            ContentUnavailableView("没有匹配内容", systemImage: "rectangle.stack",
                description: Text("试试其他应用、类型或关键词。"))
        }
    }

    private var header: some View { headerContent }

    private var headerContent: some View {
        GeometryReader { geometry in
            ZStack {
                let expandedWidth = min(480, max(240, geometry.size.width - 720))
                let searchWidth = isSearchExpanded ? expandedWidth : min(220, expandedWidth * 0.65)
                HStack(spacing: 0) {
                    // Center search when there is room. Only the leading space
                    // gives way when the controls would cover the close button.
                    Spacer(minLength: 0).frame(maxWidth: (geometry.size.width - searchWidth) / 2)
                    searchBar(expandedWidth: expandedWidth)
                        .frame(width: searchWidth)
                    quickOptions.fixedSize().padding(.leading, 14)
                }
                .padding(.trailing, 42)
                .frame(maxWidth: .infinity, alignment: .leading)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.20), value: isSearchExpanded)
                HStack {
                    HStack(spacing: 7) {
                        if compactTypeTabs && selectedIDs.count > 1 {
                            Text("已选 \(selectedIDs.count) / \(items.count)")
                                .monospacedDigit().fontWeight(.medium)
                                .accessibilityLabel("已选 \(selectedIDs.count) 项，共 \(items.count) 项")
                        } else {
                            Text("剪贴板").fontWeight(.medium)
                            Text("\(items.count)").monospacedDigit().foregroundStyle(.tertiary)
                        }
                        if isolatedDemo { Text("演示").foregroundStyle(.tertiary) }
                    }.font(.system(size: 12)).foregroundStyle(.primary.opacity(0.78))
                    Spacer(minLength: 0)
                    toolbarButton("关闭", icon: "xmark", id: "quick.close", action: dismiss)
                        .foregroundStyle(.secondary)
                }
            }
        }.frame(height: 32).padding(.horizontal, 20).padding(.vertical, 6)
    }

    private var isSearchExpanded: Bool {
        searchFocused || !query.isEmpty || typeFilter != .all || applicationFilter != .all || favoritesOnly
    }

    private func searchBar(expandedWidth: CGFloat) -> some View {
        HStack(spacing: expandedWidth < 300 ? 5 : 9) {
            Image(systemName: "magnifyingglass").font(.system(size: 14, weight: .medium))
                .foregroundStyle(.secondary)
            if typeFilter != .all {
                Text(typeTitle)
                    .font(.system(size: 11, weight: .medium)).padding(.horizontal, 7).padding(.vertical, 3)
                    .background(.primary.opacity(0.07), in: Capsule())
                    .fixedSize().accessibilityIdentifier("quick.filter.type")
            }
            if applicationFilter != .all {
                Text(history.applicationOptions.first { $0.id == applicationFilter }?.title ?? "所选应用")
                    .font(.system(size: 11, weight: .medium)).lineLimit(1).truncationMode(.middle)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(.primary.opacity(0.07), in: Capsule())
                    .frame(minWidth: 24, maxWidth: 140)
                    .accessibilityIdentifier("quick.filter.application")
            }
            if favoritesOnly {
                Image(systemName: "star.fill").font(.system(size: 11))
                    .foregroundStyle(.secondary).accessibilityLabel("只看收藏")
            }
            TextField("搜索剪贴板", text: $query).textFieldStyle(.plain)
                .font(.system(size: 14)).frame(minWidth: 50).focused($searchFocused)
                .accessibilityIdentifier("quick.search").onSubmit { pasteSelected() }
        }.padding(.leading, 12).padding(.trailing, query.isEmpty ? 45 : 70).frame(width: expandedWidth, height: 32)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading).clipped()
            .mask {
                HStack(spacing: 0) {
                    Rectangle()
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 8)
                    Color.clear.frame(width: query.isEmpty ? 36 : 62)
                }
            }
            .overlay(alignment: .trailing) { searchActions.padding(.trailing, 10) }
            .frame(height: 32)
            .background {
                if reduceTransparency { Capsule().fill(Color(nsColor: .controlBackgroundColor)) }
                else { Capsule().fill(.regularMaterial) }
            }
            .overlay { Capsule().strokeBorder(.primary.opacity(0.16), lineWidth: 0.75) }
            .overlay { Capsule().strokeBorder(searchFocused ? Color.accentColor.opacity(0.65) : .clear, lineWidth: 1.5) }
    }

    private var searchActions: some View {
        HStack(spacing: 6) {
            if !query.isEmpty {
                Button { query = ""; searchFocused = true } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }.buttonStyle(.plain).help("清除搜索").accessibilityLabel("清除搜索")
            }
            Button { filtersPresented.toggle() } label: {
                Image(systemName: "line.3.horizontal.decrease")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(typeFilter == .all ? Color.secondary : Color.accentColor)
                    .frame(width: 22, height: 24).contentShape(Rectangle())
            }.buttonStyle(.plain).help("搜索筛选 · ⌘F")
                .accessibilityLabel("筛选").accessibilityIdentifier("quick.filters")
                .popover(isPresented: $filtersPresented, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("内容类型").font(.caption).foregroundStyle(.secondary)
                        ForEach([("all", "全部类型", "square.stack"), ("text", "文本", "text.alignleft"), ("link", "链接", "link"), ("image", "图片", "photo"), ("file", "文件", "doc")], id: \.0) { value, title, icon in
                            Button {
                                if let type = ClipboardTypeFilter(rawValue: value) { selectType(type) }
                                filtersPresented = false
                            } label: {
                                HStack(spacing: 9) {
                                    Image(systemName: icon).frame(width: 18)
                                    Text(title)
                                    Spacer()
                                    if typeFilter.rawValue == value { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
                                }.padding(.horizontal, 9).padding(.vertical, 7).contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityIdentifier("quick.kind.\(value)")
                        }
                    }.font(.system(size: 13)).padding(10).frame(width: 170)
                }
        }
    }

    private var quickOptions: some View {
        HStack(spacing: 6) {
            HStack(spacing: 2) {
                ForEach([("all", "全部", "square.stack"), ("text", "文本", "text.alignleft"), ("link", "链接", "link"), ("image", "图片", "photo"), ("file", "文件", "doc")], id: \.0) { value, title, icon in
                    Button {
                        if let type = ClipboardTypeFilter(rawValue: value) { selectType(type) }
                    } label: {
                        Group {
                            if compactTypeTabs { Image(systemName: icon).frame(width: 30) }
                            else { Text(title).padding(.horizontal, 8) }
                        }.font(.system(size: 14)).frame(height: 30)
                            .background(.primary.opacity(typeFilter.rawValue == value ? 0.09 : 0), in: Capsule())
                            .contentShape(Capsule())
                    }.buttonStyle(.plain).help("\(title) · Tab / ⇧Tab 切换类型").accessibilityLabel(title).accessibilityIdentifier("quick.type.\(value)")
                        .accessibilityAddTraits(typeFilter.rawValue == value ? .isSelected : [])
                }
            }.modifier(ClipboardControlGlass())
            Button { favoritesOnly.toggle() } label: {
                Image(systemName: favoritesOnly ? "star.fill" : "star")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(favoritesOnly ? Color.orange : Color.primary.opacity(0.85))
                    .frame(width: 30, height: 30).contentShape(Capsule())
            }.buttonStyle(.plain).modifier(ClipboardControlGlass())
                .help("切换收藏筛选 · ⌘⇧D").accessibilityLabel("只看收藏")
                .accessibilityIdentifier("quick.favorites")
                .accessibilityAddTraits(favoritesOnly ? .isSelected : [])
            ApplicationFilterView(selection: $applicationFilter, presented: $applicationFilterPresented,
                                  options: applicationFilterPresented || applicationFilter != .all ? history.applicationOptions : [],
                                  totalCount: history.entries.count,
                                  cycleType: cycleType, cycleApplication: cycleApplication, clearApplication: clearApplication)
            if requestExcerptDraft != nil {
                toolbarButton(String(localized: "Compose Excerpt"), icon: "square.and.pencil", id: "quick.composeExcerpt") {
                    composeExcerpt()
                }
                .disabled(!canComposeExcerpt)
                .help(Text("Select up to 20 text or link cards with Command-click, then compose an excerpt."))
            }
            if selectedIDs.count > 1 && !compactTypeTabs {
                Text("\(selectedIDs.count) 项").font(.system(size: 11)).foregroundStyle(.secondary)
                toolbarButton("删除选中卡片", icon: "trash", id: "quick.delete") { [targets = selectedIDs] in
                    deleteCards(targets)
                }
            }
            Menu {
                let targets = selectedIDs
                Button("复制") { if targets == selectedIDs { copySelected() } }.disabled(selected == nil)
                    .keyboardShortcut("c", modifiers: .command)
                    .accessibilityIdentifier("quick.copy")
                Button(AppDistribution.takeTitle) { if targets == selectedIDs { pasteSelected(style: .formatted) } }.disabled(selected == nil)
                    .keyboardShortcut(.return, modifiers: [])
                    .accessibilityIdentifier("quick.paste")
                Button(AppDistribution.plainTitle) { if targets == selectedIDs { pasteSelected(style: .plain) } }
                    .disabled(selected == nil).keyboardShortcut(.return, modifiers: .shift)
                    .accessibilityIdentifier("quick.pastePlain")
                Button("重命名…") { if targets == selectedIDs, let selected { requestRename(selected) } }
                    .disabled(selected == nil).keyboardShortcut("r", modifiers: .command)
                    .accessibilityIdentifier("quick.rename")
                if let selected, selected.kind == .link {
                    Button("获取网页标题") { requestTitleRefresh(selected) }
                }
                Divider()
                Button(favoritesOnly ? "关闭只看收藏" : "只看收藏") { favoritesOnly.toggle() }
                    .keyboardShortcut("d", modifiers: [.command, .shift])
                Button("切换来源应用", action: cycleApplication)
                    .keyboardShortcut("g", modifiers: [.command, .shift])
                Button("清除来源应用筛选", action: clearApplication)
                    .keyboardShortcut("g", modifiers: [.option, .shift])
                Button(allSelectedAreFavorites ? "取消收藏选中卡片" : "收藏选中卡片") { toggleFavorites(targets) }
                    .disabled(selectedIDs.isEmpty).keyboardShortcut("d", modifiers: .command)
                Button("删除选中卡片", role: .destructive) { deleteCards(targets) }
                    .disabled(selectedIDs.isEmpty).keyboardShortcut(.delete, modifiers: [])
                Button("清空历史…", role: .destructive, action: requestClear)
                    .disabled(history.entries.isEmpty).accessibilityIdentifier("clearHistory")
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 15, weight: .medium))
                    .frame(width: 30, height: 30).contentShape(Capsule())
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().frame(width: 30, height: 30)
                .modifier(ClipboardControlGlass()).help("更多操作").accessibilityLabel("更多操作").accessibilityIdentifier("quick.actions")
        }.foregroundStyle(.primary.opacity(0.85))
    }

    private func toolbarButton(_ title: String, icon: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 13, weight: .medium))
                .frame(width: 30, height: 30).contentShape(Capsule())
        }.buttonStyle(.plain).modifier(ClipboardControlGlass()).help(title).accessibilityLabel(title).accessibilityIdentifier(id)
    }

    private func chooseSingle(_ entry: ClipboardEntry) {
        selection = entry.id; selectedIDs = [entry.id]; selectionAnchor = entry.id
    }
    private func reconcileSelection() {
        // Filtering or ⌘-click can remove the navigation target or the range anchor.
        guard !selectedIDs.isEmpty else {
            selection = nil
            selectionAnchor = nil
            return
        }
        if selection.map(selectedIDs.contains) != true {
            selection = results.ids.first(where: selectedIDs.contains)
        }
        if selectionAnchor.map(selectedIDs.contains) != true { selectionAnchor = selection }
    }
    private func choose(_ entry: ClipboardEntry) {
        let flags = NSApp.currentEvent?.modifierFlags ?? []
        let mode: CardSelectionMode = flags.contains(.shift) ? .range : flags.contains(.command) ? .toggle : .replace
        if mode == .replace, selectedIDs.count <= 1 { take(entry, style: .formatted); return }
        selectedIDs = QuickAccessSelection.select(in: results.ids, current: selectedIDs,
            clicked: entry.id, anchor: selectionAnchor, mode: mode)
        if selectedIDs.contains(entry.id) {
            selection = entry.id
            if mode != .range || selectionAnchor == nil { selectionAnchor = entry.id }
        } else {
            reconcileSelection()
        }
        focusCards()
    }
    private func move(_ step: Int, extending: Bool = false) {
        guard !results.ids.isEmpty else { return }
        let index = selection.flatMap { results.positions[$0] }
        let next = results.ids[index.map { max(0, min(results.ids.count - 1, $0 + step)) } ?? 0]
        if extending {
            selectedIDs = QuickAccessSelection.select(in: results.ids, current: selectedIDs, clicked: next,
                                                     anchor: selectionAnchor ?? selection, mode: .range)
            if selectionAnchor == nil { selectionAnchor = selection ?? next }
        } else { selectedIDs = [next]; selectionAnchor = next }
        selection = next
    }

    private func focusForNavigation(in window: NSWindow) {
        // Empty search is a keyboard command surface as well as a text field:
        // keep its editor ready so typing after navigation starts searching.
        if query.isEmpty || items.isEmpty { searchFocused = true }
        else { focusCards(in: window) }
    }
    private func focusCards(in window: NSWindow? = nil) {
        searchFocused = false
        guard let window = window ?? NSApp.keyWindow else { return }
        func navigationView(_ view: NSView) -> PanelCardFocusView? {
            if let focus = view as? PanelCardFocusView { return focus }
            return view.subviews.lazy.compactMap { navigationView($0) }.first
        }
        let focus = window.contentView.flatMap { navigationView($0) }
        focus?.prefersCardFocus = true
        window.makeFirstResponder(focus)
    }
    private func focusSearch(in window: NSWindow) {
        searchFocused = true
        func editableField(_ view: NSView) -> NSTextField? {
            if let field = view as? NSTextField, field.isEditable { return field }
            return view.subviews.lazy.compactMap { editableField($0) }.first
        }
        if let content = window.contentView, let field = editableField(content) {
            window.makeFirstResponder(field)
        }
    }
    private func pasteSelected(style: ClipboardPasteStyle = .formatted) {
        if let selected { take(selected, style: style) }
    }
    private func take(_ entry: ClipboardEntry, style: ClipboardPasteStyle) {
        guard selectedIDs.count <= 1, let index = results.positions[entry.id] else { return }
        let current = items[index]
        isTakingCard = true
        chooseSingle(current)
        focusCards()
        pasteEntry(current, style)
    }
    private func copySelected() {
        guard let selected else { return }
        if monitor.copy(selected, preserveFormatting: true) {
            copyFailure = nil
            dismiss()
        } else {
            copyFailure = monitor.statusMessage
        }
    }
    private func composeExcerpt() {
        guard canComposeExcerpt else { return }
        let indices = selectedIDs.compactMap { results.positions[$0] }.sorted()
        let excerpts = indices.compactMap { ClipboardExcerpt(items[$0]) }
        guard excerpts.count == indices.count else { return }
        requestExcerptDraft?(excerpts)
    }
    private func matchesVisibleSelection(_ ids: Set<UUID>) -> Bool {
        // Menu actions may arrive after the selection or filter has changed.
        guard !ids.isEmpty, ids == selectedIDs else { return false }
        let positions = results.positions
        return ids.allSatisfy { positions[$0] != nil }
    }
    private func toggleFavorites(_ ids: Set<UUID>) {
        guard matchesVisibleSelection(ids) else { return }
        Task { await history.toggleFavoritesAsync(ids) }
    }
    private func deleteCards(_ ids: Set<UUID>) {
        guard matchesVisibleSelection(ids) else { return }
        history.delete(ids)
    }

    private func selectType(_ type: ClipboardTypeFilter) {
        typeFilter = type
        if type == .image { query = "" }
        if type == .all { favoritesOnly = false }
        searchFocused = true
    }

    private func cycleType(_ direction: Int) {
        applicationFilterPresented = false
        favoritesOnly = false
        applicationFilter = .all
        selectType(typeFilter.advanced(by: direction))
        filtersPresented = false
        searchFocused = true
    }
    private func cycleApplication() {
        applicationFilterPresented = false
        favoritesOnly = false
        applicationFilter = applicationFilter.advanced(in: history.applicationOptions)
        filtersPresented = false
        searchFocused = true
    }
    private func clearApplication() {
        applicationFilterPresented = false
        applicationFilter = .all
        filtersPresented = false
        searchFocused = true
    }

    private var typeTitle: String {
        ["text": "文本", "link": "链接", "image": "图片", "file": "文件"][typeFilter.rawValue] ?? "全部"
    }
    private func label(_ entry: ClipboardEntry) -> (title: String, icon: String) {
        switch entry.kind {
        case .image: return ("图片", "photo")
        case .file: return ("文件", "doc")
        case .link: return ("链接", "link")
        case .text: return ("文本", "text.alignleft")
        }
    }
    private func card(_ entry: ClipboardEntry, quickNumber: Int?) -> some View {
        return Button { choose(entry) } label: {
            ClipboardCardFace(entry: entry, title: label(entry).title, symbol: label(entry).icon,
                code: false, selected: selectedIDs.contains(entry.id),
                quickNumber: quickNumber, layout: layout, contentRevision: ObjectIdentifier(results))
        }.buttonStyle(.plain)
            .contextMenu {
                if let targets = QuickAccessSelection.batchMenuTargets(for: entry.id, selected: selectedIDs) {
                    Button(allSelectedAreFavorites ? "取消收藏" : "收藏") {
                        toggleFavorites(targets)
                    }.keyboardShortcut("d", modifiers: .command)
                    Button("删除", role: .destructive) {
                        deleteCards(targets)
                    }.keyboardShortcut(.delete, modifiers: [])
                } else if selectedIDs.count <= 1 {
                    Button(AppDistribution.takeTitle) { take(entry, style: .formatted) }.keyboardShortcut(.return, modifiers: [])
                    Button(AppDistribution.plainTitle) { take(entry, style: .plain) }.keyboardShortcut(.return, modifiers: .shift)
                    if entry.kind == .file, let requestFileAccess {
                        Button("重新选择文件…") { requestFileAccess(entry) }
                    }
                    Divider()
                    Button("重命名…") { chooseSingle(entry); requestRename(entry) }
                        .keyboardShortcut("r", modifiers: .command)
                    if entry.kind == .link {
                        Button("获取网页标题") { requestTitleRefresh(entry) }
                    }
                }
            }
            .accessibilityIdentifier("quick.card-\(entry.id.uuidString)")
            .accessibilityLabel("\(label(entry).title)，\(entry.displayTitle ?? "")，来源：\(entry.source?.name ?? "未知来源")：\(entry.text.prefix(100))")
            .accessibilityAddTraits(selectedIDs.contains(entry.id) ? .isSelected : [])
    }
}

/// Focus/toolbar changes stop at this boundary. Only a new result snapshot,
/// selection, presentation or layout can rebuild the lazy card collection.
private struct ClipboardResultStrip: View, Equatable {
    let results: ClipboardHistoryResults
    let selectedID: UUID?
    let selectedIDs: Set<UUID>
    let followsSelection: Bool
    let hasFooter: Bool
    let presentationID: Int
    let presentationSelectionID: UUID?
    let layout: QuickPanelLayout
    let context: [String]
    let card: (ClipboardEntry, Int?) -> AnyView

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.results === rhs.results && lhs.selectedID == rhs.selectedID &&
        lhs.selectedIDs == rhs.selectedIDs && lhs.followsSelection == rhs.followsSelection &&
        lhs.hasFooter == rhs.hasFooter &&
        lhs.presentationID == rhs.presentationID && lhs.presentationSelectionID == rhs.presentationSelectionID &&
        lhs.layout == rhs.layout && lhs.context == rhs.context
    }
    var body: some View {
        ClipboardScrollView(selectedID: selectedID, selectedIndex: selectedID.flatMap { results.positions[$0] },
                            followsSelection: followsSelection,
                            resetToken: String(presentationID),
                            presentationSelectionID: presentationSelectionID.flatMap { id in
                                results.positions[id].flatMap { $0 > 0 ? id : nil }
                            }, cardWidth: layout.cardWidth) {
            LazyHStack(spacing: 16) {
                ForEach(results.entries) { entry in
                    let index = results.positions[entry.id] ?? 9
                    card(entry, index < 9 ? index + 1 : nil)
                }
            }.scrollTargetLayout().padding(.vertical, hasFooter ? 4 : 8)
        }
        // Keep 20pt in the native scroll content rather than the focus-scrollable stack.
        .contentMargins(.horizontal, 20, for: .scrollContent)
        .id(context)
        // Search/header animations must not propagate into the card strip.
        .transaction { $0.animation = nil }
    }
}
