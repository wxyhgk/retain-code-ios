import KettuKit
import SwiftUI

extension AppModel {
  /// Shows one computer's lists in every tab, or every computer's with nil, which is remembered as
  /// a choice of its own. A computer that needs a Kettu update also opens its page, where the
  /// update is.
  func pickComputer(_ id: String?) {
    if hostFilter != id { withAnimation(.snappy) { hostFilter = id } }
    if let id, host(id)?.needsKettuUpdate == true { open(.host(id)) }
  }

  /// How many things wait for you on each computer, as the bar at the foot of Home counts them.
  var waitingByComputer: [String: Int] { requests.digest(in: self).byComputer }

  /// The chosen computer as the picker checks it, nil for All.
  var pickedComputer: String? {
    hostFilter.flatMap { id in hosts.contains { $0.id == id } ? id : nil }
  }
}

extension HostModel {
  /// The computer closed the connection because its Kettu is older than this iPhone speaks.
  var needsKettuUpdate: Bool { closing == .updateHost && state != .connected }

  /// How this iPhone reaches the computer, as the computer picker says it: "Local network",
  /// "Official relay · Tokyo", "Your relay", "Reconnecting · 2 min", "Offline since yesterday, 22:14".
  func pickerConnection(at now: Date = .now) -> String {
    if needsKettuUpdate { return String(localized: "Update Kettu to connect") }
    if state != .connected && isRestartingForUpdate { return String(localized: "Restarting to install update…") }
    switch signal {
    case .online:
      switch reach {
      case .direct?: return String(localized: "Local network")
      case .relay(_, _, _, true)?:
        return String(localized: "Your relay")
      case .relay(let origin, let region, let regionNames, false)?:
        if let label = officialRelayRegionLabel(for: origin, region: region, regionNames: regionNames) {
          return String(localized: "Official relay · \(label)")
        }
        return String(localized: "Official relay")
      default: return HostSignal.online.name
      }
    case .connecting: return String(localized: "Connecting…")
    case .reconnecting:
      // `cachedAt` is when the connection dropped while the lists are not live.
      guard let since = cachedAt, now.timeIntervalSince(since) >= 60 else { return String(localized: "Reconnecting") }
      let minutes = Int(now.timeIntervalSince(since) / 60)
      return [String(localized: "Reconnecting"), String(localized: "\(minutes) min")].joined(separator: " · ")
    case .failed: return closing?.notice ?? String(localized: "Can't connect")
    case .offline:
      let since: Date? = if case .hostOffline(let date?) = state { date } else { cachedAt }
      guard let since else { return String(localized: "Offline") }
      return String(localized: "Offline since \(Self.seen(since))")
    }
  }
}

/// A computer's state as the picker marks it: its connection mark, or a still amber dot while it
/// needs a Kettu update before this iPhone can connect.
struct ComputerDot: View {
  let host: HostModel
  var size: CGFloat = 7

  var body: some View {
    if host.needsKettuUpdate {
      Circle().fill(Palette.limitWarn).frame(width: size, height: size).accessibilityHidden(true)
    } else {
      ConnectionMark(signal: host.signal, size: size)
    }
  }
}

/// The computer switcher beside the account: a capsule that says All, or the chosen computer's
/// mark, name and state. A tap brings up the drawer with how busy each computer is; a long press
/// opens a short menu of them.
struct ComputerScope: View {
  @Environment(AppModel.self) private var app
  @State private var picking = false

  var body: some View {
    let host = app.hostFilter.flatMap(app.host) ?? (app.hosts.count == 1 ? app.hosts.first : nil)
    PopButton(items: menu, primary: { picking = true }) {
      // Whole where it fits, cut short where enough of it stays to tell, and gone in a narrow list.
      ViewThatFits(in: .horizontal) {
        label(host) { $0.fixedSize() }
        label(host) { $0.frame(minWidth: 56, idealWidth: 56, maxWidth: .infinity, alignment: .leading) }
        label(host) { _ in EmptyView() }
      }
      .font(Typography.scaled(16, .medium, relativeTo: .callout))
      .foregroundStyle(Palette.ink)
      .padding(.leading, 13)
      .padding(.trailing, 11)
      .frame(height: 44)
      .contentShape(Capsule())
      .kettuGlass(in: Capsule(), interactive: true)
    }
    .buttonStyle(.plain)
    .drawer(isPresented: $picking) { ComputerDrawer() }
    .accessibilityLabel(Text("Computers"))
    .accessibilityValue(host.map { Text(verbatim: $0.displayName) } ?? Text("All computers"))
  }

