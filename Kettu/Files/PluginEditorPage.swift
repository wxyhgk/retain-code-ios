import KettuKit
import Observation
import SwiftUI
import WebKit

/// The editor each type of file opens with on this device, as the user picked it.
enum FileEditorChoice {
  private static let key = "fileEditors"

  static func of(_ path: String) -> String? {
    UserDefaults.standard.dictionary(forKey: key)?[FileEditors.typeKey(path)] as? String
  }

  static func set(_ id: String, for path: String) {
    var choices = UserDefaults.standard.dictionary(forKey: key) ?? [:]
    choices[FileEditors.typeKey(path)] = id
    UserDefaults.standard.set(choices, forKey: key)
  }
}

/// A file in an editor of a plugin on its computer: the plugin's page in an offline web view, which
/// gets the file and hands back text. What it hands back is only kept as an unsaved edit.
struct PluginEditorPage: View {
  let host: HostModel
  let projectPath: String
  let path: String
  let editor: FileEditor
  /// The file's text for an editor of text; nil for one that reads bytes.
  let text: String?
  let readOnly: Bool
  let onChange: (String) -> Void
  /// Shows the file in the app's own viewer instead.
  let leave: () -> Void
  @Environment(\.colorScheme) private var colorScheme
  @State private var page = EditorWebPage()

  var body: some View {
    ZStack {
      if let problem = page.problem {
        PanelEmpty(
          icon: .alert, title: Text("\(editor.decl.shownTitle(locale: WorkflowLocale.code)) couldn't open this file"),
          detail: Text(verbatim: problem)
        ) {
          Button("Open in Kettu's viewer", action: leave)
        }
        .frame(maxHeight: .infinity, alignment: .top)
      } else {
        if let webView = page.webView {
          EditorWebView(webView: webView).ignoresSafeArea(edges: .bottom).opacity(page.shown ? 1 : 0)
        }
        if !page.shown { ProgressView() }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Palette.card)
    .task(id: "\(editor.id) \(editor.revision)") {
      page.onChange = onChange
      await page.start(host: host, editor: editor, dark: colorScheme == .dark)
    }
    .task(id: Shown(ready: page.ready, text: text, readOnly: readOnly)) {
      guard page.ready else { return }
      let file: [String: Any] = [
        "name": FilePath.name(path), "path": path, "readOnly": readOnly || editor.decl.content == .bytes,
        "locale": WorkflowLocale.code,
      ]
      if editor.decl.content == .text {
        if let text { await page.open(file, text: text) }
      } else {
        await page.open(file, bytesOf: path, projectPath: projectPath, client: host.client)
      }
    }
    .onChange(of: colorScheme) { page.setTheme(dark: colorScheme == .dark) }
    .onDisappear { page.close() }
  }

  private struct Shown: Hashable {
    var ready: Bool
    var text: String?
    var readOnly: Bool
  }
}

private struct EditorWebView: UIViewRepresentable {
  let webView: WKWebView
  func makeUIView(context: Context) -> WKWebView { webView }
  func updateUIView(_ view: WKWebView, context: Context) {}
}

/// Keeps a drag that begins on its view from going back a page. Since iOS 26 a swipe anywhere on a
/// page goes back, which took the drag that turns a molecule or selects text in an editor. The
/// swipe from the screen's edge still goes back.
private final class OwnDrags: UIPanGestureRecognizer {
  init() {
    super.init(target: nil, action: nil)
    cancelsTouchesInView = false
    delaysTouchesEnded = false
  }

  override func shouldBeRequiredToFail(by other: UIGestureRecognizer) -> Bool {
    guard #available(iOS 26.0, *) else { return false }
    var responder: UIResponder? = view
    while let current = responder {
      if let pages = current as? UINavigationController, pages.interactiveContentPopGestureRecognizer === other {
        return true
      }
      responder = current.next
    }
    return false
  }

  // It only stands in the way of going back; the page gets every touch as before.
  override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
  override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
}

/// One editor's web view. It keeps no data, loads nothing from any network, opens no window and never
/// leaves its first page; the page reaches the app through one message handler, which takes `ready` and
/// `change` alone.
@Observable
private final class EditorWebPage: NSObject {
  private(set) var webView: WKWebView?
  /// The page listens and can be given the file.
  private(set) var ready = false
  /// It has the file.
  private(set) var shown = false
  private(set) var problem: String?
  @ObservationIgnored var onChange: (String) -> Void = { _ in }
  /// The text the page has, its own edits included.
  @ObservationIgnored private var pageText: String?
  @ObservationIgnored private var loaded = false

  /// How long a page may take to start.
  private static let startTime = Duration.seconds(10)

