import SwiftUI

struct ZipGalleryImportDestinationView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var env: HoneyBoxEnvironment
    let staged: StagedGalleryImport
    let onComplete: (String) -> Void

    @State private var selection: String = "__new__"
    @State private var newArtistName: String = ""
    @State private var isBusy = false
    @State private var message: String?
    @State private var showAlert = false
    @State private var copyDone = 0
    @State private var copyTotal = 1
    @State private var thumbDone = 0
    @State private var thumbTotal = 1
    @State private var activePhase: ImportProgressPhase = .copying
    @State private var importStatus = ""

    init(
        env: HoneyBoxEnvironment,
        staged: StagedGalleryImport,
        onComplete: @escaping (String) -> Void
    ) {
        self.env = env
        self.staged = staged
        self.onComplete = onComplete

        let suggested = staged.manifest.primarySuggestedAuthorName
            ?? (staged.manifest.needsAuthorSelection ? staged.manifest.packageBaseName : nil)
        if let suggested, !suggested.isEmpty {
            _newArtistName = State(initialValue: suggested)
            if let match = env.librarySnapshot.authors.first(where: {
                $0.name.caseInsensitiveCompare(suggested) == .orderedSame
            }) {
                _selection = State(initialValue: match.id)
            } else {
                _selection = State(initialValue: "__new__")
            }
        }
    }

    private var albumCount: Int {
        staged.manifest.authors.reduce(0) { $0 + $1.albums.count }
    }

    private var inferredAuthors: [String] {
        staged.manifest.authors.compactMap(\.suggestedName).filter { !$0.isEmpty }
    }

    private var needsManualAuthor: Bool {
        staged.manifest.needsAuthorSelection || inferredAuthors.isEmpty
    }

    var body: some View {
        Form {
            Section {
                LabeledContent("Images") {
                    Text("\(staged.manifest.totalImageCount)")
                        .foregroundStyle(.secondary)
                }
                LabeledContent("Albums") {
                    Text("\(albumCount)")
                        .foregroundStyle(.secondary)
                }
                if !inferredAuthors.isEmpty {
                    LabeledContent("Detected artists") {
                        Text(inferredAuthors.joined(separator: ", "))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.trailing)
                    }
                }
            } footer: {
                Text(previewFooter)
            }

            if needsManualAuthor {
                Section("Artist") {
                    Picker("Artist", selection: $selection) {
                        Text("New artist…").tag("__new__")
                        ForEach(env.librarySnapshot.authors) { a in
                            Text(a.name).tag(a.id)
                        }
                    }

                    if selection == "__new__" {
                        TextField("New artist name", text: $newArtistName)
                            .textInputAutocapitalization(.words)
                            .disableAutocorrection(true)
                    }
                }
            } else {
                Section("Artists") {
                    Text("Will match or create: \(inferredAuthors.joined(separator: ", "))")
                        .foregroundStyle(.secondary)
                }
            }

            if !staged.manifest.authors.isEmpty {
                Section("Albums preview") {
                    ForEach(previewAlbums.prefix(12), id: \.id) { row in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.title)
                                if let author = row.author {
                                    Text(author)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Text("\(row.count)")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                    if previewAlbums.count > 12 {
                        Text("+\(previewAlbums.count - 12) more…")
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if isBusy {
                Section {
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Copying to library")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            ProgressView(value: Double(copyDone), total: Double(max(copyTotal, 1))) {
                                Text("\(copyDone) / \(copyTotal)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.tertiary)
                            }
                            .tint(activePhase == .copying ? .accentColor : .secondary.opacity(0.35))
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Thumbnails")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            ProgressView(value: Double(thumbDone), total: Double(max(thumbTotal, 1))) {
                                Text("\(thumbDone) / \(thumbTotal)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.tertiary)
                            }
                            .tint(activePhase == .thumbnails ? .accentColor : .secondary.opacity(0.35))
                        }

                        if !importStatus.isEmpty {
                            Text(importStatus)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                    .listRowBackground(Color.clear)
                }
            }
        }
        .navigationTitle("Import from .zip")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await runImport() }
                } label: {
                    if isBusy {
                        ProgressView()
                    } else {
                        Image(systemName: "checkmark")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(isBusy || staged.manifest.totalImageCount == 0 || !canImport)
            }
        }
        .alert("Import", isPresented: $showAlert) {
            Button("OK", role: .cancel) { message = nil }
        } message: {
            Text(message ?? "")
        }
        .onDisappear {
            guard !isBusy else { return }
            ImportSecurityStaging.removeSessionDirectory(staged.sessionDirectory)
        }
    }

    private var previewFooter: String {
        "Folders become albums. Date folders (YYYY-MM-DD) get a release date. Re-importing skips images already in the library."
    }

    private struct PreviewAlbum: Identifiable {
        var id: String
        var title: String
        var author: String?
        var count: Int
    }

    private var previewAlbums: [PreviewAlbum] {
        var rows: [PreviewAlbum] = []
        for author in staged.manifest.authors {
            for album in author.albums {
                rows.append(
                    PreviewAlbum(
                        id: "\(author.suggestedName ?? "_")/\(album.importFolderKey)",
                        title: album.displayTitle,
                        author: author.suggestedName,
                        count: album.images.count
                    )
                )
            }
        }
        return rows
    }

    private var canImport: Bool {
        if needsManualAuthor {
            if selection == "__new__" {
                return !newArtistName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            return env.librarySnapshot.authors.contains(where: { $0.id == selection })
        }
        return !inferredAuthors.isEmpty
    }

    private func runImport() async {
        isBusy = true
        copyDone = 0
        copyTotal = max(1, staged.manifest.totalImageCount)
        thumbDone = 0
        thumbTotal = max(1, staged.manifest.totalImageCount)
        activePhase = .copying
        importStatus = "Starting…"
        defer { isBusy = false }

        do {
            let fallbackAuthorId: String?
            if needsManualAuthor {
                if selection == "__new__" {
                    let name = newArtistName.trimmingCharacters(in: .whitespacesAndNewlines)
                    fallbackAuthorId = try await env.createAuthor(displayName: name)
                } else {
                    fallbackAuthorId = selection
                }
            } else {
                fallbackAuthorId = nil
            }

            var authorIds: [String] = []
            authorIds.reserveCapacity(staged.manifest.authors.count)
            for plan in staged.manifest.authors {
                if let name = plan.suggestedName?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !name.isEmpty
                {
                    authorIds.append(try await env.resolveAuthor(named: name))
                } else if let fallbackAuthorId {
                    authorIds.append(fallbackAuthorId)
                } else {
                    throw ImportGalleryError.authorRequired
                }
            }

            let report = try await env.importHierarchical(
                staged: staged,
                authorIds: authorIds,
                onProgress: { phase, done, total, msg in
                    activePhase = phase
                    if phase == .copying {
                        copyDone = done
                        copyTotal = max(1, total)
                    } else {
                        thumbDone = done
                        thumbTotal = max(1, total)
                    }
                    importStatus = msg
                }
            )

            let summary = report.messages.prefix(3).joined(separator: "\n")
            let fallback = "Imported \(report.importedImages) image(s)"
                + (report.skippedDuplicates > 0 ? ", skipped \(report.skippedDuplicates) duplicate(s)" : "")
                + "."
            onComplete(summary.isEmpty ? fallback : summary)
            dismiss()
        } catch {
            message = error.localizedDescription
            showAlert = true
        }
    }
}
