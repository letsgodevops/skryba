import SwiftUI

@MainActor
final class History: ObservableObject {
    @Published var items: [ArchiveItem] = []
    @Published var selected: URL? {
        didSet {
            if oldValue != selected {
                content = ""
                readError = nil
                copied = false
            }
        }
    }
    @Published var query = ""
    @Published var error: String?
    @Published var content = ""
    @Published var readError: String?
    @Published var copied = false

    @Published var checked = Set<URL>()
    @Published var hits = Set<URL>()
    @Published var searching = false
    @Published var unreadable = 0

    var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    var visible: [ArchiveItem] { term.isEmpty ? items : items.filter { hits.contains($0.id) } }

    struct SearchKey: Equatable {
        let term: String
        let checked: Set<URL>
        let revision: UUID?
    }
    var key: SearchKey { SearchKey(term: term, checked: checked, revision: items.first?.revision) }

    func search() async {
        let request = key
        unreadable = 0
        searching = !term.isEmpty
        if searching {
            do {
                try await Task.sleep(for: .milliseconds(200))
                let result = try await ArchiveItem.search(items, term: request.term, checked: request.checked)
                guard !Task.isCancelled, request == key else { return }
                hits = result.hits
                unreadable = result.unreadable
            } catch is CancellationError { return }
            catch { self.error = error.localizedDescription }
        }
        searching = false
        if current == nil { selected = visible.first?.id }
    }

    var current: ArchiveItem? { visible.first { $0.id == selected } }

    func reload(excluding active: URL?, select url: URL? = nil) {
        do {
            try FileManager.default.createDirectory(at: Transcript.directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            items = try ArchiveItem.list(in: Transcript.directory, excluding: active)
            checked.formIntersection(items.map(\.id))
            error = nil
            if let url { query = ""; selected = url }
            if current == nil { selected = visible.first?.id }
        } catch {
            items = []
            selected = nil
            self.error = error.localizedDescription
        }
    }

    func load(_ item: ArchiveItem) async {
        content = ""
        readError = nil
        copied = false
        do {
            let text = try await Task.detached(priority: .userInitiated) { try item.displayText() }.value
            guard !Task.isCancelled, current?.revision == item.revision else { return }
            content = text
        } catch {
            guard !Task.isCancelled, current?.id == item.id else { return }
            readError = error.localizedDescription
        }
    }
}

struct HistoryView: View {
    @ObservedObject var model: History
    let refresh: () -> Void
    let rename: (ArchiveItem) -> Void
    let trash: (ArchiveItem) -> Void

