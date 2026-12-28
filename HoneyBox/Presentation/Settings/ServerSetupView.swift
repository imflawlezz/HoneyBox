import SwiftUI

struct ServerSetupView: View {
    @ObservedObject var env: AppEnvironment
    let isFirstRun: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var draft: String
    @State private var editing: Bool
    @State private var editMode: EditMode = .inactive
    @FocusState private var focused: Bool

    init(env: AppEnvironment, isFirstRun: Bool = false) {
        self.env = env
        self.isFirstRun = isFirstRun
        let saved = env.urlStore.candidateURLs.joined(separator: "\n")
        _draft = State(initialValue: saved)
        _editing = State(initialValue: !ServerAddressList(saved).isValid)
    }

    var body: some View {
        let parsed = ServerAddressList(draft)
        List {
            if editing {
                Section {
                    TextEditor(text: $draft)
                        .frame(minHeight: 116, maxHeight: 200)
                        .font(.system(.callout, design: .monospaced))
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focused)
                        .accessibilityLabel("Server addresses")
                        .accessibilityHint("One address per line")
                        .overlay(alignment: .topLeading) {
                            if draft.isEmpty {
                                Text("One address per line")
                                    .font(.callout)
                                    .foregroundStyle(.tertiary)
                                    .padding(.top, 8)
                                    .padding(.leading, 5)
                                    .allowsHitTesting(false)
                                    .accessibilityHidden(true)
                            }
                        }
                        .onAppear { if !isFirstRun { focused = true } }
                } footer: {
                    if let line = parsed.firstInvalidLine {
                        Text("Check the address on line \(line).")
                            .foregroundStyle(.red)
                    }
                }
            }

            if !parsed.addresses.isEmpty {
                Section {
                    ForEach(Array(parsed.addresses.enumerated()), id: \.element) { index, address in
                        HStack(spacing: 12) {
                            Text("\(index + 1)")
                                .font(.system(.subheadline, design: .rounded, weight: .bold))
                                .foregroundStyle(.blue)
                                .frame(width: 30, height: 30)
                                .background(.blue.opacity(0.12), in: Circle())
                            Text(address)
                                .font(.callout.weight(.medium))
                                .lineLimit(2)
                                .truncationMode(.middle)
                        }
                        .padding(.vertical, 4)
                        .deleteDisabled(editing)
                        .moveDisabled(editing)
                    }
                    .onDelete { offsets in
                        var updated = parsed.addresses
                        updated.remove(atOffsets: offsets)
                        draft = updated.joined(separator: "\n")
                        if updated.count < 2 { editMode = .inactive }
                        if updated.isEmpty { editing = true }
                    }
                    .onMove { from, to in
                        var updated = parsed.addresses
                        updated.move(fromOffsets: from, toOffset: to)
                        draft = updated.joined(separator: "\n")
                    }
                } header: {
                    HStack {
                        Text("Connection Order")
                        Spacer()
                        if !editing && parsed.addresses.count > 1 {
                            Button(editMode.isEditing ? "Done" : "Reorder",
                                   systemImage: editMode.isEditing ? "checkmark" : "arrow.up.arrow.down") {
                                withAnimation {
                                    editMode = editMode.isEditing ? .inactive : .active
                                }
                            }
                            .buttonStyle(.borderless)
                            .font(.subheadline.weight(.semibold))
                        }
                    }
                }
            }

            if !editing && !editMode.isEditing {
                SettingsAction(title: "Edit Addresses", symbol: "square.and.pencil") {
                    editing = true
                }
            }
        }
        .listStyle(.insetGrouped)
        .environment(\.editMode, $editMode)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Servers")
        .toolbar {
            if editing {
                ToolbarItem(placement: .keyboard) {
                    HStack {
                        Spacer()
                        Button("Done") {
                            focused = false
                            if parsed.isValid {
                                draft = parsed.addresses.joined(separator: "\n")
                                editing = false
                            }
                        }
                    }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", systemImage: "checkmark") {
                    if parsed.addresses != env.urlStore.candidateURLs {
                        // The new library root starts its own connection probe.
                        env.urlStore.setCandidateURLs(parsed.addresses)
                    } else if !isFirstRun {
                        Task { await env.connection.probeNow(reason: "settings") }
                        dismiss()
                    }
                }
                .labelStyle(.iconOnly)
                .fontWeight(.semibold)
                .disabled(!parsed.isValid)
            }
        }
    }
}

/// Keep the first spelling of each endpoint and its position in the user's list.
private struct ServerAddressList {
    var addresses: [String] = []
    var firstInvalidLine: Int?
    var isValid: Bool { firstInvalidLine == nil && !addresses.isEmpty }

    init(_ text: String) {
        var seen = Set<URL>()
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        for (index, line) in lines.enumerated() {
            let address = line.trimmingCharacters(in: .whitespaces)
            guard !address.isEmpty else { continue }
            guard let url = ServerConnectionManager.normalizeBaseURL(address) else {
                if firstInvalidLine == nil { firstInvalidLine = index + 1 }
                continue
            }
            if seen.insert(url).inserted { addresses.append(address) }
        }
    }
}
