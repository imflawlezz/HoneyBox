import SwiftUI

struct AdminProfileButton: View {
    @ObservedObject var env: AppEnvironment
    let kind: AdminKind
    let id: Int
    let onRemoved: () -> Void
    @State private var editing = false
    @State private var removed = false

    var body: some View {
        Button("Edit \(kind.singular)", systemImage: "pencil") { editing = true }
            .disabled(env.connection.state.isConfirmedOffline)
            .sheet(isPresented: $editing, onDismiss: { if removed { onRemoved() } }) {
                NavigationStack {
                    AdminLoad(resource: kind == .authors ? .artists : .tags) {
                        if kind == .authors, let artist = env.admin.artists.first(where: { $0.id == id }) {
                            AdminArtistEditor(artist: artist, removed: $removed)
                        } else if kind != .authors, let entry = env.admin.entries(kind).first(where: { $0.id == id }) {
                            AdminTagEditor(kind: kind, entry: entry, removed: $removed)
                        } else {
                            ContentUnavailableView("Item unavailable", systemImage: "questionmark.folder")
                                .onAppear { removed = true; env.admin.invalidate() }
                        }
                    }
                    .navigationTitle("Edit \(kind.singular)")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel", systemImage: "xmark") { editing = false }
                                .disabled(env.admin.saving)
                        }
                    }
                }
                .environment(env.admin)
            }
    }
}

private struct AdminArtistEditor: View {
    @Environment(AdminStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let artist: AdminArtist
    @Binding var removed: Bool
    @State private var name: String
    @State private var bio: String
    @State private var links: [AdminLink]
    @State private var action = AdminAction()
    @State private var confirmDelete = false
    @State private var verifyName = false
    @State private var typedName = ""

    init(artist: AdminArtist, removed: Binding<Bool>) {
        self.artist = artist
        _removed = removed
        _name = State(initialValue: artist.name)
        _bio = State(initialValue: artist.bio)
        _links = State(initialValue: artist.links)
    }

    private var modified: Bool {
        name.adminTrimmed != artist.name || bio != artist.bio || links != artist.links
    }

    private var linksValid: Bool {
        links == artist.links || links.allSatisfy {
            guard let url = URL(string: $0.url.adminTrimmed) else { return false }
            return ["http", "https"].contains(url.scheme?.lowercased()) && url.host != nil
        }
    }

    var body: some View {
        Form {
            Section("Profile") {
                TextField("Artist name", text: $name)
                TextField("Bio", text: $bio, axis: .vertical).lineLimit(3...10)
            }
            Section {
                ForEach($links, id: \.key) { $link in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 12) {
                            TextField("Platform", text: $link.platform)
                            TextField("Handle", text: $link.handle).multilineTextAlignment(.trailing)
                            Button("Remove link", systemImage: "minus.circle.fill", role: .destructive) {
                                links.removeAll { $0.key == link.key }
                            }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                        }
                        TextField("https://", text: $link.url, axis: .vertical)
                            .keyboardType(.URL).font(.callout)
                    }
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
                    .padding(.vertical, 4)
                }
                Button("Add Link", systemImage: "plus.circle.fill") {
                    links.append(AdminLink(platform: "", handle: "", url: ""))
                }
            } header: {
                Text("Links")
            } footer: {
                if !linksValid { Text("Use a full HTTP or HTTPS address for each link.") }
            }
            Section {
                Button("Delete Artist", systemImage: "trash", role: .destructive) { confirmDelete = true }
            }
        }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", systemImage: "checkmark", action: save)
                    .disabled(name.adminTrimmed.isEmpty || !linksValid || !modified)
            }
        }
        .confirmationDialog("Delete \(artist.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Continue", role: .destructive) { typedName = ""; verifyName = true }
        } message: {
            Text("This permanently removes the artist, \(artist.albumCount) albums, \(artist.mediaCount) media files and all profile links from the server.")
        }
        .alert("Delete Artist", isPresented: $verifyName) {
            TextField("Artist name", text: $typedName).autocorrectionDisabled().textInputAutocapitalization(.never)
            Button("Cancel", role: .cancel) {}
            Button("Delete Permanently", role: .destructive) {
                guard typedName == artist.name else { return }
                action.perform(store, .delete(.authors, artist.id)) { _ in removed = true; dismiss() }
            }
            .disabled(typedName != artist.name)
        } message: {
            Text("Type “\(artist.name)” to confirm. This cannot be undone.")
        }
        .adminOperation(action)
    }

    private func save() {
        let patch = AdminArtistPatch(
            name: name.adminTrimmed == artist.name ? nil : name.adminTrimmed,
            bio: bio == artist.bio ? nil : bio,
            links: links == artist.links ? nil : links.map { link in
                var clean = link
                clean.url = link.url.adminTrimmed
                return clean
            }
        )
        action.perform(store, .artist(artist.id, patch)) { _ in dismiss() }
    }
}

