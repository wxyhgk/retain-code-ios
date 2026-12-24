import KettuKit
import SwiftUI

/// Help and feedback: the questions asked most and reporting a problem.
struct HelpView: View {
  private struct FaqItem: Identifiable {
    let id: Int
    let question: LocalizedStringResource
    let answer: LocalizedStringResource
  }

  private static let faqs: [FaqItem] = [
    FaqItem(
      id: 0,
      question: "How does this iPhone connect to my computer?",
      answer:
        "Over your local network when you're on the same Wi-Fi or VPN, and automatically over an end-to-end encrypted relay when you're away. Sessions, code and keys never leave your devices readable."
    ),
    FaqItem(
      id: 1,
      question: "Why is a computer showing as offline?",
      answer:
        "Kettu needs to stay running on the computer (as the desktop app or background daemon), and the computer needs to stay awake. Turn on Prevent idle sleep under the computer's Remote access settings to keep it reachable."
    ),
    FaqItem(
      id: 2,
      question: "Which account do I sign in with?",
      answer:
        "The one on your own server. Sign in with the same account on your computers and here, and your computers show up by themselves."
    ),
    FaqItem(
      id: 3,
      question: "Can I add a headless Linux server or SSH host?",
      answer:
        "Yes. Add it over SSH from the desktop app on one of your computers, then sign that server in to the same account. It shows up at the top of Home."
    ),
  ]

  @State private var expandedFaq: Set<Int> = [0]

  var body: some View {
    Form {
      Section {
        ForEach(Self.faqs) { item in
          let isOpen = expandedFaq.contains(item.id)
          Button {
            withAnimation(.snappy(duration: 0.22)) {
              if isOpen { expandedFaq.remove(item.id) } else { expandedFaq.insert(item.id) }
            }
          } label: {
            VStack(alignment: .leading, spacing: 6) {
              HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(item.question)
                  .font(Typography.body)
                  .foregroundStyle(Palette.ink)
                  .multilineTextAlignment(.leading)
                  .frame(maxWidth: .infinity, alignment: .leading)
                Image(icon: isOpen ? .chevronUp : .chevronDown)
                  .font(Typography.icon(13, .semibold))
                  .foregroundStyle(Palette.faint)
              }
              if isOpen {
                Text(item.answer)
                  .font(Typography.scaled(14, relativeTo: .subheadline))
                  .foregroundStyle(Palette.ink2)
                  .lineSpacing(2)
                  .fixedSize(horizontal: false, vertical: true)
              }
            }
            .padding(.vertical, 3)
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
        }
      } header: {
        Text("Common questions")
      }

      Section {
        SetLink(.phoneReport(crash: false)) {
          SetRow(
            Text("Report a problem"), note: Text("Logs, crash reports or a computer's diagnostics"),
            lead: .icon(.bug)
          ) {}
        }
      } footer: {
        FormFootnoteMark { Text("You see what is in a report before it leaves this \(UIDevice.current.model).") }
      }
    }
    .formPage(Text("Help and feedback"))
  }
}

/// This app's release notes, one group per version, newest first and bundled with it; every
/// release on the website at the bottom.
struct WhatsNewView: View {
  @Environment(AppModel.self) private var app

  var body: some View {
    Form {
      ForEach(WhatsNew.releases, id: \.version) { release in
        Section {
          VStack(alignment: .leading, spacing: 7) {
            ForEach(Array(release.notes.enumerated()), id: \.offset) { _, note in
              HStack(alignment: .firstTextBaseline, spacing: 9) {
                Circle().fill(Palette.faint).frame(width: 4, height: 4).alignmentGuide(.firstTextBaseline) {
                  $0.height + 3
                }
                Text(note).fixedSize(horizontal: false, vertical: true)
              }
            }
          }
          .font(Typography.scaled(15, relativeTo: .subheadline))
          .lineSpacing(2)
          .formRowInsets(EdgeInsets(top: 11, leading: 14, bottom: 12, trailing: 14))
        } header: {
          Text(verbatim: release.version)
          Spacer(minLength: 8)
          Group {
            if release.version == AboutView.version {
              Text("\(release.date.formatted(.dateTime.month(.abbreviated).day())) · this version")
            } else {
              Text(release.date.formatted(.dateTime.month(.abbreviated).day()))
            }
          }
          .fontWeight(.regular)
        }
      }
      Section {
        Link(destination: app.account.changelogURL) {
          SetRow(Text("Every release"), lead: .icon(.list)) {
            HStack(spacing: 6) {
              Text(verbatim: "kettu.sh")
              Image(icon: .external).font(Typography.icon(15)).foregroundStyle(Palette.faint)
            }
          }
        }
      }
    }
    .formPage(Text("What's new"))
  }
}

/// The notes of the app's releases, newest first.
enum WhatsNew {
  struct Release {
    let version: String
    let date: Date
    let notes: [LocalizedStringResource]
  }

  static let releases: [Release] = [
    Release(
      version: "0.0.10", date: day(2026, 11, 23),
      notes: [
        "A new look on every screen, the same as the desktop's",
        "Requests are answered at the bottom of a session, or right on Home",
        "You: your account, your computers and this iPhone's settings, behind your picture",
        "The Overview, and pairing with a computer on the same Kettu account",
        "The Marketplace's community listings, and publishing your own",
        "Images, diagrams and formulas in replies",
        "Text size in Appearance, and the desktop's terms in Chinese",
      ]),
    Release(
      version: "0.0.9", date: day(2026, 11, 13),
      notes: [
        "A first launch in steps, from the account to notifications",
        "Pull requests and issues in replies show their state",
        "Artifacts filter by kind, agent and project, and pages open at desktop width",
        "Markdown files read rendered, with their source a tap away",
        "A tab for Routines",
        "Reply text is larger, and coming back to a computer no longer shows a drop",
      ]),
    Release(
      version: "0.0.8", date: day(2026, 11, 12),
      notes: [
        "Each step of connecting to a computer shows on its dot",
        "Home, sessions, settings, artifacts and usage redrawn in a native look",
        "Usage and the Marketplace redesigned",
      ]),
    Release(
      version: "0.0.6", date: day(2026, 11, 11),
      notes: [
        "The session page, the composer and its menus redesigned",
        "A computer's page and the pages under it redesigned",
      ]),
  ]

  private static func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
    Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: month, day: day)) ?? .distantPast
  }
}
