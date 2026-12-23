import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Meine Share Extension Principal View Controller

@objc(MeineShareViewController)
final class MeineShareViewController: UIViewController {
    private var hostingController: UIHostingController<MeineShareRootView>?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        let rootView = MeineShareRootView(
            extensionContext: extensionContext,
            onOpenHostApp: { [weak self] url in
                self?.openHostURL(url)
            },
            onCancel: { [weak self] in
                let err = NSError(domain: "app.meine.ios.share", code: NSUserCancelledError, userInfo: nil)
                self?.extensionContext?.cancelRequest(withError: err)
            },
            onComplete: { [weak self] in
                self?.extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
            }
        )

        let host = UIHostingController(rootView: rootView)
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        host.didMove(toParent: self)
        self.hostingController = host
    }

    private func openHostURL(_ url: URL) {
        let selector = sel_registerName("openURL:")
        var responder: UIResponder? = self
        while let current = responder {
            if current.responds(to: selector) {
                _ = current.perform(selector, with: url)
                return
            }
            responder = current.next
        }
    }
}

// MARK: - Incoming Preview Item

private struct IncomingSharePreview: Identifiable {
    let id = UUID()
    let displayName: String
    let subtitle: String
    let symbol: String
    let provider: NSItemProvider
    let preferredTypeID: String
}

// MARK: - SwiftUI Share Composer Sheet

private struct MeineShareRootView: View {
    let extensionContext: NSExtensionContext?
    let onOpenHostApp: (URL) -> Void
    let onCancel: () -> Void
    let onComplete: () -> Void

    @State private var previews: [IncomingSharePreview] = []
    @State private var servers: [MeineShareServerOption] = []
    @State private var destination: MeineShareDestinationKind = .localLibrary
    @State private var selectedServerID: String = ""
    @State private var remoteFolderOverride: String = ""
    @State private var askDeleteLocalAfterUpload: Bool = true
    @State private var isProcessing: Bool = false
    @State private var statusText: String = ""
    @State private var errorMessage: String?

