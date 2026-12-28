import SwiftUI

struct AdminAssignments: View {
    @Environment(AdminStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let album: AdminAlbum
    let queue: Bool
    let advance: () -> Void
    @State private var selected: [AdminEntry]
    @State private var additions: [AdminNewCharacter] = []
    @State private var suggestions: [AdminTag] = []
    @State private var action = AdminAction()
    @State private var confirmClear = false
    @State private var search = ""
    @State private var showAll = false
    @State private var creating = false
    @FocusState private var searching: Bool

    init(album: AdminAlbum, queue: Bool, advance: @escaping () -> Void) {
        self.album = album
        self.queue = queue
        self.advance = advance
        _selected = State(initialValue: album.characters.map(\.entry))
    }

    private var ids: Set<Int> { Set(selected.map(\.id)) }
    private var count: Int { selected.count + additions.count }
    private var animation: Animation? { reduceMotion ? nil : .smooth(duration: 0.22) }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(spacing: 0, pinnedViews: .sectionHeaders) {
                    albumHeader.padding(.top, 8)
                    if count > 0 { chips.padding(.top, 12) }
                    if creating {
                        AdminNewCharacterForm(name: search.adminTrimmed, cancel: { creating = false }, add: add)
                            .padding(.top, 16)
                            .id("create")
                    } else {
                        Section {
                            options
                        } header: {
                            searchBar.id("search")
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
                .frame(maxWidth: 700)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: creating) {
                if creating { reader.scrollTo("create", anchor: .top) }
            }
            .onChange(of: search) {
                if searching { reader.scrollTo("search", anchor: .top) }
            }
        }
        .background(Color(.systemGroupedBackground))
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(queue && count > 0 ? "Tag & Next" : "Save") {
                    if count == 0 { confirmClear = true } else { save() }
                }
                .buttonStyle(.glassProminent)
                .disabled(creating || (additions.isEmpty && ids == Set(album.characters.map(\.id))))
            }
        }
        .alert("Remove all tags from this album?", isPresented: $confirmClear) {
            Button("Remove Tags", role: .destructive, action: save)
            Button("Cancel", role: .cancel) {}
        }
        .adminOperation(action)
        .task {
            let path = "authors/\(album.authorId)/top-characters"
            suggestions = (try? await store.api.adminRead(path, query: [.init(name: "limit", value: "24")])) ?? []
        }
    }

    private var albumHeader: some View {
        let cover = store.api.absoluteURL(for: album.coverThumbUrl)
        return HStack(spacing: 12) {
            if let cover {
                ConstrainedFillImage(url: cover, kind: .thumb, pointSize: 64)
                    .frame(width: 64, height: 64)
                    .clipShape(.rect(cornerRadius: 14))
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(album.label).font(.system(.headline, design: .rounded)).lineLimit(2)
                Text(album.authorName).font(.subheadline).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
            }
            Spacer(minLength: 0)
            Label(count.formatted(), systemImage: "tag.fill")
                .font(.subheadline.bold()).monospacedDigit()
                .contentTransition(.numericText())
                .padding(.vertical, 7).padding(.horizontal, 11)
                .background(.white.opacity(0.17), in: Capsule())
                .accessibilityLabel("\(count) tags")
        }
        .foregroundStyle(.white)
        .padding(14)
        .background {
            LinearGradient(colors: [.indigo, .purple], startPoint: .topLeading, endPoint: .bottomTrailing)
                .overlay {
                    if let cover {
                        RemoteImageView(url: cover, maxPointSize: 160, showsPlaceholder: false)
                            .blur(radius: 26)
                    }
                }
                .overlay(.black.opacity(0.48))
        }
        .clipShape(.rect(cornerRadius: 23))
    }

    private var chips: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 152), spacing: 8)], spacing: 8) {
            ForEach(selected) { entry in
                chip(entry.name, work: entry.subtitle, isNew: false) {
                    selected.removeAll { $0.id == entry.id }
                }
            }
            ForEach(additions, id: \.self) { item in
                let workName = item.workName ?? store.works.first { $0.id == item.workId }?.name
                chip(item.characterName, work: workName, isNew: true) {
                    additions.removeAll { $0 == item }
                }
            }
        }
    }

    private func chip(_ name: String, work: String?, isNew: Bool, remove: @escaping () -> Void) -> some View {
        let tint = isNew ? Color.teal : Color.indigo
        return Button {
            withAnimation(animation) { remove() }
        } label: {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.system(.subheadline, design: .rounded, weight: .semibold))
                    if let work { Text(work).font(.caption).foregroundStyle(.secondary) }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "xmark.circle.fill").foregroundStyle(tint)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(minHeight: 48)
            .background(tint.opacity(0.13), in: .rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Remove \(name), \(work ?? "")")
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Character or work", text: $search)
                    .autocorrectionDisabled().focused($searching)
                    .submitLabel(.search)
                if !search.isEmpty {
                    Button("Clear", systemImage: "xmark.circle.fill") { search = "" }
                        .labelStyle(.iconOnly).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 46)
            .background(Color(.secondarySystemGroupedBackground), in: Capsule())
            Button("New Character", systemImage: "plus") {
                searching = false
                creating = true
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.circle)
            .controlSize(.large)
        }
        .padding(.vertical, 12)
        .background(Color(.systemGroupedBackground))
    }

    @ViewBuilder private var options: some View {
        let query = search.adminTrimmed
        let selection = ids
        let suggested = !showAll && !suggestions.isEmpty && query.isEmpty
        let entries = suggested ? suggestions.map(\.entry) :
            (query.isEmpty ? store.characters : store.characters.filter { $0.matches(query) })
        HStack {
            Text(query.isEmpty ? (suggested ? "Suggested" : "All Characters") : "Results")
                .font(.system(.headline, design: .rounded))
            Spacer()
            if query.isEmpty && !suggestions.isEmpty {
                Button(showAll ? "Suggested" : "Show All") { showAll.toggle() }
                    .font(.subheadline.weight(.semibold))
            }
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 6)
        if entries.isEmpty {
            Button {
                searching = false
                creating = true
            } label: {
                Label(query.isEmpty ? "New Character" : "Create “\(query)”", systemImage: "plus.circle.fill")
                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical)
            }
            .buttonStyle(.glass)
        }
        ForEach(entries) { entry in
            let chosen = selection.contains(entry.id)
            Button {
                withAnimation(animation) {
                    if chosen { selected.removeAll { $0.id == entry.id } }
                    else { selected.append(entry) }
                }
            } label: {
                HStack(spacing: 10) {
                    AdminEntryRow(kind: .characters, entry: entry)
                    Image(systemName: chosen ? "checkmark.circle.fill" : "plus.circle")
                        .font(.title2)
                        .foregroundStyle(chosen ? Color.accentColor : Color.secondary)
                        .contentTransition(.symbolEffect(.replace))
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 18))
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(chosen ? .isSelected : [])
            .padding(.vertical, 3)
        }
    }

    private func add(_ item: AdminNewCharacter) {
        if let match = store.characters.first(where: {
            $0.workId == item.workId && $0.name.localizedCaseInsensitiveCompare(item.characterName) == .orderedSame
        }) {
            if !ids.contains(match.id) { selected.append(match) }
        } else if !additions.contains(item) {
            additions.append(item)
        }
        search = ""
        creating = false
    }

    private func save() {
        action.perform(store, .assign(album.id, ids: ids.sorted(), new: additions)) { _ in
            if queue && count > 0 { advance() }
            dismiss()
        }
    }
}

