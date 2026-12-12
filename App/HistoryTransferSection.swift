import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers
import R1Core

@MainActor final class HistoryExportSelection: ObservableObject {
    @Published var period: HistoryExportPeriod? = .all
    var referenceDate = Date()
    @Published var startDate = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
    @Published var endDate = Date()

    var invalidDates: Bool {
        period == nil && Calendar.current.startOfDay(for: startDate) > Calendar.current.startOfDay(for: endDate)
    }
    var range: HistoryExportRange {
        if let period { return period.range(at: referenceDate) }
        let calendar = Calendar.current
        return HistoryExportRange(start: calendar.startOfDay(for: startDate),
            end: calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: endDate)))
    }
}

struct HistoryTransferFailure: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

/// The same atomic, original-byte export is used after the native save panel and in verification.
enum HistoryBackupWriter {
    static func write(_ entries: [ClipboardEntry], to url: URL) throws {
        let data = try HistoryBackup.encode(entries)
        let file = FileWrapper(regularFileWithContents: data)
        var attributes = file.fileAttributes
        attributes[FileAttributeKey.posixPermissions.rawValue] = NSNumber(value: 0o600)
        file.fileAttributes = attributes
        // Coordinate the user-selected destination, including file-provider locations.
        var coordinationError: NSError?
        var writeError: Error?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { destination in
            do { try file.write(to: destination, options: .atomic, originalContentsURL: nil) }
            catch { writeError = error }
        }
        if let coordinationError { throw coordinationError }
        if let writeError { throw writeError }
    }
}

enum HistoryBackupReader {
    static func read(_ url: URL) throws -> Data {
        var coordinationError: NSError?
        var result: Result<Data, Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { source in
            result = Result {
                let values = try source.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
                guard values.isRegularFile == true else { throw HistoryBackupError.invalid }
                guard let size = values.fileSize, size <= HistoryBackup.maximumBytes else { throw HistoryBackupError.tooLarge }
                return try Data(contentsOf: source)
            }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw CocoaError(.fileReadUnknown) }
        return try result.get()
    }
}

/// One chooser at a time, attached to this settings window. Export choices live in
/// NSSavePanel's accessory view, so there is no configuration sheet or nested save sheet.
@MainActor final class HistoryTransferController: NSObject, ObservableObject, NSOpenSavePanelDelegate {
    @Published private(set) var isBusy = false
    @Published private(set) var completion: String?
    @Published var failure: HistoryTransferFailure?
    let selection = HistoryExportSelection()
    private let history: HistoryStore
    private weak var window: NSWindow?
    private var chooser: NSSavePanel?
    private var exportEntries: [ClipboardEntry] = []
    private var accessorySubscription: AnyCancellable?
    private var completionTask: Task<Void, Never>?

    init(history: HistoryStore) { self.history = history }
    func attach(to window: NSWindow?) { self.window = window }
    func cancelChooser() { chooser?.cancel(nil) }

    func chooseImport() {
        guard !isBusy else { return }
        beginOperation()
        let panel = NSOpenPanel()
        panel.title = "导入历史"
        panel.prompt = "导入"
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        present(panel) { [weak self, weak panel] response in
            guard let self else { return }
            let selectedURL = panel?.url
            self.chooser = nil
            guard response == .OK, let url = selectedURL else { self.isBusy = false; return }
            Task { await self.importHistory(from: url) }
        }
    }

    func chooseExport() {
        guard !isBusy, !history.entries.isEmpty else { return }
        beginOperation()
        exportEntries = history.entries
        selection.referenceDate = Date()
        let panel = NSSavePanel()
        panel.title = "导出历史"
        panel.prompt = "导出"
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        let formatter = DateFormatter(); formatter.dateFormat = "yyyyMMdd-HHmmss"
        panel.nameFieldStringValue = "lite-paste-history-\(formatter.string(from: Date())).json"
        panel.delegate = self
        let host = NSHostingView(rootView: HistoryExportOptionsView(selection: selection, entries: exportEntries))
        host.sizingOptions = [.intrinsicContentSize]
        host.setFrameSize(host.fittingSize)
        panel.accessoryView = host
        // NSSavePanel observes accessory frame changes (public AppKit contract).
        // Let SwiftUI update first, then fit the optional custom date rows.
        accessorySubscription = selection.$period.dropFirst().sink { [weak host] _ in
            DispatchQueue.main.async {
                guard let host else { return }
                host.layoutSubtreeIfNeeded()
                host.setFrameSize(host.fittingSize)
            }
        }
        present(panel) { [weak self, weak panel] response in
            guard let self else { return }
            let selectedURL = panel?.url
            self.chooser = nil
            panel?.delegate = nil
            self.accessorySubscription = nil
            let snapshot = self.exportEntries
            self.exportEntries = []
            guard response == .OK, let url = selectedURL else { self.isBusy = false; return }
            let entries = self.selection.range.select(snapshot)
            Task { await self.exportHistory(entries, to: url) }
        }
    }

