import Foundation

/// An editor a plugin gives files, as its manifest declares it: which files it opens, and whether it
/// edits their text or only shows them. Its page is the plugin's own HTML, kept on the host.
public struct FileEditorDecl: Hashable, Sendable, Codable, Identifiable {
  public enum Content: String, Hashable, Sendable, Codable {
    /// Edits the file's text.
    case text
    /// Only shows the file, whatever it holds.
    case bytes
  }

  public var id: String
  public var title: [String: String]
  /// Lower case and with the dot; the longest that fits the file's name counts.
  public var extensions: [String]
  /// Whole file names in lower case.
  public var filenames: [String]
  /// Opens its files by itself; any other waits to be picked under "Open with".
  public var isDefault: Bool
  public var content: Content
  /// Takes only files with one of these texts near their start, as a program's banner in a log.
  public var contains: [String]?

  private enum CodingKeys: String, CodingKey { case id, title, extensions, filenames, priority, content, contains }

  public init(
    id: String, title: [String: String] = [:], extensions: [String] = [], filenames: [String] = [],
    isDefault: Bool = false, content: Content = .text, contains: [String]? = nil
  ) {
    self.id = id
    self.title = title
    self.extensions = extensions
    self.filenames = filenames
    self.isDefault = isDefault
    self.content = content
    self.contains = contains
  }

  public init(from decoder: any Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = try c.decode(String.self, forKey: .id)
    title = try c.decodeIfPresent([String: String].self, forKey: .title) ?? [:]
    extensions = try c.decodeIfPresent([String].self, forKey: .extensions) ?? []
    filenames = try c.decodeIfPresent([String].self, forKey: .filenames) ?? []
    isDefault = try c.decodeIfPresent(String.self, forKey: .priority) == "default"
    content = try c.decode(Content.self, forKey: .content)
    contains = try c.decodeIfPresent([String].self, forKey: .contains)
  }

  public func encode(to encoder: any Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encode(id, forKey: .id)
    try c.encode(title, forKey: .title)
    try c.encode(extensions, forKey: .extensions)
    try c.encode(filenames, forKey: .filenames)
    try c.encode(isDefault ? "default" : "option", forKey: .priority)
    try c.encode(content, forKey: .content)
    try c.encodeIfPresent(contains, forKey: .contains)
  }

  public func shownTitle(locale: String) -> String { PluginText.pick(title, own: id, locale: locale) }

  /// How closely it fits a file: its whole name, else by the extension's length; 0 for none.
  func fit(_ path: String) -> Int {
    let name = FileEditors.name(path)
    if filenames.contains(name) { return 1_000 }
    // A name that is only the extension, as `.csv`, is a hidden file without one.
    return extensions.filter { name.count > $0.count && name.hasSuffix($0) }.map(\.count).max() ?? 0
  }

  /// One declaration of a list: one this app does not understand is left out, not the whole plugin.
  struct Lossy: Decodable {
    var value: FileEditorDecl?
    init(from decoder: any Decoder) throws { value = try? FileEditorDecl(from: decoder) }
  }
}

/// An editor of a plugin on the host.
public struct FileEditor: Hashable, Sendable, Identifiable {
  public var pluginId: String
  public var pluginTitle: String
  /// Changes when its page may have.
  public var revision: Double
  public var decl: FileEditorDecl

  /// What a choice names it by, as the desktop does.
  public var id: String { "plugin:\(pluginId)/\(decl.id)" }
}

/// Which plugin's editor a file opens with, and the document its page runs in, as the hosts' own
/// client has them in `file-editors.ts`.
public enum FileEditors {
  /// Bytes of a file handed to an editor that reads bytes.
  public static let maxBytes = 32 * 1024 * 1024
  /// Bytes of one read of it.
  public static let chunk = 4 * 1024 * 1024
  /// The bytes at a file's start an editor's texts are looked for in.
  public static let head = 16 * 1024
  /// The choice of the app's own viewer over every editor.
  public static let none = "kettu"

  static func name(_ path: String) -> String {
    String(path[(path.lastIndex { $0 == "/" || $0 == "\\" }.map(path.index(after:)) ?? path.startIndex)...])
      .lowercased()
  }

  /// The editors of the plugins that are on.
  public static func all(_ plugins: [InstalledKettuPlugin], locale: String) -> [FileEditor] {
    plugins.filter(\.enabled).flatMap { plugin in
      plugin.contents.editors.map {
        FileEditor(
          pluginId: plugin.id, pluginTitle: plugin.contents.shownTitle(locale: locale), revision: plugin.updatedAt,
          decl: $0)
      }
    }
  }

  /// Whether the file's start has to be read to tell which editors open it.
  public static func needsHead(_ editors: [FileEditor], path: String) -> Bool {
    editors.contains { $0.decl.contains != nil && $0.decl.fit(path) > 0 }
  }

  /// The editors that open a file, the closest fit first and otherwise in the order given.
  public static func matching(_ editors: [FileEditor], path: String, head: String?) -> [FileEditor] {
    let start = String((head ?? "").prefix(Self.head))
    var found: [(editor: FileEditor, fit: Int)] = []
    for editor in editors {
      let fit = editor.decl.fit(path)
      guard fit > 0 else { continue }
      if let texts = editor.decl.contains, !texts.contains(where: { start.contains($0) }) { continue }
      // Behind every one that fits as well, so equals keep their order.
      let at = found.firstIndex { $0.fit < fit } ?? found.endIndex
      found.insert((editor, fit), at: at)
    }
    return found.map(\.editor)
  }

