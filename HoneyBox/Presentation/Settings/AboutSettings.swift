import SwiftUI

struct AboutSettings: View {
    @ObservedObject var connection: ServerConnectionManager
    @Environment(\.verticalSizeClass) private var verticalSize
    private static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    private static let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                appIcon
                    .frame(width: 100, height: 100)
                    .clipShape(.rect(cornerRadius: 23))
                    .shadow(color: .orange.opacity(0.25), radius: 22, y: 10)
                    .background { Honeycomb().frame(height: 252) }
                    .frame(maxWidth: .infinity)
                    .accessibilityHidden(true)

                Text("HoneyBox")
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    .padding(.top, 22)
                Text("Version \(Self.version) · Build \(Self.build)")
                    .font(.system(.subheadline, design: .rounded, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
                creatorLink
                    .padding(.top, 20)

                ServerCard(connection: connection)
                    .padding(.top, verticalSize == .compact ? 24 : 44)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 20)
            .padding(.top, verticalSize == .compact ? 22 : 64)
            .padding(.bottom, 28)
        }
        .background(Color(.systemGroupedBackground))
        .scrollBounceBehavior(.basedOnSize)
        .task { await connection.probeNow(reason: "about") }
    }

    private var creatorLink: some View {
        Link(destination: URL(string: "https://github.com/imflawlezz")!) {
            let heart = Text(Image(systemName: "heart.fill")).foregroundStyle(.red)
            let name = Text("imflawlezz").fontWeight(.semibold)
            let arrow = Text(Image(systemName: "arrow.up.right")).font(.caption2.bold()).foregroundStyle(.secondary)
            Text("Made with \(heart) by \(name) \(arrow)")
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(.primary)
                .padding(.horizontal, 2)
        }
        .buttonStyle(.glass)
        .controlSize(.large)
        .accessibilityLabel("Made with love by imflawlezz")
        .accessibilityHint("Opens imflawlezz on GitHub")
    }

    // Keep the box mark sharp at a larger size than the bundled home-screen icon.
    private var appIcon: some View {
        Image(systemName: "shippingbox")
            .font(.system(size: 58, weight: .medium))
            .foregroundStyle(LinearGradient(
                colors: [Color(red: 1, green: 0.8, blue: 0), .orange, Color(red: 1, green: 0.56, blue: 0.24)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            ))
            .shadow(color: .orange.opacity(0.26), radius: 3, y: 3)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(LinearGradient(colors: [.white, .white, .init(white: 0.92)],
                                       startPoint: .top, endPoint: .bottom))
            .overlay(RoundedRectangle(cornerRadius: 23).strokeBorder(.white.opacity(0.8), lineWidth: 2))
    }
}

private struct Honeycomb: View {
    var body: some View {
        Canvas { context, size in
            let radius = 23.0
            let pitch = radius * sqrt(3.0) + 3
            var hexagon = Path()
            for side in 0..<6 {
                let angle = Double(side) * .pi / 3
                let point = CGPoint(x: radius * sin(angle), y: radius * cos(angle))
                if side == 0 { hexagon.move(to: point) } else { hexagon.addLine(to: point) }
            }
            hexagon.closeSubpath()

            context.translateBy(x: size.width / 2, y: size.height / 2)
            for row in -3...3 {
                for column in -5...5 {
                    let x = (Double(column) + (row.isMultiple(of: 2) ? 0 : 0.5)) * pitch
                    let y = Double(row) * pitch * sqrt(3.0) / 2
                    let cell = hexagon.offsetBy(dx: x, dy: y)
                    let strength = abs(column * 7 + row * 3) % 5
                    context.fill(cell, with: .color(.orange.opacity(0.045 * Double(strength))))
                    context.stroke(cell, with: .color(.orange.opacity(0.24)), lineWidth: 1)
                }
            }
        }
        .background(.orange.opacity(0.12))
        .mask {
            RadialGradient(colors: [.white, .clear], center: .center, startRadius: 42, endRadius: 218)
                .frame(width: 450, height: 450)
                .scaleEffect(x: 1, y: 0.55)
        }
        .frame(width: 450)
        .allowsHitTesting(false)
    }
}

private struct ServerCard: View {
    @ObservedObject var connection: ServerConnectionManager
    @Environment(\.dynamicTypeSize) private var typeSize
    private var state: ServerConnectionState { connection.state }

    var body: some View {
        VStack(spacing: 18) {
            HStack(spacing: 12) {
                Image(systemName: "server.rack")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(.blue.gradient, in: .rect(cornerRadius: 13))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("HoneyBase")
                        .font(.system(.title3, design: .rounded, weight: .bold))
                    connectionStatus
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                Button {
                    Task { await connection.probeNow(reason: "about-retry") }
                } label: {
                    ZStack {
                        if connection.isProbing { ProgressView() }
                        else { Image(systemName: "arrow.clockwise").fontWeight(.semibold) }
                    }
                    .frame(width: 22, height: 22)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .controlSize(.large)
                .disabled(connection.isProbing)
                .accessibilityLabel(connection.isProbing ? "Checking connection" : "Check connection")
            }
            Divider()
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 14)) : AnyLayout(HStackLayout(spacing: 18))
            layout {
                detail("API Version", value: Text(state.health?.version ?? "—"))
                if !typeSize.isAccessibilitySize { Divider() }
                detail("Last Checked", value: state.lastProbeAt.map { Text($0, style: .time) } ?? Text("—"))
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.leading)
        .padding(20)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 26))
    }

    private var connectionStatus: some View {
        let health = state.health
        let online = health?.status.lowercased() == "ok"
        let color: Color = online ? .green : (health == nil ? .red : .orange)
        let checking = connection.isProbing && health == nil
        let status = online ? "Online" : (health?.status.capitalized ?? "Offline")
        let mode = state.mode == .lan || state.mode == .tailscale ? " · \(state.mode.displayName)" : ""
        return HStack(spacing: 7) {
            Circle().fill(checking ? Color.secondary : color).frame(width: 8, height: 8)
            Text(checking ? "Checking…" : status + mode)
                .font(.system(.subheadline, design: .rounded, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }

    private func detail(_ title: String, value: Text) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(.footnote, design: .rounded, weight: .medium))
                .foregroundStyle(.secondary)
            value.font(.system(.headline, design: .rounded)).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
