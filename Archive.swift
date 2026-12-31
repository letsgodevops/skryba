import Foundation

struct ArchiveItem: Identifiable {
    let revision = UUID()
    let url: URL
    let date: Date
    let fileID: any NSCopying & NSSecureCoding & NSObjectProtocol
    var id: URL { url }
    var title: String { url.deletingPathExtension().lastPathComponent }

    static func list(in folder: URL, excluding active: URL? = nil) throws -> [ArchiveItem] {
        let keys: Set<URLResourceKey> = [.fileResourceIdentifierKey, .isRegularFileKey, .isSymbolicLinkKey, .creationDateKey, .contentModificationDateKey, .fileSizeKey]
        let urls = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
        return try urls.compactMap { url -> ArchiveItem? in
            guard url.pathExtension.lowercased() == "md", url.standardizedFileURL != active?.standardizedFileURL else { return nil }
            let info = try url.resourceValues(forKeys: keys)
            guard info.isRegularFile == true, info.isSymbolicLink != true, info.fileSize != 0, let fileID = info.fileResourceIdentifier else { return nil }
            return ArchiveItem(url: url, date: info.creationDate ?? info.contentModificationDate ?? .distantPast, fileID: fileID)
        }.sorted { $0.date > $1.date }
    }

    static func path(_ input: String, in folder: URL) throws -> URL {
        var name = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.lowercased().hasSuffix(".md") { name.removeLast(3) }
        name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !name.hasPrefix("."), name.utf8.count <= 250,
              name.rangeOfCharacter(from: CharacterSet(charactersIn: "/:").union(.controlCharacters).union(.newlines)) == nil else {
            throw ArchiveError("Wpisz krótszą nazwę bez ukośnika, dwukropka i kropki na początku.")
        }
        return folder.appendingPathComponent(name + ".md")
    }

    func rename(_ name: String) throws -> URL {
        let next = try Self.path(name, in: url.deletingLastPathComponent())
        if next.lastPathComponent == url.lastPathComponent { return url }
        // Exclusive rename keeps both files intact even if another writer creates the destination.
        guard renamex_np(url.path, next.path, UInt32(RENAME_EXCL)) == 0 else {
            if errno == EEXIST { throw ArchiveError.duplicate }
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        return next
    }

    func moveToTrash() throws {
        // Re-read the identity after confirmation, without URL's cached resource values.
        let fresh = URL(fileURLWithPath: url.path)
        let info = try fresh.resourceValues(forKeys: [.fileResourceIdentifierKey, .isRegularFileKey, .isSymbolicLinkKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true, fileID.isEqual(info.fileResourceIdentifier) else {
            throw ArchiveError("Plik został zastąpiony. Odśwież historię i sprawdź zapis.")
        }
        try FileManager.default.trashItem(at: fresh, resultingItemURL: nil)
    }

    func displayText() throws -> String {
        let text = try read()
        // The first heading is the original filename, which can predate a rename.
        let body = text.hasPrefix("# ") && text.contains("\n\n**") ? String(text.drop(while: { $0 != "\n" })) : text
        return body.replacingOccurrences(of: #"(?m)^\*\*(\d{2}:\d{2}:\d{2} · [^\n]+?)\*\*  $"#,
            with: "$1", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]

    static func search(_ items: [ArchiveItem], term: String, checked: Set<URL>) async throws -> (hits: Set<URL>, unreadable: Int) {
        var hits = Set<URL>()
        var unreadable = 0
        for item in items where checked.isEmpty || checked.contains(item.id) {
            try Task.checkCancellation()
            if item.title.range(of: term, options: options) != nil {
                hits.insert(item.id)
                continue
            }
            do {
                if try item.displayText().range(of: term, options: options) != nil { hits.insert(item.id) }
            } catch { unreadable += 1 }
        }
        return (hits, unreadable)
    }

    func read() throws -> String {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { throw ArchiveError("Nie można odczytać tego pliku.") }
        let limit = 16 * 1024 * 1024
        let data = try file.read(upToCount: limit + 1) ?? Data()
        guard data.count <= limit else { throw ArchiveError("Plik przekracza 16 MB. Otwórz go w Finderze.") }
        guard let text = String(data: data, encoding: .utf8) else { throw ArchiveError("Nie można odczytać tekstu UTF-8.") }
        return text
    }
}

struct ArchiveError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
    static let duplicate = ArchiveError("Taka nazwa już istnieje. Wybierz inną.")
}
