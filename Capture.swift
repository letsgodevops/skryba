import AppKit
import AVFoundation
import ScreenCaptureKit

private struct CaptureError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

final class Capture: NSObject, SCStreamOutput, SCStreamDelegate {
    private let queue: DispatchQueue
    private let audio: (Bool, [Float]) -> Void
    private let failure: (String) -> Void
    // Each capture owns one session. All stream state and both converters live on queue.
    private var active: SCStream?
    private var stopping: SCStream?  // Retain until confirmation or timeout releases this Capture.
    private var sourceExit: DispatchSourceProcess?
    private var failed = false
    private var microphone: AudioResampler?
    private var micAttached = false
    private let onMute: () throws -> Void
    private let playback = AudioResampler()

    init(queue: DispatchQueue, audio: @escaping (Bool, [Float]) -> Void, onMute: @escaping () throws -> Void, failure: @escaping (String) -> Void) {
        self.queue = queue
        self.audio = audio
        self.onMute = onMute
        self.failure = failure
    }

    func start(source: Source, includeMic: Bool) async throws {
        let ids = source.bundleIDs
        if source != .system && !ids.contains(where: { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty }) {
            throw CaptureError("Uruchom aplikację \(source.rawValue) i ponownie kliknij Start.")
        }
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.current
        } catch {
            throw CaptureError("Sprawdź dostęp do nagrywania ekranu i dźwięku systemowego w Ustawieniach systemowych › Prywatność i ochrona. Uruchom aplikację ponownie. \(error.localizedDescription)")
        }
        guard let display = content.displays.first else { throw CaptureError("Brak dostępnego wyświetlacza.") }
        let filter: SCContentFilter
        let owner: pid_t?
        if source == .system {
            filter = SCContentFilter(display: display, excludingWindows: [])
            owner = nil
        } else {
            let apps = ids.flatMap { id in content.applications.filter { $0.bundleIdentifier == id } }
            guard let first = apps.first, first.bundleIdentifier == ids.first || source == .zoom else {
                throw CaptureError("Nie znaleziono źródła \(source.rawValue). Otwórz okno aplikacji i ponów próbę.")
            }
            filter = SCContentFilter(display: display, including: apps, exceptingWindows: [])
            owner = first.processID
        }
        if includeMic { try await Self.requestMic() }
        let config = Self.configuration(includeMic)
        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
        if includeMic { try stream.addStreamOutput(self, type: .microphone, sampleHandlerQueue: queue) }
        queue.sync {
            active = stream
            micAttached = includeMic
            microphone = includeMic ? AudioResampler() : nil
        }
        do {
            try await stream.startCapture()
        } catch {
            queue.sync { active = nil }
            throw CaptureError("Nie udało się uruchomić przechwytywania dźwięku (\(source.rawValue)). \(error.localizedDescription)")
        }
        guard let owner else { return }
        queue.sync {
            let exit = DispatchSource.makeProcessSource(identifier: owner, eventMask: .exit, queue: queue)
            exit.setEventHandler { [weak self] in self?.report("Aplikacja \(source.rawValue) zakończyła działanie.") }
            sourceExit = exit
            exit.activate()
        }
    }

    private static func configuration(_ includeMic: Bool) -> SCStreamConfiguration {
        let config = SCStreamConfiguration()
        config.capturesAudio = true
        config.captureMicrophone = includeMic
        config.excludesCurrentProcessAudio = true
        config.channelCount = 1
        config.sampleRate = 48_000
        // ScreenCaptureKit requires a display filter. No screen output is registered.
        config.width = 16
        config.height = 16
        config.minimumFrameInterval = CMTime(seconds: 1, preferredTimescale: 1)
        return config
    }

    private static func requestMic() async throws {
        guard await AVCaptureDevice.requestAccess(for: .audio) else {
            throw CaptureError("Zezwól Skrybie na dostęp w Ustawieniach systemowych › Prywatność i ochrona › Mikrofon.")
        }
    }

    func setMicrophone(_ enabled: Bool) async throws {
        if enabled { try await Self.requestMic() }
        let confirmation = try queue.sync { () throws -> AsyncThrowingStream<Void, Error> in
            guard let stream = active, !failed else { throw CancellationError() }
            if enabled && !micAttached {
                try stream.addStreamOutput(self, type: .microphone, sampleHandlerQueue: queue)
                micAttached = true
            }
            // Drop queued mic samples even if macOS is slow to apply the change.
            if !enabled { microphone = nil }
            let events = Self.confirmation(message: "macOS nie potwierdził zmiany mikrofonu.") { done in
                stream.updateConfiguration(Self.configuration(enabled), completionHandler: done)
            }
            if !enabled {
                do { try onMute() }
                catch { report("Błąd zapisu wypowiedzi z mikrofonu. \(error.localizedDescription)") }
            }
            return events
        }
        do {
            for try await _ in confirmation {}
        } catch {
            throw CaptureError("Skryba pomija dźwięk mikrofonu, ale macOS może nadal używać urządzenia. Aby zakończyć przechwytywanie, kliknij Stop. \(error.localizedDescription)")
        }
        if enabled {
            queue.sync {
                if active != nil && !failed { microphone = AudioResampler() }
            }
        }
    }

    func stop() async -> AsyncThrowingStream<Void, Error> {
        let stream = queue.sync { () -> SCStream? in
            sourceExit?.cancel()
            sourceExit = nil
            stopping = active
            active = nil
            return stopping
        }
        return Self.confirmation { done in
            guard let stream else { done(nil); return }
            stream.stopCapture(completionHandler: done)
        }
    }

    // ScreenCaptureKit can tear down its queues without calling the stop completion.
    // The first finish wins, so a late callback after the deadline is safe.
    static func confirmation(message: String = "Skryba przestała odbierać dźwięk. macOS nie potwierdził zatrzymania. Jeśli nadal widzisz wskaźnik przechwytywania, zamknij Skrybę.",
                             timeout: DispatchTimeInterval = .seconds(4),
                                 request: (@escaping @Sendable (Error?) -> Void) -> Void) -> AsyncThrowingStream<Void, Error> {
        let (events, completion) = AsyncThrowingStream<Void, Error>.makeStream()
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
            completion.finish(throwing: CaptureError(message))
        }
        request { error in completion.finish(throwing: error) }
        return events
    }

    private func report(_ message: String) {
        guard active != nil, !failed else { return }
        failed = true
        failure(message)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        queue.async {
            guard self.active === stream else { return }
            self.report("Przerwano przechwytywanie dźwięku. \(error.localizedDescription)")
            self.active = nil
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard active === stream, !failed, type == .microphone || type == .audio,
              sample.isValid, sample.numSamples > 0 else { return }
        let local = type == .microphone
        guard let converter = local ? microphone : playback else { return }
        do {
            let samples = try converter.convert(sample)
            if !samples.isEmpty { audio(local, samples) }
        } catch {
            report("\(local ? "Mikrofon" : "Dźwięk aplikacji") — \(error.localizedDescription)")
        }
    }
}

