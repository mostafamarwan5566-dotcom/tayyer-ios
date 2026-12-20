import PhotosUI
import QuickLook
import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum Theme {
    static let bg = Color(red: 0.043, green: 0.067, blue: 0.090)
    static let card = Color(red: 0.071, green: 0.102, blue: 0.133)
    static let row = Color(red: 0.098, green: 0.137, blue: 0.176)
    static let line = Color.white.opacity(0.07)
    static let accent = Color(red: 0.204, green: 0.780, blue: 0.631)
    static let muted = Color(red: 0.804, green: 0.851, blue: 0.882).opacity(0.55)
    static let danger = Color(red: 0.949, green: 0.420, blue: 0.420)
}

struct RootView: View {
    @StateObject private var store = TransferStore()
    @Environment(\.scenePhase) private var scenePhase

    @State private var showFiles = false
    @State private var showPhotos = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var preview: PreviewTarget?
    @State private var share: ShareTarget?
    @State private var toast: String?
    @State private var filesFailed = false
    @State private var confirmClearInbox = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    header
                    serverCard
                    if let incoming = store.incoming {
                        incomingCard(incoming)
                    }
                    if let importing = store.importing {
                        importingCard(importing)
                    }
                    outboxCard
                    inboxCard
                    if !store.clipboardText.isEmpty {
                        clipboardCard
                    }
                    howItWorks
                }
                .padding(16)
                .padding(.bottom, 24)
            }
            .background(Theme.bg.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
        }
        .tint(Theme.accent)
        .preferredColorScheme(.dark)
        .fullScreenCover(isPresented: $showFiles) {
            DocumentPicker(
                onPick: { urls in
                    showFiles = false
                    store.importFiles(urls)
                },
                onCancel: { showFiles = false }
            )
            .ignoresSafeArea()
        }
        .photosPicker(
            isPresented: $showPhotos,
            selection: $photoItems,
            maxSelectionCount: 20,
            matching: .any(of: [.images, .videos])
        )
        .onChange(of: photoItems) { items in
            importPhotoItems(items)
        }
        .sheet(item: $preview) { target in
            QuickLookView(url: target.url)
                .ignoresSafeArea()
        }
        .sheet(item: $share) { target in
            ShareSheet(items: [target.url])
                .ignoresSafeArea()
        }
        .confirmationDialog("امسح كل الملفات المستلمة؟", isPresented: $confirmClearInbox, titleVisibility: .visible) {
            Button("امسح الكل", role: .destructive) { store.clearInbox() }
            Button("إلغاء", role: .cancel) {}
        }
        .alert("تعذر فتح الملفات", isPresented: $filesFailed) {
            Button("تمام", role: .cancel) {}
        } message: {
            Text("افتح تطبيق الملفات يدويًا وروح على On My iPhone ثم Tayyer.")
        }
        .onChange(of: scenePhase) { phase in
            switch phase {
            case .background:
                store.handleBackground()
            case .active:
                store.handleForeground()
            default:
                break
            }
        }
        .overlay(alignment: .bottom) {
            toastView
        }
    }

    // MARK: header

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text("طيّر")
                    .font(.system(size: 36, weight: .heavy, design: .rounded))
                    .foregroundColor(.white)
                Text("انقل فيديوهاتك وملفاتك من الآيفون لأي جهاز — من غير كابل، من غير تطبيق، من غير حساب.")
                    .font(.footnote)
                    .foregroundColor(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Image(systemName: "paperplane.fill")
                .font(.system(size: 24, weight: .bold))
                .foregroundColor(Theme.accent)
                .padding(15)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }

    // MARK: server

    private var serverCard: some View {
        VStack(spacing: 14) {
            HStack(spacing: 8) {
                Circle()
                    .fill(store.isRunning ? Theme.accent : Theme.muted.opacity(0.45))
                    .frame(width: 9, height: 9)
                Text(store.isRunning ? "الطيّر شغال" : "الطيّر واقف")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white)
                Spacer()
                if store.isRunning {
                    Button("اقفل") { store.stop() }
                        .font(.footnote.weight(.semibold))
                        .foregroundColor(Theme.danger)
                }
            }

            if store.isRunning {
                if let url = store.url, let image = NetworkInfo.qrCode(url) {
                    Image(uiImage: image)
                        .interpolation(.none)
                        .resizable()
                        .frame(width: 205, height: 205)
                        .padding(13)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))

                    Text(url)
                        .font(.system(.footnote, design: .monospaced))
                        .foregroundColor(Theme.muted)
                        .multilineTextAlignment(.center)
                        .textSelection(.enabled)
                        .padding(.horizontal, 4)
                } else {
                    Text("مفيش شبكة واي فاي؟ اتأكد إن الآيفون متوصل بشبكة والكمبيوتر على نفس الشبكة.")
                        .font(.footnote)
                        .foregroundColor(Theme.danger)
                        .multilineTextAlignment(.center)
                }

                HStack(spacing: 10) {
                    Button {
                        if let url = store.url {
                            UIPasteboard.general.string = url
                            showToast("اتنسخ رابط الجلسة")
                        }
                    } label: {
                        Label("انسخ الرابط", systemImage: "doc.on.doc")
                    }
                    .buttonStyle(PillButtonStyle())

                    Button {
                        if let url = store.url, let link = URL(string: url) {
                            UIApplication.shared.open(link)
                        }
                    } label: {
                        Label("افتح في المتصفح", systemImage: "safari")
                    }
                    .buttonStyle(PillButtonStyle())
                }

                HStack(spacing: 10) {
                    Button {
                        store.refresh()
                        showToast("اتحدثت القايمة")
                    } label: {
                        Label("حدّث", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(PillButtonStyle())
                }

                Text("صوّر الكود بكاميرا الكمبيوتر أو الموبايل التاني، أو افتح الرابط في أي متصفح على نفس الواي فاي. الكود اللي تحت الـ QR هو كلمة سر الجلسة.")
                    .font(.caption2)
                    .foregroundColor(Theme.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("دوس تشغيل، هتلاقي كود QR — افتحه من أي جهاز على نفس الشبكة وهتشوف ملفاتك جوه المتصفح. من غير أي تطبيق على الجهاز التاني.")
                    .font(.footnote)
                    .foregroundColor(Theme.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                Button {
                    store.start()
                } label: {
                    Label("شغّل الطيّر", systemImage: "wifi")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
            }

            if let error = store.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundColor(Theme.danger)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(18)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Theme.line, lineWidth: 1)
        )
    }

    // MARK: incoming

    private func incomingCard(_ transfer: IncomingTransfer) -> some View {
        let ratio = transfer.total > 0
            ? min(1.0, Double(transfer.received) / Double(transfer.total))
            : 0
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("بيستقبل ملف الآن", systemImage: "arrow.down.circle")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white)
                Spacer()
                Text("\(Int(ratio * 100))%")
                    .font(.caption.weight(.bold))
                    .foregroundColor(Theme.accent)
            }
            Text(transfer.name)
                .font(.caption)
                .foregroundColor(Theme.muted)
                .lineLimit(1)
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.08))
                    Capsule()
                        .fill(Theme.accent)
                        .frame(width: max(6, geometry.size.width * ratio))
                }
            }
            .frame(height: 6)
            Text("\(ByteCountFormatter.string(fromByteCount: Int64(transfer.received), countStyle: .file)) من \(ByteCountFormatter.string(fromByteCount: Int64(transfer.total), countStyle: .file))")
                .font(.caption2)
                .foregroundColor(Theme.muted)
        }
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Theme.accent.opacity(0.25), lineWidth: 1)
        )
    }

    private func importingCard(_ task: ImportTaskState) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(
                    task.preparing ? "بيتم تجهيز الملف" : "بيتنقل للإرسال",
                    systemImage: "arrow.up.circle"
                )
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.white)
                Spacer()
                if !task.preparing && task.overallBytes > 0 {
                    Text("\(Int(task.ratio * 100))%")
                        .font(.caption.weight(.bold))
                        .foregroundColor(Theme.accent)
                }
            }
            Text(task.name)
                .font(.caption)
                .foregroundColor(Theme.muted)
                .lineLimit(1)

            if task.preparing || task.overallBytes == 0 {
                ProgressView()
                    .progressViewStyle(.linear)
                    .tint(Theme.accent)
            } else {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.08))
                        Capsule()
                            .fill(Theme.accent)
                            .frame(width: max(6, geometry.size.width * CGFloat(task.ratio)))
                    }
                }
                .frame(height: 6)
            }

            HStack {
                Text(
                    task.preparing
                    ? "تم تجهيز \(task.index) من \(task.total)"
                    : "\(ByteCountFormatter.string(fromByteCount: task.fileReceived, countStyle: .file)) من \(ByteCountFormatter.string(fromByteCount: task.fileBytes, countStyle: .file))"
                )
                .font(.caption2)
                .foregroundColor(Theme.muted)
                Spacer()
                if task.total > 1 && !task.preparing {
                    Text("ملف \(task.index) من \(task.total)")
                        .font(.caption2)
                        .foregroundColor(Theme.muted)
                }
            }
        }
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Theme.accent.opacity(0.25), lineWidth: 1)
        )
    }

    // MARK: outbox

    private var outboxCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("ملفاتك الجاهزة للإرسال")
                    .font(.headline)
                    .foregroundColor(.white)
                Spacer()
                Text("\(store.outbox.count)")
                    .font(.caption.weight(.bold))
                    .foregroundColor(Theme.accent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Theme.accent.opacity(0.12), in: Capsule())
            }

            HStack(spacing: 10) {
                Button {
                    showPhotos = true
                } label: {
                    Label("صور وفيديو", systemImage: "photo.on.rectangle")
                }
                .buttonStyle(PillButtonStyle())

                Button {
                    showFiles = true
                } label: {
                    Label("أي ملف", systemImage: "folder")
                }
                .buttonStyle(PillButtonStyle())
            }

            if store.outbox.isEmpty {
                Text("ضيف فيديوهات أو صور أو أي ملفات من هنا. هتظهر على الكمبيوتر أول ما تفتح الرابط — تقدر تنزلها أو تنزل الكل كملف ZIP واحد.")
                    .font(.caption)
                    .foregroundColor(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(spacing: 8) {
                    ForEach(store.outbox) { file in
                        fileRow(file, fromInbox: false)
                    }
                }
            }
        }
        .padding(18)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Theme.line, lineWidth: 1)
        )
    }

    // MARK: inbox

    private var inboxCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("ملفات وصلت للآيفون")
                    .font(.headline)
                    .foregroundColor(.white)
                Spacer()
                Text("\(store.inbox.count)")
                    .font(.caption.weight(.bold))
                    .foregroundColor(Theme.accent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Theme.accent.opacity(0.12), in: Capsule())
            }

            HStack(spacing: 10) {
                Button {
                    FilesApp.openFolder(Paths.received) { success in
                        if !success { filesFailed = true }
                    }
                } label: {
                    Label("افتح في الملفات", systemImage: "folder")
                }
                .buttonStyle(PillButtonStyle())

                if !store.inbox.isEmpty {
                    Button {
                        confirmClearInbox = true
                    } label: {
                        Label("امسح", systemImage: "trash")
                    }
                    .buttonStyle(PillButtonStyle(color: Theme.danger))
                }
            }

            if store.inbox.isEmpty {
                Text("أي ملف أو مجلد كامل تبعته من المتصفح على الكمبيوتر أو الأندرويد هيظهر هنا بنفس ترتيب المجلدات، وتقدر تعاينه أو تشاركه من غير ما تفتح تطبيق الملفات.")
                    .font(.caption)
                    .foregroundColor(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(spacing: 8) {
                    ForEach(store.inbox) { file in
                        fileRow(file, fromInbox: true)
                    }
                }
            }
        }
        .padding(18)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Theme.line, lineWidth: 1)
        )
    }

    // MARK: clipboard

    private var clipboardCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("نص وصل من الكمبيوتر", systemImage: "doc.on.clipboard")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white)
                Spacer()
                Button {
                    store.dismissClipboard()
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                        .foregroundColor(Theme.muted)
                }
            }
            Text(store.clipboardText)
                .font(.callout)
                .foregroundColor(.white)
                .lineLimit(6)
                .textSelection(.enabled)
            Button {
                store.copyClipboardText()
                showToast("اتنسخ تاني")
            } label: {
                Label("انسخ النص", systemImage: "doc.on.doc")
            }
            .buttonStyle(PillButtonStyle())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Theme.accent.opacity(0.25), lineWidth: 1)
        )
    }

    // MARK: footer

    private var howItWorks: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("إزاي بتشتغل؟")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.white)
            bullet("1", "شغّل الطيّر على الآيفون وخليك على نفس الواي فاي.")
            bullet("2", "صوّر الـ QR بأي كاميرا، أو اكتب الرابط في متصفح الكمبيوتر/الأندرويد.")
            bullet("3", "نزّل ملفاتك (أو مجلد كامل ZIP) أو ابعت ملفات ومجلدات كاملة ونصوص للآيفون — كله من المتصفح.")
            bullet("4", "لو النت قطع أثناء رفع ملف، المتصفح بيكمّل تلقائيًا من نفس المكان من غير ما يبدأ من الأول.")
            Text("سيب تطبيق طيّر مفتوح أثناء النقل. الملفات بتتخزن في مجلد Tayyer بنفس ترتيب المجلدات وتقدر توصلها من تطبيق الملفات في أي وقت.")
                .font(.caption2)
                .foregroundColor(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(Theme.card.opacity(0.5), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func bullet(_ number: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(number)
                .font(.caption.weight(.bold))
                .foregroundColor(Theme.accent)
                .frame(width: 22, height: 22)
                .background(Theme.accent.opacity(0.12), in: Circle())
            Text(text)
                .font(.caption)
                .foregroundColor(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: rows & helpers

    private func fileRow(_ file: TransferFile, fromInbox: Bool) -> some View {
        HStack(spacing: 10) {
            Button {
                preview = PreviewTarget(url: file.url)
            } label: {
                Image(systemName: file.icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(Theme.accent)
                    .frame(width: 36, height: 36)
                    .background(Theme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)

            Button {
                preview = PreviewTarget(url: file.url)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(file.name)
                        .font(.subheadline)
                        .foregroundColor(.white)
                        .lineLimit(2)
                        .truncationMode(.middle)
                    Text(file.sizeText)
                        .font(.caption2)
                        .foregroundColor(Theme.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if fromInbox {
                Button {
                    share = ShareTarget(url: file.url)
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Theme.muted)
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.plain)
            }

            Button {
                if fromInbox {
                    store.removeFromInbox(file)
                } else {
                    store.removeFromOutbox(file)
                }
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Theme.danger.opacity(0.85))
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)
        }
        .padding(9)
        .background(Theme.row, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func importPhotoItems(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        store.beginPreparing(name: "تجهيز الصور…", index: 0, total: items.count)
        Task {
            var imported: [URL] = []
            await withTaskGroup(of: URL?.self) { group in
                for item in items {
                    group.addTask { await loadPhotoURL(item) }
                }
                var done = 0
                for await url in group {
                    done += 1
                    if let url = url {
                        imported.append(url)
                    }
                    let current = done
                    await MainActor.run {
                        store.beginPreparing(
                            name: "تجهيز الصور… \(current) من \(items.count)",
                            index: current,
                            total: items.count
                        )
                    }
                }
            }
            await MainActor.run {
                photoItems = []
                if imported.isEmpty {
                    store.finishPreparing()
                    showToast("مقدرتش أقرا الصور المختارة — جرّب تضيفها من تطبيق الملفات")
                } else {
                    store.importFiles(imported)
                }
            }
        }
    }

    private func loadPhotoURL(_ item: PhotosPickerItem) async -> URL? {
        let isMovie = item.supportedContentTypes.contains { $0.conforms(to: .movie) }
        if isMovie, let movie = try? await item.loadTransferable(type: ImportedMovie.self) {
            return movie.url
        }
        if !isMovie, let image = try? await item.loadTransferable(type: ImportedImage.self) {
            return image.url
        }
        // Fallback for items whose file representation isn't offered.
        if let data = try? await item.loadTransferable(type: Data.self) {
            let ext = item.supportedContentTypes.first?.preferredFilenameExtension
                ?? (isMovie ? "mov" : "jpg")
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("tayyer-\(UUID().uuidString).\(ext)")
            if (try? data.write(to: url)) != nil {
                return url
            }
        }
        return nil
    }

    private func showToast(_ message: String) {
        withAnimation(.easeOut(duration: 0.2)) {
            toast = message
        }
        Task {
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            withAnimation(.easeOut(duration: 0.2)) {
                toast = nil
            }
        }
    }

    @ViewBuilder
    private var toastView: some View {
        if let toast = toast {
            Text(toast)
                .font(.footnote.weight(.semibold))
                .foregroundColor(Color(red: 0.02, green: 0.14, blue: 0.10))
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Theme.accent, in: Capsule())
                .padding(.bottom, 18)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

struct PillButtonStyle: ButtonStyle {
    var color: Color = Theme.accent

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.footnote.weight(.semibold))
            .foregroundColor(color)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(color.opacity(0.12), in: Capsule())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

// MARK: - Quick Look & Share

struct QuickLookView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> QLPreviewController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: QLPreviewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(url: url)
    }

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        private let url: URL

        init(url: URL) {
            self.url = url
        }

        func numberOfPreviewItems(in controller: QLPreviewController) -> Int {
            1
        }

        func previewController(_ controller: QLPreviewController,
                               previewItemAt index: Int) -> QLPreviewItem {
            url as NSURL
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct DocumentPicker: UIViewControllerRepresentable {
    var onPick: ([URL]) -> Void
    var onCancel: () -> Void = {}

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: false)
        picker.allowsMultipleSelection = true
        picker.shouldShowFileExtensions = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private let parent: DocumentPicker

        init(parent: DocumentPicker) {
            self.parent = parent
        }

        func documentPicker(_ controller: UIDocumentPickerViewController,
                            didPickDocumentsAt urls: [URL]) {
            parent.onPick(urls)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            parent.onCancel()
        }
    }
}
