import SwiftUI

/// Voca logo: coral gradient circle + 3 concentric signal arcs + center dot.
/// Matches the SVG at apps/desktop/src-tauri/icons/voca-icon.svg.
struct VocaLogo: View {
    let size: CGFloat

    private var s: CGFloat { size / 100 }

    var body: some View {
        ZStack {
            // Gradient background circle
            Circle()
                .fill(LinearGradient(
                    colors: [VocaTheme.accent, VocaTheme.accentWarm],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ))

            // Outer arc — 3/4 circle radius 25 (SVG units), lineCap round
            Path { p in
                p.addArc(
                    center: CGPoint(x: 50 * s, y: 50 * s),
                    radius: 25 * s,
                    startAngle: .degrees(180),
                    endAngle: .degrees(90),
                    clockwise: false
                )
            }
            .stroke(Color.white,
                    style: StrokeStyle(lineWidth: 8 * s, lineCap: .round))

            // Inner arc — half circle radius 15
            Path { p in
                p.addArc(
                    center: CGPoint(x: 50 * s, y: 50 * s),
                    radius: 15 * s,
                    startAngle: .degrees(180),
                    endAngle: .degrees(0),
                    clockwise: false
                )
            }
            .stroke(Color.white,
                    style: StrokeStyle(lineWidth: 6 * s, lineCap: .round))

            // Center dot
            Circle()
                .fill(Color.white)
                .frame(width: 10 * s, height: 10 * s)
        }
        .frame(width: size, height: size)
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
