import SwiftUI

struct SettingsSection: View {
    @ObservedObject var env: AppEnvironment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showAdmin = false
    private let adminColor: Color = .red

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Settings")
                .font(.system(.title2, design: .rounded, weight: .bold))
                .accessibilityAddTraits(.isHeader)
                .padding(.leading, 3)

            group {
                row("Viewer", "rectangle.inset.filled", .indigo) {
                    ViewerSettings()
                }
                Divider().padding(.leading, 62)
                row("Feed", "play.square.stack.fill", .orange) {
                    FeedSettings()
                }
                Divider().padding(.leading, 62)
                row("Library", "square.grid.2x2.fill", .teal) {
                    LibrarySettings()
                }
            }

            group {
                row("Servers", "server.rack", .blue) {
                    ServerSetupView(env: env)
                }
                Divider().padding(.leading, 62)
                row("Media Cache", "internaldrive.fill", .purple) {
                    CacheSettings(env: env)
                }
                Divider().padding(.leading, 62)
                row("About", "info.circle.fill", .pink, titleMode: .inline) {
                    AboutSettings(connection: env.connection)
                }
            }

            group {
                rowLabel("Admin Mode", "lock.shield.fill", adminColor, isOn: $env.adminEnabled)
                if env.adminEnabled {
                    VStack(spacing: 0) {
                        Divider().padding(.leading, 62)
                        Button { showAdmin = true } label: {
                            rowLabel("Admin", "wrench.and.screwdriver.fill", adminColor)
                        }
                        .buttonStyle(.plain)
                    }
                    .transition(.opacity.combined(with: .offset(y: -6)))
                }
            }
            .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: env.adminEnabled)
        }
        .fullScreenCover(isPresented: $showAdmin) {
            if env.adminEnabled { AdminView(env: env) }
        }
        .onChange(of: env.adminEnabled) { if !env.adminEnabled { showAdmin = false } }
    }

    private func group<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0, content: content)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 22))
            .clipShape(.rect(cornerRadius: 22))
    }

    private func row<Destination: View>(
        _ title: String, _ symbol: String, _ color: Color,
        titleMode: NavigationBarItem.TitleDisplayMode = .large,
        @ViewBuilder destination: () -> Destination
    ) -> some View {
        NavigationLink {
            destination()
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(titleMode)
                .toolbar { ConnectionToolbar(connection: env.connection) }
        } label: {
            rowLabel(title, symbol, color)
        }
        .buttonStyle(.plain)
    }

    private func rowLabel(
        _ title: String, _ symbol: String, _ color: Color, isOn: Binding<Bool>? = nil
    ) -> some View {
        let label = HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(color.gradient, in: .rect(cornerRadius: 10))
                .accessibilityHidden(true)
            Text(title)
                .font(.system(.body, design: .rounded, weight: .medium))
                .multilineTextAlignment(.leading)
        }
        return Group {
            if let isOn {
                Toggle(isOn: isOn) { label }
                    .tint(color)
            } else {
                HStack(spacing: 12) {
                    label
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.forward").font(.caption.bold()).foregroundStyle(.tertiary)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}

private struct ViewerSettings: View {
    @AppStorage(AppPreferences.viewerLoop) private var loop = false
    @AppStorage(AppPreferences.nextEdge) private var nextEdge: NextEdge = .right
    @AppStorage(AppPreferences.fillScreen) private var fillScreen = false
    @AppStorage(AppPreferences.keepAwake) private var keepAwake = true
    @AppStorage(AppPreferences.viewerMuted) private var muted = false

    var body: some View {
        Form {
            Section("Tap to Advance") {
                ChoiceRow(values: NextEdge.allCases, selection: $nextEdge, color: .indigo) { edge, selected in
                    let tint: Color = selected ? .indigo : .secondary
                    VStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(tint.opacity(0.16))
                            .overlay {
                                if edge == .off {
                                    Image(systemName: "minus").foregroundStyle(tint)
                                } else {
                                    Image(systemName: edge == .left ? "chevron.left" : "chevron.right")
                                        .font(.caption2.bold())
                                        .foregroundStyle(.white)
                                        .frame(width: 15, height: 39)
                                        .background(tint.gradient, in: .rect(cornerRadius: 5))
                                        .frame(maxWidth: .infinity, alignment: edge == .left ? .leading : .trailing)
                                        .padding(3)
                                }
                            }
                            .frame(width: 36, height: 45)
                            .environment(\.layoutDirection, .leftToRight)
                            .accessibilityHidden(true)
                        Text(edge == .off ? "Off" : (edge == .left ? "Left" : "Right"))
                    }
                    .padding(.vertical, 12)
                }
            }

            Section {
                Toggle("Loop Album", systemImage: "repeat", isOn: $loop)
                Toggle("Fill Screen on Open", systemImage: "arrow.up.left.and.arrow.down.right", isOn: $fillScreen)
                Toggle("Keep Screen Awake", systemImage: "sun.max.fill", isOn: $keepAwake)
                Toggle("Start Videos Muted", systemImage: "speaker.slash.fill", isOn: $muted)
            }
        }
        .tint(.indigo)
    }
}

private struct FeedSettings: View {
    @AppStorage(AppPreferences.feedLoop) private var loop = false
    @AppStorage(AppPreferences.feedMuted) private var muted = true
    @AppStorage(AppPreferences.feedAhead) private var postsAhead = FeedPrefetcher.postsAhead

    var body: some View {
        Form {
            Section("Preload") {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .center, spacing: 5) {
                        ForEach(0..<8, id: \.self) { position in
                            RoundedRectangle(cornerRadius: 7)
                                .fill(position < postsAhead ? Color.orange.gradient : Color.secondary.opacity(0.12).gradient)
                                .frame(maxWidth: 42, minHeight: 50)
                                .overlay {
                                    if position == 0 { Image(systemName: "play.fill").foregroundStyle(.white) }
                                }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .animation(.snappy(duration: 0.2), value: postsAhead)
                    .accessibilityHidden(true)
                    Picker("Preload", selection: $postsAhead) {
                        Text("1 post").tag(1)
                        ForEach([3, 5, 8], id: \.self) { Text("\($0) posts").tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                .padding(.vertical, 6)
            }

            Section {
                Toggle("Loop Album", systemImage: "repeat", isOn: $loop)
                Toggle("Start Videos Muted", systemImage: "speaker.slash.fill", isOn: $muted)
            }
        }
        .tint(.orange)
    }
}

private struct LibrarySettings: View {
    @AppStorage(AppPreferences.artistSort) private var artistSort: AuthorSortOption = .name
    @AppStorage(AppPreferences.albumSort) private var albumSort: AlbumSortOption = .newest
    @AppStorage(AppPreferences.listMode) private var listMode = false

    var body: some View {
        Form {
            Section("Collection Layout") {
                ChoiceRow(values: [false, true], selection: $listMode, color: .teal) { list, selected in
                    HStack(spacing: 8) {
                        Image(systemName: list ? "list.bullet" : "square.grid.2x2.fill")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(selected ? Color.teal : .secondary)
                            .accessibilityHidden(true)
                        Text(list ? "List" : "Grid")
                    }
                }
            }
            Section("Sort By") {
                sortPicker("Artists", symbol: "person.2.fill", selection: $artistSort)
                sortPicker("Albums", symbol: "rectangle.stack.fill", selection: $albumSort)
            }
        }
    }

    private func sortPicker<Choice: LibraryChoice>(
        _ title: String, symbol: String, selection: Binding<Choice>
    ) -> some View {
        Picker(selection: selection) {
            ForEach(Array(Choice.allCases)) { option in
                Text(option.title).tag(option)
            }
        } label: {
            Label { Text(title) } icon: { Image(systemName: symbol).foregroundStyle(.teal) }
        }
        .pickerStyle(.menu)
        .tint(.secondary)
    }
}

private struct ChoiceRow<Value: Hashable, Content: View>: View {
    let values: [Value]
    @Binding var selection: Value
    let color: Color
    @ViewBuilder var label: (Value, Bool) -> Content
    @Namespace private var highlight
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
        layout {
            ForEach(values, id: \.self) { value in
                let selected = selection == value
                Button {
                    selection = value
                } label: {
                    label(value, selected)
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .foregroundStyle(selected ? Color.primary : .secondary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background {
                            if selected {
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .fill(color.opacity(0.2))
                                    .matchedGeometryEffect(id: "selection", in: highlight)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.24), value: selection)
        .listRowInsets(EdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 6))
    }
}

struct SettingsAction: View {
    let title: String
    let symbol: String
    var role: ButtonRole? = nil
    var busy = false
    let action: () -> Void

    var body: some View {
        let color: Color = role == .destructive ? .red : .blue
        Button(role: role, action: action) {
            HStack(spacing: 8) {
                if busy { ProgressView() }
                else { Image(systemName: symbol).accessibilityHidden(true) }
                Text(title)
            }
            .font(.system(.body, design: .rounded, weight: .semibold))
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, minHeight: 24)
        }
        .buttonStyle(.glass)
        .controlSize(.large)
        .tint(color.opacity(0.14))
        .disabled(busy)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 5, leading: 4, bottom: 5, trailing: 4))
    }
}

private struct CacheSettings: View {
    @ObservedObject var env: AppEnvironment
    @State private var usage: Int64?
    @State private var isClearing = false
    @State private var confirmClear = false
    private var limit: Int64 { env.urlStore.diskCacheLimitBytes }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 18) {
                    ZStack {
                        Circle().stroke(.purple.opacity(0.12), lineWidth: 7)
                        Circle()
                            .trim(from: 0, to: min(1, CGFloat(usage ?? 0) / CGFloat(max(1, limit))))
                            .stroke(.purple.gradient, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(.easeInOut, value: usage)
                        Image(systemName: "internaldrive.fill").font(.title2).foregroundStyle(.purple)
                    }
                    .frame(width: 62, height: 62)
                    .accessibilityHidden(true)
                    let size = usage.map { $0 == 0 ? "0 KB" : ByteCountFormatter.string(fromByteCount: $0, countStyle: .memory) } ?? "—"
                    Text(size)
                        .font(.system(.title, design: .rounded, weight: .bold))
                        .contentTransition(.numericText())
                        .accessibilityLabel("Cache used")
                        .accessibilityValue(size)
                }
                .padding(.vertical, 12)
                Picker("Cache Limit", selection: Binding(
                    get: { limit }, set: { env.urlStore.setDiskCacheLimitBytes($0) }
                )) {
                    ForEach(ServerURLStore.diskCacheLimitChoices, id: \.bytes) { choice in
                        Text(choice.label).tag(choice.bytes)
                    }
                }
                .pickerStyle(.menu)
                .tint(.primary)
            }

            SettingsAction(title: "Clear Cache", symbol: "trash", role: .destructive, busy: isClearing) {
                confirmClear = true
            }
            .confirmationDialog("Clear cached media?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Clear Cache", role: .destructive) {
                    Task {
                        isClearing = true
                        await env.mediaCache.clearAll()
                        usage = await env.mediaCache.diskUsageBytes()
                        isClearing = false
                    }
                }
            } message: { Text("Originals stay on your server.") }
        }
        .task { usage = await env.mediaCache.diskUsageBytes() }
        .onChange(of: limit) { _, bytes in
            Task {
                await env.mediaCache.setDiskLimitBytes(bytes)
                usage = await env.mediaCache.diskUsageBytes()
            }
        }
    }
}
