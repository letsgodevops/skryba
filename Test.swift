import Foundation
import AVFoundation

@main struct Test {
    @MainActor static func main() async throws {
        let confirmed = Capture.confirmation { $0(nil) }
        for try await _ in confirmed {}
        var late: (@Sendable (Error?) -> Void)?
        let missing = Capture.confirmation(timeout: .milliseconds(50)) { late = $0 }
        do {
            for try await _ in missing {}
            fatalError("Missing completion should time out")
        } catch { precondition(error.localizedDescription.contains("nie potwierdził")) }
        late?(nil)
        let failed = Capture.confirmation { $0(CocoaError(.fileWriteUnknown)) }
        do {
            for try await _ in failed {}
            fatalError("Lost stop error")
        } catch { precondition((error as NSError).code == CocoaError.fileWriteUnknown.rawValue) }
        print("PASS • stop, timeout, late callback and error")
        let preview = Preview()
        precondition(preview.canConfigure && preview.mic && preview.source == .zoom)
        preview.source = .system
        precondition(!preview.mic)
        preview.mic = true
        preview.source = .slack
        precondition(preview.mic)
        preview.busy = "Start"
        precondition(!preview.canConfigure && !preview.canChangeMic)
        preview.started = Date()
        preview.busy = nil
        precondition(!preview.canConfigure && preview.canChangeMic)
        preview.changingMic = true
        precondition(!preview.canChangeMic && preview.busy == nil)
        preview.changingMic = false
        preview.started = nil
        precondition(preview.canConfigure)
        precondition(Transcript.directory == URL.documentsDirectory.appendingPathComponent("skryba", isDirectory: true))
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let session = try Transcript(resources: cwd.appendingPathComponent("build/Skryba.app/Contents/Resources"), language: "auto", source: .slack, folder: tmp)
        precondition(session.url.lastPathComponent.hasPrefix("Slack "))
        precondition(Source.system.bundleIDs.isEmpty)
        let scoped = Source.allCases.filter { $0 != .system }
        precondition(scoped.allSatisfy { !$0.bundleIDs.isEmpty })
        let ids = scoped.flatMap { $0.bundleIDs }
        precondition(Set(ids).count == ids.count)
        defer { try? FileManager.default.removeItem(at: tmp) }
        precondition(preview.target == "pl" && !preview.translating)
        preview.translating = true
        session.display = { time, speaker, line in
            preview.append(.init(time: time, speaker: speaker, text: line.text), language: line.language)
        }
        func feed(_ mic: Bool, _ name: String, to session: Transcript, duringSpeech: (() throws -> Void)? = nil) throws {
            let input = try AVAudioFile(forReading: cwd.appendingPathComponent("build/\(name).wav"))
            let buf = AVAudioPCMBuffer(pcmFormat: input.processingFormat, frameCapacity: 160)!
            while input.framePosition < input.length {
                try input.read(into: buf)
                if input.framePosition == 32_000 { try duringSpeech?() }
                try session.push(mic, Array(UnsafeBufferPointer(start: buf.floatChannelData![0], count: Int(buf.frameLength))))
            }
        }
        try feed(true, "proba", to: session)
        try feed(false, "english", to: session) {
            try session.finishMicrophone()
            let live = try String(contentsOf: session.url, encoding: .utf8)
            precondition(live.contains("Ja**") && live.contains("rozpoznawania mowy"))
            precondition(!live.contains("Pozostali**"))
        }
        try feed(true, "german", to: session)
        try session.finish()
        let final = try String(contentsOf: session.url, encoding: .utf8)
        print(final)
        precondition(final.components(separatedBy: "Pozostali**").count == 2 && final.contains("speech recognition"))
        precondition(final.components(separatedBy: "rozpoznawania mowy").count == 2)
        precondition(final.contains("Freitag") && final.contains("Berlin"))
        precondition(preview.jobs.map(\.source).sorted() == ["de", "en"])
        while let job = preview.jobs.first {
            preview.complete(job, text: "Test " + job.source)
        }
        precondition(preview.translatedCount == 2 && preview.entries.first?.translation == nil)
        let copy = tmp.appendingPathComponent("Kopia.md")
        try Transcript.saveCopy(preview.bilingualMarkdown, to: copy)
        do {
            try Transcript.saveCopy("overwrite", to: copy)
            fatalError("Overwrote translated copy")
        } catch is ArchiveError {}
        let translated = try String(contentsOf: copy, encoding: .utf8)
        precondition(translated.contains("PL · Test en") && translated.contains("PL · Test de") && translated.contains("speech recognition"))
        let permissions = try FileManager.default.attributesOfItem(atPath: copy.path)
        precondition(permissions[.posixPermissions] as? Int == 0o600)
        try FileManager.default.removeItem(at: copy)
        preview.prepare("en")
        let stale = preview.download!
        preview.target = "de"
        preview.finishDownload(stale)
        precondition(preview.jobs.isEmpty && preview.notice == nil)
        preview.append(.init(time: "10:00", speaker: "Ja", text: "Hello"), language: "en")
        preview.append(.init(time: "10:01", speaker: "Ja", text: "Cześć"), language: "pl")
        preview.translationFailed(preview.jobs.first!, message: "Test")
        precondition(preview.translating && preview.entries.dropLast().last?.text == "Hello" && preview.notice != nil)
        precondition(preview.jobs.count == 1 && preview.jobs.first?.source == "pl")
        preview.complete(preview.jobs.first!, text: "Hallo")
        precondition(preview.entries.last?.translation == "DE · Hallo" && preview.jobs.isEmpty)
        preview.target = "pl"
        let germanEntry = Preview.Entry(time: "10:02", speaker: "Ja", text: "Guten Morgen")
        preview.append(germanEntry, language: "de")
        preview.packageMissing(preview.jobs.first!)
        let prompt = preview.missingPackage!
        preview.missingPackage = nil
        preview.append(.init(time: "10:03", speaker: "Ja", text: "Danke"), language: "de")
        preview.packageMissing(preview.jobs.first!)
        precondition(preview.missingPackage == nil && preview.translating)
        preview.prepare("de", retry: prompt)
        preview.append(.init(time: "10:04", speaker: "Ja", text: "Hello"), language: "en")
        let current = preview.jobs.first!
        preview.finishDownload(preview.download!)
        preview.complete(current, text: "Cześć")
        preview.complete(preview.jobs.first!, text: "Dzień dobry")
        precondition(preview.entries.first { $0.id == germanEntry.id }?.translation == "PL · Dzień dobry")
        preview.prepare("de")
        preview.finishDownload(preview.download!, error: "Test")
        precondition(preview.downloadFailed && preview.translating && preview.jobs.isEmpty)
        print("PASS • translation routing, copy, target change and failure")
        let attrs = try FileManager.default.attributesOfItem(atPath: session.url.path)
        precondition(attrs[.posixPermissions] as? Int == 0o600)
        let active = try ArchiveItem.list(in: tmp, excluding: session.url)
        precondition(active.isEmpty)
        let items = try ArchiveItem.list(in: tmp)
        precondition(items.count == 1)
        let renamed = try items[0].rename("Rozmowa zespołu.md")
        let check = try ArchiveItem.list(in: tmp)
        let contents = try check[0].read()
        precondition(check[0].title == "Rozmowa zespołu" && contents == final)
        try Data("existing".utf8).write(to: tmp.appendingPathComponent("Zajęta.md"))
        for bad in ["../inne", ".hidden", "", "Zajęta", "a/b", "x:y"] {
            do { _ = try check[0].rename(bad); fatalError("Invalid name accepted") }
            catch is ArchiveError {}
        }
        let existing = try String(contentsOf: tmp.appendingPathComponent("Zajęta.md"), encoding: .utf8)
        precondition(existing == "existing" && FileManager.default.fileExists(atPath: renamed.path))
        let named = try Transcript(resources: cwd.appendingPathComponent("build/Skryba.app/Contents/Resources"), language: "pl", source: .zoom, name: "Test", folder: tmp)
        precondition(named.url.lastPathComponent == "Test.md")
        try named.finish()
        precondition(!FileManager.default.fileExists(atPath: named.url.path))
        let all = try ArchiveItem.list(in: tmp)
        let match = try await ArchiveItem.search(all, term: "SPEECH RECOGNITION", checked: [])
        precondition(match.hits == [renamed])
        let scopedResult = try await ArchiveItem.search(all, term: "speech", checked: [tmp.appendingPathComponent("Zajęta.md")])
        precondition(scopedResult.hits.isEmpty)
        let byName = try await ArchiveItem.search(all, term: "zajeta", checked: Set(all.map(\.id)))
        precondition(byName.hits.count == 1)
        try FileManager.default.moveItem(at: renamed, to: tmp.appendingPathComponent("moved.md"))
        try Data("replacement".utf8).write(to: renamed)
        do { try check[0].moveToTrash(); fatalError("Replaced file accepted") }
        catch is ArchiveError {}
        precondition(FileManager.default.fileExists(atPath: renamed.path))
        print("PASS • full text search, checked scope, title, stale file")
        let german = try Transcript(resources: cwd.appendingPathComponent("build/Skryba.app/Contents/Resources"), language: "de", source: .zoom, folder: tmp)
        try feed(false, "german", to: german)
        try german.finish()
        let manual = try String(contentsOf: german.url, encoding: .utf8)
        precondition(manual.contains("Freitag") && manual.contains("Berlin"))
        print("PASS • German automatic and manual")
        let old = tmp.appendingPathComponent("skryba", isDirectory: true)
        let destination = tmp.appendingPathComponent("Documents/skryba", isDirectory: true)
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("before".utf8).write(to: old.appendingPathComponent("test.md"))
        try Transcript.migrate(from: old, to: destination)
        try Transcript.migrate(from: old, to: destination)
        precondition(!FileManager.default.fileExists(atPath: old.path))
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        try Data("after".utf8).write(to: old.appendingPathComponent("test.md"))
        try Transcript.migrate(from: old, to: destination)
        let moved = try Data(contentsOf: destination.appendingPathComponent("test.md"))
        let untouched = try Data(contentsOf: old.appendingPathComponent("test.md"))
        precondition(moved == Data("before".utf8) && untouched == Data("after".utf8))
        print("PASS • Documents migration, repeat and collision")
        print("PASS • history, rename, collision, active exclusion, custom name")
    }
}
