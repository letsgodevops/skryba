import SwiftUI
import Translation

@MainActor
final class Preview: ObservableObject {
    struct Entry: Identifiable {
        let id = UUID()
        let time: String
        let speaker: String
        let text: String
        var translation: String?
        var body: String { text + (translation.map { "\n" + $0 } ?? "") }
    }

    struct Job: Identifiable {
        let id = UUID()
        let source: String
        let target: String
        let index: Int?  // A manual package download has no associated utterance.
        var pair: String { "\(source.uppercased()) → \(target.uppercased())" }
    }

    @Published var translating = false {
        didSet { if !translating { cancelTranslations() } }
    }
    @Published var target = "pl" {
        didSet { if target != oldValue { cancelTranslations() } }
    }
    @Published private(set) var jobs: [Job] = []
    @Published var showPackages = false
    @Published var packageStates: [String: LanguageAvailability.Status] = [:]
    @Published var missingPackage: Job?
    @Published private(set) var download: Job?
    @Published private(set) var downloadFailed = false
    private var prompted = Set<String>()
    @Published var notice: String?
    @Published private(set) var translatedCount = 0

    private func cancelTranslations() {
        jobs.removeAll()
        missingPackage = nil
        download = nil
        downloadFailed = false
        prompted.removeAll()
        notice = nil
    }

    func clearEntries() {
        cancelTranslations()
        translatedCount = 0
        entries.removeAll()
    }

    func append(_ entry: Entry, language: String) {
        entries.append(entry)
        guard translating, language != target else { return }
        guard jobs.count < 32 else {
            notice = "Tłumaczenie nie nadąża. Pominięto część wypowiedzi."
            return
        }
        jobs.append(Job(source: language, target: target, index: entries.count - 1))
    }

    func openLanguageSettings() {
        if !NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Localization-Settings.extension")!) {
            notice = "Otwórz Ustawienia systemowe › Ogólne › Język i region."
        }
    }

    func dismissNotice() {
        notice = nil
        downloadFailed = false
    }

    func packageMissing(_ job: Job) {
        guard jobs.first?.id == job.id else { return }
        jobs.removeFirst()
        guard download == nil, missingPackage == nil, !downloadFailed else { return }
        notice = "\(job.pair) · Brak pakietu offline. Pobierz go w menu Pakiety."
        if prompted.insert(job.pair).inserted { missingPackage = job }
    }

    func prepare(_ source: String, retry: Job? = nil) {
        guard download == nil, source != target else { return }
        if let retry, missingPackage?.id != retry.id && !prompted.contains(retry.pair) { return }
        missingPackage = nil
        notice = nil
        downloadFailed = false
        download = Job(source: source, target: target, index: retry?.index)
    }

    func finishDownload(_ job: Job, error: String? = nil) {
        guard download?.id == job.id else { return }
        download = nil
        if let error {
            downloadFailed = true
            notice = "\(job.pair) · \(error) Sprawdź języki tłumaczenia w sekcji Język i region."
            return
        }
        notice = "\(job.pair) · Pakiety gotowe"
        if let index = job.index, translating {
            jobs.insert(Job(source: job.source, target: job.target, index: index), at: jobs.isEmpty ? 0 : 1)
        }
    }

    func complete(_ job: Job, text: String) {
        guard jobs.first?.id == job.id, let index = job.index else { return }
        entries[index].translation = "\(job.target.uppercased()) · \(text)"
        translatedCount += 1
        if notice?.hasPrefix(job.pair) == true { notice = nil }
        jobs.removeFirst()
    }

    func translationFailed(_ job: Job, message: String) {
        guard jobs.first?.id == job.id else { return }
        jobs.removeFirst()
        notice = "\(job.pair) · \(message)"
    }

    var bilingualMarkdown: String {
        entries.map { "**\($0.time) · \($0.speaker)**  \n" + $0.body.replacingOccurrences(of: "\n", with: "  \n") }
            .joined(separator: "\n\n") + "\n"
    }

    @Published var follow = true
    @Published var atBottom = true
    @Published var copied = false
    @Published var entries: [Entry] = []
    static let languages = [("auto", "Auto · PL/EN/DE"), ("pl", "Polski"), ("en", "Angielski"), ("de", "Niemiecki")]
    @Published var source = Source.zoom {
        didSet {
            if source == .system && oldValue != .system { mic = false }
        }
    }
    @Published var language = "auto"
    var canConfigure: Bool { started == nil && busy == nil }
    var canChangeMic: Bool { busy == nil && !changingMic }
    @Published var changingMic = false
    @Published var mic = true
    @Published var heard = Set<Bool>()
    @Published var started: Date?
    @Published var busy: String?
    @Published var result: String?
    @Published var saved: URL?
}

