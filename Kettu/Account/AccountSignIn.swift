import AuthenticationServices
import KettuKit
import SwiftUI

extension View {
  /// The sign-in, wherever it is started: a server of the user's own, or Kettu's website. `done` gets
  /// how it ended once it did; a sheet the user closed says nothing.
  func accountSignIn(isPresented: Binding<Bool>, done: @escaping (AccountStatus) -> Void = { _ in }) -> some View {
    sheet(isPresented: isPresented) { AccountSignInSheet(done: done) }
  }
}

/// Signs in to the server a computer keeps the account on, with its address, email and password. What
/// went wrong shows in place, so nothing is typed twice.
private struct AccountSignInSheet: View {
  let done: (AccountStatus) -> Void
  @Environment(AppModel.self) private var app
  @Environment(\.dismiss) private var dismiss
  @Environment(\.webAuthenticationSession) private var webAuthenticationSession
  @State private var address = CloudServices.lastServer
  @State private var email = CloudServices.lastEmail
  @State private var password = ""
  @State private var notice: String?
  @State private var working: Task<Void, Never>?
  @FocusState private var focused: Field?

  private enum Field { case address, email, password }

  private var ready: Bool { !address.isEmpty && !email.isEmpty && !password.isEmpty && working == nil }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          TextField("Server address", text: $address, prompt: Text("Server address, such as account.example.com"))
            .keyboardType(.URL)
            .textContentType(.URL)
            .focused($focused, equals: .address)
            .submitLabel(.next)
            .onSubmit { focused = .email }
          TextField("Email", text: $email)
            .keyboardType(.emailAddress)
            .textContentType(.username)
            .focused($focused, equals: .email)
            .submitLabel(.next)
            .onSubmit { focused = .password }
          SecureField("Password", text: $password)
            .textContentType(.password)
            .focused($focused, equals: .password)
            .submitLabel(.go)
            .onSubmit(signIn)
        } footer: {
          FormFootnoteMark {
            if let notice {
              Text(verbatim: notice).foregroundStyle(Palette.danger)
            } else {
              Text("The account you made on your computer. Its computers connect by themselves once you sign in.")
            }
          }
        }
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .disabled(working != nil)
        Section {
          Button(action: signIn) {
            if working != nil { ProgressView().controlSize(.small).tint(Palette.primaryInk) } else { Text("Sign in") }
          }
          .buttonStyle(.primary(.large, fill: true))
          .disabled(!ready)
          .formBareRow()
          Button("Sign in with kettu.sh instead", action: useWebsite)
            .buttonStyle(.ghost(.large, fill: true))
            .disabled(working != nil)
            .formBareRow()
        }
      }
      .formPage(Text("Sign in"))
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
      }
    }
    .kettuProtectedSurface()
    .interactiveDismissDisabled(working != nil)
    .onAppear { focused = address.isEmpty ? .address : email.isEmpty ? .email : .password }
    .onDisappear { if working != nil { app.cancelSignIn() } }
  }

  private func signIn() {
    guard ready else { return }
    guard let server = AccountService.ownServer(from: address) else {
      notice = String(localized: "Enter the server's address, starting with https unless it is on your own network.")
      focused = .address
      return
    }
    run(.server(server, email: email, password: password)) { CloudServices.remember(server: server, email: email) }
  }

  private func useWebsite() { run(.website(webAuthenticationSession)) }

  private func run(_ way: AppModel.SignInWay, signedIn: @escaping () -> Void = {}) {
    notice = nil
    working = Task {
      let status = await app.signIn(way)
      working = nil
      switch status {
      case .signedIn:
        signedIn()
        password = ""
        dismiss()
        done(status)
      // The website's list of devices is a step of its own where the sign-in was started.
      case .signedOut(_, .deviceLimit?):
        dismiss()
        done(status)
      case .signedOut(_, let failure?):
        notice =
          switch (way, failure) {
          case (.server, .network):
            String(localized: "Couldn't reach this server. Check the address and your connection, then try again.")
          case (.server, .service): String(localized: "This server couldn't finish signing you in. Try again.")
          default: failure.notice
          }
        if failure == .password { focused = .password }
      default: break
      }
    }
  }
}
