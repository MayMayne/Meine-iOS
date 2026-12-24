import AVFoundation
import Combine
import Foundation
import os
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers
#if canImport(Translation)
import Translation
#endif

// MARK: - CompatBindable (iOS 15+ Drop-In Replacement for @Bindable)

@propertyWrapper
@dynamicMemberLookup
struct CompatBindable<Object: ObservableObject> {
    var wrappedValue: Object
    var projectedValue: CompatBindable<Object> { self }

    init(wrappedValue: Object) {
        self.wrappedValue = wrappedValue
    }

    init(_ wrappedValue: Object) {
        self.wrappedValue = wrappedValue
    }

    subscript<Value>(dynamicMember keyPath: ReferenceWritableKeyPath<Object, Value>) -> Binding<Value> {
        let obj = wrappedValue
        return Binding(
            get: { obj[keyPath: keyPath] },
            set: { obj[keyPath: keyPath] = $0 }
        )
    }
}

// MARK: - Task.compatSleep (iOS 15+ Replacement for Task.sleep(for:))

extension Task where Success == Never, Failure == Never {
    static func compatSleep(milliseconds: Double) async throws {
        let ns = UInt64(max(0, milliseconds) * 1_000_000.0)
        try await Task.sleep(nanoseconds: ns)
    }

    static func compatSleep(milliseconds: Int) async throws {
        let ns = UInt64(max(0, milliseconds)) * 1_000_000
        try await Task.sleep(nanoseconds: ns)
    }

    static func compatSleep(seconds: Double) async throws {
        let ns = UInt64(max(0, seconds) * 1_000_000_000.0)
        try await Task.sleep(nanoseconds: ns)
    }

    static func compatSleep(seconds: Int) async throws {
        let ns = UInt64(max(0, seconds)) * 1_000_000_000
        try await Task.sleep(nanoseconds: ns)
    }
}

// MARK: - Animation Compatibility (iOS 15+ Replacements for .smooth / .snappy / .spring(duration:))

extension Animation {
    static func compatSmooth(duration: Double = 0.32, extraBounce: Double = 0.0) -> Animation {
        if #available(iOS 17.0, *) {
            return .smooth(duration: duration, extraBounce: extraBounce)
        }
        let damping = max(0.65, min(1.0, 1.0 - extraBounce))
        return .spring(response: duration, dampingFraction: damping)
    }

    static func compatSnappy(duration: Double = 0.24, extraBounce: Double = 0.0) -> Animation {
        if #available(iOS 17.0, *) {
            return .snappy(duration: duration, extraBounce: extraBounce)
        }
        let damping = max(0.65, min(0.92, 0.86 - extraBounce))
        return .spring(response: duration, dampingFraction: damping)
    }

    static func compatSpring(duration: Double = 0.3, bounce: Double = 0.0) -> Animation {
        if #available(iOS 17.0, *) {
            return .spring(duration: duration, bounce: bounce)
        }
        let damping = max(0.55, min(1.0, 1.0 - bounce))
        return .spring(response: duration, dampingFraction: damping)
    }
}

// MARK: - Color Gradient Compatibility (iOS 15+ Replacement for Color.gradient)

extension Color {
    var compatGradient: AnyShapeStyle {
        if #available(iOS 16.0, *) {
            return AnyShapeStyle(self.gradient)
        }
        return AnyShapeStyle(
            LinearGradient(
                colors: [self.opacity(0.92), self],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }
}

// MARK: - UIWindowScene Orientation Compatibility

extension UIWindowScene {
    @MainActor
    func compatRequestOrientation(_ mask: UIInterfaceOrientationMask) {
        if #available(iOS 16.0, *) {
            self.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
        } else {
            let target: UIInterfaceOrientation
            if mask.contains(.landscapeRight) && !mask.contains(.portrait) {
                target = .landscapeRight
            } else if mask.contains(.landscapeLeft) && !mask.contains(.portrait) {
                target = .landscapeLeft
            } else {
                target = .portrait
            }
            UIDevice.current.setValue(target.rawValue, forKey: "orientation")
            UIViewController.attemptRotationToDeviceOrientation()
        }
    }
}

// MARK: - Environment Bridging for iOS 15+ (Supports Both Required @EnvironmentObject & Optional @Environment)

private struct OptionalAppModelKey: EnvironmentKey {
    static let defaultValue: AppModel? = nil
}

private struct OptionalTabBarChromeKey: EnvironmentKey {
    static let defaultValue: TabBarChromeState? = nil
}

extension EnvironmentValues {
    var optionalAppModel: AppModel? {
        get { self[OptionalAppModelKey.self] }
        set { self[OptionalAppModelKey.self] = newValue }
    }

    var optionalTabBarChrome: TabBarChromeState? {
        get { self[OptionalTabBarChromeKey.self] }
        set { self[OptionalTabBarChromeKey.self] = newValue }
    }
}

extension View {
    func injectMeineEnvironment(_ app: AppModel) -> some View {
        self
            .environmentObject(app)
            .environment(\.optionalAppModel, app)
    }

    func injectTabBarChrome(_ chrome: TabBarChromeState) -> some View {
        self
            .environmentObject(chrome)
            .environment(\.optionalTabBarChrome, chrome)
    }
}

// MARK: - Navigation Compatibility (NavigationStack + NavigationLink(value:) on iOS 15+)

private struct CompatRoutePusherKey: EnvironmentKey {
    static let defaultValue: ((AnyHashable) -> Void)? = nil
}

extension EnvironmentValues {
    var compatRoutePusher: ((AnyHashable) -> Void)? {
        get { self[CompatRoutePusherKey.self] }
        set { self[CompatRoutePusherKey.self] = newValue }
    }
}

struct CompatNavigationStack<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        if #available(iOS 16.0, *) {
            NavigationStack {
                content()
            }
        } else {
            NavigationView {
                content()
            }
            .navigationViewStyle(.stack)
        }
    }
}

