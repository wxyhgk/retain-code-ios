import KettuKit
import SwiftUI

/// The computers in a strip over Home, in the user's own order: All, then each with what goes on
/// there. A tap shows one alone, a long press moves it; the button that stays at the end counts
/// them and opens the drawer with every one.
struct HomeComputerStrip: View {
  let marks: [HomeHostMark]
  @Environment(AppModel.self) private var app
  @State private var picking = false
  @State private var room: CGFloat = 0
  @ScaledMetric(relativeTo: .caption) private var width: CGFloat = 64

  private static let all = "all"
  private static let lead: CGFloat = 8

  /// A tile's width. Where the tiles do not all fit, the last in view stands half in it, which
  /// tells that the strip goes on.
  private var step: CGFloat {
    let room = room - Self.lead
    guard room > 0, CGFloat(marks.count + 1) * width > room else { return width }
    return room / (max(1, (room / width - 0.25).rounded(.down)) + 0.5)
  }

  var body: some View {
    let picked = app.pickedComputer
    HStack(alignment: .top, spacing: 0) {
      ScrollViewReader { scroller in
        ScrollView(.horizontal) {
          HStack(alignment: .top, spacing: 0) {
            tile(on: picked == nil, width: step) {
              app.pickComputer(nil)
            } label: {
              HomeStripTile(name: Text("All"), on: picked == nil, waiting: marks.reduce(0) { $0 + $1.waiting }) {
                Image(icon: .layers).font(Typography.icon(21))
              }
            }
            .id(Self.all)
            ForEach(marks) { mark in
              tile(on: picked == mark.id, width: step) {
                app.pickComputer(mark.id)
              } label: {
                HomeStripTile(mark, on: picked == mark.id)
              }
              .contextMenu { menu(mark.host) }
              .id(mark.id)
            }
          }
          .padding(.leading, Self.lead)
          .padding(.trailing, 20)
        }
        .scrollIndicators(.hidden)
        .onGeometryChange(for: CGFloat.self) {
          $0.size.width
        } action: {
          room = $0
        }
        .mask {
          HStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing).frame(width: Self.lead)
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 16)
          }
        }
        .onChange(of: picked, initial: true) { old, new in
          // The one picked from the drawer may stand out of sight.
          if old == new {
            scroller.scrollTo(new ?? Self.all, anchor: .center)
          } else {
            withAnimation(.snappy) { scroller.scrollTo(new ?? Self.all, anchor: .center) }
          }
        }
      }
      tile(on: false, width: width) {
        picking = true
      } label: {
        HomeStripTile(name: Text("\(marks.count) computers"), outlined: true) {
          Image(icon: .grid).font(Typography.icon(20))
        }
      }
      .padding(.trailing, 6)
      .drawer(isPresented: $picking) { ComputerDrawer() }
      .accessibilityLabel(Text("Computers"))
      .accessibilityValue(Text("\(marks.count) computers"))
    }
    .padding(.top, 2)
    .padding(.bottom, 4)
    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    .sensoryFeedback(.selection, trigger: picked)
  }

  private func tile<L: View>(
    on: Bool, width: CGFloat, action: @escaping () -> Void, @ViewBuilder label: () -> L
  ) -> some View {
    Button(action: action) {
      label().frame(width: width).contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(on ? .isSelected : [])
  }

  @ViewBuilder private func menu(_ host: HostModel) -> some View {
    if let index = app.hosts.firstIndex(where: { $0.id == host.id }) {
      if index > 0 {
        Button {
          withAnimation(.snappy) { app.moveHosts(from: IndexSet(integer: index), to: index - 1) }
        } label: {
          Label("Move left", image: .arrowLeft)
        }
      }
      if index < app.hosts.count - 1 {
        Button {
          withAnimation(.snappy) { app.moveHosts(from: IndexSet(integer: index), to: index + 2) }
        } label: {
          Label("Move right", image: .arrowRight)
        }
      }
    }
    Button {
      app.open(.host(host.id))
    } label: {
      Label("Open \(host.displayName)", image: .laptop)
    }
  }
}

