import Foundation
import AVFoundation

final class VideoMergerService: @unchecked Sendable {
    private let lock = NSLock()
    private var activeExportSession: AVAssetExportSession?
    private var activeProcess: Process?
    private var isCancelled = false

    static func findFFmpegPath() -> String? {
        let candidates = [
            "/opt/homebrew/bin/ffmpeg", // Apple Silicon Homebrew
            "/usr/local/bin/ffmpeg",    // Intel Homebrew / manual install
            "/usr/bin/ffmpeg"
        ]
        for path in candidates {
            if FileManager.default.isExecutableFile(atPath: path) {
                return path
            }
        }
        // Fallback: check PATH via /usr/bin/env which
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/which")
        process.arguments = ["ffmpeg"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
            if process.terminationStatus == 0 {
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                if let path = String(data: data, encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines),
                   !path.isEmpty,
                   FileManager.default.isExecutableFile(atPath: path) {
                    return path
                }
            }
        } catch {
            return nil
        }
        return nil
    }

    func cancel() {
        lock.lock()
        isCancelled = true
        let session = activeExportSession
        let process = activeProcess
        lock.unlock()

        session?.cancelExport()
        if let process, process.isRunning {
            process.terminate()
        }
    }

    func merge(
        items: [VideoItem],
        outputURL: URL,
        engine: MergeEngine,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws {
        guard items.count >= 2 else {
            throw MergeError.insufficientFiles
        }

        lock.lock()
        isCancelled = false
        activeExportSession = nil
        activeProcess = nil
        lock.unlock()

        switch engine {
        case .avFoundation:
            try await mergeWithAVFoundation(items: items, outputURL: outputURL, onProgress: onProgress)
        case .ffmpeg:
            try await mergeWithFFmpeg(items: items, outputURL: outputURL, onProgress: onProgress)
        }
    }

    // MARK: - Native AVFoundation Passthrough (Zero Re-encoding)

    private func mergeWithAVFoundation(
        items: [VideoItem],
        outputURL: URL,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws {
        let composition = AVMutableComposition()

        guard let compositionVideoTrack = composition.addMutableTrack(
            withMediaType: .video,
            preferredTrackID: kCMPersistentTrackID_Invalid
        ) else {
            throw MergeError.failedToCreateCompositionTrack
        }

        let compositionAudioTrack = composition.addMutableTrack(
            withMediaType: .audio,
            preferredTrackID: kCMPersistentTrackID_Invalid
        )

        var currentTime = CMTime.zero
        var appliedTransform = false
        var hasAnyAudio = false

        for (index, item) in items.enumerated() {
            if checkCancelled() {
                throw MergeError.cancelled
            }

            let asset = AVURLAsset(url: item.url)
            let duration = try await asset.load(.duration)
            guard duration.isValid, duration > .zero else { continue }

            let timeRange = CMTimeRange(start: .zero, duration: duration)

            let videoTracks = try await asset.loadTracks(withMediaType: .video)
            if let sourceVideoTrack = videoTracks.first {
                try compositionVideoTrack.insertTimeRange(timeRange, of: sourceVideoTrack, at: currentTime)
                if !appliedTransform {
                    if let transform = try? await sourceVideoTrack.load(.preferredTransform) {
                        compositionVideoTrack.preferredTransform = transform
                    }
                    appliedTransform = true
                }
            }

            let audioTracks = try await asset.loadTracks(withMediaType: .audio)
            if let sourceAudioTrack = audioTracks.first, let compositionAudioTrack {
                try compositionAudioTrack.insertTimeRange(timeRange, of: sourceAudioTrack, at: currentTime)
                hasAnyAudio = true
            }

            currentTime = CMTimeAdd(currentTime, duration)
            // First 10% of progress is composition assembly
            onProgress(Double(index + 1) / Double(items.count) * 0.1)
        }

        if !hasAnyAudio, let compositionAudioTrack {
            composition.removeTrack(compositionAudioTrack)
        }

        if FileManager.default.fileExists(atPath: outputURL.path) {
            try FileManager.default.removeItem(at: outputURL)
        }

        guard let exportSession = AVAssetExportSession(
            asset: composition,
            presetName: AVAssetExportPresetPassthrough
        ) else {
            throw MergeError.failedToCreateExportSession
        }

        exportSession.outputURL = outputURL
        exportSession.outputFileType = outputFileType(for: outputURL)
        exportSession.shouldOptimizeForNetworkUse = true

        lock.lock()
        activeExportSession = exportSession
        lock.unlock()

        defer {
            lock.lock()
            activeExportSession = nil
            lock.unlock()
        }

        let progressTask = Task.detached(priority: .utility) {
            while !Task.isCancelled {
                let rawProgress = Double(exportSession.progress)
                let scaled = 0.1 + (rawProgress * 0.9)
                onProgress(min(max(scaled, 0.1), 0.99))
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
        }

        defer {
            progressTask.cancel()
        }

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            exportSession.exportAsynchronously {
                switch exportSession.status {
                case .completed:
                    onProgress(1.0)
                    continuation.resume()
                case .cancelled:
                    continuation.resume(throwing: MergeError.cancelled)
                case .failed:
                    let message = exportSession.error?.localizedDescription ?? "Unknown export error"
                    continuation.resume(throwing: MergeError.exportFailed(message))
                default:
                    continuation.resume(throwing: MergeError.exportFailed("Status tidak terduga: \(exportSession.status.rawValue)"))
                }
            }
        }
    }

    private func outputFileType(for url: URL) -> AVFileType {
        switch url.pathExtension.lowercased() {
        case "mov":
            return .mov
        case "m4v":
            return .m4v
        default:
            return .mp4
        }
    }

    // MARK: - FFmpeg Concat Demuxer (-c copy, Zero Re-encoding)

    private func mergeWithFFmpeg(
        items: [VideoItem],
        outputURL: URL,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws {
        guard let ffmpegPath = Self.findFFmpegPath() else {
            throw MergeError.ffmpegNotFound
        }

        let tempListURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("mp4merger_\(UUID().uuidString).txt")

        let listContent = items.map { item -> String in
            let escapedPath = item.url.path.replacingOccurrences(of: "'", with: "'\\''")
            return "file '\(escapedPath)'"
        }.joined(separator: "\n")

        try listContent.write(to: tempListURL, atomically: true, encoding: .utf8)

        defer {
            try? FileManager.default.removeItem(at: tempListURL)
        }

        let totalDurationMicros = items.reduce(0.0) { $0 + max($1.duration, 0) } * 1_000_000.0

        var arguments = [
            "-f", "concat",
            "-safe", "0",
            "-i", tempListURL.path,
            "-c", "copy"
        ]

        let ext = outputURL.pathExtension.lowercased()
        if ext == "mp4" || ext == "mov" || ext == "m4v" {
            arguments.append(contentsOf: ["-movflags", "+faststart"])
        }

        arguments.append(contentsOf: [
            "-progress", "pipe:1",
            "-nostats",
            "-y",
            outputURL.path
        ])

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: ffmpegPath)
            process.arguments = arguments

            let stdoutPipe = Pipe()
            let stderrPipe = Pipe()
            process.standardOutput = stdoutPipe
            process.standardError = stderrPipe

            var stderrBuffer = Data()
            let bufferLock = NSLock()

            stdoutPipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                guard !data.isEmpty, let chunk = String(data: data, encoding: .utf8) else { return }
                for line in chunk.split(separator: "\n") {
                    if line.hasPrefix("out_time_us="), totalDurationMicros > 0 {
                        let valueString = line.replacingOccurrences(of: "out_time_us=", with: "")
                        if let micros = Double(valueString), micros >= 0 {
                            let pct = min(max(micros / totalDurationMicros, 0.0), 0.99)
                            onProgress(pct)
                        }
                    } else if line == "progress=end" {
                        onProgress(1.0)
                    }
                }
            }

            stderrPipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                guard !data.isEmpty else { return }
                bufferLock.lock()
                stderrBuffer.append(data)
                bufferLock.unlock()
            }

            process.terminationHandler = { proc in
                stdoutPipe.fileHandleForReading.readabilityHandler = nil
                stderrPipe.fileHandleForReading.readabilityHandler = nil

                self.lock.lock()
                let wasCancelled = self.isCancelled
                self.activeProcess = nil
                self.lock.unlock()

                if wasCancelled {
                    try? FileManager.default.removeItem(at: outputURL)
                    continuation.resume(throwing: MergeError.cancelled)
                    return
                }

                if proc.terminationStatus == 0 {
                    onProgress(1.0)
                    continuation.resume()
                } else {
                    bufferLock.lock()
                    let errorOutput = String(data: stderrBuffer, encoding: .utf8) ?? ""
                    bufferLock.unlock()
                    let lastLines = errorOutput
                        .split(separator: "\n")
                        .suffix(4)
                        .joined(separator: "\n")
                    continuation.resume(throwing: MergeError.ffmpegFailed(
                        lastLines.isEmpty ? "Exit code \(proc.terminationStatus)" : lastLines
                    ))
                }
            }

            self.lock.lock()
            self.activeProcess = process
            self.lock.unlock()

            do {
                try process.run()
            } catch {
                self.lock.lock()
                self.activeProcess = nil
                self.lock.unlock()
                continuation.resume(throwing: MergeError.ffmpegFailed(error.localizedDescription))
            }
        }
    }

    private func checkCancelled() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return isCancelled
    }
}