struct CompatNavigationPathStack<Element: Hashable, Content: View, Destination: View>: View {
    @Binding var path: [Element]
    @ViewBuilder var content: () -> Content
    @ViewBuilder var destination: (Element) -> Destination

    var body: some View {
        if #available(iOS 16.0, *) {
            NavigationStack(path: $path) {
                content()
                    .navigationDestination(for: Element.self) { element in
                        destination(element)
                    }
            }
        } else {
            NavigationView {
                ZStack {
                    content()
                    CompatPathBridgeLink(path: $path, index: 0, destination: destination)
                }
            }
            .navigationViewStyle(.stack)
            .environment(\.compatRoutePusher) { anyVal in
                if let typed = anyVal.base as? Element {
                    path.append(typed)
                }
            }
        }
    }
}

private struct CompatPathBridgeLink<Element: Hashable, Destination: View>: View {
    @Binding var path: [Element]
    let index: Int
    @ViewBuilder var destination: (Element) -> Destination

    private var isActiveBinding: Binding<Bool> {
        Binding(
            get: { path.count > index },
            set: { active in
                if !active && path.count > index {
                    path.removeSubrange(index..<path.count)
                }
            }
        )
    }

    var body: some View {
        NavigationLink(
            isActive: isActiveBinding,
            destination: {
                if path.count > index {
                    ZStack {
                        destination(path[index])
                        CompatPathBridgeLink(path: $path, index: index + 1, destination: destination)
                    }
                } else {
                    EmptyView()
                }
            },
            label: { EmptyView() }
        )
        .hidden()
        .frame(width: 0, height: 0)
    }
}

struct CompatNavigationLink<Value: Hashable, Label: View>: View {
    let value: Value
    @ViewBuilder var label: () -> Label
    @Environment(\.compatRoutePusher) private var pusher

    init(value: Value, @ViewBuilder label: @escaping () -> Label) {
        self.value = value
        self.label = label
    }

    var body: some View {
        if #available(iOS 16.0, *) {
            NavigationLink(value: value, label: label)
        } else {
            Button {
                pusher?(AnyHashable(value))
            } label: {
                label()
            }
            .buttonStyle(.plain)
        }
    }
}

// MARK: - LabeledContent & ContentUnavailableView (iOS 15+)

struct CompatLabeledContent<Label: View, Content: View>: View {
    @ViewBuilder var content: () -> Content
    @ViewBuilder var label: () -> Label

    init(@ViewBuilder content: @escaping () -> Content, @ViewBuilder label: @escaping () -> Label) {
        self.content = content
        self.label = label
    }

    var body: some View {
        if #available(iOS 16.0, *) {
            LabeledContent(content: content, label: label)
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                label()
                Spacer(minLength: 8)
                content()
                    .foregroundStyle(.secondary)
            }
        }
    }
}

extension CompatLabeledContent where Label == Text, Content == Text {
    init(_ title: String, value: String) {
        self.label = { Text(title) }
        self.content = { Text(value) }
    }
}

struct CompatContentUnavailableView<Label: View, Description: View, Actions: View>: View {
    @ViewBuilder var label: () -> Label
    @ViewBuilder var description: () -> Description
    @ViewBuilder var actions: () -> Actions

    init(
        @ViewBuilder label: @escaping () -> Label,
        @ViewBuilder description: @escaping () -> Description = { EmptyView() },
        @ViewBuilder actions: @escaping () -> Actions = { EmptyView() }
    ) {
        self.label = label
        self.description = description
        self.actions = actions
    }

    var body: some View {
        if #available(iOS 17.0, *) {
            ContentUnavailableView(label: label, description: description, actions: actions)
        } else {
            VStack(spacing: 12) {
                label()
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.primary)
                description()
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                actions()
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

extension CompatContentUnavailableView where Label == SwiftUI.Label<Text, Image>, Description == Text, Actions == EmptyView {
    init(_ title: String, systemImage: String, description: Text = Text("")) {
        self.label = { SwiftUI.Label(title, systemImage: systemImage) }
        self.description = { description }
        self.actions = { EmptyView() }
    }
}

// MARK: - Multiline TextField Compatibility (axis: .vertical on iOS 16+, TextField on iOS 15)

struct CompatMultilineTextField: View {
    let placeholder: String
    @Binding var text: String
    var lineRange: ClosedRange<Int>? = nil

    init(_ placeholder: String, text: Binding<String>, lineLimit: ClosedRange<Int>? = nil) {
        self.placeholder = placeholder
        self._text = text
        self.lineRange = lineLimit
    }

    var body: some View {
        if #available(iOS 16.0, *) {
            if let lineRange {
                TextField(placeholder, text: $text, axis: .vertical)
                    .lineLimit(lineRange)
            } else {
                TextField(placeholder, text: $text, axis: .vertical)
            }
        } else {
            TextField(placeholder, text: $text)
                .lineLimit(lineRange?.upperBound)
        }
    }
}

// MARK: - CompatUnevenRoundedRectangle (iOS 15+ Replacement for UnevenRoundedRectangle)

struct CompatUnevenRoundedRectangle: Shape {
    var topLeadingRadius: CGFloat = 0
    var bottomLeadingRadius: CGFloat = 0
    var bottomTrailingRadius: CGFloat = 0
    var topTrailingRadius: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        if #available(iOS 16.0, *) {
            return UnevenRoundedRectangle(
                topLeadingRadius: topLeadingRadius,
                bottomLeadingRadius: bottomLeadingRadius,
                bottomTrailingRadius: bottomTrailingRadius,
                topTrailingRadius: topTrailingRadius
            ).path(in: rect)
        }
        var p = Path()
        let tl = min(topLeadingRadius, min(rect.width, rect.height) / 2)
        let tr = min(topTrailingRadius, min(rect.width, rect.height) / 2)
        let br = min(bottomTrailingRadius, min(rect.width, rect.height) / 2)
        let bl = min(bottomLeadingRadius, min(rect.width, rect.height) / 2)

