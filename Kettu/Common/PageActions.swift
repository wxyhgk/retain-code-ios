import SwiftUI

/// A page's `dismiss` and `openURL`, kept where reading them draws nothing again. SwiftUI gives a
/// page new ones whenever it pushes another, so on iOS 18 a page that reads one itself and also has
/// a `navigationDestination` draws itself and its destination in turns for ever, and the app hangs.
@MainActor
final class PageActions {
  fileprivate var dismissAction: DismissAction?
  fileprivate var openURLAction: OpenURLAction?

  func dismiss() { dismissAction?() }
  func openURL(_ url: URL) { openURLAction?(url) }
}

extension View {
  /// Keeps `actions` able to leave this page and to open links from it.
  func keepsActions(in actions: PageActions) -> some View {
    background { PageActionsKeeper(actions: actions).accessibilityHidden(true) }
  }
}

private struct PageActionsKeeper: View {
  let actions: PageActions
  @Environment(\.dismiss) private var dismiss
  @Environment(\.openURL) private var openURL

  var body: some View {
    let _ = keep()
    Color.clear
  }

  private func keep() {
    actions.dismissAction = dismiss
    actions.openURLAction = openURL
  }
}