  /// The one a file opens with: the user's pick for its type, else the first that opens its files by
  /// itself, or nil for the app's own viewer.
  public static func chosen(_ matching: [FileEditor], choice: String?) -> FileEditor? {
    if choice == none { return nil }
    return matching.first { $0.id == choice } ?? matching.first { $0.decl.isDefault }
  }

  /// What a choice of editor is kept by: the file's extension, or its name without one.
  public static func typeKey(_ path: String) -> String {
    let name = name(path)
    guard let dot = name.lastIndex(of: "."), dot > name.startIndex else { return name }
    return String(name[dot...])
  }

  // MARK: The page

  /// The name the page's messages come under.
  public static let bridge = "kettuEditor"

  /// Offline, as the desktop's: an editor made of ES modules loads them from its own inline text at
  /// `blob:` URLs, which reaches nothing its inline scripts could not.
  static let policy =
    "default-src 'none'; script-src 'unsafe-inline' blob:; style-src 'unsafe-inline'; "
    + "img-src data: blob:; font-src data:; connect-src 'none'; form-action 'none'; "
    + "base-uri 'none'; frame-src 'none'; object-src 'none'"

  /// What a page may say. It cannot save: the app's own button does.
  public enum Message: Equatable, Sendable {
    case ready
    case change(String)

    public init?(_ body: Any) {
      guard let message = body as? [String: Any], let type = message["type"] as? String else { return nil }
      switch (type, message["text"] as? String) {
      case ("ready", _): self = .ready
      case ("change", let text?): self = .change(text)
      default: return nil
      }
    }
  }

  /// `window.kettuEditor` as the desktop gives it, over the web view's message handler in place of a
  /// parent frame. The app calls `__kettuEditorHost`: a file's bytes come in base64 parts, since the
  /// page can load nothing.
  private static let script = """
    (function () {
      var opened = null, opens = [], themes = [], theme = 'light', parts = [];
      var port = window.webkit.messageHandlers.\(bridge);
      function post(type, text) { port.postMessage({ type: type, text: text }); }
      function call(listeners, value) {
        listeners.forEach(function (listener) {
          try { listener(value); } catch (error) { console.error(error); }
        });
      }
      function paint(mode, css) {
        theme = mode === 'dark' ? 'dark' : 'light';
        var root = document.documentElement;
        root.setAttribute('data-theme', theme);
        root.style.colorScheme = theme;
        document.getElementById('kettu-editor-theme').textContent = css;
      }
      Object.defineProperty(window, 'kettuEditor', { value: Object.freeze({
        onOpen: function (listener) {
          opens.push(listener);
          if (opened) listener(opened);
        },
        onTheme: function (listener) { themes.push(listener); },
        theme: function () { return theme; },
        change: function (text) { if (opened && !opened.readOnly) post('change', String(text)); },
        save: function () {}
      }) });
      Object.defineProperty(window, '__kettuEditorHost', { value: Object.freeze({
        theme: function (mode, css) { paint(mode, css); call(themes, theme); },
        part: function (data) {
          var text = atob(data), bytes = new Uint8Array(text.length);
          for (var i = 0; i < text.length; i++) bytes[i] = text.charCodeAt(i);
          parts.push(bytes);
        },
        open: function (file, text) {
          var content = { text: text };
          if (text === null) {
            var size = parts.reduce(function (sum, part) { return sum + part.length; }, 0);
            var bytes = new Uint8Array(size), at = 0;
            parts.forEach(function (part) { bytes.set(part, at); at += part.length; });
            content = { bytes: bytes.buffer };
          }
          parts = [];
          opened = Object.assign({}, file, content);
          call(opens, opened);
        },
        drop: function () { parts = []; }
      }) });
      theme = document.documentElement.getAttribute('data-theme') || THEME;
      document.documentElement.setAttribute('data-theme', theme);
      document.documentElement.style.colorScheme = theme;
      addEventListener('DOMContentLoaded', function () { post('ready'); });
    })();
    """

  /// The page an editor runs in: the plugin's HTML behind the offline policy and the bridge.
  /// `css` sets the theme's tokens.
  public static func document(html: String, css: String, dark: Bool) -> String {
    // A page that may not scale also stays put when one of its small fields takes the keyboard.
    let head =
      "<meta http-equiv=\"Content-Security-Policy\" content=\"\(policy)\">"
      + "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1,maximum-scale=1\">"
      + "<style id=\"kettu-editor-theme\">\(css)</style>"
      + "<style>html,body{margin:0;height:100%;background:var(--bg-surface);color:var(--text-primary);"
      + "font:13px/1.5 -apple-system,sans-serif;-webkit-text-size-adjust:100%}"
      + "*,*::before,*::after{box-sizing:border-box}</style>"
      + "<script>\(script.replacingOccurrences(of: "THEME", with: dark ? "'dark'" : "'light'"))</script>"
    // The policy stands before anything of the plugin's: what the page has of its own `html` and
    // `head` is merged into these by the parser.
    let start = SafeTextParsers.htmlDoctypeEndIndex(in: html)
    return "<!doctype html><html><head><meta charset=\"utf-8\">\(head)</head>\(html[start...])"
  }
}