        p.move(to: CGPoint(x: rect.minX + tl, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - tr, y: rect.minY))
        p.addArc(center: CGPoint(x: rect.maxX - tr, y: rect.minY + tr), radius: tr, startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - br))
        p.addArc(center: CGPoint(x: rect.maxX - br, y: rect.maxY - br), radius: br, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        p.addLine(to: CGPoint(x: rect.minX + bl, y: rect.maxY))
        p.addArc(center: CGPoint(x: rect.minX + bl, y: rect.maxY - bl), radius: bl, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + tl))
        p.addArc(center: CGPoint(x: rect.minX + tl, y: rect.minY + tl), radius: tl, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        p.closeSubpath()
        return p
    }
}

// MARK: - CompatShareLink (iOS 15+ Replacement for ShareLink)

struct CompatShareLink<Label: View>: View {
    private enum Payload {
        case url(URL)
        case text(String)
    }

    private let payload: Payload
    private let subject: Text?
    private let message: Text?
    @ViewBuilder private var label: () -> Label
    @State private var showLegacyShareSheet = false

    init(item: URL, subject: Text? = nil, message: Text? = nil, @ViewBuilder label: @escaping () -> Label) {
        self.payload = .url(item)
        self.subject = subject
        self.message = message
        self.label = label
    }

    init(item: String, subject: Text? = nil, message: Text? = nil, @ViewBuilder label: @escaping () -> Label) {
        self.payload = .text(item)
        self.subject = subject
        self.message = message
        self.label = label
    }

    var body: some View {
        if #available(iOS 16.0, *) {
            switch payload {
            case .url(let url):
                if let subject, let message {
                    ShareLink(item: url, subject: subject, message: message, label: label)
                } else if let subject {
                    ShareLink(item: url, subject: subject, label: label)
                } else {
                    ShareLink(item: url, label: label)
                }
            case .text(let text):
                if let subject, let message {
                    ShareLink(item: text, subject: subject, message: message, label: label)
                } else if let subject {
                    ShareLink(item: text, subject: subject, label: label)
                } else {
                    ShareLink(item: text, label: label)
                }
            }
        } else {
            Button {
                showLegacyShareSheet = true
            } label: {
                label()
            }
            .sheet(isPresented: $showLegacyShareSheet) {
                CompatActivityViewController(activityItems: legacyItems)
            }
        }
    }

    private var legacyItems: [Any] {
        switch payload {
        case .url(let url): return [url]
        case .text(let text): return [text]
        }
    }
}

extension CompatShareLink where Label == SwiftUI.Label<Text, Image> {
    init(_ title: String, item: URL) {
        self.init(item: item) {
            SwiftUI.Label(title, systemImage: "square.and.arrow.up")
        }
    }

    init(_ title: String, item: String) {
        self.init(item: item) {
            SwiftUI.Label(title, systemImage: "square.and.arrow.up")
        }
    }
}

private struct CompatActivityViewController: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

// MARK: - CompatPhotosPicker (iOS 14+ PHPickerViewController Wrapper Replacing iOS 16 PhotosPicker)

enum CompatPhotosPickerFilter: Hashable, Sendable {
    case images
    case videos
    case imagesAndVideos

    var phFilter: PHPickerFilter {
        switch self {
        case .images: return .images
        case .videos: return .videos
        case .imagesAndVideos: return .any(of: [.images, .videos])
        }
    }
}

struct CompatPhotosPickerItem: Identifiable, Equatable, Hashable, @unchecked Sendable {
    let id: String
    let provider: NSItemProvider

    init(id: String = UUID().uuidString, provider: NSItemProvider) {
        self.id = id
        self.provider = provider
    }

    static func == (lhs: CompatPhotosPickerItem, rhs: CompatPhotosPickerItem) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    var supportedContentTypes: [UTType] {
        provider.registeredTypeIdentifiers.compactMap { UTType($0) }
    }

    /// Drop-in async Data loader matching `PhotosPickerItem.loadTransferable(type: Data.self)`.
    func loadTransferable(type: Data.Type) async throws -> Data? {
        let preferredTypes: [UTType] = [.image, .png, .jpeg, .heic, .gif, .movie, .mpeg4Movie, .quickTimeMovie, .data]
        for ut in preferredTypes where provider.hasItemConformingToTypeIdentifier(ut.identifier) {
            if let data = try? await loadData(forTypeIdentifier: ut.identifier) {
                return data
            }
        }
        if let first = provider.registeredTypeIdentifiers.first {
            return try? await loadData(forTypeIdentifier: first)
        }
        return nil
    }

    /// Streams a picked video or file directly to a temporary URL (zero-OOM, works on iOS 15+).
    func loadMovieFileURL() async throws -> URL? {
        let movieTypes: [UTType] = [.movie, .mpeg4Movie, .quickTimeMovie, .video, .audiovisualContent]
        for ut in movieTypes where provider.hasItemConformingToTypeIdentifier(ut.identifier) {
            if let url = try? await copyFileRepresentation(forTypeIdentifier: ut.identifier, fallbackExt: "mp4") {
                return url
            }
        }
        return nil
    }

    /// Streams any picked media file (image or video) directly to a temporary URL.
    func loadMediaFileURL() async throws -> URL? {
        if let movieURL = try await loadMovieFileURL() {
            return movieURL
        }
        let imageTypes: [UTType] = [.gif, .heic, .png, .jpeg, .image]
        for ut in imageTypes where provider.hasItemConformingToTypeIdentifier(ut.identifier) {
            let ext = ut.preferredFilenameExtension ?? "jpg"
            if let url = try? await copyFileRepresentation(forTypeIdentifier: ut.identifier, fallbackExt: ext) {
                return url
            }
        }
        if let first = provider.registeredTypeIdentifiers.first {
            let ext = UTType(first)?.preferredFilenameExtension ?? "bin"
            return try? await copyFileRepresentation(forTypeIdentifier: first, fallbackExt: ext)
        }
        return nil
    }

