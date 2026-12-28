import SwiftUI

struct AuthorDetailView: View {
    @ObservedObject var env: AppEnvironment
    let authorId: Int
    var summary: AuthorSummary? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var loadedRevision = 0
    @State private var pages = AlbumPages()
    @State private var detail: AuthorDetail?
    @State private var errorMessage: String?
    @State private var retry = 0
    @State private var filterOption: AlbumFilterOption = .all
    @State private var nameVisible = true

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: 12) {
                    if let detail {
                        header(detail, width: geo.size.width)
                        AlbumBrowserSection(
                            env: env, albums: detail.albums, width: geo.size.width,
                            filter: filterOption, source: .author(authorId), pages: pages, showsArtist: false
                        )
                        .id(ObjectIdentifier(pages))
                    }
                }
                .padding(.top, 8)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(nameVisible ? "" : (detail?.name ?? "Artist"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ConnectionToolbar(connection: env.connection)
            if env.adminEnabled, detail != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    AdminProfileButton(env: env, kind: .authors, id: authorId) { dismiss() }
                }
            }
            AlbumFilterToolbar(filter: $filterOption, albums: detail?.albums ?? [], facetYears: pages.years)
        }
        .task(id: "\(retry)|\(env.connection.state.isConfirmedOffline)|\(env.catalogRevision)") {
            guard !env.connection.state.isConfirmedOffline else { return }
            if env.admin.wasRemoved(.authors, id: authorId) {
                if detail == nil { dismiss() }
                return
            }
            if loadedRevision != env.catalogRevision {
                if loadedRevision < env.admin.lastReloadRevision { pages = AlbumPages() }
                loadedRevision = env.catalogRevision
                await load(refresh: true)
            } else if detail == nil { await load() }
        }
        .refreshable {
            await load(refresh: true)
            pages = AlbumPages()
        }
        .overlay {
            if detail == nil {
                DetailPlaceholder(offline: env.connection.state.isConfirmedOffline, error: errorMessage) { retry += 1 }
            }
        }
        .alert("Error", isPresented: Binding(
            get: { detail != nil && errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func header(_ artist: AuthorDetail, width: CGFloat) -> some View {
        VStack(spacing: 10) {
            CoverCollage(
                seed: artist.id,
                covers: (artist.previewThumbUrls ?? artist.albums.artworkPaths).compactMap { env.api.absoluteURL(for: $0) }
            )
            .frame(height: min(216, width * 0.43))
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .padding(.horizontal, GalleryGridMetrics.horizontalPadding)

            ArtistAvatar(id: artist.id, name: artist.name, url: env.api.absoluteURL(for: artist.avatarUrl), size: 96)
                .background(Circle().fill(Color(.systemGroupedBackground)).padding(-5))
                .padding(.top, -58)

            Text(artist.name)
                .font(.system(.title, design: .rounded, weight: .bold))
                .multilineTextAlignment(.center)
                .padding(.horizontal)
                .accessibilityAddTraits(.isHeader)
                .onScrollVisibilityChange { nameVisible = $0 }

            ArtistCounts(albums: artist.albumCount ?? artist.albums.count, media: artist.mediaCount)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)

            if env.adminEnabled {
                NavigationLink {
                    AdminAlbumList(env: env, filter: AdminAlbumQuery(authorId: artist.id, untagged: true))
                } label: {
                    Label("Untagged Albums", systemImage: "tag.slash")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.glass)
            }

            if let bio = artist.bio?.trimmingCharacters(in: .whitespacesAndNewlines), !bio.isEmpty {
                Text(bio)
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 540)
                    .padding(.horizontal, 24)
            }

            if let sources = artist.sources, !sources.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(sources) { source in
                            if let raw = source.url, let url = URL(string: raw), url.scheme != nil {
                                Link(destination: url) {
                                    sourceLabel(source, linked: true)
                                }
                                .buttonStyle(.plain)
                            } else {
                                sourceLabel(source, linked: false)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                }
                .defaultScrollAnchor(.center, for: .alignment)
                .scrollClipDisabled()
            }
        }
    }

    private func sourceLabel(_ source: AuthorSource, linked: Bool) -> some View {
        HStack(spacing: 6) {
            Text(source.platform.capitalized)
                .fontWeight(.semibold)
            if !source.handle.isEmpty {
                Text(source.handle).foregroundStyle(.secondary)
            }
            if linked {
                Image(systemName: "arrow.up.right").font(.caption2.bold())
            }
        }
        .font(.subheadline)
        .lineLimit(1)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .glassEffect(linked ? .regular.interactive() : .regular, in: .capsule)
    }

    private func load(refresh: Bool = false) async {
        guard authorId > 0 else { return }
        errorMessage = nil
        do {
            let updated = try await env.api.artistHeader(id: authorId, summary: summary, refresh: refresh)
            try Task.checkCancellation()
            detail = updated
        } catch {
            if TaskCancellation.isCancellation(error) { return }
            errorMessage = error.localizedDescription
        }
    }
}
