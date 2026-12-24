import SwiftUI

struct ServerSetupView: View {
    @ObservedObject var env: AppEnvironment
    var isFirstRun: Bool = false

    @State private var urlsText: String = ""
    @State private var overrideText: String = ""
    @State private var statusMessage: String?
    @State private var isTesting = false

    var body: some View {
        Form {
            Section {
                Text(
                    isFirstRun
                    ? "Добавьте адреса HoneyBase в порядке приоритета. Приложение сначала проверит LAN, затем Tailscale."
                    : "Кандидаты проверяются сверху вниз через GET /api/health."
                )
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }

            Section("Адреса сервера (по одному на строку)") {
                TextEditor(text: $urlsText)
                    .font(.body.monospaced())
                    .frame(minHeight: 120)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                Text("Подсказки: \(ServerURLStore.placeholderHints.joined(separator: ", "))")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            Section("Ручной override (опционально)") {
                TextField("http://…", text: $overrideText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
            }

            Section {
                Button {
                    save()
                } label: {
                    Text("Сохранить")
                }
                Button {
                    Task { await testConnection() }
                } label: {
                    if isTesting {
                        ProgressView()
                    } else {
                        Text("Проверить соединение")
                    }
                }
                .disabled(isTesting)
            }

            if let statusMessage {
                Section("Статус") {
                    Text(statusMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(isFirstRun ? "Сервер HoneyBase" : "Адреса сервера")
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
        statusMessage = "Сохранено. Запустите проверку соединения."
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
            statusMessage = state.lastError ?? "Не удалось подключиться."
        }
    }
}
