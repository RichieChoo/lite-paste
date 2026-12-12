import SwiftUI
import R1Core

struct ExcerptDraftView: View {
    let copy: (String) -> Bool
    @State private var excerpts: [ClipboardExcerpt]
    @State private var selectedID: UUID?
    @State private var includeSources = true
    @State private var editedDraft: String?
    @State private var copySucceeded: Bool?

    init(excerpts: [ClipboardExcerpt], copy: @escaping (String) -> Bool) {
        self.copy = copy
        _excerpts = State(initialValue: excerpts)
        _selectedID = State(initialValue: excerpts.first?.id)
    }

    private var selectedIndex: Int? { excerpts.firstIndex { $0.id == selectedID } }
    private var canMoveUp: Bool { (selectedIndex ?? 0) > 0 }
    private var canMoveDown: Bool { selectedIndex.map { $0 < excerpts.count - 1 } ?? false }
    private var draft: String {
        editedDraft ?? ClipboardExcerpt.assemble(excerpts, includeSources: includeSources)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Source Cards").font(.headline)
                    List(excerpts, selection: $selectedID) { excerpt in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(excerpt.text).lineLimit(2)
                            if let source = excerpt.source {
                                Text(source).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }.padding(.vertical, 3).tag(excerpt.id)
                    }
                    .accessibilityIdentifier("excerpt.sources")
                    HStack(spacing: 6) {
                        Button { move(-1) } label: { Image(systemName: "arrow.up") }
                            .accessibilityLabel("Move Up").help("Move Up").disabled(!canMoveUp)
                            .accessibilityIdentifier("excerpt.moveUp")
                        Button { move(1) } label: { Image(systemName: "arrow.down") }
                            .accessibilityLabel("Move Down").help("Move Down").disabled(!canMoveDown)
                            .accessibilityIdentifier("excerpt.moveDown")
                    }
                    Toggle("Include source app names", isOn: $includeSources)
                        .accessibilityIdentifier("excerpt.includeSources")
                }
                .frame(width: 220)
                .disabled(editedDraft != nil)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Draft").font(.headline)
                    TextEditor(text: Binding(get: { draft }, set: {
                        editedDraft = $0
                        copySucceeded = nil
                    }))
                    .font(.body)
                    .padding(5)
                    .background(.background, in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary))
                    .accessibilityLabel("Draft")
                    .accessibilityIdentifier("excerpt.draft")
                    if editedDraft != nil {
                        Button("Discard Text Edits") { editedDraft = nil; copySucceeded = nil }
                            .help("Discard manual edits to reorder the source cards or change source labels.")
                    }
                }
                .frame(maxWidth: .infinity)
            }
            HStack {
                if draft.utf8.count > ClipboardExcerpt.maximumBytes {
                    Text("Shorten the draft to 64 KB or less to copy it.")
                        .foregroundStyle(.red)
                } else if let copySucceeded {
                    if copySucceeded {
                        Label("Copied Draft", systemImage: "checkmark")
                            .accessibilityIdentifier("excerpt.copied")
                    } else {
                        Text("Couldn’t copy the draft. Try again.").foregroundStyle(.red)
                    }
                }
                Spacer()
                Button("Copy Draft") { copySucceeded = copy(draft) }
                    .disabled(!ClipboardExcerpt.canCopy(draft))
                    .accessibilityIdentifier("excerpt.copy")
                    .buttonStyle(.borderedProminent)
            }
            .font(.callout)
        }
        .padding(20)
        .frame(minWidth: 650, minHeight: 420)
        .onChange(of: includeSources) { copySucceeded = nil }
    }

    private func move(_ offset: Int) {
        guard let index = selectedIndex, excerpts.indices.contains(index + offset) else { return }
        excerpts.swapAt(index, index + offset)
        copySucceeded = nil
    }
}