    private func loadData(forTypeIdentifier typeIdentifier: String) async throws -> Data? {
        try await withCheckedThrowingContinuation { continuation in
            provider.loadDataRepresentation(forTypeIdentifier: typeIdentifier) { data, error in
                if let data {
                    continuation.resume(returning: data)
                } else if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private func copyFileRepresentation(forTypeIdentifier typeIdentifier: String, fallbackExt: String) async throws -> URL? {
        try await withCheckedThrowingContinuation { continuation in
            provider.loadFileRepresentation(forTypeIdentifier: typeIdentifier) { url, error in
                if let url {
                    let ext = url.pathExtension.isEmpty ? fallbackExt : url.pathExtension
                    let dst = FileManager.default.temporaryDirectory
                        .appendingPathComponent("meine_pick_\(UUID().uuidString).\(ext)")
                    do {
                        try? FileManager.default.removeItem(at: dst)
                        try FileManager.default.copyItem(at: url, to: dst)
                        continuation.resume(returning: dst)
                    } catch {
                        continuation.resume(throwing: error)
                    }
                } else if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }
}

struct CompatPhotosPicker<Label: View>: View {
    private let singleSelection: Binding<CompatPhotosPickerItem?>?
    private let multiSelection: Binding<[CompatPhotosPickerItem]>?
    private let maxSelectionCount: Int
    private let matching: CompatPhotosPickerFilter
    private let photoLibrary: PHPhotoLibrary?
    @ViewBuilder private var label: () -> Label
    @State private var isPresented = false

    init(
        selection: Binding<CompatPhotosPickerItem?>,
        matching: CompatPhotosPickerFilter = .images,
        photoLibrary: PHPhotoLibrary? = nil,
        @ViewBuilder label: @escaping () -> Label
    ) {
        self.singleSelection = selection
        self.multiSelection = nil
        self.maxSelectionCount = 1
        self.matching = matching
        self.photoLibrary = photoLibrary
        self.label = label
    }

    init(
        selection: Binding<[CompatPhotosPickerItem]>,
        maxSelectionCount: Int = 20,
        matching: CompatPhotosPickerFilter = .images,
        photoLibrary: PHPhotoLibrary? = nil,
        @ViewBuilder label: @escaping () -> Label
    ) {
        self.singleSelection = nil
        self.multiSelection = selection
        self.maxSelectionCount = max(1, maxSelectionCount)
        self.matching = matching
        self.photoLibrary = photoLibrary
        self.label = label
    }

    var body: some View {
        Button {
            isPresented = true
        } label: {
            label()
        }
        .sheet(isPresented: $isPresented) {
            CompatPHPickerRepresentable(
                maxSelectionCount: maxSelectionCount,
                matching: matching,
                photoLibrary: photoLibrary
            ) { picked in
                isPresented = false
                if let singleSelection {
                    singleSelection.wrappedValue = picked.first
                }
                if let multiSelection {
                    multiSelection.wrappedValue = picked
                }
            }
            .ignoresSafeArea()
        }
    }
}

private struct CompatPHPickerRepresentable: UIViewControllerRepresentable {
    let maxSelectionCount: Int
    let matching: CompatPhotosPickerFilter
    let photoLibrary: PHPhotoLibrary?
    let onFinish: ([CompatPhotosPickerItem]) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onFinish: onFinish)
    }

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = photoLibrary.map { PHPickerConfiguration(photoLibrary: $0) } ?? PHPickerConfiguration()
        config.selectionLimit = maxSelectionCount
        config.filter = matching.phFilter
        let vc = PHPickerViewController(configuration: config)
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let onFinish: ([CompatPhotosPickerItem]) -> Void
        init(onFinish: @escaping ([CompatPhotosPickerItem]) -> Void) {
            self.onFinish = onFinish
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            let items = results.map { res in
                CompatPhotosPickerItem(
                    id: res.assetIdentifier ?? UUID().uuidString,
                    provider: res.itemProvider
                )
            }
            onFinish(items)
        }
    }
}

// MARK: - Presentation & View Modifier Compatibility (iOS 15+)

enum CompatPresentationDetent: Hashable {
    case medium
    case large
    case fraction(CGFloat)
    case height(CGFloat)

    @available(iOS 16.0, *)
    var native: PresentationDetent {
        switch self {
        case .medium: return .medium
        case .large: return .large
        case .fraction(let f): return .fraction(f)
        case .height(let h): return .height(h)
        }
    }
}

enum CompatVisibility: Hashable {
    case automatic
    case visible
    case hidden

    @available(iOS 16.0, *)
    var native: Visibility {
        switch self {
        case .automatic: return .automatic
        case .visible: return .visible
        case .hidden: return .hidden
        }
    }
}

private struct CompatTwoArgOnChangeModifier<V: Equatable>: ViewModifier {
    let value: V
    let action: (V, V) -> Void
    @State private var previous: V

    init(value: V, action: @escaping (V, V) -> Void) {
        self.value = value
        self.action = action
        self._previous = State(initialValue: value)
    }

    func body(content: Content) -> some View {
        content.onChange(of: value) { newValue in
            let old = previous
            previous = newValue
            action(old, newValue)
        }
    }
}

extension View {
    @ViewBuilder
    func compatOnChange<V: Equatable>(of value: V, perform action: @escaping (V, V) -> Void) -> some View {
        if #available(iOS 17.0, *) {
            self.onChange(of: value) { oldVal, newVal in
                action(oldVal, newVal)
            }
        } else {
            self.modifier(CompatTwoArgOnChangeModifier(value: value, action: action))
        }
    }

    @ViewBuilder
    func compatOnChange<V: Equatable>(of value: V, _ action: @escaping () -> Void) -> some View {
        self.onChange(of: value) { _ in
            action()
        }
    }

    @ViewBuilder
    func compatPresentationDetents(_ detents: Set<CompatPresentationDetent>) -> some View {
        if #available(iOS 16.0, *) {
            self.presentationDetents(Set(detents.map(\.native)))
        } else {
            self
        }
    }