  private func label(_ host: HostModel?, @ViewBuilder name: (Text) -> some View) -> some View {
    HStack(spacing: 7) {
      if let host {
        HostIcon(host.info, size: 16, relativeTo: .subheadline)
          .opacity(host.signal == .offline ? 0.45 : 1)
          .fixedSize()
        name(Text(verbatim: host.displayName))
        ComputerDot(host: host, size: 7).fixedSize()
      } else {
        Image(icon: .layers).font(Typography.icon(18)).fixedSize()
        Text("All").fixedSize()
      }
      Image(icon: .unfoldMore).font(Typography.icon(14)).foregroundStyle(Palette.ink3).fixedSize()
    }
    .lineLimit(1)
  }

  private func menu() -> [PopItem] {
    let picked = app.pickedComputer
    let waiting = app.waitingByComputer
    var items: [PopItem] = []
    if app.hosts.count > 1 {
      items.append(
        .row(String(localized: "All computers"), icon: .layers, on: picked == nil) { app.pickComputer(nil) })
      items.append(.line)
    }
    for host in app.hosts {
      let needs = waiting[host.id] ?? 0
      items.append(
        .row(
          host.displayName, art: HostIcon(host.info, size: 17, relativeTo: .callout),
          value: host.signal == .offline
            ? String(localized: "Offline") : needs > 0 ? String(localized: "\(needs) need you") : nil,
          warm: host.signal != .offline && needs > 0, on: picked == host.id
        ) { app.pickComputer(host.id) })
    }
    items.append(.line)
    items.append(.row(String(localized: "Add a computer…"), icon: .plus) { app.open(.addComputer) })
    return items
  }
}

/// Every computer with how it is reached, what runs and waits there and how busy it is; pulled up
/// it says more. Many computers show as a grid that takes no scrolling, with those rows under it
/// once it is pulled up. A tap shows that computer's lists in every tab, or opens the page of the
/// only one; the button at a row's end opens its page, terminal and files, and the last row what
/// spans every computer. What the list on Home shows and adding a computer stand at the top.
struct ComputerDrawer: View {
  @Environment(AppModel.self) private var app
  @Environment(\.putAway) private var putAway
  @State private var pulledUp = false
  @State private var draggingHost: String?
  @State private var pressedHost: String?

  private var several: Bool { app.hosts.count > 1 }
  /// More than the rows of a half-tall drawer hold.
  private var many: Bool { app.hosts.count > 6 }