/// A computer as an icon with its name under it and the most pressing thing there at its corner:
/// how many wait, that something runs, or how many are unread.
struct HomeStripTile<Icon: View>: View {
  let name: Text
  var on = false
  var outlined = false
  var waiting = 0
  var running = 0
  var unread = 0
  var away = false
  @ViewBuilder let icon: Icon

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
    VStack(spacing: 5) {
      icon
        .foregroundStyle(on ? Palette.control : Palette.ink)
        .opacity(away ? 0.4 : 1)
        .frame(width: 46, height: 46)
        .background(on ? Palette.controlTint : outlined ? .clear : Palette.subtle, in: shape)
        .overlay {
          shape.strokeBorder(on ? Palette.control : outlined ? Palette.line : .clear, lineWidth: on ? 1.5 : 1)
        }
        .overlay(alignment: .topTrailing) { badge.offset(x: 6, y: -6) }
      name
        .font(Typography.scaled(12, on ? .semibold : .regular, relativeTo: .caption))
        .foregroundStyle(on ? Palette.ink : away ? Palette.faint : Palette.ink2)
        .multilineTextAlignment(.center)
        .lineLimit(2, reservesSpace: true)
        .minimumScaleFactor(0.85)
        .padding(.horizontal, 2)
        .accessibilityLabel(away ? Text("\(name), \(Text("Offline"))") : name)
    }
    .padding(.top, 6)
  }

  @ViewBuilder private var badge: some View {
    if waiting > 0 {
      count(waiting, Palette.attDot).accessibilityLabel(Text("\(waiting) need you"))
    } else if running > 0 {
      DotMatrix(phase: .chase, size: 11, tint: Palette.attDot, live: !away)
        .padding(3.5)
        .background(Palette.app, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Running")
    } else if unread > 0 {
      count(unread, Palette.control).accessibilityLabel("Unread")
    }
  }

  private func count(_ count: Int, _ color: Color) -> some View {
    Text(count, format: .number)
      .font(.system(size: 11, weight: .bold)).monospacedDigit().foregroundStyle(Palette.onFill)
      .padding(.horizontal, 5)
      .frame(minWidth: 18, minHeight: 18)
      .background(color, in: Capsule())
      .padding(1.5)
      .background(Palette.app, in: Capsule())
  }
}

extension HomeStripTile where Icon == HostIcon {
  init(_ mark: HomeHostMark, on: Bool) {
    self.init(
      name: Text(verbatim: mark.host.displayName), on: on, waiting: mark.waiting, running: mark.running,
      unread: mark.unread, away: mark.host.isOffline
    ) {
      HostIcon(mark.host.info, size: 21, relativeTo: .callout)
    }
  }
}

/// The name of the computer picked in the strip over its Bots and projects, how it is reached, and
/// what adds to it. A tap opens its page.
struct HomePickedHeader: View {
  let host: HostModel
  let projects: Int
  let sessions: Int
  @Environment(AppModel.self) private var app

  var body: some View {
    HStack(spacing: 8) {
      Button {
        app.open(.host(host.id))
      } label: {
        VStack(alignment: .leading, spacing: 2) {
          Text(verbatim: host.displayName).font(Typography.scaled(18, .semibold, relativeTo: .headline))
            .foregroundStyle(Palette.ink)
          HStack(spacing: 5) {
            if host.signal.isBusy {
              ProgressView().controlSize(.mini)
            } else {
              ComputerDot(host: host, size: 6)
            }
            Text(verbatim: facts).foregroundStyle(host.needsKettuUpdate ? Palette.warning : Palette.ink3)
          }
          .font(Typography.facts)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityElement(children: .combine)
      .accessibilityAddTraits(.isHeader)
      if host.state.isConnected {
        PopButton(items: { HomeAdd.items(on: host, app: app, named: false) }) {
          Image(icon: .plus).font(Typography.icon(19)).foregroundStyle(Palette.ink2)
            .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.trailing, -13)
        .accessibilityLabel("Add to \(host.displayName)")
      }
    }
    .homeRow(56)
  }

  private var facts: String {
    // Since when it is away stands in the notice over the list.
    var parts = [host.isOffline ? String(localized: "Offline") : host.compactHeaderConnection()]
    if projects > 0 { parts.append(String(localized: "\(projects) projects")) }
    if sessions > 0 { parts.append(String(localized: "^[\(sessions) session](inflect: true)")) }
    return parts.joined(separator: " \u{00B7} ")
  }
}

/// A heading of Home by state, such as "Needs you 5".
struct HomeStateHeader: View {
  let title: Text
  let count: Int?
  /// Counts what waits for the user.
  var urgent = false

  var body: some View {
    HStack(spacing: 6) {
      title.foregroundStyle(Palette.ink3)
      if let count {
        Text(count, format: .number).foregroundStyle(urgent ? Palette.att : Palette.ink).monospacedDigit()
      }
      Spacer(minLength: 0)
    }
    .font(Typography.scaled(15, .medium, relativeTo: .subheadline))
    .frame(minHeight: HomeSize.part)
    .padding(.horizontal, HomeSize.edge)
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isHeader)
  }
}

/// A session or a task among those of all computers: its title, then its project and computer.
struct HomeAcrossLabel: View {
  let node: HomeNode
  let run: RunLine?