// Keep both states visible even when the meeting app has focus.
private struct TranscriptSwitch: ToggleStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(spacing: 8) {
                configuration.label
                Capsule()
                    .fill(configuration.isOn ? Color.blue : Color.gray)
                    .frame(width: 40, height: 22)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle().fill(.white).frame(width: 18, height: 18).padding(2)
                    }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 1 : 0.6)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch)
        }
    }
}

private struct PackageStatus: View {
    @ObservedObject var model: Preview

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Pakiety Apple Translation").font(.headline)
            ForEach(Preview.languages.dropFirst().filter { $0.0 != model.target }, id: \.0) { code, title in
                HStack {
                    Text("\(title) → \(model.target.uppercased())")
                    Spacer()
                    if model.packageStates[code] == .installed {
                        Label("Gotowe", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else if model.download?.source == code {
                        ProgressView().controlSize(.small)
                        Text("Przygotowywanie…")
                    } else if model.packageStates[code] == .supported {
                        Text("Brak pakietu").foregroundStyle(.secondary)
                        Button("Pobierz") {
                            model.showPackages = false
                            model.prepare(code)
                        }.disabled(model.download != nil)
                    } else if model.packageStates[code] == .unsupported {
                        Text("Nieobsługiwane")
                    } else {
                        ProgressView().controlSize(.small)
                    }
                }
            }
            Divider()
            Text("Postęp pobierania sprawdzisz w ustawieniach macOS w sekcji Języki tłumaczenia (Translation Languages).")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button("Otwórz ustawienia języków…") { model.openLanguageSettings() }
        }
        .padding(18).frame(width: 360)
        .task(id: model.target) {
            model.packageStates = [:]
            let target = Locale.Language(identifier: model.target)
            while !Task.isCancelled {
                let availability = LanguageAvailability()
                for (code, _) in Preview.languages.dropFirst() where code != model.target {
                    let status = await availability.status(from: .init(identifier: code), to: target)
                    guard !Task.isCancelled else { return }
                    model.packageStates[code] = status
                }
                if !model.packageStates.values.contains(.supported) { return }
                do { try await Task.sleep(for: .seconds(3)) } catch { return }
            }
        }
    }
}

struct TranscriptView: View {
    @ObservedObject var model: Preview
    let history: () -> Void
    let setMic: (Bool) -> Void
    let toggle: () -> Void
    let folder: () -> Void
    let saveTranslation: () -> Void


