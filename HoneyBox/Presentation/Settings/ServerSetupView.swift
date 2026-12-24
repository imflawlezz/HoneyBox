import SwiftUI

struct ServerSetupView: View {
    @ObservedObject var env: AppEnvironment
    var isFirstRun: Bool = false

    @State private var urlsText: String = ""
    @State private var overrideText: String = ""
    @State private var statusMessage: String?
    @State private var isTesting = false

    var body: some View {
        List {
            Section {
                Text(
                    isFirstRun
                    ? "Add HoneyBase URLs in priority order. LAN first, then Tailscale."
                    : "Probed top-down via GET /api/health."
                )
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .listRowBackground(Color.clear)
            }

            Section {
                TextEditor(text: $urlsText)
                    .font(.body.monospaced())
                    .frame(minHeight: 120)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                Text(ServerURLStore.placeholderHints.joined(separator: "\n"))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            } header: {
                Label("Server URLs", systemImage: "link")
            }

            Section {
                TextField("https://… or http://…", text: $overrideText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .font(.body.monospaced())
            } header: {
                Label("Manual Override", systemImage: "hand.raised.fill")
            }

            Section {
                Button {
                    save()
                } label: {
                    Label("Save", systemImage: "checkmark.circle.fill")
                }

                Button {
                    Task { await testConnection() }
                } label: {
                    if isTesting {
                        ProgressView()
                    } else {
                        Label("Test Connection", systemImage: "bolt.horizontal.circle")
                    }
                }
                .disabled(isTesting)
            }

            if let statusMessage {
                Section {
                    Text(statusMessage)
                        .font(.footnote)
                        .foregroundStyle(statusMessage.hasPrefix("OK") ? Color.secondary : Color.red)
                        .textSelection(.enabled)
                } header: {
                    Label("Status", systemImage: "waveform.path.ecg")
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(isFirstRun ? "HoneyBase Server" : "Server URLs")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            urlsText = env.urlStore.candidateURLs.joined(separator: "\n")
            overrideText = env.urlStore.manualOverrideURL ?? ""
        }
    }

    private func save() {
        let lines = urlsText
            .split(whereSeparator: \.isNewline)
            .map(String.init)
        env.urlStore.setCandidateURLs(lines)
        env.urlStore.setManualOverride(overrideText.isEmpty ? nil : overrideText)
        statusMessage = "Saved"
    }

    private func testConnection() async {
        save()
        isTesting = true
        defer { isTesting = false }
        let state = await env.connection.probeNow(reason: "settings-test")
        if let base = state.baseURL {
            let version = state.health?.version ?? "?"
            statusMessage = "OK · \(state.mode.displayName) · \(base.absoluteString) · v\(version)"
        } else {
            statusMessage = state.lastError ?? "Unreachable"
        }
    }
}
