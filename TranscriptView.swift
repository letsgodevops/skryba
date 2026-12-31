import SwiftUI

@MainActor
final class Preview: ObservableObject {
    struct Entry: Identifiable {
        let id = UUID()
        let time: String
        let speaker: String
        let text: String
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

struct TranscriptView: View {
    @ObservedObject var model: Preview
    let history: () -> Void
    let setMic: (Bool) -> Void
    let toggle: () -> Void
    let folder: () -> Void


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
                    let body = model.entries.map { "\($0.time) · \($0.speaker)\n\($0.text)" }.joined(separator: "\n\n")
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
            .onChange(of: model.entries.count, initial: true) { _, _ in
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
