import AppKit
import PDFKit
import UniformTypeIdentifiers
import Vision
import OrguysCore

/// The original photos, scans and PDFs, in the app's data folder (readable only by the user).
enum ReceiptFiles {
    static var folder: URL { DataFile.folder.appendingPathComponent("receipts", isDirectory: true) }
    /// A name that leads out of the folder (only possible in an imported file) becomes one that does not exist.
    static func url(_ file: String) -> URL { folder.appendingPathComponent(SafeFile.name(file) ?? "ungueltig") }

    static func isSupported(_ url: URL) -> Bool {
        guard let t = UTType(filenameExtension: url.pathExtension) else { return false }
        return t.conforms(to: .pdf) || t.conforms(to: .image)
    }

    /// Copies the file unchanged: the tax office may want to see the original.
    static func add(_ source: URL, id: UUID) throws -> String {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let name = "\(id.uuidString).\(source.pathExtension.lowercased())"
        try FileManager.default.copyItem(at: source, to: url(name))
        DataFile.protect(url(name))
        return name
    }

    private static let cache: NSCache<NSString, NSImage> = { let c = NSCache<NSString, NSImage>(); c.countLimit = 80; return c }()

    /// First page or photo, at most `side` points large (thumbnails never keep full photos in memory).
    static func preview(_ file: String, side: CGFloat) async -> NSImage? { await thumbnail(url(file), side: side) }

    static func thumbnail(_ u: URL, side: CGFloat) async -> NSImage? {
        let key = "\(u.path)@\(Int(side))" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        let cg = await Task.detached(priority: .userInitiated) { image(u, side: side * 2) }.value
        guard let cg else { return nil }
        let img = NSImage(cgImage: cg, size: NSSize(width: cg.width / 2, height: cg.height / 2))
        cache.setObject(img, forKey: key)
        return img
    }

    nonisolated static func image(_ url: URL, side: CGFloat) -> CGImage? {
        if url.pathExtension.lowercased() == "pdf" {
            guard let page = PDFDocument(url: url)?.page(at: 0) else { return nil }
            let b = page.bounds(for: .mediaBox)
            let k = side / max(b.width, b.height, 1)
            return page.thumbnail(of: CGSize(width: b.width * k, height: b.height * k), for: .mediaBox)
                .cgImage(forProposedRect: nil, context: nil, hints: nil)
        }
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(src, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: side,
        ] as CFDictionary)
    }

    // MARK: Reading

    /// Text rows of a receipt. PDFs with real text are read directly, everything else with Apple's on-device
    /// text recognition; nothing leaves the Mac.
    nonisolated static func rows(_ url: URL) -> [String] {
        if url.pathExtension.lowercased() == "pdf", let doc = PDFDocument(url: url) {
            let text = (0..<min(doc.pageCount, 5)).compactMap { doc.page(at: $0)?.string }.joined(separator: "\n")
            if text.filter(\.isLetter).count > 20 { return text.components(separatedBy: .newlines) }
        }
        guard let cg = image(url, side: 3000) else { return [] }
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        req.recognitionLanguages = ["de-DE", "en-US"]
        req.usesLanguageCorrection = false // prices and shop names, not prose
        try? VNImageRequestHandler(cgImage: cg).perform([req])
        // „SUMME“ on the left and „12,50“ on the right arrive as separate pieces: join what sits on one line.
        var lines: [(y: CGFloat, height: CGFloat, parts: [(x: CGFloat, text: String)])] = []
        for o in (req.results ?? []).sorted(by: { $0.boundingBox.midY > $1.boundingBox.midY }) {
            guard let t = o.topCandidates(1).first?.string else { continue }
            let b = o.boundingBox
            if let i = lines.indices.last, abs(lines[i].y - b.midY) < min(lines[i].height, b.height) * 0.5 {
                lines[i].parts.append((b.minX, t))
            } else {
                lines.append((b.midY, b.height, [(b.minX, t)]))
            }
        }
        return lines.map { $0.parts.sorted { $0.x < $1.x }.map(\.text).joined(separator: " ") }
    }
}

/// Adds, edits and exports receipts.
extension AppStore {
    /// Copies the files in, reads them in the background and adds one entry per file. Returns what did not work.
    func importReceipts(_ urls: [URL]) async -> String? {
        var failed: [String] = []
        for source in urls {
            let scoped = source.startAccessingSecurityScopedResource()
            defer { if scoped { source.stopAccessingSecurityScopedResource() } }
            guard ReceiptFiles.isSupported(source) else { failed.append(source.lastPathComponent); continue }
            let id = UUID()
            do {
                let file = try ReceiptFiles.add(source, id: id)
                let u = ReceiptFiles.url(file)
                // In the list right away: the very first recognition can take a minute or two, because macOS
                // prepares its model then. What was read fills in afterwards, but never over something typed meanwhile.
                let blank = Receipt(id: id, file: file, merchant: source.deletingPathExtension().lastPathComponent)
                addReceipt(blank)
                let found = await Task.detached(priority: .userInitiated) { ReceiptParser.parse(ReceiptFiles.rows(u)) }.value
                updateReceipt(id) { r in
                    if r.merchant == blank.merchant, let m = found.merchant { r.merchant = m }
                    if r.date == blank.date, let d = found.date { r.date = d }
                    if r.cents == nil { r.cents = found.cents }
                    if r.category == nil { r.category = found.category }
                }
            } catch { failed.append(source.lastPathComponent) }
        }
        return failed.isEmpty ? nil : "Nicht übernommen: \(failed.joined(separator: ", ")). Möglich sind Fotos, Scans und PDFs."
    }

    /// Writes „Belege <year>“ into `parent`: one folder per category and a table. Returns the new folder.
    static func exportReceipts(_ receipts: [Receipt], year: Int, to parent: URL) throws -> URL {
        let fm = FileManager.default
        func free(_ dir: URL, _ name: String) -> URL {
            let ext = (name as NSString).pathExtension, base = (name as NSString).deletingPathExtension
            var u = dir.appendingPathComponent(name), n = 2
            while fm.fileExists(atPath: u.path) {
                u = dir.appendingPathComponent("\(base) (\(n))" + (ext.isEmpty ? "" : ".\(ext)")); n += 1
            }
            return u
        }
        let root = free(parent, "Belege \(year)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        var rows: [(Receipt, String)] = []
        for r in receipts.sorted(by: { $0.date < $1.date }) {
            let dir = root.appendingPathComponent(ReceiptExport.folder(r), isDirectory: true)
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let target = free(dir, ReceiptExport.fileName(r))
            try fm.copyItem(at: ReceiptFiles.url(r.file), to: target)
            rows.append((r, "\(dir.lastPathComponent)/\(target.lastPathComponent)"))
        }
        try Data(ReceiptExport.csv(rows.map { (receipt: $0.0, path: $0.1) }).utf8)
            .write(to: root.appendingPathComponent("Belege \(year).csv"), options: .atomic)
        return root
    }
}
