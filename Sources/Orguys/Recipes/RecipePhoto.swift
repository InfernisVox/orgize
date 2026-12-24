import AppKit
import PDFKit
import SwiftUI
import UniformTypeIdentifiers
import Vision
import OrguysCore

/// Reads a photographed cookbook page with Apple's text recognition; the picture never leaves the Mac and is not kept.
enum RecipePhoto {
    static let maxPages = 6

    static func pages(_ url: URL) -> [CGImage] {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        if url.pathExtension.lowercased() == "pdf" {
            guard let doc = PDFDocument(url: url) else { return [] }
            return (0..<min(doc.pageCount, maxPages)).compactMap { i in
                guard let p = doc.page(at: i) else { return nil }
                let b = p.bounds(for: .mediaBox), k = 3000 / max(b.width, b.height, 1)
                return p.thumbnail(of: CGSize(width: b.width * k, height: b.height * k), for: .mediaBox).cgImage(forProposedRect: nil, context: nil, hints: nil)
            }
        }
        return ReceiptFiles.image(url, side: 3000).map { [$0] } ?? []
    }

    static func pieces(_ image: CGImage) -> [RecipeScan.Piece] {
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        req.recognitionLanguages = ["de-DE", "en-US"]
        req.usesLanguageCorrection = true
        try? VNImageRequestHandler(cgImage: image).perform([req])
        return (req.results ?? []).compactMap { o in
            guard let t = o.topCandidates(1).first, t.confidence > 0.2 else { return nil }
            let b = o.boundingBox
            return RecipeScan.Piece(t.string, x: b.minX, y: 1 - b.maxY, width: b.width, height: b.height)
        }
    }

    /// Text of all pages in reading order, and small pictures to compare it with.
    static func read(_ urls: [URL]) async -> (text: String, thumbs: [NSImage]) {
        await Task.detached(priority: .userInitiated) {
            var pages: [[RecipeScan.Piece]] = [], thumbs: [NSImage] = []
            for u in urls {
                for img in Self.pages(u) where pages.count < maxPages {
                    autoreleasepool {
                        pages.append(pieces(img))
                        if let t = small(img) { thumbs.append(t) }
                    }
                }
            }
            return (pages.contains { !$0.isEmpty } ? RecipeScan.text(pages: pages) : "", thumbs)
        }.value
    }
    private static func small(_ img: CGImage) -> NSImage? {
        let k = 700 / CGFloat(max(img.width, img.height)), w = Int(CGFloat(img.width) * k), h = Int(CGFloat(img.height) * k)
        guard let c = CGContext(data: nil, width: max(w, 1), height: max(h, 1), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.interpolationQuality = .high
        c.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        return c.makeImage().map { NSImage(cgImage: $0, size: NSSize(width: w / 2, height: h / 2)) }
    }
}

/// Mode "Foto" of the import form: choose, drop or paste a page; then check what was read.
struct RecipePhotoField: View {
    @Binding var text: String
    @Binding var error: String?
    @Binding var reading: Bool
    /// Pictures to read right away.
    var start: [URL] = []
    @ViewState private var thumbs: [NSImage] = []
    @ViewState private var over = false
    @ViewState private var zoomed: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.m) {
            if text.isEmpty {
                VStack(spacing: Theme.m) {
                    if reading {
                        LoadingSpinner(size: 22)
                        Text("Lese die Seite … Beim ersten Mal kann das ein, zwei Minuten dauern.").font(.ui(13)).foregroundStyle(Theme.mutedText)
                    } else {
                        Image(systemName: "text.viewfinder").font(.system(size: 26, weight: .light)).foregroundStyle(Theme.accent)
                        Text("Foto oder Scan einer Kochbuchseite hierher ziehen").font(.ui(14, .medium))
                        HStack(spacing: Theme.s) {
                            Button("Fotos auswählen …", action: pick).buttonStyle(OutlineButtonStyle())
                            Button("Aus Zwischenablage", action: paste).buttonStyle(OutlineButtonStyle())
                        }
                        Text("Mehrere Seiten in der Reihenfolge des Buchs. Gelesen wird auf diesem Mac.").font(.ui(12)).foregroundStyle(Theme.mutedText)
                    }
                }
                .frame(maxWidth: .infinity).frame(height: 190)
                .background(RoundedRectangle(cornerRadius: Theme.controlRadius).fill(over ? Theme.accentSoft : Theme.cardColor))
                .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(over ? Theme.accent : Theme.borderStrong, style: StrokeStyle(lineWidth: 1, dash: [5, 5])))
                .dropDestination(for: URL.self) { urls, _ in read(urls.filter(\.isFileURL)); return true } isTargeted: { over = $0 }
            } else {
                HStack(alignment: .top, spacing: Theme.m) {
                    ScrollView {
                        VStack(spacing: Theme.s) {
                            ForEach(thumbs.indices, id: \.self) { i in
                                Button { zoomed = i } label: {
                                    Image(nsImage: thumbs[i]).resizable().scaledToFit().frame(width: 120).clipShape(RoundedRectangle(cornerRadius: 6))
                                }
                                .buttonStyle(.plain).help("Größer zeigen")
                                .popover(isPresented: Binding(get: { zoomed == i }, set: { if !$0 { zoomed = nil } }), arrowEdge: .leading) {
                                    Image(nsImage: thumbs[i]).resizable().scaledToFit().frame(maxWidth: 520, maxHeight: 640).padding(8)
                                }
                            }
                        }
                    }
                    .scrollIndicators(.never).frame(width: 120)
                    TextEditor(text: $text).font(.ui(13.5)).scrollContentBackground(.hidden).padding(Theme.s)
                        .background(RoundedRectangle(cornerRadius: Theme.controlRadius).fill(Theme.cardColor))
                        .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Theme.border))
                }
                .frame(height: 300)
                HStack {
                    Text("Vergleiche kurz Titel und Mengen mit dem Foto. Eine Zutat pro Zeile, ein Schritt pro Zeile.").font(.ui(12)).foregroundStyle(Theme.mutedText)
                    Spacer()
                    Button("Anderes Foto") { text = ""; thumbs = [] }.buttonStyle(GhostButtonStyle(padding: 5)).font(.ui(12.5))
                }
            }
        }
        .onAppear { if !start.isEmpty, text.isEmpty { read(start) } }
    }

    private func pick() {
        let p = NSOpenPanel(); p.allowsMultipleSelection = true; p.canChooseDirectories = false; p.allowedContentTypes = [.image, .pdf]
        if p.runModal() == .OK { read(p.urls) }
    }

    private func paste() {
        let pb = NSPasteboard.general
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty { read(urls); return }
        guard let img = NSImage(pasteboard: pb), let tiff = img.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]),
              let f = try? Backups.temporary("seite.png") else { error = "In der Zwischenablage ist kein Bild."; return }
        do { try png.write(to: f) } catch { self.error = error.localizedDescription; return }
        read([f]) { try? FileManager.default.removeItem(at: f.deletingLastPathComponent()) }
    }

    private func read(_ urls: [URL], after: @escaping () -> Void = {}) {
        let good = urls.filter(ReceiptFiles.isSupported)
        guard !good.isEmpty, !reading else { if good.isEmpty { error = "Möglich sind Fotos, Scans und PDFs." }; after(); return }
        error = nil; reading = true
        Task {
            let r = await RecipePhoto.read(good)
            after()
            reading = false; thumbs = r.thumbs; text = r.text
            if r.text.isEmpty { error = "Auf dem Bild war kein Text zu erkennen. Hilft oft: gerade von oben, bei gutem Licht, nah genug." }
        }
    }
}
