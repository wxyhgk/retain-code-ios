import KettuKit
import SwiftUI

/// Home with the field a new session starts from at its foot, and what waits for you over that. The
/// same view fills an iPhone and stands as the list beside the page where there is room.
struct RootTabs: View {
  @Environment(AppModel.self) private var app

  var body: some View {
    StandingPage { HomeView() }.equatable()
      .tint(Palette.control)
      .measuresTabBar(.home)
      .safeAreaInset(edge: .bottom, spacing: 0) { foot }
      .toolbar(.hidden, for: .navigationBar)
      // The keyboard belongs to a page over this one.
      .ignoresSafeArea(.keyboard, edges: .bottom)
  }

  private var foot: some View {
    VStack(spacing: 0) {
      RequestBarSlot()
      // With no computer the page only asks for one.
      if !app.hosts.isEmpty { NewSessionField() }
    }
    .background {
      // The list fades out behind the two instead of showing cut between and under them.
      LinearGradient(
        stops: [
          .init(color: Palette.app.opacity(0), location: 0),
          .init(color: Palette.app.opacity(0.94), location: 0.42),
          .init(color: Palette.app, location: 0.7),
        ], startPoint: .top, endPoint: .bottom
      )
      .padding(.top, -16)
      .ignoresSafeArea(.container, edges: .bottom)
      .allowsHitTesting(false)
    }
  }
}

/// New session's composer as it stands at the foot of Home: a tap opens the page with the keyboard
/// up, and the plus opens it on what to attach. A message left unsent shows here until it goes.
private struct NewSessionField: View {
  @Environment(AppModel.self) private var app
  @State private var draft = ""

  var body: some View {
    let shape = Capsule()
    HStack(spacing: 0) {
      PopButton(items: { attachItems }) {
        PlusLabel().frame(width: 50, height: 52).contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .disabled(!app.hosts.contains { $0.state.isConnected })
      .accessibilityLabel("Add")
      Button {
        app.startNewSession(NewSessionTarget(typing: true))
      } label: {
        Group {
          if draft.isEmpty {
            Text("Describe a task…").foregroundStyle(Palette.ink3)
          } else {
            Text(verbatim: draft).foregroundStyle(Palette.ink)
          }
        }
        .font(Typography.scaled(16, relativeTo: .callout))
        .lineLimit(1)
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        .padding(.trailing, 20)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("New session")
      .accessibilityValue(draft)
    }
    .kettuGlass(in: shape, interactive: true, fallback: .tray)
    .frame(maxWidth: 560)
    .padding(.horizontal, 8)
    .padding(.bottom, 6)
    .frame(maxWidth: .infinity)
    // Read again whenever a page opens or closes over the list.
    .onChange(of: app.paths[.home]?.last, initial: true) {
      let saved = app.draftStore.newSessionDraft()?.draft.text ?? ""
      draft = saved.split(whereSeparator: \.isNewline).joined(separator: " ")
    }
  }

  private var attachItems: [PopItem] {
    [
      .row(String(localized: "Photos"), icon: .image) { start(.photos) },
      .row(String(localized: "Camera"), icon: .camera, disabled: !CameraPicker.isAvailable) { start(.camera) },
      .row(String(localized: "Files"), icon: .file) { start(.files) },
    ]
  }

  private func start(_ attach: NewSessionTarget.Attach) {
    app.startNewSession(NewSessionTarget(attach: attach))
  }
}

/// Home filling the window, in one `NavigationStack` around it so a pushed page covers the field at
/// its foot and going back slides it in again from the first frame.
struct TabsMain: View {
  @Environment(AppModel.self) private var app
  @State private var showingShortcuts = false

  var body: some View {
    NavigationStack(path: Binding(get: { app.paths[.home] ?? [] }, set: { app.paths[.home] = $0 })) {
      RootTabs()
        .navigationDestination(for: AppRoute.self) { RouteView(route: $0) }
    }
    .tint(Palette.control)
    .kettuKeyboardShortcuts(
      handlers: KeyboardShortcutHandlers(
        newSession: { app.startNewSession() },
        search: { app.open(.search) },
        openYou: { app.open(.settings) },
        toggleSidebar: {},
        goBack: { app.goBack() },
        toggleHelp: { showingShortcuts.toggle() },
        closeOrLeave: { app.goBack() },
        previousSession: {},
        nextSession: {},
        toggleTerminal: { NotificationCenter.default.post(name: .kettuToggleTerminal, object: nil) },
        newTerminal: { NotificationCenter.default.post(name: .kettuNewTerminal, object: nil) },
        answerRequest: { _ in }
      ),
      showingHelp: $showingShortcuts
    )
  }
}

/// What a button says besides its icon: something there waits for you, or something failed.
enum TabMark: Hashable {
  case waiting, failed

  var color: Color { self == .waiting ? Palette.attDot : Palette.dangerStrong }
  var words: LocalizedStringKey { self == .waiting ? "Something needs you" : "Something failed" }
}

extension AppModel {
  /// The dot on Library's button: a workflow task or a routine's run there waits for you.
  var libraryMark: TabMark? {
    let digest = requests.digest(in: self)
    return digest.tasks || digest.runs ? .waiting : nil
  }
}
