import Foundation
import AppKit
import Combine
import UniformTypeIdentifiers

public enum ShelfItemKind: String, Codable {
    case file
    case url
    case text
    case image
}

public struct ShelfItem: Identifiable, Equatable {
    public let id: UUID
    public let kind: ShelfItemKind
    public let title: String
    public let subtitle: String
    public let fileURL: URL?
    public let textContent: String?
    public let image: NSImage?
    public let createdAt: Date

    public init(
        id: UUID = UUID(),
        kind: ShelfItemKind,
        title: String,
        subtitle: String,
        fileURL: URL? = nil,
        textContent: String? = nil,
        image: NSImage? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.fileURL = fileURL
        self.textContent = textContent
        self.image = image
        self.createdAt = createdAt
    }

    public static func == (lhs: ShelfItem, rhs: ShelfItem) -> Bool {
        lhs.id == rhs.id
    }

    public var previewImage: NSImage {
        if let image = image {
            return image
        }
        if let url = fileURL {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        switch kind {
        case .url:
            return NSImage(systemSymbolName: "link", accessibilityDescription: nil) ?? NSImage()
        case .text:
            return NSImage(systemSymbolName: "doc.text", accessibilityDescription: nil) ?? NSImage()
        case .image:
            return NSImage(systemSymbolName: "photo", accessibilityDescription: nil) ?? NSImage()
        case .file:
            return NSImage(systemSymbolName: "doc", accessibilityDescription: nil) ?? NSImage()
        }
    }

    public func makeItemProvider() -> NSItemProvider {
        if let url = fileURL {
            return NSItemProvider(object: url as NSURL)
        }
        if let text = textContent {
            return NSItemProvider(object: text as NSString)
        }
        if let image = image {
            return NSItemProvider(object: image)
        }
        return NSItemProvider(object: title as NSString)
    }
}

public final class SharedShelfStore: ObservableObject {
    public static let shared = SharedShelfStore()

    @Published public private(set) var items: [ShelfItem] = []
    private let maxItems = 30

    private init() {}

    public func addFile(_ url: URL) {
        let title = url.lastPathComponent
        if items.contains(where: { $0.fileURL == url }) {
            return
        }
        let subtitle = formatFileSize(for: url) ?? url.deletingLastPathComponent().lastPathComponent
        let item = ShelfItem(kind: .file, title: title, subtitle: subtitle, fileURL: url)
        insert(item)
    }

    public func addURL(_ url: URL) {
        let absolute = url.absoluteString
        if items.contains(where: { $0.textContent == absolute }) { return }
        let host = url.host ?? "URL"
        let item = ShelfItem(kind: .url, title: host, subtitle: absolute, fileURL: url.isFileURL ? url : nil, textContent: absolute)
        insert(item)
    }

    public func addText(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let firstLine = trimmed.components(separatedBy: .newlines).first ?? trimmed
        let title = String(firstLine.prefix(40))
        let item = ShelfItem(kind: .text, title: title, subtitle: "\(trimmed.count) ch", textContent: trimmed)
        insert(item)
    }

    public func addImage(_ image: NSImage, title: String = "Screenshot") {
        let item = ShelfItem(kind: .image, title: title, subtitle: "\(Int(image.size.width))×\(Int(image.size.height))", image: image)
        insert(item)
    }

    public func remove(_ item: ShelfItem) {
        items.removeAll { $0.id == item.id }
    }

    public func clear() {
        items.removeAll()
    }

    public func copyItem(_ item: ShelfItem) {
        let pb = NSPasteboard.general
        pb.clearContents()
        if let url = item.fileURL {
            pb.writeObjects([url as NSURL])
        } else if let text = item.textContent {
            pb.setString(text, forType: .string)
        } else if let img = item.image {
            pb.writeObjects([img])
        }
    }

    public func revealInFinder(_ item: ShelfItem) {
        guard let url = item.fileURL, url.isFileURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    private func insert(_ item: ShelfItem) {
        DispatchQueue.main.async {
            self.items.insert(item, at: 0)
            if self.items.count > self.maxItems {
                self.items = Array(self.items.prefix(self.maxItems))
            }
        }
    }

    private func formatFileSize(for url: URL) -> String? {
        guard url.isFileURL,
              let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey])
        else { return nil }
        if values.isDirectory == true { return "Folder" }
        guard let bytes = values.fileSize else { return nil }
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}