    @ViewBuilder
    func compatPresentationDragIndicator(_ visibility: CompatVisibility) -> some View {
        if #available(iOS 16.0, *) {
            self.presentationDragIndicator(visibility.native)
        } else {
            self
        }
    }

    @ViewBuilder
    func compatPresentationBackground<S: ShapeStyle>(_ style: S) -> some View {
        if #available(iOS 16.4, *) {
            self.presentationBackground(style)
        } else {
            self
        }
    }

    @ViewBuilder
    func compatPresentationCornerRadius(_ radius: CGFloat?) -> some View {
        if #available(iOS 16.4, *) {
            self.presentationCornerRadius(radius)
        } else {
            self
        }
    }

    @ViewBuilder
    func compatPresentationCompactAdaptationPopover() -> some View {
        if #available(iOS 16.4, *) {
            self.presentationCompactAdaptation(.popover)
        } else {
            self
        }
    }

    @ViewBuilder
    func compatPresentationBackgroundInteractionMedium() -> some View {
        if #available(iOS 16.4, *) {
            self.presentationBackgroundInteraction(.enabled(upThrough: .medium))
        } else {
            self
        }
    }

    @ViewBuilder
    func compatContentTransitionOpacity() -> some View {
        if #available(iOS 16.0, *) {
            self.contentTransition(.opacity)
        } else {
            self
        }
    }

    @ViewBuilder
    func compatScrollContentBackground(_ visibility: CompatVisibility) -> some View {
        if #available(iOS 16.0, *) {
            self.scrollContentBackground(visibility.native)
        } else {
            self
        }
    }

    @ViewBuilder
    func compatFormStyleGrouped() -> some View {
        if #available(iOS 16.0, *) {
            self.formStyle(.grouped)
        } else {
            self
        }
    }

    @ViewBuilder
    func compatScrollDismissesKeyboardInteractively() -> some View {
        if #available(iOS 16.0, *) {
            self.scrollDismissesKeyboard(.interactively)
        } else {
            self
        }
    }

    @ViewBuilder
    func compatScrollIndicators(_ visibility: CompatVisibility) -> some View {
        if #available(iOS 16.0, *) {
            switch visibility {
            case .automatic: self.scrollIndicators(.automatic)
            case .visible: self.scrollIndicators(.visible)
            case .hidden: self.scrollIndicators(.hidden)
            }
        } else {
            self
        }
    }

    @ViewBuilder
    func compatToolbarHidden(_ hidden: Bool, forNavigationBar: Bool = true, forTabBar: Bool = false) -> some View {
        if #available(iOS 16.0, *) {
            let vis: Visibility = hidden ? .hidden : .visible
            if forNavigationBar && forTabBar {
                self.toolbar(vis, for: .navigationBar, .tabBar)
            } else if forTabBar {
                self.toolbar(vis, for: .tabBar)
            } else {
                self.toolbar(vis, for: .navigationBar)
            }
        } else {
            if forNavigationBar {
                self.navigationBarHidden(hidden)
            } else {
                self
            }
        }
    }

    @ViewBuilder
    func compatToolbarBackground(_ visibility: CompatVisibility, forNavigationBar: Bool = true) -> some View {
        if #available(iOS 16.0, *) {
            if forNavigationBar {
                self.toolbarBackground(visibility.native, for: .navigationBar)
            } else {
                self.toolbarBackground(visibility.native)
            }
        } else {
            self
        }
    }

    @ViewBuilder
    func compatToolbarColorScheme(_ scheme: ColorScheme?, forNavigationBar: Bool = true) -> some View {
        if #available(iOS 16.0, *) {
            if forNavigationBar {
                self.toolbarColorScheme(scheme, for: .navigationBar)
            } else {
                self.toolbarColorScheme(scheme)
            }
        } else {
            self
        }
    }

    @ViewBuilder
    func compatPersistentSystemOverlaysHidden(_ hidden: Bool) -> some View {
        if #available(iOS 16.0, *) {
            self.persistentSystemOverlays(hidden ? .hidden : .automatic)
        } else {
            self
        }
    }

    @ViewBuilder
    func compatFontWeight(_ weight: Font.Weight?) -> some View {
        if #available(iOS 16.0, *) {
            self.fontWeight(weight)
        } else {
            self
        }
    }

    @ViewBuilder
    func compatMonospaced() -> some View {
        if #available(iOS 16.0, *) {
            self.monospaced()
        } else {
            self
        }
    }

    @ViewBuilder
    func compatTracking(_ tracking: CGFloat) -> some View {
        if #available(iOS 16.0, *) {
            self.tracking(tracking)
        } else {
            self
        }
    }

    @ViewBuilder
    func compatBold() -> some View {
        if #available(iOS 16.0, *) {
            self.bold()
        } else {
            self
        }
    }

    @ViewBuilder
    func compatItalic() -> some View {
        if #available(iOS 16.0, *) {
            self.italic()
        } else {
            self
        }
    }

    @ViewBuilder
    func compatLineLimit(_ range: ClosedRange<Int>) -> some View {
        if #available(iOS 16.0, *) {
            self.lineLimit(range)
        } else {
            self.lineLimit(range.upperBound)
        }
    }

    @ViewBuilder
    func compatContentMargins(_ edges: Edge.Set, _ length: CGFloat) -> some View {
        if #available(iOS 17.0, *) {
            self.contentMargins(edges, length, for: .scrollContent)
        } else {
            self
        }
    }

    @ViewBuilder
    func compatContentTransitionNumeric() -> some View {
        if #available(iOS 16.0, *) {
            self.contentTransition(.numericText())
        } else {
            self
        }
    }

    @ViewBuilder
    func compatContentTransitionSymbolReplace() -> some View {
        if #available(iOS 17.0, *) {
            self.contentTransition(.symbolEffect(.replace))
        } else {
            self
        }
    }

    @ViewBuilder
    func compatSymbolEffectBounce<T: Equatable>(value: T) -> some View {
        if #available(iOS 17.0, *) {
            self.symbolEffect(.bounce, value: value)
        } else {
            self
        }
    }

    @ViewBuilder
    func compatSymbolEffectPulse(isActive: Bool) -> some View {
        if #available(iOS 17.0, *) {
            self.symbolEffect(.pulse, isActive: isActive)
        } else {
            self
        }
    }

    @ViewBuilder
    func compatNavigationDestination<D: View>(
        isPresented: Binding<Bool>,
        @ViewBuilder destination: @escaping () -> D
    ) -> some View {
        if #available(iOS 16.0, *) {
            self.navigationDestination(isPresented: isPresented, destination: destination)
        } else {
            self.background(
                NavigationLink(isActive: isPresented, destination: destination, label: { EmptyView() })
                    .hidden()
            )
        }
    }

    @ViewBuilder
    func compatNavigationDestination<Item: Hashable, D: View>(
        item: Binding<Item?>,
        @ViewBuilder destination: @escaping (Item) -> D
    ) -> some View {
        if #available(iOS 17.0, *) {
            self.navigationDestination(item: item, destination: destination)
        } else {
            self.background(
                NavigationLink(
                    isActive: Binding(
                        get: { item.wrappedValue != nil },
                        set: { if !$0 { item.wrappedValue = nil } }
                    ),
                    destination: {
                        if let val = item.wrappedValue {
                            destination(val)
                        } else {
                            EmptyView()
                        }
                    },
                    label: { EmptyView() }
                )
                .hidden()
            )
        }
    }

    @ViewBuilder
    func compatScrollTargetLayout() -> some View {
        if #available(iOS 17.0, *) {
            self.scrollTargetLayout()
        } else {
            self
        }
    }

    @ViewBuilder
    func compatScrollTargetBehaviorPaging() -> some View {
        if #available(iOS 17.0, *) {
            self.scrollTargetBehavior(.paging)
        } else {
            self
        }
    }

    @ViewBuilder
    func compatScrollPositionID<ID: Hashable>(_ id: Binding<ID?>) -> some View {
        if #available(iOS 17.0, *) {
            self.scrollPosition(id: id)
        } else {
            self
        }
    }

    @ViewBuilder
    func compatOnChange<V: Equatable>(
        of value: V,
        initial: Bool,
        perform action: @escaping (V, V) -> Void
    ) -> some View {
        if #available(iOS 17.0, *) {
            self.onChange(of: value, initial: initial) { oldVal, newVal in
                action(oldVal, newVal)
            }
        } else {
            self.modifier(CompatInitialOnChangeModifier(value: value, initial: initial, action: action))
        }
    }

    @ViewBuilder
    func compatOnScrollPhaseChange(_ action: @escaping (CompatScrollPhase, CompatScrollPhase) -> Void) -> some View {
        if #available(iOS 18.0, *) {
            self.onScrollPhaseChange { oldPhase, newPhase in
                action(CompatScrollPhase(oldPhase), CompatScrollPhase(newPhase))
            }
        } else {
            self
        }
    }

    @ViewBuilder
    func compatTrackScrollMotionGate() -> some View {
        if #available(iOS 18.0, *) {
            self.onScrollPhaseChange { _, phase in
                ScrollMotionGate.shared.isScrolling = phase.isScrolling
            }
        } else {
            self
        }
    }

    @ViewBuilder
    func compatOnScrollOffsetBucket(
        divisor: CGFloat = 16.0,
        includeTopInset: Bool = false,
        clampNonNegative: Bool = false,
        action: @escaping (Int) -> Void
    ) -> some View {
        if #available(iOS 18.0, *) {
            self.onScrollGeometryChange(for: Int.self) { geo in
                let rawY = includeTopInset ? (geo.contentOffset.y + geo.contentInsets.top) : geo.contentOffset.y
                let clamped = clampNonNegative ? max(0, rawY) : rawY
                return Int((clamped / divisor).rounded())
            } action: { _, bucket in
                action(bucket)
            }
        } else {
            self
        }
    }

    @ViewBuilder
    func compatScrollOffsetYDriver(requestedY: Binding<CGFloat?>) -> some View {
        if #available(iOS 18.0, *) {
            self.modifier(CompatScrollPositionYModifier(requestedY: requestedY))
        } else {
            self
        }
    }

    @ViewBuilder
    func compatTranslationPresentation(isPresented: Binding<Bool>, text: String) -> some View {
        #if canImport(Translation)
        if #available(iOS 17.4, *) {
            self.translationPresentation(isPresented: isPresented, text: text)
        } else {
            self
        }
        #else
        self
        #endif
    }
}

