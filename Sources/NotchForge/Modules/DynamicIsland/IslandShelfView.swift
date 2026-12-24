import SwiftUI
import AppKit
import UniformTypeIdentifiers

public struct IslandShelfView: View {
    @ObservedObject var shelf = SharedShelfStore.shared
    @ObservedObject var settings = AppSettings.shared
    @ObservedObject var state = IslandState.shared

    public init() {}

    public var body: some View {
        VStack(spacing: 8) {
            HStack {
                Label("\(shelf.items.count)", systemImage: "tray.full.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
                Spacer()
                if !shelf.items.isEmpty {
                    Button {
                        shelf.clear()
                    } label: {
                        Text(settings.t("app.clear"))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.65))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.white.opacity(0.1), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            if shelf.items.isEmpty {
                dropZonePlaceholder
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(shelf.items) { item in
                            ShelfItemCard(item: item)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(height: 92)
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(state.isDragTargeted ? Color.cyan : Color.clear, style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
                )
            }
        }
        .onDrop(of: [.fileURL, .url, .plainText, .image], isTargeted: $state.isDragTargeted) { providers in
            handleDrop(providers: providers)
        }
    }

    private var dropZonePlaceholder: some View {
        VStack(spacing: 6) {
            Image(systemName: state.isDragTargeted ? "arrow.down.circle.fill" : "tray.and.arrow.down")
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(state.isDragTargeted ? Color.cyan : Color.white.opacity(0.55))
            Text(settings.t("island.drop_hint"))
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.65))
        }
        .frame(maxWidth: .infinity)
        .frame(height: 92)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(state.isDragTargeted ? Color.cyan.opacity(0.16) : Color.white.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    state.isDragTargeted ? Color.cyan : Color.white.opacity(0.16),
                    style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])
                )
        )
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        var accepted = false
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                accepted = true
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { data, _ in
                    if let urlData = data as? Data,
                       let url = URL(dataRepresentation: urlData, relativeTo: nil) {
                        SharedShelfStore.shared.addFile(url)
                    } else if let url = data as? URL {
                        SharedShelfStore.shared.addFile(url)
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                accepted = true
                provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { data, _ in
                    if let urlData = data as? Data,
                       let url = URL(dataRepresentation: urlData, relativeTo: nil) {
                        if url.isFileURL {
                            SharedShelfStore.shared.addFile(url)
                        } else {
                            SharedShelfStore.shared.addURL(url)
                        }
                    } else if let url = data as? URL {
                        if url.isFileURL {
                            SharedShelfStore.shared.addFile(url)
                        } else {
                            SharedShelfStore.shared.addURL(url)
                        }
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                accepted = true
                provider.loadObject(ofClass: NSImage.self) { object, _ in
                    if let img = object as? NSImage {
                        SharedShelfStore.shared.addImage(img)
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                accepted = true
                provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { data, _ in
                    if let text = data as? String {
                        SharedShelfStore.shared.addText(text)
                    } else if let d = data as? Data, let text = String(data: d, encoding: .utf8) {
                        SharedShelfStore.shared.addText(text)
                    }
                }
            }
        }
        return accepted
    }
}

private final class ShelfCardHoverState: ObservableObject {
    @Published var isHovering = false
}

private struct ShelfItemCard: View {
    let item: ShelfItem
    @ObservedObject var shelf = SharedShelfStore.shared
    @ObservedObject var settings = AppSettings.shared
    @ObservedObject private var hoverState = ShelfCardHoverState()

    var body: some View {
        VStack(spacing: 5) {
            Image(nsImage: item.previewImage)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 38, height: 38)
                .clipShape(RoundedRectangle(cornerRadius: 7))

            Text(item.title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)

            Text(item.subtitle)
                .font(.system(size: 8.5))
                .foregroundStyle(.white.opacity(0.55))
                .lineLimit(1)
        }
        .padding(7)
        .frame(width: 82, height: 84)
        .background(Color.white.opacity(hoverState.isHovering ? 0.16 : 0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(alignment: .topTrailing) {
            if hoverState.isHovering {
                Button {
                    shelf.remove(item)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.85))
                }
                .buttonStyle(.plain)
                .offset(x: 4, y: -4)
            }
        }
        .onHover { hoverState.isHovering = $0 }
        .onDrag {
            item.makeItemProvider()
        }
        .contextMenu {
            Button(settings.t("app.copy")) {
                shelf.copyItem(item)
            }
            if let url = item.fileURL, url.isFileURL {
                Button(settings.t("island.reveal_finder")) {
                    shelf.revealInFinder(item)
                }
            }
            Button(settings.t("island.share")) {
                shareItem(item)
            }
            Divider()
            Button(settings.t("app.delete")) {
                shelf.remove(item)
            }
        }
    }

    private func shareItem(_ item: ShelfItem) {
        var shareables: [Any] = []
        if let url = item.fileURL { shareables.append(url) }
        else if let text = item.textContent { shareables.append(text) }
        else if let img = item.image { shareables.append(img) }
        guard !shareables.isEmpty else { return }

        let anchor: NSView? =
            ModuleManager.shared.dynamicIslandModule?.windowController.anchorView
            ?? NSApp.keyWindow?.contentView
            ?? NSApp.windows.first(where: { $0.isVisible })?.contentView
        guard let view = anchor else { return }
        let picker = NSSharingServicePicker(items: shareables)
        let targetRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        picker.show(relativeTo: targetRect, of: view, preferredEdge: .minY)
    }
}