private final class AudioResampler {
    private let target = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
    private var converter: AVAudioConverter?

    func convert(_ sample: CMSampleBuffer) throws -> [Float] {
        let count = sample.numSamples
        guard let description = sample.formatDescription,
              let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(description),
              let format = AVAudioFormat(streamDescription: asbd), format.sampleRate > 0,
              let input = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)) else {
            throw CaptureError("Nieobsługiwany format dźwięku.")
        }
        input.frameLength = input.frameCapacity
        let code = CMSampleBufferCopyPCMDataIntoAudioBufferList(sample, at: 0, frameCount: Int32(count), into: input.mutableAudioBufferList)
        guard code == noErr else { throw CaptureError("Błąd odczytu dźwięku (\(code)).") }
        if converter?.inputFormat != format {
            converter = AVAudioConverter(from: format, to: target)
        }
        let capacity = AVAudioFrameCount(ceil(Double(count) * target.sampleRate / format.sampleRate)) + 32
        guard let converter, let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else {
            throw CaptureError("Nie można przygotować konwersji dźwięku.")
        }
        var supplied = false
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, flag in
            if supplied { flag.pointee = .noDataNow; return nil }
            supplied = true
            flag.pointee = .haveData
            return input
        }
        if let error { throw error }
        guard status != .error, let data = output.floatChannelData else {
            throw CaptureError("Błąd konwersji dźwięku do 16 kHz.")
        }
        return Array(UnsafeBufferPointer(start: data[0], count: Int(output.frameLength)))
    }
}