private struct AdminNewCharacterForm: View {
    @Environment(AdminStore.self) private var store
    @State var name: String
    let cancel: () -> Void
    let add: (AdminNewCharacter) -> Void
    @State private var work: AdminEntry?
    @State private var create = false
    @State private var workName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("New Character").font(.system(.title3, design: .rounded, weight: .bold))
                Spacer()
                Button("Cancel", systemImage: "xmark.circle.fill", action: cancel)
                    .labelStyle(.iconOnly).font(.title2).foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                CharacterPortrait(id: work?.id ?? 5, name: name.isEmpty ? "?" : name, url: nil, size: 44)
                TextField("Character name", text: $name)
                    .font(.headline).autocorrectionDisabled()
            }
            Picker("Work", selection: $create) {
                Text("Existing Work").tag(false)
                Text("New Work").tag(true)
            }
            .pickerStyle(.segmented)
            if create {
                Label {
                    TextField("Work name", text: $workName).autocorrectionDisabled()
                } icon: { Image(systemName: "books.vertical.fill").foregroundStyle(.teal) }
                .frame(minHeight: 44)
            } else {
                NavigationLink {
                    AdminPicker(kind: .works, selection: work?.id) { work = $0 }
                } label: {
                    HStack {
                        Label(work?.name ?? "Choose Work", systemImage: "books.vertical.fill")
                            .foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "chevron.forward").font(.caption.bold()).foregroundStyle(.secondary)
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Button(action: submit) {
                Label("Add Tag", systemImage: "plus").font(.headline).frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .disabled(name.adminTrimmed.isEmpty || (create ? workName.adminTrimmed.isEmpty : work == nil))
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 22))
    }

    private func submit() {
        let existing = create ? store.works.first {
            $0.name.localizedCaseInsensitiveCompare(workName.adminTrimmed) == .orderedSame
        } : work
        add(AdminNewCharacter(characterName: name.adminTrimmed, workId: existing?.id,
                              workName: existing == nil ? workName.adminTrimmed : nil))
    }
}
