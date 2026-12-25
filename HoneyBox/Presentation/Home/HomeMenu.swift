import SwiftUI

struct HomeMenu: View {
    @ObservedObject var env: AppEnvironment
    let home: HomeResponse?
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        let columnCount = typeSize.isAccessibilitySize ? 1 : (sizeClass == .regular ? 4 : 2)
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: columnCount),
                    spacing: 12
                ) {
                    collection(.favorites)
                    collection(.lastWatched)
                    collection(.latest)
                    collection(.random)
                }

                NavigationLink {
                    SettingsView(env: env)
                } label: {
                    PreferenceLabel(title: "Settings", icon: "slider.horizontal.3", color: .indigo)
                }
                .buttonStyle(.plain)
            }
            .padding(16)
            .frame(maxWidth: 850)
            .frame(maxWidth: .infinity)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Menu")
        .toolbar { ConnectionToolbar(connection: env.connection) }
        .navigationBarTitleDisplayMode(.large)
    }

    private func collection(_ section: HomeAlbumSection) -> some View {
        let albums = section == .random ? env.homeRandomAlbums : home.map(section.albums) ?? []
        let covers = Array(albums.artworkPaths.prefix(3))
        return NavigationLink {
            HomeAlbumsView(env: env, section: section, preview: albums)
        } label: {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 0) {
                    Image(systemName: section.symbol)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(section.color)
                        .frame(width: 40, height: 40)
                        .background(.background.opacity(0.7), in: Circle())
                    Spacer(minLength: 0)
                    if !covers.isEmpty {
                        AlbumCoverStack(env: env, covers: covers, size: 44)
                    }
                }
                .frame(height: 65)
                HStack(spacing: 5) {
                    Text(section.rawValue)
                        .font(.system(.headline, design: .rounded, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.forward")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(15)
            .background {
                LinearGradient(
                    colors: [section.color.opacity(0.1), section.color.opacity(0.28)],
                    startPoint: .bottomLeading, endPoint: .topTrailing
                )
            }
            .clipShape(.rect(cornerRadius: 23))
            .contentShape(.rect(cornerRadius: 23))
        }
        .buttonStyle(.plain)
    }

}