  var body: some View {
    let hosts = app.hosts
    let picked = app.pickedComputer
    let waiting = app.waitingByComputer
    let full = pulledUp || !several
    VStack(spacing: 0) {
      DrawerBar(title: Text("Computers")) {
        GlassGroup {
          PopButton(items: { HomeViewMenu.items(app, leave: putAway) }) { GlassGroupIcon(.sliders) }
            .accessibilityLabel("View options")
          Button {
            go(to: .addComputer)
          } label: {
            GlassGroupIcon(.plus)
          }
          .accessibilityLabel("Add a computer")
        }
      }
      DrawerScroll {
        VStack(spacing: 10) {
          if many {
            card { grid(hosts, picked: picked) }
            manage
          } else if several {
            card {
              choice(nil, on: picked == nil) { all(hosts, needs: waiting.values.reduce(0, +), on: picked == nil) }
            }
          }
          card {
            ForEach(hosts) { host in
              if host.id != hosts.first?.id {
                Palette.line.frame(height: 0.5).padding(.leading, 48)
              }
              ZStack(alignment: .topTrailing) {
                if several {
                  ComputerDrawerRow(
                    host: host, needs: waiting[host.id] ?? 0, on: picked == host.id, full: full
                  )
                  .background(pressedHost == host.id ? Palette.hover : .clear)
                  .opacity(draggingHost == host.id ? 0.5 : 1)
                  .contentShape(Rectangle())
                  .overlay {
                    DirectDragReorder(
                      scope: "drawer.computer",
                      id: host.id,
                      enabled: true,
                      cornerRadius: 16,
                      onPressChange: { pressed in
                        if pressed {
                          pressedHost = host.id
                        } else if pressedHost == host.id {
                          pressedHost = nil
                        }
                      },
                      onDragging: { active in
                        withAnimation(.snappy(duration: 0.2)) {
                          if active {
                            draggingHost = host.id
                          } else if draggingHost == host.id {
                            draggingHost = nil
                          }
                        }
                      },
                      onTap: {
                        putAway()
                        app.pickComputer(host.id)
                      },
                      contextMenu: { drawerOrderMenu(host) }
                    ) { source in
                      withAnimation(.snappy(duration: 0.2)) {
                        app.moveHost(source, to: host.id)
                      }
                    }
                  }
                  .accessibilityAddTraits(picked == host.id ? [.isButton, .isSelected] : .isButton)
                  .accessibilityAction {
                    putAway()
                    app.pickComputer(host.id)
                  }
                  .accessibilityActions {
                    if let index = app.hosts.firstIndex(where: { $0.id == host.id }) {
                      if index > 0 {
                        Button("Move up") {
                          withAnimation(.snappy) { app.moveHosts(from: IndexSet(integer: index), to: index - 1) }
                        }
                      }
                      if index < app.hosts.count - 1 {
                        Button("Move down") {
                          withAnimation(.snappy) { app.moveHosts(from: IndexSet(integer: index), to: index + 2) }
                        }
                      }
                    }
                  }
                } else {
                  choice(host.id, on: false) {
                    ComputerDrawerRow(
                      host: host, needs: waiting[host.id] ?? 0, on: false, full: full)
                  }
                  .contextMenu { order(host) }
                }
                PopButton(items: { places(on: host) }) {
                  Image(icon: .more).font(Typography.icon(18)).foregroundStyle(Palette.ink3)
                    .frame(width: 44, height: 40).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, 4)
                .accessibilityLabel("More on \(host.displayName)")
              }
            }
          }
          if several {
            Text("Hold and drag to set the order they appear in.")
              .font(Typography.facts).foregroundStyle(Palette.ink3)
              .frame(maxWidth: .infinity, alignment: .leading)
              .padding(.horizontal, 16)
            if !many { manage }
          } else {
            Text("Add another computer to see its sessions here too.")
              .font(Typography.facts).foregroundStyle(Palette.ink3)
              .frame(maxWidth: .infinity, alignment: .leading)
              .padding(.horizontal, 16)
            card {
              Button {
                go(to: .addComputer)
              } label: {
                HStack(spacing: 12) {
                  Image(icon: .plus).font(Typography.icon(18)).frame(width: 20)
                  Text("Add a computer").font(Typography.scaled(16, relativeTo: .callout))
                  Spacer(minLength: 0)
                }
                .foregroundStyle(Palette.control)
                .padding(.horizontal, 16)
                .frame(minHeight: 48)
                .contentShape(Rectangle())
              }
              .buttonStyle(RowPressStyle())
            }
          }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
      }
    }
    .animation(.snappy, value: full)
    .drawerHeight(size(hosts), pulledUp: $pulledUp, dragLocked: draggingHost != nil)
  }

  /// Half shows every computer's meters, or as many as fit; pulled up it says more about each.
  private func size(_ hosts: [HostModel]) -> DrawerHeight {
    guard several else { return .fit }
    let bottom: CGFloat = many ? 46 : 70
    if many {
      let lines = CGFloat((hosts.count + Self.columns) / Self.columns)
      return .half(72 + lines * 98 + 26 + Self.manageHeight + bottom, tall: 2000)
    }
    let measured = hosts.count { $0.state.isConnected && $0.load.offered }
    let plain = CGFloat(hosts.count - measured) * 59
    let half = 72 + 66 + CGFloat(measured) * 93 + plain + Self.manageHeight + bottom
    let tall = 72 + 66 + CGFloat(measured) * 133 + plain + Self.manageHeight + bottom
    return .half(min(half, 480), tall: tall)
  }

  private static let columns = 5
  /// The last row's card with the gap over it.
  private static let manageHeight: CGFloat = 68

  /// What spans every computer, on a page of its own.
  private var manage: some View {
    card {
      Button {
        UserDefaults.standard.set(ComputerChoice.all, forKey: ComputerChoice.key)
        go(to: .hosts)
      } label: {
        DeskRow(Text("Manage computers"), icon: .laptop, note: Text("Updates, network and each one's settings")) {
          DeskChevron()
        }
      }
      .buttonStyle(RowPressStyle())
    }
  }

  /// Where the button at a computer's end goes.
  private func places(on host: HostModel) -> [PopItem] {
    var items: [PopItem] = [
      .row(String(localized: "Open \(host.displayName)"), icon: .laptop) { go(to: .host(host.id)) }
    ]
    guard host.state.isConnected else { return items }
    items.append(.line)
    items.append(.row(String(localized: "Terminal"), icon: .terminal) { go(to: .hostTerminal(host.id)) })
    items.append(.row(String(localized: "Files"), icon: .folder) { go(to: .hostFiles(host.id, path: nil)) })
    if MobileDevicesModel.of(host).offered != false {
      items.append(.row(String(localized: "Devices"), icon: .phone) { go(to: .hostDevices(host.id)) })
    }
    if host.isMine {
      items.append(.row(String(localized: "Agents"), icon: .robot) { go(to: .manage(host.id, .agents)) })
    }
    return items
  }

  private func grid(_ hosts: [HostModel], picked: String?) -> some View {
    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: Self.columns), spacing: 8) {
      let marks = hosts.map(HomeHostMark.init)
      choice(nil, on: picked == nil) {
        HomeStripTile(name: Text("All"), on: picked == nil, waiting: marks.reduce(0) { $0 + $1.waiting }) {
          Image(icon: .layers).font(Typography.icon(21))
        }
        .frame(maxWidth: .infinity)
      }
      ForEach(marks) { mark in
        choice(mark.id, on: picked == mark.id) {
          HomeStripTile(mark, on: picked == mark.id).frame(maxWidth: .infinity)
        }
        .contextMenu { order(mark.host) }
      }
    }
    .padding(.horizontal, 6)
    .padding(.top, 8)
    .padding(.bottom, 6)
    .dynamicTypeSize(...DynamicTypeSize.xLarge)
  }

  private func card<C: View>(@ViewBuilder _ content: () -> C) -> some View {
    VStack(spacing: 0) { content() }
      .background(Palette.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
      .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
  }

  private func choice<L: View>(_ id: String?, on: Bool, @ViewBuilder label: () -> L) -> some View {
    Button {
      if let id, !several { return go(to: .host(id)) }
      putAway()
      app.pickComputer(id)
    } label: {
      label().contentShape(Rectangle())
    }
    .buttonStyle(RowPressStyle())
    .accessibilityAddTraits(on ? .isSelected : [])
  }

  private func all(_ hosts: [HostModel], needs: Int, on: Bool) -> some View {
    HStack(spacing: 12) {
      Image(icon: .layers).font(Typography.icon(19)).foregroundStyle(Palette.ink).frame(width: 20)
      VStack(alignment: .leading, spacing: 1) {
        Text("All computers").font(Typography.scaled(16, .medium, relativeTo: .callout)).foregroundStyle(Palette.ink)
        Text("\(hosts.count { $0.signal == .online }) of \(hosts.count) online")
          .font(Typography.facts).foregroundStyle(Palette.ink3)
      }
      Spacer(minLength: 8)
      ComputerNeeds(count: needs, on: on)
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 9)
  }

  @ViewBuilder private func order(_ host: HostModel) -> some View {
    if let index = app.hosts.firstIndex(where: { $0.id == host.id }) {
      if index > 0 {
        Button {
          withAnimation(.snappy) { app.moveHosts(from: IndexSet(integer: index), to: index - 1) }
        } label: {
          Label("Move up", image: .arrowUp)
        }
      }
      if index < app.hosts.count - 1 {
        Button {
          withAnimation(.snappy) { app.moveHosts(from: IndexSet(integer: index), to: index + 2) }
        } label: {
          Label("Move down", image: .arrowDown)
        }
      }
    }
    Button {
      go(to: .host(host.id))
    } label: {
      Label("Open \(host.displayName)", image: .laptop)
    }
  }

  private func drawerOrderMenu(_ host: HostModel) -> UIMenu {
    var actions: [UIMenuElement] = []
    if let index = app.hosts.firstIndex(where: { $0.id == host.id }) {
      var orderActions: [UIAction] = []
      if index > 0 {
        orderActions.append(
          UIAction(title: String(localized: "Move up"), image: UIImage(resource: .arrowUp)) { _ in
            withAnimation(.snappy) { app.moveHosts(from: IndexSet(integer: index), to: index - 1) }
          })
      }
      if index < app.hosts.count - 1 {
        orderActions.append(
          UIAction(title: String(localized: "Move down"), image: UIImage(resource: .arrowDown)) { _ in
            withAnimation(.snappy) { app.moveHosts(from: IndexSet(integer: index), to: index + 2) }
          })
      }
      if !orderActions.isEmpty {
        actions.append(UIMenu(options: .displayInline, children: orderActions))
      }
    }
    actions.append(
      UIAction(title: String(localized: "Open \(host.displayName)"), image: UIImage(resource: .laptop)) { _ in
        go(to: .host(host.id))
      })
    return UIMenu(children: actions)
  }

  private func go(to route: AppRoute) {
    putAway()
    app.open(route)
  }
}

