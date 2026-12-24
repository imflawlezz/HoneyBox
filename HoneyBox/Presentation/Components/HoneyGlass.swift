import SwiftUI

extension View {
    /// Native Liquid Glass on iOS 26+, ultra-thin material fallback otherwise.
    @ViewBuilder
    func honeyGlass(
        _ glass: HoneyGlassStyle = .regular,
        in shape: HoneyGlassShape = .capsule
    ) -> some View {
        if #available(iOS 26.0, *) {
            switch shape {
            case .capsule:
                self.glassEffect(glass.swiftUIGlass, in: .capsule)
            case .circle:
                self.glassEffect(glass.swiftUIGlass, in: .circle)
            case .rect(let radius):
                self.glassEffect(glass.swiftUIGlass, in: .rect(cornerRadius: radius))
            }
        } else {
            switch shape {
            case .capsule:
                self.background(.ultraThinMaterial, in: Capsule())
            case .circle:
                self.background(.ultraThinMaterial, in: Circle())
            case .rect(let radius):
                self.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            }
        }
    }
}

enum HoneyGlassStyle {
    case regular
    case clear
    case interactive

    @available(iOS 26.0, *)
    var swiftUIGlass: Glass {
        switch self {
        case .regular:
            return .regular
        case .clear:
            return .clear
        case .interactive:
            return .regular.interactive()
        }
    }
}

enum HoneyGlassShape {
    case capsule
    case circle
    case rect(CGFloat)
}
