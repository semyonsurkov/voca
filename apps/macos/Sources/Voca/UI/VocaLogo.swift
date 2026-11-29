import SwiftUI

/// Compact app mark used everywhere in the macOS UI.
struct VocaLogo: View {
    let size: CGFloat

    var body: some View {
        Image("VocaIcon")
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: size, height: size)
            .compositingGroup()
            .shadow(color: VocaTheme.accent.opacity(size > 30 ? 0.22 : 0), radius: size * 0.12, y: size * 0.05)
            .accessibilityHidden(true)
    }
}

#Preview {
    HStack(spacing: 16) {
        VocaLogo(size: 18)
        VocaLogo(size: 32)
        VocaLogo(size: 64)
    }
    .padding()
}