/// A drawer's list, which scrolls once the drawer stands at its tallest.
struct DrawerScroll<Content: View>: View {
  @ViewBuilder let content: Content
  @Environment(\.drawerPulledUp) private var pulledUp

  var body: some View {
    ScrollView { content }
      .scrollDisabled(!pulledUp)
      .scrollBounceBehavior(.basedOnSize)
      .scrollIndicators(.hidden)
  }
}

/// How many wait there, and the check on the chosen one.
private struct ComputerNeeds: View {
  let count: Int
  let on: Bool

  var body: some View {
    HStack(spacing: 8) {
      if count > 0 {
        Text("\(count) need you").font(Typography.scaled(15, relativeTo: .subheadline)).foregroundStyle(Palette.att)
          .lineLimit(1).fixedSize()
      }
      if on { Image(icon: .check).font(Typography.icon(17, .semibold)).foregroundStyle(Palette.control) }
    }
  }
}

/// One computer in the drawer: its name, how it is reached and what runs there, then its CPU,
/// memory and disk while it is connected.
private struct ComputerDrawerRow: View {
  let host: HostModel
  let needs: Int
  let on: Bool
  let full: Bool

  var body: some View {
    let running = host.homeCounts.running
    let load = host.load.shownLive?.load
    HStack(alignment: .top, spacing: 12) {
      HostIcon(host.info, size: 20, relativeTo: .callout).foregroundStyle(Palette.ink).frame(width: 20).padding(.top, 1)
      VStack(alignment: .leading, spacing: 0) {
        HStack(spacing: 8) {
          Text(verbatim: host.displayName).font(Typography.scaled(16, .medium, relativeTo: .callout))
            .foregroundStyle(Palette.ink).lineLimit(1)
          Spacer(minLength: 8)
          ComputerNeeds(count: needs, on: on)
        }
        // The row's own button stands at the end of this line, over the ones below.
        .padding(.trailing, 32)
        HStack(spacing: 6) {
          Group {
            if host.signal == .reconnecting {
              TimelineView(.periodic(from: .now, by: 30)) { context in way(running, at: context.date) }
            } else {
              way(running, at: .now)
            }
          }
          Spacer(minLength: 8)
          if let battery = load?.battery {
            BatteryMark(battery: battery, text: charge(battery))
          }
        }
        .font(Typography.facts)
        if host.state.isConnected && host.load.offered { meters(load) }
      }
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 10)
    .opacity(host.signal == .offline ? 0.5 : 1)
    .followsLoad(host)
    .accessibilityElement(children: .combine)
  }