extension Text {
    func compatFontWeight(_ weight: Font.Weight?) -> Text {
        self.fontWeight(weight)
    }

    func compatTracking(_ tracking: CGFloat) -> Text {
        self.tracking(tracking)
    }

    func compatBold() -> Text {
        self.bold()
    }

    func compatItalic() -> Text {
        self.italic()
    }

    func compatItalic(_ isActive: Bool) -> Text {
        isActive ? self.italic() : self
    }
}

enum CompatScrollPhase: Equatable, Hashable, Sendable {
    case idle
    case tracking
    case interacting
    case decelerating
    case animating

    var isScrolling: Bool {
        self != .idle
    }

    @available(iOS 18.0, *)
    init(_ phase: ScrollPhase) {
        switch phase {
        case .idle: self = .idle
        case .tracking: self = .tracking
        case .interacting: self = .interacting
        case .decelerating: self = .decelerating
        case .animating: self = .animating
        @unknown default: self = .idle
        }
    }
}

private struct CompatInitialOnChangeModifier<V: Equatable>: ViewModifier {
    let value: V
    let initial: Bool
    let action: (V, V) -> Void
    @State private var previous: V
    @State private var didFireInitial = false

    init(value: V, initial: Bool, action: @escaping (V, V) -> Void) {
        self.value = value
        self.initial = initial
        self.action = action
        self._previous = State(initialValue: value)
    }

