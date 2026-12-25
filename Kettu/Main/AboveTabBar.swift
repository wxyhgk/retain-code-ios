import KettuKit
import SwiftUI

/// Where the bars at the bottom of Home begin, New session's field and the request bar over it, so
/// what floats over them moves with them.
@Observable
final class BottomBars {
  /// The bottom of the window's safe area, in the window.
  fileprivate var floor: CGFloat = 0
  /// Where a root's own content ends, over New session's field and the request bar.
  fileprivate var tops: [AppSection: CGFloat] = [:]
  /// The bars last went down, slower than they come back.
  fileprivate var folding = false

  /// How far the bars reach up from the bottom of the safe area on a root.
  fileprivate func height(_ section: AppSection) -> CGFloat {
    GeometrySafety.nonNegativeFinite(floor - (tops[section] ?? floor))
  }

  /// Takes a measured edge, ignoring the fractions a redraw jitters by.
  fileprivate func setTop(_ y: CGFloat, of section: AppSection) {
    let old = tops[section] ?? 0
    guard abs(old - y) > 0.5 else { return }
    folding = y > old
    tops[section] = y
  }

  fileprivate func setFloor(_ y: CGFloat) {
    if abs(floor - y) > 0.5 { floor = y }
  }
}

private struct AboveTabBar: ViewModifier {
  let otherwise: CGFloat
  @Environment(AppModel.self) private var app
  @Environment(BottomBars.self) private var bars: BottomBars?

  func body(content: Content) -> some View {
    let overBars = (bars?.height(app.section) ?? 0) + 12
    // Beside a page it stands over both the list's bars and the page.
    let room = !app.tabRootShows ? otherwise : app.nothingOpen ? overBars : max(overBars, otherwise)
    let spring: Animation =
      bars?.folding == true
      ? .spring(response: 0.42, dampingFraction: 0.76) : .spring(response: 0.3, dampingFraction: 0.74)
    content
      .padding(.bottom, room)
      .animation(spring, value: room)
  }
}

private struct TabRootBottom: ViewModifier {
  let section: AppSection
  @Environment(BottomBars.self) private var bars: BottomBars?

  func body(content: Content) -> some View {
    content.onGeometryChange(for: CGFloat.self) {
      $0.frame(in: .global).maxY
    } action: {
      bars?.setTop($0, of: section)
    }
  }
}

extension View {
  /// Keeps this, at the bottom of the window, right above New session's field and the request bar
  /// while Home shows, and at least `otherwise` above the bottom edge while a page is open.
  func aboveTabBar(otherwise: CGFloat) -> some View {
    modifier(AboveTabBar(otherwise: otherwise))
  }

  /// Measures where the bars at the bottom of this root begin.
  func measuresTabBar(_ section: AppSection) -> some View {
    modifier(TabRootBottom(section: section))
  }

  /// Measures the bottom of the window, which what floats over the bars stands on.
  func measuresWindowBottom(_ bars: BottomBars) -> some View {
    onGeometryChange(for: CGFloat.self) {
      $0.frame(in: .global).maxY
    } action: {
      bars.setFloor($0)
    }
  }
}
