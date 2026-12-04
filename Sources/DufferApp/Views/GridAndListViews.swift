import AppKit
import DufferCore
import QuickLookThumbnailing
import SwiftUI

struct FileGridView: View {
    @ObservedObject var pane: PaneViewModel
    @ObservedObject var appState: AppStateViewModel
    let side: ActivePaneSide

    private var iconSize: CGFloat {
        CGFloat(appState.preferencesStore.preferences.gridIconSize)
    }

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: iconSize + 28, maximum: iconSize + 44), spacing: 12)]
    }

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(pane.displayedItems) { item in
                    GridItemCard(
                        item: item,
                        iconSize: iconSize,
                        isSelected: pane.selectedURLs.contains(item.url),
                        isCut: appState.clipboard.isCut(item.url),
                        showExtension: appState.preferencesStore.preferences.showFileExtensions
                    )
                    .onTapGesture(count: 2) {
                        appState.activeSide = side
                        appState.openItem(item, in: pane)
                    }
                    .onTapGesture(count: 1) {
                        appState.activeSide = side
                        if NSEvent.modifierFlags.contains(.command) {
                            if pane.selectedURLs.contains(item.url) {
                                pane.selectedURLs.remove(item.url)
                            } else {
                                pane.selectedURLs.insert(item.url)
                            }
                        } else {
                            pane.selectedURLs = [item.url]
                        }
                    }
                }
            }
            .padding(14)
        }
        .background(Color(nsColor: .textBackgroundColor))
    }
}

private struct GridItemCard: View {
    let item: FileItem
    let iconSize: CGFloat
    let isSelected: Bool
    let isCut: Bool
    let showExtension: Bool

    @State private var thumbnail: NSImage?

    var body: some View {
        VStack(spacing: 6) {
            Image(nsImage: thumbnail ?? NSWorkspace.shared.icon(forFile: item.url.path))
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: iconSize, height: iconSize)
                .cornerRadius(6)

            Text(showExtension || item.isFolderContainer ? item.name : item.stem)
                .font(.system(size: 11.5))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
                .background(isSelected ? Color.accentColor : Color.clear)
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .cornerRadius(4)
        }
        .padding(6)
        .background(isSelected ? Color.accentColor.opacity(0.15) : Color.clear)
        .cornerRadius(8)
        .opacity((isCut || item.isHidden) ? 0.5 : 1.0)
        .task(id: item.url) {
            await loadThumbnail()
        }
    }

    private func loadThumbnail() async {
        let req = QLThumbnailGenerator.Request(
            fileAt: item.url,
            size: CGSize(width: iconSize * 2, height: iconSize * 2),
            scale: 2.0,
            representationTypes: .thumbnail
        )
        if let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: req) {
            thumbnail = rep.nsImage
        }
    }
}

struct FileCompactListView: View {
    @ObservedObject var pane: PaneViewModel
    @ObservedObject var appState: AppStateViewModel
    let side: ActivePaneSide

    private let columns = [
        GridItem(.adaptive(minimum: 200, maximum: 280), spacing: 8)
    ]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, alignment: .leading, spacing: 4) {
                ForEach(pane.displayedItems) { item in
                    let isSelected = pane.selectedURLs.contains(item.url)
                    HStack(spacing: 6) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
                            .resizable()
                            .frame(width: 16, height: 16)
                        Text(appState.preferencesStore.preferences.showFileExtensions || item.isFolderContainer ? item.name : item.stem)
                            .font(.system(size: 12))
                            .lineLimit(1)
                        Spacer()
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .background(isSelected ? Color.accentColor : Color.clear)
                    .foregroundStyle(isSelected ? Color.white : Color.primary)
                    .cornerRadius(4)
                    .opacity((appState.clipboard.isCut(item.url) || item.isHidden) ? 0.5 : 1.0)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) {
                        appState.activeSide = side
                        appState.openItem(item, in: pane)
                    }
                    .onTapGesture(count: 1) {
                        appState.activeSide = side
                        pane.selectedURLs = [item.url]
                    }
                }
            }
            .padding(10)
        }
        .background(Color(nsColor: .textBackgroundColor))
    }
}