    func body(content: Content) -> some View {
        content
            .onAppear {
                if initial && !didFireInitial {
                    didFireInitial = true
                    action(value, value)
                }
            }
            .onChange(of: value) { newValue in
                let old = previous
                previous = newValue
                action(old, newValue)
            }
    }
}

@available(iOS 18.0, *)
private struct CompatScrollPositionYModifier: ViewModifier {
    @Binding var requestedY: CGFloat?
    @State private var scrollPosition = ScrollPosition(edge: .top)

    func body(content: Content) -> some View {
        content
            .scrollPosition($scrollPosition)
            .onChange(of: requestedY) { _, targetY in
                guard let targetY else { return }
                scrollPosition.scrollTo(y: targetY)
                requestedY = nil
            }
    }
}

// MARK: - iOS 15+ SwiftUI View Snapshot Helper (Replaces ImageRenderer on iOS 15)

@MainActor
enum CompatViewSnapshotter {
    static func renderImage<V: View>(_ view: V, size: CGSize, scale: CGFloat = 2.0) -> UIImage? {
        if #available(iOS 16.0, *) {
            let renderer = ImageRenderer(content: view.frame(width: size.width, height: size.height))
            renderer.scale = scale
            renderer.proposedSize = ProposedViewSize(size)
            return renderer.uiImage
        }
        let host = UIHostingController(rootView: view.frame(width: size.width, height: size.height))
        host.view.bounds = CGRect(origin: .zero, size: size)
        host.view.backgroundColor = .clear
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { _ in
            host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
        }
    }
}

// MARK: - iOS 15+ CompatDuration (Wire-Compatible Drop-In for Swift.Duration)

struct CompatDuration: Equatable, Hashable, Comparable, Codable, Sendable {
    let secondsPart: Int64
    let attosecondsPart: Int64

    var components: (seconds: Int64, attoseconds: Int64) {
        (secondsPart, attosecondsPart)
    }

    static let zero = CompatDuration(seconds: 0, attoseconds: 0)

    init(seconds: Int64, attoseconds: Int64 = 0) {
        self.secondsPart = seconds
        self.attosecondsPart = attoseconds
    }

    static func seconds(_ value: Double) -> CompatDuration {
        guard value.isFinite else { return .zero }
        let whole = Int64(value.rounded(.towardZero))
        let frac = value - Double(whole)
        let attos = Int64((frac * 1e18).rounded())
        return CompatDuration(seconds: whole, attoseconds: attos)
    }

    static func seconds(_ value: Int) -> CompatDuration {
        CompatDuration(seconds: Int64(value), attoseconds: 0)
    }

    static func seconds(_ value: Int64) -> CompatDuration {
        CompatDuration(seconds: value, attoseconds: 0)
    }

    static func < (lhs: CompatDuration, rhs: CompatDuration) -> Bool {
        if lhs.secondsPart != rhs.secondsPart {
            return lhs.secondsPart < rhs.secondsPart
        }
        return lhs.attosecondsPart < rhs.attosecondsPart
    }

    init(from decoder: Decoder) throws {
        // Matches Swift.Duration's official Codable wire representation: [seconds, attoseconds]
        if var unkeyed = try? decoder.unkeyedContainer() {
            let s = try unkeyed.decode(Int64.self)
            let a = (try? unkeyed.decode(Int64.self)) ?? 0
            self.secondsPart = s
            self.attosecondsPart = a
            return
        }
        if let single = try? decoder.singleValueContainer(),
           let d = try? single.decode(Double.self) {
            self = CompatDuration.seconds(d)
            return
        }
        enum CodingKeys: String, CodingKey {
            case seconds, attoseconds, secondsPart, attosecondsPart
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let s = try container.decodeIfPresent(Int64.self, forKey: .seconds)
            ?? container.decodeIfPresent(Int64.self, forKey: .secondsPart)
            ?? 0
        let a = try container.decodeIfPresent(Int64.self, forKey: .attoseconds)
            ?? container.decodeIfPresent(Int64.self, forKey: .attosecondsPart)
            ?? 0
        self.secondsPart = s
        self.attosecondsPart = a
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.unkeyedContainer()
        try container.encode(secondsPart)
        try container.encode(attosecondsPart)
    }
}

// MARK: - iOS 15+ CompatAnyShape (Replaces iOS 16 AnyShape)

struct CompatAnyShape: Shape {
    private let makePath: (CGRect) -> Path

    init<S: Shape>(_ shape: S) {
        self.makePath = { rect in shape.path(in: rect) }
    }

    func path(in rect: CGRect) -> Path {
        makePath(rect)
    }
}

// MARK: - iOS 15+ Width Geometry Observer (Replaces iOS 16 onGeometryChange)

private struct CompatViewportWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 0 { value = next }
    }
}

extension View {
    @ViewBuilder
    func compatOnWidthChange(_ action: @escaping (CGFloat) -> Void) -> some View {
        if #available(iOS 18.0, *) {
            self.onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { _, newWidth in
                action(newWidth)
            }
        } else {
            self
                .background(
                    GeometryReader { proxy in
                        Color.clear.preference(key: CompatViewportWidthKey.self, value: proxy.size.width)
                    }
                )
                .onPreferenceChange(CompatViewportWidthKey.self, perform: action)
        }
    }

    @ViewBuilder
    func compatOnNamedTapGesture(coordinateSpaceName: String, perform action: @escaping (CGPoint) -> Void) -> some View {
        if #available(iOS 16.0, *) {
            self.onTapGesture(coordinateSpace: .named(coordinateSpaceName), perform: action)
        } else {
            self.simultaneousGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named(coordinateSpaceName))
                    .onEnded { value in
                        let dx = value.translation.width
                        let dy = value.translation.height
                        if (dx * dx + dy * dy) <= 144 {
                            action(value.location)
                        }
                    }
            )
        }
    }
}

