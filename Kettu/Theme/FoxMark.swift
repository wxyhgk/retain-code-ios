import KettuKit
import SwiftUI

/// RetainCode's mark without its tile, in the theme's two sets of colors; the logo beside the
/// greeting.
struct FoxMark: View {
  @ScaledMetric private var size: CGFloat

  init(size: CGFloat = 34, relativeTo style: Font.TextStyle = .largeTitle) {
    _size = ScaledMetric(wrappedValue: size, relativeTo: style)
  }

  var body: some View {
    ZStack {
      ForEach(Array(FoxPaths.parts.enumerated()), id: \.offset) { _, part in
        VectorShape(path: part.path, viewBox: FoxPaths.viewBox).fill(part.color)
      }
    }
    .frame(width: size, height: size)
    .accessibilityHidden(true)
  }
}

// From RetainCode's mark, a prompt's arrow in an open ring, without its tile.
private enum FoxPaths {
  static let viewBox = CGRect(x: 227, y: 232, width: 560, height: 560)

  static let parts: [(path: CGPath, color: Color)] = [
    (
      "M 719.64 315.62 A 273 273 0 1 0 719.64 708.38 A 37 37 0 0 0 668.24 655.15 A 199 199 0 1 1 668.24 368.85 A 37 37 0 0 0 719.64 315.62 Z",
      0x1A1A1A, 0xFFFFFF
    ),
    (
      "M 510.79 404.13 L 598.79 488.13 A 33 33 0 0 1 598.79 535.87 L 510.79 619.87 A 33 33 0 0 1 465.21 572.13 L 528.21 512 L 465.21 451.87 A 33 33 0 0 1 510.79 404.13 Z",
      0xFF6A2B, 0xFF6A2B
    ),
  ].map { (SVGPath.parse($0.0), Color(light: $0.1, dark: $0.2)) }
}