  private var host: HostModel { node.host }

  var body: some View {
    let end = HomeRowEnd.of(node, run: run)
    HStack(spacing: 10) {
      HostIcon(host.info, size: 18, relativeTo: .callout).foregroundStyle(Palette.ink3).frame(width: HomeSize.mark)
      VStack(alignment: .leading, spacing: 1) {
        Text(verbatim: node.title).font(Typography.scaled(16, relativeTo: .callout)).foregroundStyle(Palette.ink)
        Text("\(project) \u{00B7} \(Text(verbatim: host.displayName))").font(Typography.facts)
          .foregroundStyle(Palette.ink3)
      }
      .lineLimit(1)
      Spacer(minLength: 8)
      // What waits or is unread also says since when, as nothing else on the page does.
      if end == .waits || end == .unread, node.updatedAt > 0 {
        Text(verbatim: RelativeTime.brief(node.updatedAt))
          .font(Typography.scaled(15, relativeTo: .subheadline)).monospacedDigit().foregroundStyle(Palette.ink3)
          .fixedSize()
      }
      HomeRowEndView(end)
    }
  }

  private var project: Text {
    node.scratch ? Text("No project") : Text(verbatim: host.projectName(node.projectPath))
  }
}

/// The session last opened, to go on with it. Its computer shows where both fit whole.
struct HomeLastRow: View {
  let node: HomeNode

  var body: some View {
    HStack(spacing: 10) {
      Image(icon: .clock).font(Typography.icon(19)).foregroundStyle(Palette.ink3).frame(width: HomeSize.mark)
      Text("Last opened").foregroundStyle(Palette.ink3).fixedSize()
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 10) {
          title
          Spacer(minLength: 8)
          Text(verbatim: node.host.displayName).font(Typography.scaled(15, relativeTo: .subheadline))
            .foregroundStyle(Palette.faint)
        }
        title.frame(maxWidth: .infinity, alignment: .leading)
      }
      Image(icon: .chevronRight).font(Typography.icon(13)).foregroundStyle(Palette.faint)
    }
    .font(Typography.scaled(16, relativeTo: .callout))
    .lineLimit(1)
  }

  private var title: some View { Text(verbatim: node.title).foregroundStyle(Palette.ink) }
}

/// Brings back the rows a long list leaves out, and folds them again.
struct HomeFoldRow: View {
  let more: Text
  let open: Bool
  let toggle: () -> Void

  var body: some View {
    Button(action: toggle) {
      HStack(spacing: 10) {
        Image(icon: open ? .chevronUp : .more).font(Typography.icon(18)).foregroundStyle(Palette.ink3)
          .frame(width: HomeSize.mark)
        (open ? Text("Show less") : more)
          .font(Typography.scaled(16, relativeTo: .callout)).foregroundStyle(Palette.ink3).monospacedDigit()
        Spacer(minLength: 0)
      }
      .homeRow()
    }
    .buttonStyle(RowPressStyle())
  }
}