    var body: some View {
        NavigationView {
            Form {
                Section("Nội dung nhận được (\(previews.count))") {
                    if previews.isEmpty {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Đang kiểm tra tệp được chia sẻ...")
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        ForEach(previews) { item in
                            HStack(spacing: 12) {
                                Image(systemName: item.symbol)
                                    .font(.title3)
                                    .foregroundStyle(.blue)
                                    .frame(width: 28)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.displayName)
                                        .font(.subheadline.weight(.semibold))
                                        .lineLimit(1)
                                    Text(item.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                }

                Section("Đích lưu / Tải lên") {
                    Picker("Đích đến", selection: $destination) {
                        ForEach(MeineShareDestinationKind.allCases) { kind in
                            Label(kind.title, systemImage: kind.symbol).tag(kind)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }

                if destination == .linkedServer {
                    Section("Chọn Máy chủ từ xa") {
                        if servers.isEmpty {
                            Text("Chưa có máy chủ liên kết nào. Hãy thêm WebDAV, S3, SFTP, FTP, NFS hoặc Drive trong Meine -> Cài đặt -> Lưu trữ liên kết.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            Picker("Máy chủ", selection: $selectedServerID) {
                                ForEach(servers) { srv in
                                    Text("\(srv.name) (\(srv.kindLabel))").tag(srv.id)
                                }
                            }
                            TextField("Thư mục đích (bỏ trống = mặc định)", text: $remoteFolderOverride)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            Toggle("Hỏi xóa bản gốc cục bộ sau khi upload", isOn: $askDeleteLocalAfterUpload)
                        }
                    }
                }

                if let errorMessage, !errorMessage.isEmpty {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }

                if isProcessing {
                    Section {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text(statusText.isEmpty ? "Đang đóng gói chuyển sang Meine..." : statusText)
                                .font(.subheadline)
                        }
                    }
                }
            }
            .navigationTitle("Gửi sang Meine")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { onCancel() }
                        .disabled(isProcessing)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(destination == .linkedServer ? "Tải lên" : "Lưu vào Meine") {
                        Task { await submitShare() }
                    }
                    .font(.body.weight(.semibold))
                    .disabled(isProcessing || previews.isEmpty || (destination == .linkedServer && servers.isEmpty))
                }
            }
            .task {
                loadContext()
            }
        }
        .navigationViewStyle(.stack)
    }

    private func loadContext() {
        servers = MeineShareHandoffBridge.loadServerOptions()
        if selectedServerID.isEmpty, let first = servers.first {
            selectedServerID = first.id
        }
        guard let inputItems = extensionContext?.inputItems as? [NSExtensionItem] else { return }
        var found: [IncomingSharePreview] = []
        for extItem in inputItems {
            for provider in extItem.attachments ?? [] {
                let typeID = pickPreferredType(for: provider)
                let suggested = provider.suggestedName ?? "Tệp chia sẻ"
                let sym = symbolForType(typeID)
                found.append(IncomingSharePreview(
                    displayName: suggested,
                    subtitle: typeID,
                    symbol: sym,
                    provider: provider,
                    preferredTypeID: typeID
                ))
            }
        }
        previews = found
    }

    private func pickPreferredType(for provider: NSItemProvider) -> String {
        let priority = [
            UTType.fileURL.identifier,
            UTType.movie.identifier,
            UTType.audio.identifier,
            UTType.pdf.identifier,
            UTType.archive.identifier,
            UTType.image.identifier,
            UTType.url.identifier,
            UTType.plainText.identifier,
            UTType.data.identifier
        ]
        for tid in priority where provider.hasItemConformingToTypeIdentifier(tid) {
            return tid
        }
        return provider.registeredTypeIdentifiers.first ?? UTType.data.identifier
    }

    private func symbolForType(_ typeID: String) -> String {
        if typeID.contains("movie") || typeID.contains("video") { return "film.fill" }
        if typeID.contains("audio") || typeID.contains("mp3") { return "waveform" }
        if typeID.contains("image") || typeID.contains("jpeg") || typeID.contains("png") { return "photo.fill" }
        if typeID.contains("pdf") { return "doc.richtext.fill" }
        if typeID.contains("url") { return "link" }
        if typeID.contains("text") { return "doc.text.fill" }
        return "doc.fill"
    }

    private func submitShare() async {
        isProcessing = true
        errorMessage = nil
        var stagedItems: [MeineShareHandoffItem] = []

        let activeServer = servers.first(where: { $0.id == selectedServerID })
        let chosenRemoteFolder: String? = {
            let trimmed = remoteFolderOverride.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
            return activeServer?.remoteFolder
        }()

        for (index, item) in previews.enumerated() {
            statusText = "Đang chuẩn bị mục \(index + 1)/\(previews.count)..."
            if let handoff = await materializeAttachment(
                item,
                destination: destination,
                profileID: destination == .linkedServer ? selectedServerID : nil,
                remoteFolder: destination == .linkedServer ? chosenRemoteFolder : nil,
                askDelete: destination == .linkedServer ? askDeleteLocalAfterUpload : false
            ) {
                stagedItems.append(handoff)
            }
        }

        guard !stagedItems.isEmpty else {
            isProcessing = false
            errorMessage = "Không đọc được nội dung tệp được chia sẻ."
            return
        }

        MeineShareHandoffBridge.enqueueItems(stagedItems)
        if let openURL = URL(string: "meine://share-inbox") {
            onOpenHostApp(openURL)
        }
        try? await Task.sleep(nanoseconds: 180_000_000)
        isProcessing = false
        onComplete()
    }

    private func materializeAttachment(
        _ preview: IncomingSharePreview,
        destination: MeineShareDestinationKind,
        profileID: String?,
        remoteFolder: String?,
        askDelete: Bool
    ) async -> MeineShareHandoffItem? {
        let provider = preview.provider
        let typeID = preview.preferredTypeID

        // 1. Try file representation first (handles files, images, videos, PDFs, archives without RAM spikes!)
        if typeID != UTType.plainText.identifier && typeID != UTType.url.identifier {
            if let result = await loadFileURL(from: provider, typeID: typeID, suggestedName: preview.displayName) {
                defer { try? FileManager.default.removeItem(at: result.localURL.deletingLastPathComponent()) }
                if let staged = try? MeineShareHandoffBridge.stageFile(from: result.localURL, preferredName: result.preferredName) {
                    return MeineShareHandoffItem(
                        id: UUID().uuidString,
                        stagedRelativePath: staged.relativePath,
                        originalFileName: staged.fileName,
                        originalSourceURLString: result.originalURL?.absoluteString,
                        sharedURLString: nil,
                        sharedText: nil,
                        destinationKind: destination,
                        targetProfileID: profileID,
                        targetRemoteFolder: remoteFolder,
                        askDeleteLocalAfterUpload: askDelete,
                        sizeBytes: staged.sizeBytes,
                        createdAt: Date()
                    )
                }
            }
        }

        // 2. Fallback to item loading (URLs, plain text, UIImage, Data)
        return await withCheckedContinuation { cont in
            provider.loadItem(forTypeIdentifier: typeID, options: nil) { rawItem, _ in
                if let url = rawItem as? URL {
                    if url.isFileURL,
                       let staged = try? MeineShareHandoffBridge.stageFile(from: url, preferredName: preview.displayName) {
                        cont.resume(returning: MeineShareHandoffItem(
                            id: UUID().uuidString,
                            stagedRelativePath: staged.relativePath,
                            originalFileName: staged.fileName,
                            originalSourceURLString: url.absoluteString,
                            sharedURLString: nil,
                            sharedText: nil,
                            destinationKind: destination,
                            targetProfileID: profileID,
                            targetRemoteFolder: remoteFolder,
                            askDeleteLocalAfterUpload: askDelete,
                            sizeBytes: staged.sizeBytes,
                            createdAt: Date()
                        ))
                        return
                    }
                    cont.resume(returning: MeineShareHandoffItem(
                        id: UUID().uuidString,
                        stagedRelativePath: nil,
                        originalFileName: url.host ?? preview.displayName,
                        originalSourceURLString: nil,
                        sharedURLString: url.absoluteString,
                        sharedText: nil,
                        destinationKind: destination,
                        targetProfileID: profileID,
                        targetRemoteFolder: remoteFolder,
                        askDeleteLocalAfterUpload: false,
                        sizeBytes: 0,
                        createdAt: Date()
                    ))
                    return
                }
                if let text = rawItem as? String {
                    let isLink = text.hasPrefix("http://") || text.hasPrefix("https://") || text.hasPrefix("magnet:")
                    cont.resume(returning: MeineShareHandoffItem(
                        id: UUID().uuidString,
                        stagedRelativePath: nil,
                        originalFileName: preview.displayName,
                        originalSourceURLString: nil,
                        sharedURLString: isLink ? text.trimmingCharacters(in: .whitespacesAndNewlines) : nil,
                        sharedText: isLink ? nil : text,
                        destinationKind: destination,
                        targetProfileID: profileID,
                        targetRemoteFolder: remoteFolder,
                        askDeleteLocalAfterUpload: false,
                        sizeBytes: Int64(text.utf8.count),
                        createdAt: Date()
                    ))
                    return
                }
                if let img = rawItem as? UIImage, let data = img.jpegData(compressionQuality: 0.92),
                   let staged = try? MeineShareHandoffBridge.stageData(data, fileName: "\(preview.displayName).jpg") {
                    cont.resume(returning: MeineShareHandoffItem(
                        id: UUID().uuidString,
                        stagedRelativePath: staged.relativePath,
                        originalFileName: staged.fileName,
                        originalSourceURLString: nil,
                        sharedURLString: nil,
                        sharedText: nil,
                        destinationKind: destination,
                        targetProfileID: profileID,
                        targetRemoteFolder: remoteFolder,
                        askDeleteLocalAfterUpload: false,
                        sizeBytes: staged.sizeBytes,
                        createdAt: Date()
                    ))
                    return
                }
                if let data = rawItem as? Data,
                   let staged = try? MeineShareHandoffBridge.stageData(data, fileName: preview.displayName) {
                    cont.resume(returning: MeineShareHandoffItem(
                        id: UUID().uuidString,
                        stagedRelativePath: staged.relativePath,
                        originalFileName: staged.fileName,
                        originalSourceURLString: nil,
                        sharedURLString: nil,
                        sharedText: nil,
                        destinationKind: destination,
                        targetProfileID: profileID,
                        targetRemoteFolder: remoteFolder,
                        askDeleteLocalAfterUpload: false,
                        sizeBytes: staged.sizeBytes,
                        createdAt: Date()
                    ))
                    return
                }
                cont.resume(returning: nil)
            }
        }
    }

    private func loadFileURL(from provider: NSItemProvider, typeID: String, suggestedName: String) async -> (localURL: URL, originalURL: URL?, preferredName: String)? {
        await withCheckedContinuation { cont in
            provider.loadFileRepresentation(forTypeIdentifier: typeID) { tempURL, _ in
                guard let tempURL else {
                    cont.resume(returning: nil)
                    return
                }
                // Copy immediately inside the callback before iOS deletes tempURL
                let scratchDir = FileManager.default.temporaryDirectory.appendingPathComponent("MeineShareCopy_\(UUID().uuidString)", isDirectory: true)
                try? FileManager.default.createDirectory(at: scratchDir, withIntermediateDirectories: true)
                let fileName = tempURL.lastPathComponent.isEmpty ? suggestedName : tempURL.lastPathComponent
                let copyURL = scratchDir.appendingPathComponent(fileName)
                do {
                    try FileManager.default.copyItem(at: tempURL, to: copyURL)
                    cont.resume(returning: (copyURL, tempURL, fileName))
                } catch {
                    cont.resume(returning: nil)
                }
            }
        }
    }
}
