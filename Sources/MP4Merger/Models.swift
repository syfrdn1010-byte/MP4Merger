import Foundation
import AppKit
import AVFoundation
import CoreMedia

enum MergeEngine: String, CaseIterable, Identifiable {
    case avFoundation = "Native macOS (AVFoundation)"
    case ffmpeg = "FFmpeg (-c copy)"

    var id: String { rawValue }

    var subtitle: String {
        switch self {
        case .avFoundation:
            return "Tanpa dependensi tambahan • Cocok untuk MP4/MOV/M4V"
        case .ffmpeg:
            return "Kompatibilitas maksimal • Mendukung MP4, MOV, MKV, TS"
        }
    }
}

struct VideoItem: Identifiable, Equatable {
    let id: UUID
    let url: URL
    var duration: Double
    var fileSize: Int64
    var resolution: String
    var codec: String
    var frameRate: Double
    var thumbnail: NSImage?
    var isLoadingMetadata: Bool

    var fileName: String {
        url.lastPathComponent
    }

    var formattedDuration: String {
        Self.formatDuration(duration)
    }

    var formattedFileSize: String {
        ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
    }

    init(url: URL) {
        self.id = UUID()
        self.url = url
        self.duration = 0
        self.fileSize = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
        self.resolution = "—"
        self.codec = "—"
        self.frameRate = 0
        self.thumbnail = nil
        self.isLoadingMetadata = true
    }

    static func == (lhs: VideoItem, rhs: VideoItem) -> Bool {
        lhs.id == rhs.id
    }

    static func formatDuration(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "00:00" }
        let totalSeconds = Int(seconds.rounded())
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let secs = totalSeconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        } else {
            return String(format: "%02d:%02d", minutes, secs)
        }
    }
}

enum MergeError: LocalizedError {
    case insufficientFiles
    case failedToCreateCompositionTrack
    case failedToCreateExportSession
    case exportFailed(String)
    case cancelled
    case ffmpegNotFound
    case ffmpegFailed(String)
    case invalidOutputURL

    var errorDescription: String? {
        switch self {
        case .insufficientFiles:
            return "Pilih minimal 2 file video untuk digabungkan."
        case .failedToCreateCompositionTrack:
            return "Gagal membuat track komposisi video/audio."
        case .failedToCreateExportSession:
            return "Gagal menginisialisasi sesi ekspor passthrough macOS."
        case .exportFailed(let reason):
            return "Gagal menggabungkan video: \(reason)"
        case .cancelled:
            return "Proses penggabungan dibatalkan."
        case .ffmpegNotFound:
            return "FFmpeg tidak ditemukan. Install dengan: brew install ffmpeg"
        case .ffmpegFailed(let reason):
            return "FFmpeg gagal: \(reason)"
        case .invalidOutputURL:
            return "Lokasi penyimpanan output tidak valid."
        }
    }
}

struct MetadataLoader {
    static func loadMetadata(for url: URL) async -> (duration: Double, resolution: String, codec: String, frameRate: Double, thumbnail: NSImage?) {
        let asset = AVURLAsset(url: url)

        var durationSeconds: Double = 0
        var resolution = "—"
        var codec = "—"
        var frameRate: Double = 0

        if let duration = try? await asset.load(.duration) {
            let secs = CMTimeGetSeconds(duration)
            if secs.isFinite && secs > 0 {
                durationSeconds = secs
            }
        }

        if let videoTracks = try? await asset.loadTracks(withMediaType: .video),
           let track = videoTracks.first {
            if let naturalSize = try? await track.load(.naturalSize),
               let transform = try? await track.load(.preferredTransform) {
                let transformed = naturalSize.applying(transform)
                let width = Int(abs(transformed.width).rounded())
                let height = Int(abs(transformed.height).rounded())
                if width > 0 && height > 0 {
                    resolution = "\(width)×\(height)"
                }
            }

            if let nominalRate = try? await track.load(.nominalFrameRate) {
                frameRate = Double(nominalRate)
            }

            if let descriptions = try? await track.load(.formatDescriptions),
               let desc = descriptions.first {
                let subType = CMFormatDescriptionGetMediaSubType(desc)
                codec = fourCCToCodecName(subType)
            }
        }

        let thumbnail = generateThumbnail(for: asset)
        return (durationSeconds, resolution, codec, frameRate, thumbnail)
    }

    private static func generateThumbnail(for asset: AVAsset) -> NSImage? {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 160, height: 90)
        let time = CMTime(seconds: 0.5, preferredTimescale: 600)
        if let cgImage = try? generator.copyCGImage(at: time, actualTime: nil) {
            return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        }
        if let cgImage = try? generator.copyCGImage(at: .zero, actualTime: nil) {
            return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        }
        return nil
    }

    private static func fourCCToCodecName(_ code: FourCharCode) -> String {
        switch code {
        case kCMVideoCodecType_H264:
            return "H.264"
        case kCMVideoCodecType_HEVC, kCMVideoCodecType_HEVCWithAlpha:
            return "HEVC (H.265)"
        case kCMVideoCodecType_AppleProRes422, kCMVideoCodecType_AppleProRes422HQ,
             kCMVideoCodecType_AppleProRes422LT, kCMVideoCodecType_AppleProRes422Proxy,
             kCMVideoCodecType_AppleProRes4444, kCMVideoCodecType_AppleProRes4444XQ:
            return "ProRes"
        case kCMVideoCodecType_MPEG4Video:
            return "MPEG-4"
        case 0x61763031: // 'av01'
            return "AV1"
        default:
            let bytes: [UInt8] = [
                UInt8((code >> 24) & 0xFF),
                UInt8((code >> 16) & 0xFF),
                UInt8((code >> 8) & 0xFF),
                UInt8(code & 0xFF)
            ]
            let raw = String(bytes: bytes, encoding: .ascii)?.trimmingCharacters(in: .whitespaces) ?? "Unknown"
            return raw.isEmpty ? "Unknown" : raw
        }
    }
}
