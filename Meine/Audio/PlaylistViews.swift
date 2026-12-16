import SwiftUI

// MARK: - 1-Tap Add Track to Playlist Sheet (With Quick New Playlist Creation)

struct AddToPlaylistSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var sourceID: SourceID
    var item: CatalogItem

    @State private var newPlaylistTitle = ""
    @State private var showCreateField = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        CachedCoverImage(urlString: item.coverURL, fallbackSymbol: item.symbol, maxPixelSize: 144)
                            .frame(width: 48, height: 48)
                            .background(app.theme.filledAccentColor.opacity(0.22))
                            .meineMediaFrame(cornerRadius: app.theme.controlCornerRadius)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                            Text(item.artist ?? item.subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .padding(.vertical, 2)
                }

                Section("Tạo Playlist nhạc mới") {
                    HStack(spacing: 10) {
                        TextField("Tên playlist (VD: Chill Đêm Khuya)…", text: $newPlaylistTitle)
                        Button("Tạo") {
                            let clean = newPlaylistTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !clean.isEmpty else { return }
                            HapticTap.success()
                            _ = app.createQuickMusicPlaylist(title: clean, initialTrack: (sourceID, item))
                            newPlaylistTitle = ""
                            dismiss()
                        }
                        .buttonStyle(MeineButtonStyle(.primary, fullWidth: false, compact: true))
                        .disabled(newPlaylistTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }

                Section("Thêm vào Playlist có sẵn (\(app.musicPlaylists.count))") {
                    if app.musicPlaylists.isEmpty {
                        Text("Chưa có Playlist nhạc nào — hãy nhập tên ở trên để tạo ngay.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        let ref = app.mediaRef(sourceID: sourceID, item: item)
                        ForEach(app.musicPlaylists) { col in
                            let alreadyIn = col.items.contains(ref)
                            Button {
                                HapticTap.selection()
                                if alreadyIn {
                                    app.removeItem(ref, fromCollectionID: col.id)
                                    app.showHUD("Đã gỡ khỏi \(col.title)")
                                } else {
                                    app.addItem(item, sourceID: sourceID, toCollectionID: col.id)
                                    dismiss()
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: alreadyIn ? "checkmark.circle.fill" : "music.note.list")
                                        .font(.title3)
                                        .foregroundStyle(alreadyIn ? app.theme.filledAccentColor : .secondary)
                                        .frame(width: 34)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(col.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                        Text("\(col.items.count) bài hát")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if alreadyIn {
                                        Text("Đã có")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(app.theme.filledAccentColor)
                                    }
                                }
                                .frame(minHeight: 44)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .navigationTitle("Thêm vào Playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Xong") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Featured Liquid Metallic Music Playlist Shelf (Home & Library)

struct MusicPlaylistShelfView: View {
    @Environment(AppModel.self) private var app
    var showCreateButton: Bool = true
    var onCreateTap: () -> Void

    var body: some View {
        let playlists = app.musicPlaylists
        let controlShape = app.theme.controlShape()
        let pillShape = app.theme.pillShape()

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Playlist")
                    .font(.system(.title3, design: app.theme.displayFontDesign).weight(.bold))
                    .foregroundStyle(.primary)
                Spacer()
                if showCreateButton && !playlists.isEmpty {
                    Button {
                        HapticTap.light()
                        onCreateTap()
                    } label: {
                        Label("Tạo", systemImage: "plus")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(app.theme.filledAccentInkColor)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(app.theme.filledAccentColor, in: pillShape)
                    }
                    .buttonStyle(TactileCardButtonStyle(pressScale: 0.96))
                }
            }

            if playlists.isEmpty {
                Button {
                    HapticTap.light()
                    onCreateTap()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "music.note.list")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(app.theme.filledAccentColor)
                            .frame(width: 44, height: 44)
                            .background(app.theme.filledAccentColor.opacity(0.14), in: controlShape)
                        Text("Tạo Playlist nhạc đầu tiên")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Spacer(minLength: 4)
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                            .foregroundStyle(app.theme.filledAccentColor)
                    }
                    .padding(12)
                    .frame(minHeight: 58)
                    .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)
                }
                .buttonStyle(TactileCardButtonStyle(pressScale: 0.985))
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(playlists) { col in
                            let resolved = app.playlistItems(for: col)
                            let firstCover = resolved.first?.item.coverURL
                            let allOffline = !resolved.isEmpty && resolved.allSatisfy {
                                app.downloads.isDownloaded(sourceID: $0.sourceID, itemID: $0.item.id)
                            }
                            VStack(alignment: .leading, spacing: 9) {
                                NavigationLink(value: Route.collection(col.id)) {
                                    ZStack(alignment: .bottomTrailing) {
                                        CachedCoverImage(urlString: firstCover, fallbackSymbol: "music.note.list", maxPixelSize: 360)
                                            .frame(width: 162, height: 108)
                                            .background(
                                                LinearGradient(
                                                    colors: [app.theme.filledAccentColor.opacity(0.72), app.theme.primaryColor.opacity(0.65)],
                                                    startPoint: .topLeading,
                                                    endPoint: .bottomTrailing
                                                )
                                            )
                                            .meineMediaFrame(cornerRadius: app.theme.controlCornerRadius)

                                        Text("\(resolved.count) bài")
                                            .font(.caption2.weight(.bold).monospacedDigit())
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3.5)
                                            .background(.black.opacity(0.58), in: pillShape)
                                            .padding(8)
                                    }
                                }
                                .buttonStyle(TactileCardButtonStyle())
                                .contextMenu {
                                    if !resolved.isEmpty {
                                        Button {
                                            HapticTap.light()
                                            app.downloads.downloadPlaylist(entries: resolved) { app.showHUD($0) }
                                        } label: {
                                            Label("Tải toàn bộ Playlist từ nguồn về", systemImage: "arrow.down.circle")
                                        }
                                    }
                                }

                                Text(col.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)

                                HStack(spacing: 6) {
                                    Button {
                                        HapticTap.medium()
                                        app.playPlaylist(col, startIndex: 0, automix: false)
                                    } label: {
                                        Image(systemName: "play.fill")
                                            .font(.subheadline.weight(.bold))
                                            .offset(x: MeineOpticalIconOffset.x(for: "play.fill", size: 15))
                                            .foregroundStyle(app.theme.filledAccentInkColor)
                                            .frame(maxWidth: .infinity, minHeight: 44)
                                            .background(app.theme.filledAccentColor, in: controlShape)
                                    }
                                    .buttonStyle(TactileCardButtonStyle(pressScale: 0.96))
                                    .disabled(resolved.isEmpty)
                                    .accessibilityLabel("Phát \(col.title)")

                                    Button {
                                        HapticTap.medium()
                                        app.playPlaylist(col, startIndex: 0, automix: true)
                                    } label: {
                                        Image(systemName: "infinity")
                                            .font(.subheadline.weight(.bold))
                                            .foregroundStyle(app.theme.filledAccentColor)
                                            .frame(width: 44, height: 44)
                                            .background(app.theme.filledAccentColor.opacity(0.14), in: controlShape)
                                    }
                                    .buttonStyle(TactileCardButtonStyle(pressScale: 0.94))
                                    .disabled(resolved.isEmpty)
                                    .accessibilityLabel("Phát \(col.title) với Automix")

                                    Button {
                                        HapticTap.light()
                                        app.downloads.downloadPlaylist(entries: resolved) { app.showHUD($0) }
                                    } label: {
                                        Image(systemName: allOffline ? "arrow.down.circle.fill" : "arrow.down.circle")
                                            .font(.subheadline.weight(.bold))
                                            .foregroundStyle(allOffline ? app.theme.successColor : app.theme.filledAccentColor)
                                            .frame(width: 44, height: 44)
                                            .background(
                                                (allOffline ? app.theme.successColor : app.theme.filledAccentColor).opacity(0.14),
                                                in: controlShape
                                            )
                                    }
                                    .buttonStyle(TactileCardButtonStyle(pressScale: 0.94))
                                    .disabled(resolved.isEmpty)
                                    .accessibilityLabel(allOffline ? "Đã tải toàn bộ \(col.title)" : "Tải \(col.title) offline")
                                }
                            }
                            .padding(10)
                            .frame(width: 182)
                            .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }
}
