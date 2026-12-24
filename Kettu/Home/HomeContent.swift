import KettuKit
import SwiftUI

/// What Home's list is narrowed to.
enum HomeOnly: Hashable, CaseIterable {
  case all, waiting, running, unread

  var name: String {
    switch self {
    case .all: String(localized: "All")
    case .waiting: String(localized: "Needs you")
    case .running: String(localized: "Running")
    case .unread: String(localized: "Unread")
    }
  }

  @MainActor func holds(_ node: HomeNode) -> Bool {
    switch self {
    case .all: true
    case .waiting: node.needsYou
    case .running: HomeGroup(node) == .running
    case .unread: node.unseen
    }
  }

  @MainActor func holds(_ item: HostBot) -> Bool {
    switch self {
    case .all: true
    case .waiting: HomeBotLine(item).state == .waits
    case .running: HomeBotLine(item).state == .runs
    case .unread: item.bot.unread
    }
  }
}

/// What goes on on a computer, as its tile in the strip over Home marks it.
struct HomeHostMark: Identifiable, Equatable {
  let host: HostModel
  var waiting = 0
  var running = 0
  var unread = 0

  var id: String { host.id }

  static func == (a: Self, b: Self) -> Bool {
    a.host === b.host && a.waiting == b.waiting && a.running == b.running && a.unread == b.unread
  }

  @MainActor init(_ host: HostModel) {
    self.host = host
    for node in host.homeTree { add(waits: node.needsYou, runs: HomeGroup(node) == .running, unseen: node.unseen) }
    for bot in host.bots {
      let state = HomeBotLine(HostBot(host: host, bot: bot)).state
      add(waits: state == .waits, runs: state == .runs, unseen: bot.unread)
    }
  }

  private mutating func add(waits: Bool, runs: Bool, unseen: Bool) {
    if waits { waiting += 1 } else if runs { running += 1 } else if unseen { unread += 1 }
  }
}

/// The sessions and tasks of all computers by what they need, each in one part only.
struct HomeStates: Equatable {
  /// The session last opened, unless another part has it already.
  var last: HomeNode?
  var waiting: [HomeNode] = []
  var running: [HomeNode] = []
  var unread: [HomeNode] = []
  var pinned: [HomeNode] = []
  var recent: [HomeNode] = []
  /// Bots that wait for the user stand with what waits; the others have a part of their own.
  var waitingBots: [HostBot] = []
  var bots: [HostBot] = []

  /// The latest others fill the page up to this many rows, and are never fewer than `fewest`.
  private static let full = 12
  private static let fewest = 5

  var nodes: [HomeNode] { [last].compactMap { $0 } + waiting + running + unread + pinned + recent }
  var isEmpty: Bool { nodes.isEmpty && waitingBots.isEmpty && bots.isEmpty }

  @MainActor init(_ nodes: [HomeNode] = [], bots: [HostBot] = [], last ref: SessionRef? = nil) {
    var others: [HomeNode] = []
    for node in nodes.sorted(by: { ($0.updatedAt, $0.id) > ($1.updatedAt, $1.id) }) {
      switch HomeGroup(node) {
      case .needsYou: waiting.append(node)
      case .running: running.append(node)
      case .recent:
        if node.unseen {
          unread.append(node)
        } else if node.pinnedAt != nil {
          pinned.append(node)
        } else {
          others.append(node)
        }
      }
    }
    pinned.sort { ($0.pinnedAt ?? 0, $0.id) < ($1.pinnedAt ?? 0, $1.id) }
    if let ref, let at = others.firstIndex(where: { $0.host.id == ref.hostId && $0.session?.id == ref.sessionId }) {
      last = others.remove(at: at)
    }
    let shown = waiting.count + running.count + unread.count + pinned.count
    recent = Array(others.prefix(max(Self.fewest, Self.full - shown)))
    for item in bots {
      if HomeBotLine(item).state == .waits { waitingBots.append(item) } else { self.bots.append(item) }
    }
  }
}

/// Home's list as it is drawn: the pinned sessions, then either one part for each computer with
/// its Bots and projects, or the Bots and the projects of all computers shown. By state, it is the
/// sessions of all computers by what they need, and a picked computer's own page.
struct HomeContent: Equatable {
  enum Shape: Equatable { case states, picked, computers, parts }

  struct Group: Identifiable, Equatable {
    let host: HostModel
    let bots: [HostBot]
    let projects: [HomeProject]
    let hiddenEmpty: Int

    var id: String { host.id }

    static func == (a: Self, b: Self) -> Bool {
      a.host === b.host && a.bots == b.bots && a.projects == b.projects && a.hiddenEmpty == b.hiddenEmpty
    }