private struct AdminTagEditor: View {
    @Environment(AdminStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let kind: AdminKind
    let entry: AdminEntry
    @Binding var removed: Bool
    @State private var name: String
    @State private var aliases: String
    @State private var workId: Int?
    @State private var target: AdminEntry?
    @State private var confirmMerge = false
    @State private var confirmDelete = false
    @State private var action = AdminAction()

    init(kind: AdminKind, entry: AdminEntry, removed: Binding<Bool>) {
        self.kind = kind
        self.entry = entry
        _removed = removed
        _name = State(initialValue: entry.name)
        _aliases = State(initialValue: entry.altNames ?? "")
        _workId = State(initialValue: entry.workId)
    }

    private var modified: Bool {
        name.adminTrimmed != entry.name || aliases != (entry.altNames ?? "") || workId != entry.workId
    }

    var body: some View {
        Form {
            Section {
                AdminEntryRow(kind: kind, entry: entry)
                    .padding(16)
                    .background(kind.color.opacity(0.11), in: .rect(cornerRadius: 22))
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)

            Section {
                Label {
                    TextField("Name", text: $name).font(.headline)
                } icon: { Image(systemName: "pencil").foregroundStyle(kind.color) }
                Label {
                    TextField("Alternative names", text: $aliases, axis: .vertical)
                        .lineLimit(1...4)
                } icon: { Image(systemName: "textformat.abc").foregroundStyle(kind.color) }
                if kind == .characters {
                    NavigationLink {
                        AdminPicker(kind: .works, selection: workId) { workId = $0.id }
                    } label: {
                        LabeledContent {
                            Text(store.works.first { $0.id == workId }?.name ?? "Choose")
                        } label: {
                            Label("Work", systemImage: "books.vertical.fill")
                        }
                    }
                }
            }
            .autocorrectionDisabled()
            Section {
                NavigationLink {
                    AdminPicker(kind: kind, excluded: entry.id, selection: target?.id, title: "Merge Into") { target = $0 }
                } label: {
                    LabeledContent {
                        Text(target?.label ?? "Choose")
                    } label: {
                        Label("Merge Into", systemImage: "arrow.triangle.merge")
                    }
                }
                if let target {
                    Button("Merge into \(target.name)", systemImage: "arrow.triangle.merge", role: .destructive) {
                        confirmMerge = true
                    }
                }
            }
            .disabled(modified)
            Section {
                Button("Delete \(kind.singular)", systemImage: "trash", role: .destructive) { confirmDelete = true }
            }
        }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", systemImage: "checkmark") {
                    let patch = AdminTagPatch(name: name.adminTrimmed == entry.name ? nil : name.adminTrimmed,
                                              altNames: aliases == (entry.altNames ?? "") ? nil : aliases,
                                              workId: workId == entry.workId ? nil : workId)
                    action.perform(store, .tag(kind, entry.id, patch)) { _ in dismiss() }
                }
                .disabled(name.adminTrimmed.isEmpty || !modified)
            }
        }
        .alert("Merge \(kind.title)?", isPresented: $confirmMerge, presenting: target) { target in
            Button("Cancel", role: .cancel) {}
            Button("Merge", role: .destructive) {
                action.perform(store, .merge(kind, source: entry.id, target: target.id)) { _ in
                    removed = true
                    dismiss()
                }
            }
        } message: { target in
            Text("“\(entry.label)” will be removed and its albums assigned to “\(target.label)”. \(kind == .works ? "Characters with matching names will also merge. " : "")This cannot be undone.")
        }
        .alert("Delete “\(entry.label)”?", isPresented: $confirmDelete) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) {
                action.perform(store, .delete(kind, entry.id)) { _ in removed = true; dismiss() }
            }
        } message: {
            Text(kind == .works
                 ? "All \(entry.characterCount ?? 0) characters in this work will also be deleted. Albums and files will remain."
                 : "This removes the character from all albums. Albums and files will remain.")
        }
        .adminOperation(action)
    }
}

extension AdminEntry {
    var label: String { subtitle.map { "\(name) · \($0)" } ?? name }
}
