import Foundation
import SwiftUI
import AppKit
import UniformTypeIdentifiers

@MainActor
final class MergerViewModel: ObservableObject {
    @Published var items: [VideoItem] = []
    @Published var selectedEngine: MergeEngine = .avFoundation
    @Published var isFFmpegAvailable: Bool = false
    @Published var ffmpegPath: String?
    @Published var isMerging: Bool = false
    @Published var isDropTargeted: Bool = false
    @Published var progress: Double = 0.0
    @Published var errorMessage: String?
    @Published var lastOutputURL: URL?
    @Published var lastElapsedSeconds: Double?

    private let mergerService = VideoMergerService()
    private let supportedExtensions: Set<String> = ["mp4", "mov", "m4v", "mkv", "ts", "mts"]

    init() {
        refreshFFmpegStatus()
    }

    func refreshFFmpegStatus() {
        let path = VideoMergerService.findFFmpegPath()
        ffmpegPath = path
        isFFmpegAvailable = (path != nil)
    }

    var totalDuration: Double {
        items.reduce(0) { $0 + $1.duration }
    }

    var formattedTotalDuration: String {
        VideoItem.formatDuration(totalDuration)
    }

    var totalFileSize: Int64 {
        items.reduce(0) { $0 + $1.fileSize }
    }

    var formattedTotalFileSize: String {
        ByteCountFormatter.string(fromByteCount: totalFileSize, countStyle: .file)
    }

    var canMerge: Bool {
        items.count >= 2 && !isMerging
    }

    var compatibilityWarning: String? {
        let loaded = items.filter { !$0.isLoadingMetadata }
        guard loaded.count >= 2 else { return nil }

        var warnings: [String] = []

        let codecs = Set(loaded.map(\.codec).filter { $0 != "—" })
        if codecs.count > 1 {
            warnings.append("Codec berbeda (\(codecs.sorted().joined(separator: ", ")))")
        }

        let resolutions = Set(loaded.map(\.resolution).filter { $0 != "—" })
        if resolutions.count > 1 {
            warnings.append("Resolusi berbeda (\(resolutions.sorted().joined(separator: ", ")))")
        }

        let hasNonNativeFormat = items.contains {
            let ext = $0.url.pathExtension.lowercased()
            return ext == "mkv" || ext == "ts" || ext == "mts"
        }
        if hasNonNativeFormat && selectedEngine == .avFoundation {
            warnings.append("Format MKV/TS sebaiknya gunakan engine FFmpeg (-c copy)")
        }

        if warnings.isEmpty {
            return nil
        }
        return warnings.joined(separator: " • ") + ". Tanpa render ulang bekerja paling optimal jika codec & resolusi sama."
    }

    func openFilePicker() {
        let panel = NSOpenPanel()
        panel.title = "Pilih File Video"
        panel.message = "Pilih minimal 2 file MP4/MOV untuk digabungkan tanpa render ulang."
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true

        var contentTypes: [UTType] = [.mpeg4Movie, .quickTimeMovie, .movie]
        if let mkv = UTType(filenameExtension: "mkv") { contentTypes.append(mkv) }
        if let m4v = UTType(filenameExtension: "m4v") { contentTypes.append(m4v) }
        if let ts = UTType(filenameExtension: "ts") { contentTypes.append(ts) }
        panel.allowedContentTypes = contentTypes

        if panel.runModal() == .OK {
            addURLs(panel.urls)
        }
    }

    func addURLs(_ urls: [URL]) {
        errorMessage = nil
        let validURLs = urls.filter { url in
            supportedExtensions.contains(url.pathExtension.lowercased())
        }
        guard !validURLs.isEmpty else { return }

        var newItems: [VideoItem] = []
        for url in validURLs {
            let item = VideoItem(url: url)
            items.append(item)
            newItems.append(item)
        }

        // If user dropped MKV/TS and FFmpeg is available, auto-suggest FFmpeg
        let hasMKVOrTS = validURLs.contains {
            let ext = $0.pathExtension.lowercased()
            return ext == "mkv" || ext == "ts" || ext == "mts"
        }
        if hasMKVOrTS && isFFmpegAvailable {
            selectedEngine = .ffmpeg
        }

        for item in newItems {
            let itemID = item.id
            let itemURL = item.url
            Task {
                let meta = await MetadataLoader.loadMetadata(for: itemURL)
                if let index = self.items.firstIndex(where: { $0.id == itemID }) {
                    self.items[index].duration = meta.duration
                    self.items[index].resolution = meta.resolution
                    self.items[index].codec = meta.codec
                    self.items[index].frameRate = meta.frameRate
                    self.items[index].thumbnail = meta.thumbnail
                    self.items[index].isLoadingMetadata = false
                }
            }
        }
    }