    @MainActor var waiting: Int {
      projects.reduce(0) { $0 + $1.treeWaitingCount } + bots.count { HomeBotLine($0).state == .waits }
    }
    @MainActor var running: Int {
      projects.reduce(0) { $0 + $1.treeRunningCount } + bots.count { HomeBotLine($0).state == .runs }
    }
  }

  var pinned: [HomeNode] = []
  var groups: [Group] = []
  var shape = Shape.parts
  /// Every computer, for the strip; empty with a single one.
  var marks: [HomeHostMark] = []
  var states = HomeStates()
  /// Drawn as one list of Bots and one of projects: a single computer, or the flat list of all.
  var parts: Bool { shape == .parts }
  var bots: [HostBot] { groups.flatMap(\.bots) }
  /// The projects of a flat list, which keeps an order of its own across computers.
  var projects: [HomeProject] = []

  var isEmpty: Bool {
    states.isEmpty && pinned.isEmpty && projects.isEmpty && groups.allSatisfy { $0.bots.isEmpty && $0.projects.isEmpty }
  }

  @MainActor static func build(_ app: AppModel, hosts: [HostModel], botOrder: String) -> HomeContent {
    let several = app.hosts.count > 1 && hosts.count > 1
    let snapshot = HomeProjectsSnapshot.build(
      hosts: hosts, several: several, layout: app.homeProjectLayout, sort: app.homeProjectSort,
      showEmpty: app.homeShowEmptyProjects && app.homeOnly == .all, flatOrder: app.homeFlatProjectOrder,
      shownBotIds: app.shownProjectBotIds)
    let only = app.homeOnly
    let bots = HomeBotOrder.ordered(
      hosts.flatMap { host in host.bots.map { HostBot(host: host, bot: $0) } }, saved: botOrder
    )
    .filter(only.holds)

    /// The pinned sessions stand in a part of their own, and No project comes last.
    func rows(_ items: [HomeProject]) -> [HomeProject] {
      let shown = items.compactMap { item -> HomeProject? in
        let nodes = item.nodes.filter { $0.pinnedAt == nil && only.holds($0) }
        if nodes.isEmpty && (item.project == nil || only != .all) { return nil }
        return HomeProject(host: item.host, project: item.project, nodes: nodes)
      }
      return shown.filter { $0.project != nil } + shown.filter { $0.project == nil }
    }

    var content = HomeContent()
    content.pinned = snapshot.allFlatEditableItems.flatMap(\.nodes)
      .filter { $0.pinnedAt != nil && only.holds($0) }
      .sorted { ($0.pinnedAt ?? 0, $0.id) < ($1.pinnedAt ?? 0, $1.id) }
    if app.hosts.count > 1 { content.marks = app.hosts.map(HomeHostMark.init) }
    content.shape =
      several
      ? [.status: .states, .computer: .computers, .flat: .parts][app.homeProjectLayout] ?? .parts
      : app.hosts.count > 1 ? .picked : .parts
    if content.shape == .states {
      content.states = HomeStates(
        snapshot.allFlatEditableItems.flatMap(\.nodes).filter(only.holds), bots: bots,
        last: only == .all ? app.lastOpened : nil)
      content.pinned = []
    }
    if content.shape != .computers {
      content.projects = rows(snapshot.flatItems)
      content.groups = hosts.map { host in
        Group(host: host, bots: bots.filter { $0.host === host }, projects: [], hiddenEmpty: 0)
      }
    } else {
      content.groups = snapshot.groups.compactMap { group in
        let made = Group(
          host: group.host, bots: bots.filter { $0.host === group.host }, projects: rows(group.items),
          hiddenEmpty: group.hiddenEmptyCount)
        return only != .all && made.bots.isEmpty && made.projects.isEmpty ? nil : made
      }
    }
    return content
  }

  /// Every project drawn, in either arrangement.
  var allProjects: [HomeProject] { shape == .computers ? groups.flatMap(\.projects) : projects }
}

extension HomeProject {
  /// How many projects a list shows before the rest folds into one row, and how many it takes for
  /// that to be worth a row.
  private static let shown = 8
  private static let folds = 11

  /// The projects a long list shows while it is folded, in their order: the pinned ones, those
  /// where something waits, runs or is unread, and the latest others. All of a short list.
  static func leading(_ items: [HomeProject]) -> [HomeProject] {
    guard items.count >= folds else { return items }
    let (needed, others) = items.reduce(into: ([HomeProject](), [HomeProject]())) { parts, item in
      if item.isPinned || item.hasActiveAttention || item.hasUnread {
        parts.0.append(item)
      } else {
        parts.1.append(item)
      }
    }
    let latest = others.sorted { $0.updatedAt > $1.updatedAt }.prefix(max(0, shown - needed.count))
    let kept = Set((needed + latest).map(\.id))
    return items.filter { kept.contains($0.id) }
  }
}