  private func charge(_ battery: HostBattery) -> String {
    let left = full && battery.onBattery ? battery.minutesLeft : nil
    return [LoadText.charge(battery), left.map { String(localized: "\(LoadText.minutes($0)) left") }]
      .compactMap { $0 }.joined(separator: " · ")
  }

  private func way(_ running: Int, at now: Date) -> some View {
    HStack(spacing: 6) {
      ComputerDot(host: host)
      Text(verbatim: ComputerLines.host(host, running: running, at: now))
        .foregroundStyle(host.needsKettuUpdate ? Palette.warning : Palette.ink3)
        .lineLimit(1)
    }
  }

  @ViewBuilder private func meters(_ load: HostLoad?) -> some View {
    HStack(alignment: .top, spacing: 14) {
      LoadMeter(
        name: Text("CPU"), value: load.map { LoadText.percent($0.cpu.percent) }, share: (load?.cpu.percent ?? 0) / 100,
        note: full ? load.map(LoadText.cores) : nil)
      LoadMeter(
        name: Text(LocalizedStringResource("Computer memory", defaultValue: "Memory")),
        value: load.map { LoadText.percent($0.memory.percent) },
        share: (load?.memory.percent ?? 0) / 100, level: load?.memory.level ?? .ok,
        note: full ? load.map { LoadText.memoryOf($0.memory) } : nil)
      LoadMeter(
        name: Text("Disk"), value: load.map { $0.disk.map { LoadText.diskBytes($0.free) } ?? "–" },
        share: load?.disk?.usedShare ?? 0, level: load?.disk?.level ?? .ok,
        note: full ? load?.disk.map { String(localized: "free of \(LoadText.diskBytes($0.total))") } : nil)
    }
    .padding(.top, 9)
    if full, let load, load.network != nil || load.power?.primaryReading != nil {
      HStack(spacing: 14) {
        if let network = load.network {
          HStack(spacing: 8) {
            Text("Network").foregroundStyle(Palette.ink3)
            Text(verbatim: "↓ \(LoadText.rate(network.receivePerSecond))")
            Text(verbatim: "↑ \(LoadText.rate(network.sendPerSecond))")
          }
        }
        Spacer(minLength: 0)
        if let power = load.power?.primaryReading {
          HStack(spacing: 6) {
            Text("Power").foregroundStyle(Palette.ink3)
            Text(verbatim: LoadText.watts(power.watts)).fontWeight(.medium)
          }
        }
      }
      .font(Typography.scaled(12, relativeTo: .caption)).monospacedDigit().foregroundStyle(Palette.ink)
      .lineLimit(1)
      .padding(.top, 9)
      .transition(.opacity)
    }
  }
}

