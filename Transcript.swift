import Foundation

// Accessed only on the capture queue. Only final text is written to disk.
final class Transcript: @unchecked Sendable {
    static let directory = URL.documentsDirectory.appendingPathComponent("skryba", isDirectory: true)
    static var displayPath: String { (directory.path as NSString).abbreviatingWithTildeInPath }

    static func migrate(from old: URL, to destination: URL) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: old.path), !fm.fileExists(atPath: destination.path) else { return }
        let info = try old.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard info.isDirectory == true, info.isSymbolicLink != true else { return }
        let files = try fm.contentsOfDirectory(at: old, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        for file in files where file.lastPathComponent != ".DS_Store" {
            let attrs = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard file.pathExtension.lowercased() == "md", attrs.isRegularFile == true, attrs.isSymbolicLink != true else {
                throw ArchiveError("Folder ~/skryba zawiera inne pliki. Pozostawiono go bez zmian.")
            }
        }
        try fm.moveItem(at: old, to: destination)
    }

    private let file: FileHandle
    private let clock = DateFormatter()
    private let recognizer: Recognizer
    let url: URL
    private let playbackLabel: String
    private var closed = false
    var display: (String, String, String) -> Void = { _, _, _ in }

    init(resources: URL, language: String, source: Source, name: String = "", folder: URL = directory) throws {
        playbackLabel = source == .system ? "Mac" : "Pozostali"
        recognizer = try Recognizer(resources: resources, language: language)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        clock.locale = Locale(identifier: "en_US_POSIX")
        clock.dateFormat = "yyyy-MM-dd HH-mm-ss"
        let stamp = clock.string(from: Date())
        let automatic = "\(source.rawValue) \(stamp) \(UUID().uuidString.prefix(6))"
        url = try ArchiveItem.path(name.isEmpty ? automatic : name, in: folder)
        let fd = open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        if fd < 0 && errno == EEXIST { throw ArchiveError.duplicate }
        guard fd >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        clock.dateFormat = "HH:mm:ss"
    }

    private func append(_ lines: [Line]) throws {
        for line in lines where !line.text.isEmpty {
            let time = clock.string(from: Date())
            let speaker = line.mic ? "Ja" : playbackLabel
            let entry = "**\(time) · \(speaker)**  \n\(line.text)\n\n"
            display(time, speaker, line.text)
            if try file.offset() == 0 {
                try file.write(contentsOf: Data("# \(url.deletingPathExtension().lastPathComponent)\n\n".utf8))
            }
            try file.write(contentsOf: Data(entry.utf8))
        }
    }

    func push(_ mic: Bool, _ samples: [Float]) throws {
        guard !closed else { return }
        try append(recognizer.push(mic: mic, samples: samples))
    }

    func finishMicrophone() throws {
        if !closed, let line = try recognizer.flush(mic: true) { try append([line]) }
    }

    func finish() throws {
        closed = true
        try append(recognizer.finish())
        let empty = try file.offset() == 0
        try file.synchronize()
        try file.close()
        if empty { try FileManager.default.removeItem(at: url) }
    }
}
