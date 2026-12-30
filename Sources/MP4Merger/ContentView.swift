import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @ObservedObject var viewModel: MergerViewModel

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()

            if viewModel.items.isEmpty {
                emptyDropZone
            } else {
                videoListSection
            }

            if let warning = viewModel.compatibilityWarning {
                warningBanner(warning)
            }

            if let error = viewModel.errorMessage {
                errorBanner(error)
            }

            if let outputURL = viewModel.lastOutputURL, !viewModel.isMerging {
                successBanner(outputURL: outputURL)
            }

            Divider()
            footerControls
        }
        .frame(minWidth: 740, minHeight: 540)
        .onDrop(of: [.fileURL], isTargeted: $viewModel.isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 12) {
            Image(systemName: "film.stack.fill")
                .font(.system(size: 26))
                .foregroundStyle(.tint)

            VStack(alignment: .leading, spacing: 2) {
                Text("MP4 Merger — Lossless")
                    .font(.headline)
                Text("Gabungkan video tanpa render ulang • Apple Silicon Native")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                viewModel.openFilePicker()
            } label: {
                Label("Tambah Video", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .disabled(viewModel.isMerging)

            if !viewModel.items.isEmpty {
                Menu {
                    Button("Urutkan Nama (A → Z)") {
                        viewModel.sortByName(ascending: true)
                    }
                    Button("Urutkan Nama (Z → A)") {
                        viewModel.sortByName(ascending: false)
                    }
                    Button("Balik Urutan") {
                        viewModel.reverseOrder()
                    }
                    Divider()
                    Button("Hapus Semua", role: .destructive) {
                        viewModel.clearAll()
                    }
                } label: {
                    Label("Urutkan", systemImage: "arrow.up.arrow.down")
                }
                .disabled(viewModel.isMerging)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(.ultraThinMaterial)
    }

    // MARK: - Empty State / Drop Zone

    private var emptyDropZone: some View {
        VStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(
                        style: StrokeStyle(lineWidth: 2, dash: [8, 6])
                    )
                    .foregroundStyle(viewModel.isDropTargeted ? Color.accentColor : Color.secondary.opacity(0.4))
                    .background(
                        RoundedRectangle(cornerRadius: 16)
                            .fill(viewModel.isDropTargeted ? Color.accentColor.opacity(0.08) : Color.clear)
                    )

                VStack(spacing: 12) {
                    Image(systemName: "arrow.down.doc.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(viewModel.isDropTargeted ? Color.accentColor : Color.secondary)

                    Text("Seret & lepas file MP4 ke sini")
                        .font(.title3.weight(.semibold))

                    Text("Mendukung MP4, MOV, M4V (dan MKV/TS via FFmpeg)\nKualitas 100% asli • Proses super cepat tanpa re-encode")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)

                    Button {
                        viewModel.openFilePicker()
                    } label: {
                        Label("Pilih File dari Finder", systemImage: "folder")
                            .padding(.horizontal, 8)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .padding(.top, 4)
                }
                .padding(32)
            }
            .padding(24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Video List

    private var videoListSection: some View {
        VStack(spacing: 0) {
            HStack {
                Text("\(viewModel.items.count) video dalam antrean")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("Total durasi: \(viewModel.formattedTotalDuration)  •  Total ukuran: \(viewModel.formattedTotalFileSize)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
            .background(Color(nsColor: .controlBackgroundColor))

            Divider()

            List {
                ForEach(Array(viewModel.items.enumerated()), id: \.element.id) { index, item in
                    VideoRowView(
                        index: index + 1,
                        item: item,
                        isFirst: index == 0,
                        isLast: index == viewModel.items.count - 1,
                        isDisabled: viewModel.isMerging,
                        onMoveUp: { viewModel.moveUp(item) },
                        onMoveDown: { viewModel.moveDown(item) },
                        onDelete: { viewModel.removeItem(item) }
                    )
                }
                .onMove { source, destination in
                    viewModel.moveItems(from: source, to: destination)
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))
            .overlay {
                if viewModel.isDropTargeted {
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Color.accentColor, lineWidth: 3)
                        .background(Color.accentColor.opacity(0.08))
                        .padding(6)
                }
            }
        }
    }

    // MARK: - Banners

    private func warningBanner(_ text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(text)
                .font(.caption)
                .foregroundStyle(.primary)
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.12))
    }

    private func errorBanner(_ text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "xmark.octagon.fill")
                .foregroundStyle(.red)
            Text(text)
                .font(.caption)
                .foregroundStyle(.primary)
                .textSelection(.enabled)
            Spacer()
            Button("Tutup") {
                viewModel.errorMessage = nil
            }
            .buttonStyle(.borderless)
            .font(.caption)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.red.opacity(0.12))
    }

    private func successBanner(outputURL: URL) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .font(.title3)

            VStack(alignment: .leading, spacing: 2) {
                Text("Berhasil digabungkan tanpa render ulang!")
                    .font(.caption.weight(.semibold))
                let elapsedStr = viewModel.lastElapsedSeconds.map { String(format: " dalam %.2f detik", $0) } ?? ""
                Text("\(outputURL.lastPathComponent)\(elapsedStr)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer()

            Button("Putar") {
                viewModel.openLastOutput()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button("Buka di Finder") {
                viewModel.revealLastOutputInFinder()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.green.opacity(0.12))
    }

    // MARK: - Footer Controls

    private var footerControls: some View {
        VStack(spacing: 10) {
            if viewModel.isMerging {
                HStack(spacing: 12) {
                    ProgressView(value: viewModel.progress, total: 1.0)
                        .progressViewStyle(.linear)
                    Text("\(Int((viewModel.progress * 100).rounded()))%")
                        .font(.caption.monospacedDigit())
                        .frame(width: 38, alignment: .trailing)
                    Button("Batal") {
                        viewModel.cancelMerge()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text("Engine:")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)

                        Picker("", selection: $viewModel.selectedEngine) {
                            ForEach(MergeEngine.allCases) { engine in
                                Text(engine.rawValue).tag(engine)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 360)
                        .disabled(viewModel.isMerging)

                        if viewModel.selectedEngine == .ffmpeg {
                            Image(systemName: viewModel.isFFmpegAvailable ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                                .foregroundStyle(viewModel.isFFmpegAvailable ? .green : .orange)
                                .help(viewModel.isFFmpegAvailable
                                      ? "FFmpeg ditemukan di \(viewModel.ffmpegPath ?? "")"
                                      : "FFmpeg belum terpasang. Jalankan: brew install ffmpeg")
                        }
                    }

                    Text(viewModel.selectedEngine.subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    viewModel.startMerge()
                } label: {
                    Label(
                        viewModel.isMerging ? "Menggabungkan..." : "Gabungkan Video",
                        systemImage: "arrow.triangle.merge"
                    )
                    .padding(.horizontal, 10)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!viewModel.canMerge)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial)
    }

    // MARK: - Drag & Drop Helper

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard !viewModel.isMerging else { return false }
        var foundAny = false

        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                foundAny = true
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    var droppedURL: URL?
                    if let data = item as? Data {
                        droppedURL = URL(dataRepresentation: data, relativeTo: nil)
                    } else if let url = item as? URL {
                        droppedURL = url
                    }
                    if let url = droppedURL {
                        Task { @MainActor in
                            viewModel.addURLs([url])
                        }
                    }
                }
            }
        }
        return foundAny
    }
}

struct VideoRowView: View {
    let index: Int
    let item: VideoItem
    let isFirst: Bool
    let isLast: Bool
    let isDisabled: Bool
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text("\(index)")
                .font(.caption.monospacedDigit().weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 22, alignment: .trailing)

            ZStack {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.secondary.opacity(0.15))
                if let thumb = item.thumbnail {
                    Image(nsImage: thumb)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    Image(systemName: "film")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 68, height: 40)
            .clipShape(RoundedRectangle(cornerRadius: 6))

            VStack(alignment: .leading, spacing: 3) {
                Text(item.fileName)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.middle)

                HStack(spacing: 10) {
                    if item.isLoadingMetadata {
                        Text("Memuat info...")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Label(item.formattedDuration, systemImage: "clock")
                        Label(item.resolution, systemImage: "aspectratio")
                        Label(item.codec, systemImage: "cpu")
                        Text(item.formattedFileSize)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Spacer()

            HStack(spacing: 4) {
                Button(action: onMoveUp) {
                    Image(systemName: "chevron.up")
                }
                .buttonStyle(.borderless)
                .disabled(isFirst || isDisabled)
                .help("Pindah ke atas")

                Button(action: onMoveDown) {
                    Image(systemName: "chevron.down")
                }
                .buttonStyle(.borderless)
                .disabled(isLast || isDisabled)
                .help("Pindah ke bawah")

                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "trash")
                        .foregroundStyle(.red)
                }
                .buttonStyle(.borderless)
                .disabled(isDisabled)
                .help("Hapus dari daftar")
            }
        }
        .padding(.vertical, 4)
    }
}