    func panel(_ sender: Any, validate url: URL) throws {
        if selection.invalidDates {
            throw NSError(domain: "r1.backup", code: 1,
                userInfo: [NSLocalizedDescriptionKey: "结束日期不能早于开始日期。"])
        }
        if selection.range.select(exportEntries).isEmpty {
            throw NSError(domain: "r1.backup", code: 2,
                userInfo: [NSLocalizedDescriptionKey: "所选时间范围内没有记录，请选择其他范围。"])
        }
    }

    private func present(_ panel: NSSavePanel, completion: @escaping (NSApplication.ModalResponse) -> Void) {
        chooser = panel
        if let window, window.isVisible { panel.beginSheetModal(for: window, completionHandler: completion) }
        else { panel.begin(completionHandler: completion) }
    }
    private func beginOperation() {
        completionTask?.cancel()
        completion = nil; failure = nil; isBusy = true
    }
    private func finish(_ message: String) {
        isBusy = false; completion = message
        completionTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(5)) } catch { return }
            self?.completion = nil
        }
    }
    private func report(_ error: Error, title: String) {
        isBusy = false
        failure = HistoryTransferFailure(title: title, message: error.localizedDescription)
    }
    // Internal async operations also allow transactional file verification without UI automation.
    func exportHistory(_ entries: [ClipboardEntry], to url: URL) async {
        beginOperation()
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            try await Task.detached(priority: .userInitiated) { try HistoryBackupWriter.write(entries, to: url) }.value
            finish("备份已导出")
        } catch { report(error, title: "导出失败") }
    }
    func importHistory(from url: URL) async {
        beginOperation()
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try await Task.detached(priority: .userInitiated) {
                try HistoryBackupReader.read(url)
            }.value
            if await history.importHistoryAsync(data) { finish("历史已导入，重复记录已跳过") }
            else {
                isBusy = false
                failure = HistoryTransferFailure(title: "导入失败", message: history.errorMessage ?? "现有记录未更改。")
            }
        } catch { report(error, title: "导入失败") }
    }
}

struct HistoryTransferSection: View {
    @ObservedObject var history: HistoryStore
    @StateObject private var transfer: HistoryTransferController

    init(history: HistoryStore) {
        self.history = history
        _transfer = StateObject(wrappedValue: HistoryTransferController(history: history))
    }
    var body: some View {
        HStack(spacing: 8) {
            Text("历史备份").font(.system(size: 14, weight: .medium))
            Spacer()
            if transfer.isBusy {
                ProgressView().controlSize(.small).accessibilityLabel("正在处理备份")
            } else if let completion = transfer.completion {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    .help(completion).accessibilityLabel(completion)
            }
            Button("导入…", action: transfer.chooseImport)
                .disabled(transfer.isBusy).accessibilityIdentifier("settings.importHistory")
            Button("导出…", action: transfer.chooseExport)
                .disabled(transfer.isBusy || history.entries.isEmpty)
                .accessibilityIdentifier("settings.exportHistory")
        }
        .background(HistoryTransferWindowReader(attach: transfer.attach))
        .onDisappear(perform: transfer.cancelChooser)
        .alert(item: $transfer.failure) { failure in
            Alert(title: Text(failure.title), message: Text(failure.message), dismissButton: .default(Text("好")))
        }
    }
}

/// Only the user's meaningful choice and the matching record count appear in the save panel.
struct HistoryExportOptionsView: View {
    @ObservedObject var selection: HistoryExportSelection
    let entries: [ClipboardEntry]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("时间范围", selection: $selection.period) {
                ForEach(HistoryExportPeriod.allCases, id: \.rawValue) { Text($0.title).tag(Optional($0)) }
                Text("自定义日期").tag(Optional<HistoryExportPeriod>.none)
            }.accessibilityIdentifier("settings.exportRange")
            if selection.period == nil {
                DatePicker("开始日期", selection: $selection.startDate, displayedComponents: .date)
                    .accessibilityIdentifier("settings.exportStart")
                DatePicker("结束日期", selection: $selection.endDate, displayedComponents: .date)
                    .accessibilityIdentifier("settings.exportEnd")
            }
            if selection.invalidDates {
                Text("结束日期不能早于开始日期。").font(.caption).foregroundStyle(.red)
            } else {
                Text("\(selection.range.select(entries).count) 条记录 · 保留完整原图")
                    .font(.caption).foregroundStyle(.secondary)
                    .help("JSON 备份未加密。自定义日期包含结束当天；文件卡片仅备份引用，不包含源文件。")
            }
        }.padding(.vertical, 12).frame(width: 360)
    }
}

/// Reads only its own settings view's window; never inspects other applications.
private struct HistoryTransferWindowReader: NSViewRepresentable {
    let attach: (NSWindow?) -> Void
    func makeNSView(context: Context) -> Reader { Reader(attach: attach) }
    func updateNSView(_ view: Reader, context: Context) { view.attach = attach; attach(view.window) }
    final class Reader: NSView {
        var attach: (NSWindow?) -> Void
        init(attach: @escaping (NSWindow?) -> Void) { self.attach = attach; super.init(frame: .zero) }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); attach(window) }
    }
}
