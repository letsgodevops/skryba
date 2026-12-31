import Foundation

struct Line {
    let language: String
    let mic: Bool
    let text: String
}

// Both inputs and the native models are confined to the capture queue.
final class Recognizer {
    private struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    private struct Word: Decodable {
        let text: String
        let join: Bool?
    }

    private final class Channel {
        var pcm = [Float]()
        var quiet = 0
        var lastLanguage = "pl"
    }

    private let microphone = Channel()
    private let zoom = Channel()
    private let language: String
    private var models = [String: OpaquePointer]()
    private var lid: OpaquePointer?

    init(resources: URL, language: String) throws {
        self.language = language
        let vad = resources.appendingPathComponent("silero_vad.onnx")
        if language == "auto" {
            let bytes = try Data(contentsOf: resources.appendingPathComponent("tinylid.bin"))
            lid = bytes.withUnsafeBytes { tinylid_load($0.bindMemory(to: UInt8.self).baseAddress, $0.count) }
            let detector = try Data(contentsOf: vad)
            guard lid != nil, detector.withUnsafeBytes({
                tinylid_set_vad(lid, $0.bindMemory(to: UInt8.self).baseAddress, $0.count)
            }) == 0 else { throw Failure("Nie można wczytać detektora języka lub mowy.") }
        }
        for (code, file) in [("pl", "pl-cs-sk.tzf"), ("en", "en-ru-uk.tzf"), ("de", "fr-de.tzf")] where language == "auto" || language == code {
            var error = [CChar](repeating: 0, count: 512)
            guard let model = tinyasr_load_file(resources.appendingPathComponent(file).path, vad.path, &error, 512)
            else { throw Failure("Nie można wczytać modelu \(code): \(String(cString: error))") }
            models[code] = model
        }
        guard !models.isEmpty else { throw Failure("Nieobsługiwany język transkrypcji.") }
    }

    deinit {
        for model in models.values { tinyasr_free(model) }
        tinylid_free(lid)
    }

    func push(mic: Bool, samples: [Float]) throws -> [Line] {
        let channel = mic ? microphone : zoom
        var lines = [Line]()
        // Look for a 600 ms pause in 20 ms frames. Keep inference bounded even in continuous speech.
        var rest = samples[...]
        while !rest.isEmpty {
            let frame = rest.prefix(320 - channel.pcm.count % 320)
            channel.pcm.append(contentsOf: frame)
            rest = rest.dropFirst(frame.count)
            guard channel.pcm.count % 320 == 0 else { continue }
            let power = channel.pcm.suffix(320).reduce(Float.zero) { $0 + $1 * $1 }
            channel.quiet = power < 320 * 0.002 * 0.002 ? channel.quiet + 320 : 0
            let count = channel.pcm.count
            if channel.quiet == count {
                // Keep 200 ms of pre-roll so quiet consonants survive.
                if count >= 9600 { channel.pcm.removeFirst(count - 3200); channel.quiet = 3200 }
            } else if channel.quiet >= 9600 || (count >= 112000 && channel.quiet >= 1920) || count >= 160000 {
                // After 7 s prefer even a 120 ms word break over cutting at the 10 s limit.
                if let line = try flush(mic: mic) { lines.append(line) }
            }
        }
        return lines
    }

    func finish() throws -> [Line] {
        try [true, false].compactMap { try flush(mic: $0) }
    }

    func flush(mic: Bool) throws -> Line? {
        let channel = mic ? microphone : zoom
        let pcm = channel.pcm
        channel.pcm = []
        channel.quiet = 0
        guard !pcm.isEmpty else { return nil }

        var code = language
        if let lid {
            var name = [CChar](repeating: 0, count: 32)
            var probability: Float = 0
            switch tinylid_detect(lid, pcm, pcm.count, "pl,en,de", &name, 32, &probability) {
            case 0: return nil
            case 1:
                if probability >= 0.5 { channel.lastLanguage = String(cString: name) }
                code = channel.lastLanguage
            default: throw Failure("Nie udało się rozpoznać języka.")
            }
        }

        var error = [CChar](repeating: 0, count: 512)
        guard let model = models[code], let file = tinyasr_file_new(model, code, 0, &error, 512)
        else { throw Failure("Nie można rozpocząć transkrypcji (\(code)): \(String(cString: error))") }
        defer { tinyasr_file_free(file) }
        tinyasr_file_push(file, pcm, pcm.count)
        tinyasr_file_finish(file)
        var text = ""
        while let json = tinyasr_file_next(file) {
            let words = try JSONDecoder().decode([Word].self, from: Data(bytes: json, count: strlen(json)))
            for word in words {
                if !text.isEmpty && word.join != true { text += " " }
                text += word.text
            }
        }
        return text.isEmpty ? nil : Line(language: code, mic: mic, text: text)
    }
}
