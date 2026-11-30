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
                        CachedCoverImage(urlString: item.coverURL, fallbackSymbol: item.symbol)
                            .frame(width: 48, height: 48)
                            .background(app.theme.filledAccentColor.opacity(0.22))
                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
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
                        Button {
                            let clean = newPlaylistTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !clean.isEmpty else { return }
                            HapticTap.success()
                            _ = app.createQuickMusicPlaylist(title: clean, initialTrack: (sourceID, item))
                            newPlaylistTitle = ""
                            dismiss()
                        } label: {
                            Text("Tạo")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(app.theme.filledAccentInkColor)
                                .padding(.horizontal, 14)
                                .frame(minHeight: 44)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(app.theme.filledAccentColor)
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
    var onCreateTap: () -> Void

    var body: some View {
        let playlists = app.musicPlaylists
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Playlist Nhạc")
                        .font(.system(.headline, design: .serif).weight(.semibold))
                        .foregroundStyle(app.theme.inkColor)
                    Text(playlists.isEmpty ? "Gom bài yêu thích từ mọi nguồn & bật Automix" : "\(playlists.count) playlist · Chạm để phát hoặc bật Automix")
                        .font(.caption)
                        .foregroundStyle(app.theme.secondaryInkColor)
                }
                Spacer()
                Button {
                    HapticTap.light()
                    onCreateTap()
                } label: {
                    Label("Tạo mới", systemImage: "plus")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(app.theme.filledAccentInkColor)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .background(app.theme.filledAccentColor, in: Capsule())
                }
                .buttonStyle(.plain)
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
                            .background(app.theme.filledAccentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Tạo Playlist Nhạc đầu tiên")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(app.theme.inkColor)
                            Text("Gom bài từ mọi nguồn · Phát liền mạch bằng DJ Automix")
                                .font(.caption)
                                .foregroundStyle(app.theme.secondaryInkColor)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                            .foregroundStyle(app.theme.filledAccentColor)
                    }
                    .padding(12)
                    .frame(minHeight: 62)
                    .liquidGlassCard(cornerRadius: 18, border: app.theme.hairlineBorderColor)
                }
                .buttonStyle(.plain)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(Array(playlists.enumerated()), id: \.element.id) { idx, col in
                            let resolved = app.playlistItems(for: col)
                            let firstCover = resolved.first?.item.coverURL
                            VStack(alignment: .leading, spacing: 10) {
                                NavigationLink(value: Route.collection(col.id)) {
                                    ZStack(alignment: .bottomTrailing) {
                                        CachedCoverImage(urlString: firstCover, fallbackSymbol: "music.note.list")
                                            .frame(width: 158, height: 112)
                                            .background(
                                                LinearGradient(
                                                    colors: [app.theme.filledAccentColor.opacity(0.72), app.theme.primaryColor.opacity(0.65)],
                                                    startPoint: .topLeading,
                                                    endPoint: .bottomTrailing
                                                )
                                            )
                                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                                        Text("\(resolved.count) bài")
                                            .font(.caption2.weight(.bold).monospacedDigit())
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(.black.opacity(0.55), in: Capsule())
                                            .padding(8)
                                    }
                                }
                                .buttonStyle(.plain)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(col.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(app.theme.inkColor)
                                        .lineLimit(1)
                                    Text(resolved.first?.item.title ?? "Chưa có bài hát")
                                        .font(.caption2)
                                        .foregroundStyle(app.theme.secondaryInkColor)
                                        .lineLimit(1)
                                }

                                HStack(spacing: 8) {
                                    Button {
                                        HapticTap.medium()
                                        app.playPlaylist(col, startIndex: 0, automix: false)
                                    } label: {
                                        Label("Phát", systemImage: "play.fill")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(app.theme.filledAccentInkColor)
                                            .frame(maxWidth: .infinity, minHeight: 44)
                                            .background(app.theme.filledAccentColor, in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(resolved.isEmpty)

                                    Button {
                                        HapticTap.medium()
                                        app.playPlaylist(col, startIndex: 0, automix: true)
                                    } label: {
                                        Image(systemName: "infinity")
                                            .font(.subheadline.weight(.bold))
                                            .foregroundStyle(app.theme.filledAccentColor)
                                            .frame(width: 44, height: 44)
                                            .background(app.theme.filledAccentColor.opacity(0.14), in: Circle())
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(resolved.isEmpty)
                                    .accessibilityLabel("Phát Playlist với Automix")
                                }
                            }
                            .padding(10)
                            .frame(width: 178)
                            .liquidGlassCard(cornerRadius: 20, border: app.theme.hairlineBorderColor)
                            .catalogReveal(index: idx)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }
}
