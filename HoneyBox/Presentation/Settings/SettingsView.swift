import SwiftUI

struct SettingsView: View {
    @ObservedObject var env: AppEnvironment
    @EnvironmentObject private var lock: AppLockManager

    @State private var diskUsage: Int64 = 0
    @State private var statusMessage: String?
    @State private var isClearing = false
    @State private var isProbing = false

    var body: some View {
        Form {
            connectionSection
            cacheSection
            securitySection
            aboutSection
        }
        .navigationTitle("Настройки")
        .task { await refreshDiskUsage() }
        .onChange(of: env.urlStore.diskCacheLimitBytes) { _, newValue in
            Task {
                await env.mediaCache.setDiskLimitBytes(newValue)
                await refreshDiskUsage()
            }
        }
    }

    private var connectionSection: some View {
        Section("Сервер") {
            LabeledContent("Режим", value: env.connection.state.mode.displayName)
            if let base = env.connection.state.baseURL {
                LabeledContent("Активный URL") {
                    Text(base.absoluteString)
                        .font(.footnote.monospaced())
                        .textSelection(.enabled)
                }
            }
            if let health = env.connection.state.health {
                LabeledContent("Версия", value: health.version)
                LabeledContent("Альбомы", value: "\(health.counts.albums)")
                LabeledContent("Медиа", value: "\(health.counts.media)")
            }
            if let err = env.connection.state.lastError {
                Text(err)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }

            NavigationLink("Изменить адреса…") {
                ServerSetupView(env: env, isFirstRun: false)
            }

            Button {
                Task {
                    isProbing = true
                    _ = await env.connection.probeNow(reason: "settings")
                    isProbing = false
                }
            } label: {
                if isProbing {
                    ProgressView()
                } else {
                    Text("Перепроверить соединение")
                }
            }
        }
    }

    private var cacheSection: some View {
        Section("Кэш") {
            LabeledContent("Занято", value: ByteCountFormatter.string(fromByteCount: diskUsage, countStyle: .file))

            Picker("Лимит диска", selection: Binding(
                get: { env.urlStore.diskCacheLimitBytes },
                set: { env.urlStore.setDiskCacheLimitBytes($0) }
            )) {
                ForEach(ServerURLStore.diskCacheLimitChoices, id: \.bytes) { choice in
                    Text(choice.label).tag(choice.bytes)
                }
            }

            Button(role: .destructive) {
                Task {
                    isClearing = true
                    await env.mediaCache.clearAll()
                    await refreshDiskUsage()
                    isClearing = false
                    statusMessage = "Кэш очищен."
                }
            } label: {
                if isClearing {
                    ProgressView()
                } else {
                    Text("Очистить кэш")
                }
            }

            if let statusMessage {
                Text(statusMessage)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var securitySection: some View {
        Section("Безопасность") {
            Toggle("Face ID / код-пароль", isOn: $lock.appLockEnabled)
        }
    }

    private var aboutSection: some View {
        Section("О приложении") {
            Text("HoneyBox — клиент просмотра для self-hosted HoneyBase. Импорт и метаданные управляются на сервере.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Text("Контракт API: docs/API.md и docs/openapi.json")
                .font(.footnote)
                .foregroundStyle(.tertiary)
        }
    }

    private func refreshDiskUsage() async {
        diskUsage = await env.mediaCache.diskUsageBytes()
    }
}
