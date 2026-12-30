# MP4 Merger — macOS Apple Silicon (Tanpa Render Ulang)

Aplikasi native macOS (SwiftUI + AVFoundation) untuk menggabungkan beberapa file video MP4/MOV **tanpa render ulang** (*lossless stream copy*), sehingga kualitas video 100% asli dan proses penggabungan berlangsung sangat cepat.

## Fitur Utama
- **Apple Silicon Native (`arm64`)**: Dibangun dengan Swift & SwiftUI untuk Mac M1/M2/M3/M4 (macOS 13.0 Ventura ke atas).
- **2 Engine Lossless (Tanpa Re-encode)**:
  1. **Native macOS (`AVFoundation` Passthrough)** — Default, tidak butuh aplikasi tambahan apa pun. Cocok untuk `.mp4`, `.mov`, `.m4v`.
  2. **FFmpeg (`-c copy`)** — Opsional, mendukung `.mp4`, `.mov`, `.m4v`, `.mkv`, `.ts` dengan kompatibilitas container maksimal.
- **Drag & Drop + Pengurutan**: Seret file langsung ke jendela aplikasi, ubah urutan (drag / tombol naik-turun / urutkan A–Z), lihat thumbnail, durasi, resolusi, dan codec.
- **Deteksi Kompatibilitas Otomatis**: Memberi peringatan jika ada video dengan codec atau resolusi berbeda.

## Cara Build & Jalankan di Mac Apple Silicon

Pastikan Xcode Command Line Tools sudah terpasang (jika belum, jalankan `xcode-select --install`).

```bash
cd MP4Merger
chmod +x build_app.sh
./build_app.sh
```

Hasil aplikasi berada di `dist/MP4Merger.app`. Untuk langsung membukanya:

```bash
open dist/MP4Merger.app
```

### Opsi Tambahan
- **Pasang langsung ke `/Applications`**:
  ```bash
  ./build_app.sh --install
  ```
- **Buat file installer `.dmg`**:
  ```bash
  ./build_app.sh --dmg
  ```
- **Jalankan cepat tanpa build `.app`**:
  ```bash
  swift run
  ```

### (Opsional) Mengaktifkan Engine FFmpeg
Jika ingin memakai mode **FFmpeg (`-c copy`)** untuk file `.mkv`/`.ts` atau file MP4 dengan struktur stream khusus:
```bash
brew install ffmpeg
```
Aplikasi otomatis mendeteksi FFmpeg di `/opt/homebrew/bin/ffmpeg`.
