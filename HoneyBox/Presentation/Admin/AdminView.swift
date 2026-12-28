import SwiftUI

struct AdminView: View {
    @ObservedObject var env: AppEnvironment
    private var store: AdminStore { env.admin }
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var loadError: String?
    @State private var retry = 0
    @AppStorage(AppPreferences.instantDelete) private var instantDelete = false

    var body: some View {
        let offline = env.connection.state.isConfirmedOffline
        NavigationStack {
            Group {
                if offline || store.stats == nil {
                    DetailPlaceholder(offline: offline, error: loadError) {
                        retry += 1
                    }
                } else {
                    dashboard
                }
            }
            .navigationTitle("Admin")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
                ConnectionToolbar(connection: env.connection)
            }
        }
        .environment(store)
        .task(id: "\(offline)-\(store.revision)-\(retry)") { if !offline { await loadStats() } }
    }

    private func loadStats() async {
        loadError = nil
        do { try await store.load(.stats) }
        catch { if !TaskCancellation.isCancellation(error) { loadError = AdminStore.message(error) } }
    }

    private var dashboard: some View {
        ScrollView {
            VStack(spacing: 20) {
                if let error = loadError {
                    Button { retry += 1 } label: {
                        Label(error, systemImage: "arrow.clockwise")
                    }
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12),
                                         count: typeSize.isAccessibilitySize ? 1 : 2), spacing: 12) {
                    ForEach(AdminKind.allCases) { kind in
                        card(kind)
                    }
                }
                VStack(spacing: 0) {
                    NavigationLink {
                        AdminAlbumList(env: env)
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "line.3.horizontal.decrease")
                                .foregroundStyle(.indigo)
                                .frame(width: 40, height: 40)
                                .background(.indigo.opacity(0.13), in: Circle())
                            Text("Browse Albums").font(.system(.headline, design: .rounded))
                            Spacer()
                            Image(systemName: "chevron.forward").font(.caption.bold()).foregroundStyle(.tertiary)
                        }
                        .padding(16)
                        .contentShape(Rectangle())
                    }
                    Divider().padding(.leading, 70)
                    NavigationLink {
                        AdminAlbumList(env: env, filter: AdminAlbumQuery(untagged: true))
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "tag.slash.fill")
                                .foregroundStyle(.orange)
                                .frame(width: 40, height: 40)
                                .background(.orange.opacity(0.13), in: Circle())
                            Text("Untagged Albums").font(.system(.headline, design: .rounded))
                            Spacer()
                            if let count = store.stats?.untaggedAlbums {
                                Text(count.formatted()).foregroundStyle(.secondary)
                            }
                            Image(systemName: "chevron.forward").font(.caption.bold()).foregroundStyle(.tertiary)
                        }
                        .padding(16)
                        .contentShape(Rectangle())
                    }
                }
                .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 22))
                .buttonStyle(.plain)
                Toggle(isOn: $instantDelete) {
                    HStack(spacing: 14) {
                        Image(systemName: "trash.fill")
                            .foregroundStyle(.red)
                            .frame(width: 40, height: 40)
                            .background(.red.opacity(0.13), in: Circle())
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Instant Delete").font(.system(.headline, design: .rounded))
                            Text("Delete albums and files without confirmation.")
                                .font(.footnote).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .tint(.red)
                .padding(16)
                .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 22))
                if let count = store.stats?.media ?? env.connection.state.health?.counts.media {
                    Label("\(count.formatted()) media items", systemImage: "photo.on.rectangle.angled")
                        .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                }
            }
            .padding(16)
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
        .background(Color(.systemGroupedBackground))
        .refreshable { await loadStats() }
    }

    private func card(_ kind: AdminKind) -> some View {
        let color = kind.color
        let stats = store.stats
        let count: Int? = switch kind {
        case .albums: stats?.albums ?? env.connection.state.health?.counts.albums
        case .authors: stats?.authors ?? store.artists.count
        case .works: stats?.works ?? store.works.count
        case .characters: stats?.characters ?? store.characters.count
        }
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: kind.symbol)
                    .foregroundStyle(.white).font(.body.bold())
                    .frame(width: 38, height: 38)
                    .background(color.gradient, in: .rect(cornerRadius: 12))
                Spacer()
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(count?.formatted() ?? "—")
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    .minimumScaleFactor(0.6).lineLimit(1)
                    .contentTransition(.numericText())
                Text(kind.title).font(.system(.headline, design: .rounded))
            }
        }
        .padding(17)
        .background(LinearGradient(colors: [color.opacity(0.08), color.opacity(0.24)],
                                   startPoint: .bottomLeading, endPoint: .topTrailing),
                    in: .rect(cornerRadius: 24))
    }
}

extension AdminKind {
    var color: Color {
        switch self {
        case .albums: .indigo
        case .authors: .orange
        case .works: .teal
        case .characters: .pink
        }
    }
}

struct AdminEntryRow: View {
    @Environment(AdminStore.self) private var store
    let kind: AdminKind
    let entry: AdminEntry

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if kind == .characters {
                    CharacterPortrait(id: entry.id, name: entry.name, url: nil, size: 46)
                } else if let url = store.api.absoluteURL(for: entry.thumbnail) {
                    ConstrainedFillImage(url: url, kind: kind == .authors ? .avatar : .thumb, pointSize: 46)
                } else {
                    Image(systemName: kind.symbol)
                        .foregroundStyle(kind.color)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(kind.color.opacity(0.12))
                }
            }
            .frame(width: 46, height: 46)
            .clipShape(.rect(cornerRadius: kind == .authors ? 23 : 12))
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.name).font(.system(.body, design: .rounded, weight: .semibold)).lineLimit(2)
                if let subtitle = entry.subtitle, !subtitle.isEmpty {
                    Text(subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if let count = entry.count {
                Label(count.formatted(), systemImage: kind == .albums ? "photo" : "rectangle.stack")
                    .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    .fixedSize()
            }
        }
        .contentShape(Rectangle())
    }
}

struct AdminPicker: View {
    @Environment(AdminStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let kind: AdminKind
    var excluded: Int?
    var selection: Int?
    var title: String?
    var select: (AdminEntry) -> Void
    @State private var search = ""

    var body: some View {
        let entries = store.entries(kind).filter { $0.id != excluded && $0.matches(search) }
        List(entries) { entry in
            Button {
                select(entry)
                dismiss()
            } label: {
                HStack {
                    AdminEntryRow(kind: kind, entry: entry)
                    if selection == entry.id { Image(systemName: "checkmark").foregroundStyle(.tint) }
                }
            }
            .buttonStyle(.plain)
        }
        .overlay { if entries.isEmpty { ContentUnavailableView.search(text: search) } }
        .searchable(text: $search)
        .navigationTitle(title ?? kind.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
