import SwiftUI

struct SettingsView: View {
    @ObservedObject var env: AppEnvironment
    @State private var diskUsage: Int64?
    @State private var isClearing = false
    @State private var confirmClear = false

    private var limit: Int64 { env.urlStore.diskCacheLimitBytes }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                NavigationLink {
                    ServerSetupView(env: env)
                } label: {
                    PreferenceLabel(title: "Servers", icon: "server.rack", color: .teal)
                }
                .buttonStyle(.plain)

                cacheCard

                if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                    Text("HoneyBox \(version)").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding(16)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.large)
        .toolbar { ConnectionToolbar(connection: env.connection) }
        .task { diskUsage = await env.mediaCache.diskUsageBytes() }
    }

    private var cacheCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("Media Cache", systemImage: "internaldrive.fill")
                    .font(.system(.headline, design: .rounded))
                Spacer()
                Button {
                    confirmClear = true
                } label: {
                    if isClearing {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "trash").foregroundStyle(.red)
                    }
                }
                .buttonStyle(.glass)
                .accessibilityLabel("Clear cache")
                .disabled(isClearing)
                .confirmationDialog("Clear cached media?", isPresented: $confirmClear, titleVisibility: .visible) {
                    Button("Clear Cache", role: .destructive) {
                        Task {
                            isClearing = true
                            await env.mediaCache.clearAll()
                            diskUsage = await env.mediaCache.diskUsageBytes()
                            isClearing = false
                        }
                    }
                } message: {
                    Text("Originals stay on your server.")
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                Text(diskUsage.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .memory) } ?? "—")
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    .contentTransition(.numericText())
                ProgressView(value: Double(min(diskUsage ?? 0, limit)), total: Double(limit))
                    .tint(.indigo)
                    .animation(.easeInOut, value: diskUsage)
            }

            Divider()
            LabeledContent("Cache Limit") {
                Picker("Cache Limit", selection: Binding(
                    get: { limit },
                    set: { bytes in
                        env.urlStore.setDiskCacheLimitBytes(bytes)
                        Task {
                            await env.mediaCache.setDiskLimitBytes(bytes)
                            diskUsage = await env.mediaCache.diskUsageBytes()
                        }
                    }
                )) {
                    ForEach(ServerURLStore.diskCacheLimitChoices, id: \.bytes) { choice in
                        Text(choice.label).tag(choice.bytes)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .tint(.primary)
            }
        }
        .padding(20)
        .background {
            RoundedRectangle(cornerRadius: 22)
                .fill(Color(.secondarySystemGroupedBackground))
                .overlay {
                    LinearGradient(colors: [.indigo.opacity(0.13), .clear], startPoint: .topLeading, endPoint: .bottomTrailing)
                        .clipShape(.rect(cornerRadius: 22))
                }
        }
    }
}

struct PreferenceLabel: View {
    let title: String
    let icon: String
    let color: Color

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 38, height: 38)
                .background(color.gradient, in: .rect(cornerRadius: 12))
            Text(title)
                .font(.system(.headline, design: .rounded, weight: .semibold))
            Spacer(minLength: 0)
            Image(systemName: "chevron.forward").font(.caption.bold()).foregroundStyle(.tertiary)
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 22))
        .contentShape(Rectangle())
    }
}