// MARK: - iOS 15+ Synchronization Replacements (CompatAtomic & CompatLockedState)

enum CompatAtomicOrdering {
    case relaxed
    case acquiring
    case releasing
    case acquiringAndReleasing
    case sequentiallyConsistent
}

final class CompatAtomic<Value>: @unchecked Sendable {
    private let lockPtr: UnsafeMutablePointer<os_unfair_lock>
    private var storage: Value

    init(_ initialValue: Value) {
        self.lockPtr = UnsafeMutablePointer<os_unfair_lock>.allocate(capacity: 1)
        self.lockPtr.initialize(to: os_unfair_lock())
        self.storage = initialValue
    }

    deinit {
        lockPtr.deinitialize(count: 1)
        lockPtr.deallocate()
    }

    @inline(__always)
    func load(ordering: CompatAtomicOrdering = .relaxed) -> Value {
        os_unfair_lock_lock(lockPtr)
        let v = storage
        os_unfair_lock_unlock(lockPtr)
        return v
    }

    @inline(__always)
    func store(_ value: Value, ordering: CompatAtomicOrdering = .relaxed) {
        os_unfair_lock_lock(lockPtr)
        storage = value
        os_unfair_lock_unlock(lockPtr)
    }

    @inline(__always)
    func exchange(_ desired: Value, ordering: CompatAtomicOrdering = .acquiringAndReleasing) -> Value {
        os_unfair_lock_lock(lockPtr)
        let old = storage
        storage = desired
        os_unfair_lock_unlock(lockPtr)
        return old
    }

    @inline(__always)
    func mutate<R>(_ body: (inout Value) -> R) -> R {
        os_unfair_lock_lock(lockPtr)
        let res = body(&storage)
        os_unfair_lock_unlock(lockPtr)
        return res
    }
}

extension CompatAtomic where Value: FixedWidthInteger {
    @inline(__always)
    func wrappingAdd(_ delta: Value, ordering: CompatAtomicOrdering = .relaxed) -> (oldValue: Value, newValue: Value) {
        mutate { val in
            let old = val
            val = val &+ delta
            return (old, val)
        }
    }
}

extension CompatAtomic where Value: Equatable {
    @inline(__always)
    func compareExchange(
        expected: Value,
        desired: Value,
        ordering: CompatAtomicOrdering = .acquiringAndReleasing
    ) -> (exchanged: Bool, original: Value) {
        mutate { val in
            let original = val
            if val == expected {
                val = desired
                return (true, original)
            }
            return (false, original)
        }
    }
}

final class CompatLockedState<State>: @unchecked Sendable {
    private let lockPtr: UnsafeMutablePointer<os_unfair_lock>
    private var state: State

    init(initialState: State) {
        self.lockPtr = UnsafeMutablePointer<os_unfair_lock>.allocate(capacity: 1)
        self.lockPtr.initialize(to: os_unfair_lock())
        self.state = initialState
    }

    deinit {
        lockPtr.deinitialize(count: 1)
        lockPtr.deallocate()
    }

    func withLock<R>(_ body: (inout State) throws -> R) rethrows -> R {
        os_unfair_lock_lock(lockPtr)
        defer { os_unfair_lock_unlock(lockPtr) }
        return try body(&state)
    }
}

// MARK: - iOS 15+ AVFoundation Async Export & Image Generation Wrappers

extension AVAssetExportSession {
    func compatExport(
        to outputURL: URL,
        as fileType: AVFileType,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws {
        if #available(iOS 18.0, *) {
            let monitorTask: Task<Void, Never>? = onProgress.map { callback in
                Task {
                    for await state in self.states(updateInterval: 0.12) {
                        if case .exporting(let prog) = state {
                            callback(prog.fractionCompleted)
                        }
                    }
                }
            }
            defer { monitorTask?.cancel() }
            try await self.export(to: outputURL, as: fileType)
            return
        }

        self.outputURL = outputURL
        self.outputFileType = fileType

        let pollTask: Task<Void, Never>? = onProgress.map { callback in
            nonisolated(unsafe) let session = self
            return Task {
                while !Task.isCancelled {
                    let frac = Double(session.progress)
                    if frac > 0 {
                        callback(min(1.0, max(0.0, frac)))
                    }
                    try? await Task.sleep(nanoseconds: 120_000_000)
                }
            }
        }
        defer { pollTask?.cancel() }

        nonisolated(unsafe) let session = self
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                session.exportAsynchronously {
                    switch session.status {
                    case .completed:
                        continuation.resume(returning: ())
                    case .cancelled:
                        continuation.resume(throwing: CancellationError())
                    default:
                        let err = session.error ?? NSError(
                            domain: "AVAssetExportSession",
                            code: Int(session.status.rawValue),
                            userInfo: [NSLocalizedDescriptionKey: "Xuất media thất bại (mã \(session.status.rawValue))."]
                        )
                        continuation.resume(throwing: err)
                    }
                }
            }
        } onCancel: {
            session.cancelExport()
        }
    }
}

extension AVAssetImageGenerator {
    func compatImage(at requestedTime: CMTime) async throws -> (image: CGImage, actualTime: CMTime) {
        if #available(iOS 16.0, *) {
            return try await self.image(at: requestedTime)
        }
        var actual = CMTime.zero
        let cg = try self.copyCGImage(at: requestedTime, actualTime: &actual)
        return (cg, actual)
    }
}