    func removeItem(_ item: VideoItem) {
        items.removeAll { $0.id == item.id }
    }

    func moveItems(from source: IndexSet, to destination: Int) {
        items.move(fromOffsets: source, toOffset: destination)
    }

    func moveUp(_ item: VideoItem) {
        guard let index = items.firstIndex(of: item), index > 0 else { return }
        items.swapAt(index, index - 1)
    }

    func moveDown(_ item: VideoItem) {
        guard let index = items.firstIndex(of: item), index < items.count - 1 else { return }
        items.swapAt(index, index + 1)
    }

    func sortByName(ascending: Bool) {
        items.sort {
            let cmp = $0.fileName.localizedStandardCompare($1.fileName)
            return ascending ? (cmp == .orderedAscending) : (cmp == .orderedDescending)
        }
    }

    func reverseOrder() {
        items.reverse()
    }

    func clearAll() {
        items.removeAll()
        errorMessage = nil
        lastOutputURL = nil
        lastElapsedSeconds = nil
        progress = 0
    }

    func startMerge() {
        guard canMerge else { return }

        if selectedEngine == .ffmpeg && !isFFmpegAvailable {
            errorMessage = MergeError.ffmpegNotFound.localizedDescription
            return
        }

        let savePanel = NSSavePanel()
        savePanel.title = "Simpan Video Gabungan"
        savePanel.prompt = "Gabungkan"
        savePanel.canCreateDirectories = true

        let defaultExt = defaultOutputExtension()
        let baseName = items.first?.url.deletingPathExtension().lastPathComponent ?? "video"
        savePanel.nameFieldStringValue = "\(baseName)_merged.\(defaultExt)"
        if let firstDir = items.first?.url.deletingLastPathComponent() {
            savePanel.directoryURL = firstDir
        }

        var allowedTypes: [UTType] = [.mpeg4Movie, .quickTimeMovie]
        if selectedEngine == .ffmpeg, let mkv = UTType(filenameExtension: "mkv") {
            allowedTypes.append(mkv)
        }
        savePanel.allowedContentTypes = allowedTypes

        guard savePanel.runModal() == .OK, let outputURL = savePanel.url else {
            return
        }

        runMerge(to: outputURL)
    }

    private func defaultOutputExtension() -> String {
        let firstExt = items.first?.url.pathExtension.lowercased() ?? "mp4"
        if selectedEngine == .avFoundation {
            return (firstExt == "mov" || firstExt == "m4v") ? firstExt : "mp4"
        }
        return firstExt.isEmpty ? "mp4" : firstExt
    }

    private func runMerge(to outputURL: URL) {
        let currentItems = items
        let currentEngine = selectedEngine
        let service = mergerService

        isMerging = true
        progress = 0
        errorMessage = nil
        lastOutputURL = nil
        lastElapsedSeconds = nil

        let startTime = Date()

        Task { [weak self] in
            guard let self else { return }
            do {
                try await service.merge(
                    items: currentItems,
                    outputURL: outputURL,
                    engine: currentEngine
                ) { [weak viewModel = self] newProgress in
                    Task { @MainActor in
                        viewModel?.progress = newProgress
                    }
                }

                let elapsed = Date().timeIntervalSince(startTime)
                self.isMerging = false
                self.progress = 1.0
                self.lastOutputURL = outputURL
                self.lastElapsedSeconds = elapsed
            } catch {
                self.isMerging = false
                self.progress = 0
                self.errorMessage = error.localizedDescription
            }
        }
    }

    func cancelMerge() {
        mergerService.cancel()
    }

    func revealLastOutputInFinder() {
        guard let url = lastOutputURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func openLastOutput() {
        guard let url = lastOutputURL else { return }
        NSWorkspace.shared.open(url)
    }
}