  func start(host: HostModel, editor: FileEditor, dark: Bool) async {
    close()
    problem = nil
    do {
      let html = try await host.client.fileEditorPage(editor)
      // A page never runs without the rules that keep it offline.
      guard let rules = await ArtifactWeb.ownRuleList() else {
        problem = String(localized: "The page couldn't be kept offline, so it wasn't opened.")
        return
      }
      guard !Task.isCancelled else { return }
      let view = makeView(rules)
      webView = view
      view.loadHTMLString(
        FileEditors.document(html: html, css: PageTheme.css(isDark: dark), dark: dark), baseURL: nil)
      try await Task.sleep(for: Self.startTime)
      if !ready { problem = String(localized: "It didn't start.") }
    } catch is CancellationError {
      // The file closed, or another editor took its place.
    } catch {
      problem = host.words(for: error) ?? error.localizedDescription
    }
  }

  func close() {
    webView?.configuration.userContentController.removeAllScriptMessageHandlers()
    webView?.stopLoading()
    webView = nil
    ready = false
    shown = false
    loaded = false
    pageText = nil
  }

  func open(_ file: [String: Any], text: String) async {
    // What the page itself wrote comes back once saved; giving it again would lose its place.
    guard text != pageText else { return }
    pageText = text
    await call("__kettuEditorHost.open(file, text)", ["file": file, "text": text])
    shown = true
  }

  func open(_ file: [String: Any], bytesOf path: String, projectPath: String, client: HostClient) async {
    do {
      await call("__kettuEditorHost.drop()")
      var at = 0
      while true {
        let (bytes, size) = try await client.readFileBytes(
          projectPath, path: path, offset: at, length: FileEditors.chunk)
        try Task.checkCancellation()
        guard size <= FileEditors.maxBytes else {
          problem = String(
            localized:
              "It is \(FilePreview.bytes(size)); editors open up to \(FilePreview.bytes(FileEditors.maxBytes)).")
          return
        }
        if !bytes.isEmpty { await call("__kettuEditorHost.part(data)", ["data": bytes.base64EncodedString()]) }
        at += bytes.count
        if bytes.isEmpty || at >= size { break }
      }
      await call("__kettuEditorHost.open(file, null)", ["file": file])
      shown = true
    } catch is CancellationError {
      // The file closed while it was read.
    } catch {
      problem = error.localizedDescription
    }
  }

  func setTheme(dark: Bool) {
    Task {
      await call(
        "__kettuEditorHost.theme(mode, css)", ["mode": dark ? "dark" : "light", "css": PageTheme.css(isDark: dark)])
    }
  }

  private func call(_ script: String, _ arguments: [String: Any] = [:]) async {
    _ = try? await webView?.callAsyncJavaScript(script, arguments: arguments, contentWorld: .page)
  }

  private func makeView(_ rules: WKContentRuleList) -> WKWebView {
    let configuration = WKWebViewConfiguration()
    configuration.websiteDataStore = .nonPersistent()
    configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
    configuration.preferences.isElementFullscreenEnabled = false
    configuration.mediaTypesRequiringUserActionForPlayback = .all
    configuration.allowsAirPlayForMediaPlayback = false
    configuration.dataDetectorTypes = []
    let controller = configuration.userContentController
    controller.add(rules)
    controller.add(WeakScriptMessageHandler(self), name: FileEditors.bridge)
    controller.addUserScript(
      WKUserScript(
        source: PageTheme.disablePeerConnectionsScript, injectionTime: .atDocumentStart, forMainFrameOnly: false))
    let view = WKWebView(frame: .zero, configuration: configuration)
    view.navigationDelegate = self
    view.uiDelegate = self
    view.isOpaque = false
    view.backgroundColor = .clear
    view.scrollView.backgroundColor = .clear
    view.allowsLinkPreview = false
    view.allowsBackForwardNavigationGestures = false
    view.isInspectable = false
    view.addGestureRecognizer(OwnDrags())
    return view
  }
}

extension EditorWebPage: WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
  func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
    guard message.frameInfo.isMainFrame, message.webView === webView, let said = FileEditors.Message(message.body)
    else { return }
    switch said {
    case .ready: ready = true
    case .change(let text):
      guard shown, text != pageText else { return }
      pageText = text
      onChange(text)
    }
  }

  func webView(
    _ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
    decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
  ) {
    let first =
      !loaded && action.targetFrame?.isMainFrame == true && action.request.url?.absoluteString == "about:blank"
    decisionHandler(first ? .allow : .cancel)
  }

  func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) { loaded = true }

  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    problem = String(localized: "It stopped. The file may be too large for this \(UIDevice.current.model).")
  }

  func webView(
    _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction,
    windowFeatures: WKWindowFeatures
  ) -> WKWebView? { nil }

  func webView(
    _ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
    initiatedByFrame frame: WKFrameInfo,
    type: WKMediaCaptureType, decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void
  ) {
    decisionHandler(.deny)
  }
}