/// A share as a short bar under its name and value.
struct LoadMeter: View {
  let name: Text
  /// Nil until the first reading comes in.
  let value: String?
  let share: Double
  var level = LoadLevel.ok
  var note: String?

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 4) {
        name.foregroundStyle(Palette.ink3)
        Spacer(minLength: 0)
        Text(verbatim: value ?? "00%").fontWeight(.medium).monospacedDigit().foregroundStyle(ink)
          .redacted(reason: value == nil ? .placeholder : [])
      }
      .font(Typography.scaled(12, relativeTo: .caption))
      .lineLimit(1)
      .minimumScaleFactor(0.8)
      Capsule().fill(Palette.ringTrack).frame(height: 4)
        .overlay(alignment: .leading) {
          GeometryReader { proxy in
            Capsule().fill(level.fill(Palette.limitOk))
              .frame(width: value == nil ? 0 : max(4, proxy.size.width * min(1, max(0, share))))
          }
        }
        .animation(.snappy, value: share)
      if let note {
        Text(verbatim: note).font(Typography.scaled(11, relativeTo: .caption2)).monospacedDigit()
          .foregroundStyle(Palette.ink3).lineLimit(1).minimumScaleFactor(0.8)
          .transition(.opacity)
      }
    }
  }

  private var ink: Color {
    switch level {
    case .ok: Palette.ink
    case .warn: Palette.warning
    case .critical: Palette.danger
    }
  }
}

/// The second line of a computer: "Official relay · Tokyo · 2 running".
enum ComputerLines {
  static func host(_ host: HostModel, running: Int, at now: Date = .now) -> String {
    var parts = [host.pickerConnection(at: now)]
    if running > 0 { parts.append(String(localized: "\(running) running")) }
    return parts.joined(separator: " · ")
  }
}