    private var live: Bool { model.started != nil }
    private var empty: Bool { model.entries.isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().frame(width: 48, height: 48).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Transkrypcja").font(.system(size: 20, weight: .semibold))
                    if let saved = model.saved {
                        Text(saved.deletingPathExtension().lastPathComponent).foregroundStyle(.secondary).truncationMode(.middle)
                    }
                }
                Spacer()
                Toggle("Auto-scroll", isOn: $model.follow)
                    .toggleStyle(TranscriptSwitch()).fixedSize()
                    .help("Przewijaj automatycznie do najnowszej wypowiedzi")
                if let busy = model.busy {
                    ProgressView().controlSize(.small)
                    Text(busy)
                } else if let date = model.started {
                    HStack(spacing: 7) {
                        Circle().fill(.red).frame(width: 8, height: 8)
                        Text("Na żywo").fontWeight(.medium)
                        Text(date, style: .timer).monospacedDigit().fixedSize()
                    }.padding(.horizontal, 12).padding(.vertical, 7).background(.red.opacity(0.09), in: Capsule())
                } else if let result = model.result {
                    Label(result, systemImage: model.saved == nil ? "info.circle" : "checkmark.circle.fill")
                        .foregroundStyle(model.saved == nil ? Color.secondary : .green)
                }
            }.lineLimit(1).padding(.horizontal, 24).padding(.vertical, 18)
            HStack(spacing: 12) {
                Picker("Źródło dźwięku", selection: $model.source) {
                    ForEach(Source.allCases, id: \.self) { source in
                        Text(source.rawValue).tag(source)
                    }
                }.labelsHidden().disabled(!model.canConfigure).help(model.source.scope)
                Picker("Język", selection: $model.language) {
                    ForEach(Preview.languages, id: \.0) { code, title in
                        Text(title).tag(code)
                    }
                }.labelsHidden().disabled(!model.canConfigure).help("Język transkrypcji")
                Spacer(minLength: 0)
                Toggle("Dołącz mój mikrofon", isOn: Binding(get: { model.mic }, set: setMic))
                    .disabled(!model.canChangeMic)
                    .toggleStyle(TranscriptSwitch()).fixedSize()
                    .help("Mikrofon działa niezależnie od wyciszenia w aplikacji rozmowy.")
            }
            .padding(.horizontal, 22).padding(.bottom, 14)
            translationControls
            Divider()
            ZStack {
                Color(nsColor: .textBackgroundColor)
                if empty {
                    VStack(spacing: 10) {
                        Image(systemName: live ? "waveform" : "text.bubble")
                            .font(.system(size: 32, weight: .medium)).foregroundStyle(.indigo)
                            .frame(width: 74, height: 74).background(.indigo.opacity(0.09), in: Circle()).padding(.bottom, 6)
                        Text(live ? "Czekam na wypowiedź" : "Gotowe do transkrypcji").font(.title3.weight(.semibold))
                        Text(live ? "Tekst pojawi się po krótkiej pauzie." : "Wybierz źródło dźwięku powyżej i kliknij Start.")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    conversation
                }
            }
            Divider()
            HStack(spacing: 16) {
                if live {
                    signal(true, "Mikrofon")
                    signal(false, "Aplikacja")
                } else {
                    Label("Lokalnie na Macu", systemImage: "lock").labelStyle(.titleAndIcon).foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    let body = model.entries.map { "\($0.time) · \($0.speaker)\n\($0.body)" }.joined(separator: "\n\n")
                    NSPasteboard.general.clearContents()
                    model.copied = NSPasteboard.general.setString(body, forType: .string)
                } label: { Label(model.copied ? "Skopiowano" : "Kopiuj całość", systemImage: model.copied ? "checkmark" : "doc.on.doc") }
                .disabled(empty).help("Kopiuj całą transkrypcję")
                .task(id: model.copied) {
                    if model.copied { try? await Task.sleep(for: .seconds(2)); model.copied = false }
                }
                Button(action: history) { Label("Historia", systemImage: "clock.arrow.circlepath").labelStyle(.titleAndIcon) }
                    .help("Historia transkrypcji")
                Button(action: folder) { Label("Otwórz folder", systemImage: "folder") }.help("Otwórz folder z zapisami")
                Button(action: toggle) {
                    Label(live ? "Stop" : "Start", systemImage: live ? "stop.fill" : "play.fill")
                        .labelStyle(.titleAndIcon).frame(minWidth: 68)
                }.buttonStyle(.borderedProminent).tint(live ? .red : .indigo).controlSize(.large)
                    .disabled(model.busy != nil)
            }.labelStyle(.iconOnly).buttonStyle(.plain).padding(.horizontal, 24).padding(.vertical, 14)
        }.background(Color(nsColor: .windowBackgroundColor))
    }

    private var settingsButton: some View {
        Button("Ustawienia…") { model.openLanguageSettings() }
            .help("Wybierz Translation Languages, aby zobaczyć postęp pobierania")
    }

    private var translationControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Toggle("Tłumacz na żywo", isOn: $model.translating)
                    .toggleStyle(TranscriptSwitch()).fixedSize()
                Picker("Na", selection: $model.target) {
                    ForEach(Preview.languages.dropFirst(), id: \.0) { code, title in
                        Text(title).tag(code)
                    }
                }.fixedSize()
                Spacer()
                if model.translatedCount > 0 && model.saved != nil && model.canConfigure && model.jobs.isEmpty && model.download == nil {
                    Button("Zapisz kopię", action: saveTranslation)
                        .help("Zapisz oryginał z tłumaczeniami w historii")
                } else if let job = model.jobs.first {
                    ProgressView().controlSize(.small)
                    Text(job.pair).foregroundStyle(.secondary)
                }
                Button("Pakiety") { model.showPackages.toggle() }
                    .popover(isPresented: $model.showPackages) {
                        PackageStatus(model: model)
                    }
            }
            if let job = model.download {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("\(job.pair) · Oczekiwanie na instalację pakietów Apple")
                    Spacer()
                    settingsButton
                }
            }
            if let notice = model.notice {
                HStack {
                    Text(notice).font(.callout).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    if model.downloadFailed { settingsButton }
                    Button { model.dismissNotice() } label: { Image(systemName: "xmark") }
                        .buttonStyle(.plain).accessibilityLabel("Zamknij komunikat")
                }
            }
        }
        .padding(.horizontal, 22).padding(.bottom, 12)
        .alert(item: $model.missingPackage) { job in
            Alert(title: Text("Pobrać pakiety tłumaczenia \(job.pair)?"),
                  message: Text("Apple Translation potrzebuje dodatkowych danych do pracy offline. Pobranie wymaga internetu. Transkrypcja trwa dalej."),
                  primaryButton: .default(Text("Pobierz")) { model.prepare(job.source, retry: job) },
                  secondaryButton: .cancel(Text("Nie teraz")))
        }
        .background {
            if let job = model.jobs.first {
                let source = Locale.Language(identifier: job.source)
                let target = Locale.Language(identifier: job.target)
                Color.clear
                    .translationTask(source: source, target: target) { session in
                        let status = await LanguageAvailability().status(from: source, to: target)
                        guard model.jobs.first?.id == job.id, let index = job.index, !Task.isCancelled else { return }
                        guard status != .unsupported else {
                            model.translationFailed(job, message: "macOS nie obsługuje tej pary języków.")
                            return
                        }
                        guard status == .installed else {
                            model.packageMissing(job)
                            return
                        }
                        do {
                            let result = try await session.translate(model.entries[index].text)
                            model.complete(job, text: result.targetText)
                        } catch {
                            guard !Task.isCancelled else { return }
                            model.translationFailed(job, message: error.localizedDescription)
                        }
                    }
                    .id(job.id)
            }
            // A package download must not block translation of installed languages.
            if let job = model.download {
                let source = Locale.Language(identifier: job.source)
                let target = Locale.Language(identifier: job.target)
                Color.clear
                    .translationTask(source: source, target: target) { session in
                        do {
                            try await session.prepareTranslation()
                            let status = await LanguageAvailability().status(from: source, to: target)
                            model.finishDownload(job, error: status == .installed ? nil : "macOS nie potwierdził instalacji.")
                        } catch {
                            guard !Task.isCancelled else { return }
                            model.finishDownload(job, error: error.localizedDescription)
                        }
                    }
                    .id(job.id)
            }
        }
    }

    private func signal(_ mic: Bool, _ title: String) -> some View {
        let off = mic && !model.mic
        let received = model.heard.contains(mic)
        let state = off ? "wyłączony" : received ? "wykryto sygnał" : "oczekiwanie na sygnał"
        return HStack(spacing: 6) {
            Image(systemName: off ? "mic.slash" : mic ? "mic.fill" : "speaker.wave.2.fill")
                .foregroundStyle(off ? Color.secondary : received ? .green : .orange)
            Text(title).foregroundStyle(.secondary)
        }.help("\(title) · \(state)").accessibilityElement(children: .combine).accessibilityValue(state)
    }

    private var conversation: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 24) {
                    ForEach(model.entries) { entry in
                        let mine = entry.speaker == "Ja"
                        let color: Color = mine ? .indigo : .teal
                        HStack(alignment: .top, spacing: 14) {
                            Image(systemName: mine ? "person.fill" : entry.speaker == "Mac" ? "speaker.wave.2.fill" : "person.2.fill")
                                .font(.system(size: 15)).foregroundStyle(color)
                                .frame(width: 34, height: 34).background(color.opacity(0.12), in: Circle())
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 10) {
                                    Text(entry.speaker).font(.system(size: 14, weight: .semibold))
                                    Text(entry.time).font(.system(size: 12).monospacedDigit()).foregroundStyle(.secondary)
                                }
                                Text(entry.text).font(.system(size: 16)).lineSpacing(4).textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                                if let translation = entry.translation {
                                    Text(translation).font(.system(size: 15)).foregroundStyle(.blue)
                                        .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Color.clear.frame(height: 1).id("end")
                }.padding(.horizontal, 26).padding(.top, 24)
            }
            .onScrollGeometryChange(for: Bool.self) { $0.visibleRect.maxY >= $0.contentSize.height - 36 }
                action: { _, bottom in model.atBottom = bottom }
            .onScrollPhaseChange { old, phase, context in
                if phase == .idle && (old == .interacting || old == .decelerating) &&
                    context.geometry.visibleRect.maxY < context.geometry.contentSize.height - 36 {
                    model.follow = false
                }
            }
            .onChange(of: model.follow) { _, enabled in
                if enabled { reader.scrollTo("end", anchor: .bottom) }
            }
            .onChange(of: model.entries.count + model.translatedCount, initial: true) { _, _ in
                if model.follow { reader.scrollTo("end", anchor: .bottom) }
            }
            .overlay(alignment: .bottom) {
                if !model.atBottom && !model.follow {
                    Button { reader.scrollTo("end", anchor: .bottom) } label: {
                        Label("Najnowsza wypowiedź", systemImage: "arrow.down")
                    }.controlSize(.large).padding(.bottom, 12)
                }
            }
        }
    }
}
