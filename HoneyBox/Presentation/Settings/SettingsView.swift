import SwiftUI

struct SettingsView: View {
    @ObservedObject var env: AppEnvironment
    @EnvironmentObject private var lock: AppLockManager

    @State private var diskUsage: Int64 = 0
    @State private var statusMessage: String?
    @State private var isClearing = false
    @State private var isProbing = false
    @State private var overrideEnabled = false
    @State private var overrideDraft = ""

    private var appVersion: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "—"
        return "\(short) (\(build))"
    }

    var body: some View {
        List {
            connectionSection
            storageSection
            securitySection
            aboutSection
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Settings")
        .task {
            overrideEnabled = env.urlStore.manualOverrideURL != nil
            overrideDraft = env.urlStore.manualOverrideURL ?? ""
            await refreshDiskUsage()
        }
        .onChange(of: env.urlStore.diskCacheLimitBytes) { _, newValue in
            Task {
                await env.mediaCache.setDiskLimitBytes(newValue)
                await refreshDiskUsage()
            }
        }
        .onChange(of: env.urlStore.manualOverrideURL) { _, newValue in
            overrideEnabled = newValue != nil
            overrideDraft = newValue ?? overrideDraft
        }
    }

    // MARK: - Connection

    private var connectionSection: some View {
        Section {
            HStack(spacing: 12) {
                settingsIcon("antenna.radiowaves.left.and.right", color: modeColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(env.connection.state.mode.displayName)
                        .font(.body.weight(.semibold))
                    if let base = env.connection.state.baseURL {
                        Text(base.absoluteString)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .textSelection(.enabled)
                    } else {
                        Text("Not connected")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if let health = env.connection.state.health {
                LabeledContent {
                    Text(health.version)
                        .foregroundStyle(.secondary)
                } label: {
                    Label("API", systemImage: "server.rack")
                }
            }

            if let err = env.connection.state.lastError {
                Label(err, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
            }

            NavigationLink {
                ServerSetupView(env: env, isFirstRun: false)
            } label: {
                Label("Server URLs", systemImage: "link")
            }

            Toggle(isOn: Binding(
                get: { overrideEnabled },
                set: { enabled in
                    overrideEnabled = enabled
                    if !enabled {
                        env.urlStore.setManualOverride(nil)
                        overrideDraft = ""
                        Task { _ = await env.connection.probeNow(reason: "override-off") }
                    }
                }
            )) {
                Label("Manual Override", systemImage: "hand.raised.fill")
            }

            if overrideEnabled {
                TextField("https://… or http://…", text: $overrideDraft)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .font(.body.monospaced())
                    .onSubmit { applyOverride() }
                Button("Apply Override") { applyOverride() }
            }

            Button {
                Task {
                    isProbing = true
                    if overrideEnabled { applyOverride() }
                    _ = await env.connection.probeNow(reason: "settings")
                    isProbing = false
                }
            } label: {
                if isProbing {
                    ProgressView()
                } else {
                    Label("Test Connection", systemImage: "bolt.horizontal.circle")
                }
            }
        } header: {
            Text("Connection")
        }
    }

    // MARK: - Storage

    private var storageSection: some View {
        Section {
            LabeledContent {
                Text(ByteCountFormatter.string(fromByteCount: diskUsage, countStyle: .file))
                    .foregroundStyle(.secondary)
            } label: {
                Label("Used", systemImage: "internaldrive.fill")
            }

            Picker(selection: Binding(
                get: { env.urlStore.diskCacheLimitBytes },
                set: { env.urlStore.setDiskCacheLimitBytes($0) }
            )) {
                ForEach(ServerURLStore.diskCacheLimitChoices, id: \.bytes) { choice in
                    Text(choice.label).tag(choice.bytes)
                }
            } label: {
                Label("Limit", systemImage: "gauge.with.dots.needle.33percent")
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
                    Label("Clear Cache", systemImage: "trash")
                }
            }

            if let statusMessage {
                Text(statusMessage)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Storage & Cache")
        }
    }

    // MARK: - Security

    private var securitySection: some View {
        Section {
            Toggle(isOn: $lock.appLockEnabled) {
                Label("Face ID / Passcode", systemImage: "lock.fill")
            }
        } header: {
            Text("Security")
        }
    }

    // MARK: - About

    private var aboutSection: some View {
        Section {
            LabeledContent {
                Text(appVersion)
                    .foregroundStyle(.secondary)
            } label: {
                Label("Version", systemImage: "info.circle.fill")
            }

            LabeledContent {
                Text(env.connection.state.health?.status ?? env.connection.state.mode.displayName)
                    .foregroundStyle(.secondary)
            } label: {
                Label("Status", systemImage: "checkmark.seal.fill")
            }

            if let health = env.connection.state.health {
                LabeledContent {
                    Text("\(health.counts.albums)")
                        .foregroundStyle(.secondary)
                } label: {
                    Label("Albums", systemImage: "rectangle.stack.fill")
                }
                LabeledContent {
                    Text("\(health.counts.media)")
                        .foregroundStyle(.secondary)
                } label: {
                    Label("Media", systemImage: "photo.fill")
                }
            }
        } header: {
            Text("About")
        }
    }

    private var modeColor: Color {
        switch env.connection.state.mode {
        case .lan: return .green
        case .tailscale: return .teal
        case .unknown: return .orange
        case .offline: return .red
        }
    }

    private func settingsIcon(_ systemImage: String, color: Color) -> some View {
        Image(systemName: systemImage)
            .font(.body.weight(.semibold))
            .foregroundStyle(.white)
            .frame(width: 30, height: 30)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    private func applyOverride() {
        let trimmed = overrideDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            env.urlStore.setManualOverride(nil)
            overrideEnabled = false
            return
        }
        env.urlStore.setManualOverride(trimmed)
        Task { _ = await env.connection.probeNow(reason: "override-apply") }
    }

    private func refreshDiskUsage() async {
        diskUsage = await env.mediaCache.diskUsageBytes()
    }
}