/// What Home's list shows and how: by computer or flat, its order, what it is narrowed to, and
/// what acts on many sessions at once.
enum HomeViewMenu {
  @MainActor static func items(_ app: AppModel, leave: @escaping @MainActor () -> Void) -> [PopItem] {
    var items: [PopItem] = []
    if app.hosts.count > 1 {
      items.append(
        .row(String(localized: "By status"), icon: .activity, on: app.homeProjectLayout == .status) {
          withAnimation(.snappy) { app.homeProjectLayout = .status }
        })
      items.append(
        .row(String(localized: "By computer"), icon: .laptop, on: app.homeProjectLayout == .computer) {
          withAnimation(.snappy) { app.homeProjectLayout = .computer }
        })
      items.append(
        .row(String(localized: "Flat"), icon: .list, on: app.homeProjectLayout == .flat) {
          withAnimation(.snappy) { app.homeProjectLayout = .flat }
        })
      items.append(.line)
    }
    items.append(
      .more(
        String(localized: "Sort"), icon: .sort, value: sortName(app.homeProjectSort),
        HomeProjectSort.allCases.map { sort in
          .row(sortName(sort), on: app.homeProjectSort == sort) {
            withAnimation(.snappy) { app.homeProjectSort = sort }
          }
        }))
    var only: [PopItem] = HomeOnly.allCases.map { choice in
      .row(choice.name, on: app.homeOnly == choice) { withAnimation(.snappy) { app.homeOnly = choice } }
    }
    only.append(.line)
    only.append(
      .row(String(localized: "Projects without sessions"), on: app.homeShowEmptyProjects, stays: true) {
        withAnimation(.snappy) { app.homeShowEmptyProjects.toggle() }
      })
    items.append(.more(String(localized: "Only show"), icon: .filter, value: app.homeOnly.name, only))
    // By state no project shows until a computer is picked.
    if app.hosts.count == 1 || app.pickedComputer != nil || app.homeProjectLayout != .status {
      let folded = allFolded(app)
      items.append(
        .row(
          folded ? String(localized: "Expand all") : String(localized: "Collapse all"), icon: folded ? .expand : .shrink
        ) { foldAll(app, open: folded) })
    }
    items.append(.line)
    items.append(
      .row(String(localized: "Select sessions"), icon: .checkCircle) {
        leave()
        app.selectingSessions = true
      })
    let hosts = app.hostFilter.flatMap(app.host).map { [$0] } ?? app.hosts
    if hosts.count == 1, let host = hosts.first {
      items.append(
        .row(String(localized: "Archived sessions"), icon: .archiveBox) {
          leave()
          app.open(.archivedSessions(host.id))
        })
    } else if hosts.count > 1 {
      items.append(
        .more(
          String(localized: "Archived sessions"), icon: .archiveBox,
          hosts.map { host in
            .row(host.displayName, art: HostIcon(host.info, size: 17, relativeTo: .callout)) {
              leave()
              app.open(.archivedSessions(host.id))
            }
          }))
    }
    if !HostBot.idle(on: hosts).isEmpty {
      items.append(
        .row(String(localized: "Clean up unused Bots…"), icon: .bot) {
          leave()
          app.cleaningBots = true
        })
    }
    return items
  }

  static func sortName(_ sort: HomeProjectSort) -> String {
    switch sort {
    case .custom: String(localized: "Custom order")
    case .recent: String(localized: "Recent")
    case .name: String(localized: "Name")
    }
  }

  /// Every project's and computer's fold, by key.
  @MainActor private static func keys(_ app: AppModel) -> [String] {
    let hosts = app.hostFilter.flatMap(app.host).map { [$0] } ?? app.hosts
    return HomeProject.rows(hosts, shownBotIds: app.shownProjectBotIds).filter { !$0.nodes.isEmpty }.map(\.foldKey)
  }

  @MainActor private static func allFolded(_ app: AppModel) -> Bool {
    let saved = app.folds.savedStates
    return keys(app).allSatisfy { saved[$0] == false }
  }

  @MainActor private static func foldAll(_ app: AppModel, open: Bool) {
    withAnimation(.snappy(duration: 0.22)) { app.folds.setMany(keys(app).map { ($0, open) }) }
  }
}
