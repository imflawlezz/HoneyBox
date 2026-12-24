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
        }
        .navigationTitle("Settings")
        .task { await refreshDiskUsage() }
        .onChange(of: env.urlStore.diskCacheLimitBytes) { _, newValue in
            Task {
                await env.mediaCache.setDiskLimitBytes(newValue)
                await refreshDiskUsage()
            }
        }
    }

    private var connectionSection: some View {
        Section("Server") {
            LabeledContent("Mode", value: env.connection.state.mode.displayName)
            if let base = env.connection.state.baseURL {
                LabeledContent("URL") {
                    Text(base.absoluteString)
                        .font(.footnote.monospaced())
                        .textSelection(.enabled)
                }
            }
            if let health = env.connection.state.health {
                LabeledContent("Version", value: health.version)
                LabeledContent("Albums", value: "\(health.counts.albums)")
                LabeledContent("Media", value: "\(health.counts.media)")
            }
            if let err = env.connection.state.lastError {
                Text(err)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
            }

            NavigationLink("Edit URLs") {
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
                    Text("Test Connection")
                }
            }
        }
    }

    private var cacheSection: some View {
        Section("Cache") {
            LabeledContent("Used", value: ByteCountFormatter.string(fromByteCount: diskUsage, countStyle: .file))

            Picker("Limit", selection: Binding(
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
                    statusMessage = "Cache cleared"
                }
            } label: {
                if isClearing {
                    ProgressView()
                } else {
                    Text("Clear Cache")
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
        Section("Security") {
            Toggle("Face ID / Passcode", isOn: $lock.appLockEnabled)
        }
    }

    private func refreshDiskUsage() async {
        diskUsage = await env.mediaCache.diskUsageBytes()
    }
}
