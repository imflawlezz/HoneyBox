import SwiftUI

struct ViewerGrid: View {
    @ObservedObject var env: AppEnvironment
    let items: [MediaItem]
    let current: Int
    let select: (Int) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                let count = max(3, Int(geo.size.width / 105))
                let spacing = GalleryGridMetrics.mediaSpacing
                let tile = max(1, GalleryGridMetrics.mediaTileWidth(containerWidth: geo.size.width, columns: count))
                let columns = Array(repeating: GridItem(.fixed(tile), spacing: spacing), count: count)
                ScrollViewReader { reader in
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: spacing) {
                            ForEach(items.indices, id: \.self) { index in
                                let media = items[index]
                                Button { select(index) } label: {
                                    MediaThumbCell(url: env.api.absoluteURL(for: media.thumbnailPath),
                                                   isVideo: media.isVideo, duration: media.durationSec, tile: tile)
                                        .overlay(alignment: .topLeading) {
                                            Text("\(index + 1)")
                                                .font(.caption2.bold().monospacedDigit())
                                                .foregroundStyle(.white)
                                                .padding(.horizontal, 6).padding(.vertical, 3)
                                                .background(.black.opacity(0.55), in: Capsule())
                                                .padding(6)
                                        }
                                        .overlay {
                                            if index == current {
                                                RoundedRectangle(cornerRadius: GalleryGridMetrics.mediaCorner)
                                                    .strokeBorder(Color.accentColor, lineWidth: 3)
                                            }
                                        }
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(media.isVideo ? "Video \(index + 1)" : "Photo \(index + 1)")
                                .accessibilityAddTraits(index == current ? .isSelected : [])
                            }
                        }
                        .padding(.vertical, 8)
                    }
                    .onAppear { reader.scrollTo(current, anchor: .center) }
                }
            }
            .navigationTitle("Gallery")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