    var body: some View {
        HSplitView {
            VStack(spacing: 12) {
                HStack {
                    Label("Historia", systemImage: "clock.arrow.circlepath").font(.title2.weight(.semibold))
                    Spacer()
                    Button(action: refresh) { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(.plain).help("Odśwież historię")
                }.padding(.top, 18)
                HStack {
                    TextField("Szukaj w nazwach i treści", text: $model.query).textFieldStyle(.roundedBorder)
                    if !model.query.isEmpty {
                        Button { model.query = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).help("Wyczyść wyszukiwanie")
                    }
                }
                HStack {
                    Text(model.checked.isEmpty ? "Wszystkie rozmowy" : "Wybrane (\(model.checked.count))")
                    Spacer()
                    if !model.checked.isEmpty {
                        Button("Wszystkie") { model.checked.removeAll() }.buttonStyle(.link)
                    }
                    if model.searching { ProgressView().controlSize(.small) }
                    else if !model.term.isEmpty { Text("Wyniki: \(model.visible.count)") }
                }.font(.caption).foregroundStyle(.secondary)
                if model.unreadable > 0 {
                    Text("Nie odczytano plików: \(model.unreadable)").font(.caption).foregroundStyle(.orange)
                }
                List(model.visible, selection: $model.selected) { item in
                    HStack {
                        Toggle("Szukaj w tej rozmowie", isOn: Binding(
                            get: { model.checked.contains(item.id) },
                            set: { on in
                                if on { model.checked.insert(item.id) } else { model.checked.remove(item.id) }
                            }
                        )).toggleStyle(.checkbox).labelsHidden().help("Ogranicz wyszukiwanie do zaznaczonych rozmów")
                        VStack(alignment: .leading, spacing: 5) {
                            Text(item.title).foregroundStyle(.primary).fontWeight(.medium).lineLimit(2)
                            Text(item.date.formatted(.dateTime.locale(Locale(identifier: "pl_PL")).day().month(.abbreviated).year().hour().minute()))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }.padding(.vertical, 6).tag(item.id)
                    .contextMenu {
                        Button("Zmień nazwę…") { rename(item) }
                        Button("Przenieś do Kosza…", role: .destructive) { trash(item) }
                    }
                }.listStyle(.sidebar).padding(.horizontal, -10)
                if model.query.isEmpty {
                    Text("Zaznacz rozmowy, aby zawęzić wyszukiwanie.").font(.caption).foregroundStyle(.secondary).padding(.bottom, 10)
                }
            }.padding(.horizontal, 14).frame(minWidth: 240, idealWidth: 265, maxWidth: 305).background(Color(nsColor: .windowBackgroundColor))
            VStack(spacing: 0) {
                if let item = model.current {
                    HStack(spacing: 14) {
                        Text(item.title).font(.title3.bold()).lineLimit(2).help(item.title)
                        Spacer()
                        Button { rename(item) } label: { Label("Zmień nazwę", systemImage: "pencil") }.help("Zmień nazwę")
                        Button {
                            NSPasteboard.general.clearContents()
                            model.copied = NSPasteboard.general.setString(model.content, forType: .string)
                        } label: { Label("Kopiuj tekst", systemImage: model.copied ? "checkmark" : "doc.on.doc") }
                            .disabled(model.content.isEmpty).help("Kopiuj tekst")
                        Button { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
                            label: { Label("Pokaż w Finderze", systemImage: "folder") }.help("Pokaż w Finderze")
                        Button(role: .destructive) { trash(item) }
                            label: { Label("Przenieś do Kosza", systemImage: "trash") }.help("Przenieś do Kosza")
                    }.buttonStyle(.plain).labelStyle(.iconOnly).padding(20)
                    Divider()
                    SearchText(text: model.readError ?? model.content, term: model.term)
                        .id(item.id).task(id: item.revision) { await model.load(item) }
                } else if model.searching {
                    ProgressView("Szukam…")
                } else {
                    ContentUnavailableView(model.error == nil ? (model.query.isEmpty ? "Brak transkrypcji" : "Brak wyników") : "Błąd odczytu",
                        systemImage: "doc.text", description: Text(model.error ?? (model.query.isEmpty ? "Po zakończeniu rozmowy znajdziesz tu jej zapis." : "Zmień frazę lub zakres wyszukiwania.")))
                }
            }.frame(minWidth: 365, maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .textBackgroundColor))
        }.task(id: model.key) { await model.search() }
    }
}

// NSTextView provides selection, native find controls and navigation through long transcripts.
private struct SearchText: NSViewRepresentable {
    let text: String
    let term: String

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        let view = scroll.documentView as! NSTextView
        view.isEditable = false
        view.isRichText = false
        view.usesFindBar = true
        view.font = .systemFont(ofSize: 15)
        view.textContainerInset = NSSize(width: 17, height: 20)
        return scroll
    }

    final class Coordinator { var term = "" }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView,
              view.string != text || context.coordinator.term != term else { return }
        context.coordinator.term = term
        if view.string != text { view.string = text }
        let string = text as NSString
        let all = NSRange(location: 0, length: string.length)
        view.layoutManager?.removeTemporaryAttribute(.backgroundColor, forCharacterRange: all)
        guard !term.isEmpty else { return }
        var rest = all
        while rest.length > 0 {
            let match = string.range(of: term, options: ArchiveItem.options, range: rest)
            guard match.location != NSNotFound, match.length > 0 else { break }
            view.layoutManager?.addTemporaryAttribute(.backgroundColor, value: NSColor.systemYellow.withAlphaComponent(0.45), forCharacterRange: match)
            if rest.location == 0 { view.scrollRangeToVisible(match) }
            rest.location = NSMaxRange(match)
            rest.length = string.length - rest.location
        }
    }
}
