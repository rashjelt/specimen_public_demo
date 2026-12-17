import HealthCore
import HealthData
import SwiftUI

/// The first screen (local-first plan step 4, text 4): with an account (the
/// Sign in form), without one, or the demo. A build with no server settings
/// never shows it: it opens the demo (`AppModel.demoOnly`).
struct SignInView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    NavigationStack {
      CardList {
        Section {
          NavigationLink("Use with an account") { SignInForm() }
            .accessibilityIdentifier("first.account")
        } footer: {
          CardFooter { Text("Your data gets backed up to the cloud.") }
        }
        Section {
          Button("Use without an account") { model.useWithoutAccount() }
            .accessibilityIdentifier("first.noAccount")
        } footer: {
          CardFooter { Text("Your data is only saved locally.") }
        }
        DemoSignInSection()
        // Delete all's phone part left folders (audit-delete-all plan, 4a).
        if model.deleteFilesStayed {
          Section {
          } footer: {
            CardFooter { Text(BackupStatus.deleteFilesStayed).foregroundStyle(.red) }
          }
        }
      }
      .navigationTitle(AppBuild.name)
    }
  }
}

/// Email and password (no email links). The fields are marked for iCloud
/// Keychain, so Face ID can fill them. From the first screen, and from
/// Settings without an account.
struct SignInForm: View {
  @Environment(AppModel.self) private var model
  @State private var email = ""
  @State private var password = ""
  @State private var showPassword = false
  @State private var busy = false
  @State private var error: String?
  @FocusState private var focus: Field?

  enum Field { case email, password }

  var body: some View {
    CardList {
      Section {
        TextField("Email", text: $email)
          .textContentType(.username)
          .keyboardType(.emailAddress)
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
          .focused($focus, equals: .email)
          .submitLabel(.next)
          .onSubmit { focus = .password }
        HStack {
          // Shown as plain text on request: a secure field takes no paste
          // in the Simulator and can type other characters than a
          // non-US Mac keyboard shows.
          Group {
            if showPassword {
              TextField("Password", text: $password)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            } else {
              SecureField("Password", text: $password)
            }
          }
          .textContentType(.password)
          .focused($focus, equals: .password)
          .submitLabel(.go)
          .onSubmit(signIn)
          Button {
            showPassword.toggle()
          } label: {
            Image(systemName: showPassword ? "eye.slash" : "eye")
              .foregroundStyle(.secondary)
          }
          .buttonStyle(.plain)
          .accessibilityLabel(showPassword ? "Hide password" : "Show password")
        }
      } footer: {
        CardFooter {
          if let error {
            Text(error).foregroundStyle(.red)
          }
        }
      }
      Section {
        Button(action: signIn) {
          HStack {
            Text(model.restoringCloud ? "Restoring the backup…" : busy ? "Signing in…" : "Sign in")
            if busy || model.restoringCloud { Spacer(); ProgressView() }
          }
        }
        .disabled(busy || model.restoringCloud || email.isEmpty || password.isEmpty)
        .accessibilityIdentifier("signIn.button")
      }
    }
    .inlineTitle("Sign in")
    .recoveryCodeSheet(shownHere: { !$0 })
    .onChange(of: model.signInFailure, initial: true) { _, failure in
      guard let failure else { return }
      error = failure
      model.signInFailure = nil
    }
  }

  private func signIn() {
    guard !busy, !email.isEmpty, !password.isEmpty else { return }
    busy = true
    error = nil
    Task {
      do {
        try await model.signIn(email: email.trimmingCharacters(in: .whitespaces), password: password)
      } catch {
        self.error = Self.message(error)
      }
      busy = false
    }
  }

  static func message(_ error: Error) -> String {
    if error is URLError { return "No connection. Signing in needs the internet once." }
    if let http = error as? CloudHTTPError {
      return "Signing in didn't finish: \((500..<600).contains(http.status) ? BackupStatus.Reason.server : .refused).text)."
    }
    let text = error.localizedDescription
    if text.localizedCaseInsensitiveContains("invalid login") { return "Wrong email or password." }
    return text
  }
}

/// The recovery code screen (text 25): a cloud backup the Keychain's key
/// can't open. Restore, or Cancel (signed out again, nothing replaced).
struct RecoveryCodeEntry: View {
  @Environment(AppModel.self) private var model
  @State private var code = ""
  @State private var busy = false
  @State private var error: String?

  var body: some View {
    NavigationStack {
      CardList {
        Section {
          TextField("Recovery code", text: $code)
            .textInputAutocapitalization(.characters)
            .autocorrectionDisabled()
            .font(.base.monospaced())
            .accessibilityIdentifier("recovery.field")
        } footer: {
          CardFooter {
            if let error { Text(error).foregroundStyle(.red) }
          }
        }
        Section {
          Button(action: restore) {
            HStack {
              Text(busy ? "Restoring the backup…" : "Restore")
              if busy { Spacer(); ProgressView() }
            }
          }
          .disabled(busy || code.isEmpty)
          .accessibilityIdentifier("recovery.restore")
        }
      }
      .inlineTitle("Recovery code")
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { Task { await model.cancelCode() } }
            .disabled(busy)
        }
      }
    }
    .interactiveDismissDisabled()
  }

  private func restore() {
    busy = true
    error = nil
    Task {
      error = await model.openWithCode(code)
      busy = false
    }
  }
}

extension View {
  /// The recovery code screen as a sheet, from where signing in was: the
  /// Sign in form (`shownHere(false)`: the session isn't showing yet) or the
  /// tabs (`shownHere(true)`: after the sign-in question).
  func recoveryCodeSheet(shownHere: @escaping (_ sessionShowing: Bool) -> Bool) -> some View {
    modifier(RecoveryCodeSheet(shownHere: shownHere))
  }
}

extension View {
  /// Signed in to an account that has a backup, on a phone with data: keep
  /// the phone's data or use the backup; nothing is uploaded until then. A
  /// backup that couldn't be put on the phone is said, then asked again.
  func signInQuestion(_ session: UserSession) -> some View {
    modifier(SignInQuestion(session: session))
  }
}

private struct SignInQuestion: ViewModifier {
  let session: UserSession
  @Environment(AppModel.self) private var model

  func body(content: Content) -> some View {
    content
      .alert(
        model.signInQuestion.map(BackupStatus.signInQuestion) ?? "",
        isPresented: Binding(
          get: { model.signInQuestion != nil && model.restoreFailure == nil }, set: { if !$0 { model.signInQuestion = nil } })
      ) {
        Button("Use the backup") { Task { await model.useCloudBackup(session) } }
        Button("Keep this phone's data") { model.keepPhoneData(session) }
      }
      .alert(
        model.restoreFailure ?? "",
        isPresented: Binding(get: { model.restoreFailure != nil }, set: { if !$0 { model.restoreFailure = nil } })
      ) {
        Button("OK") { model.signInQuestion = model.backupDate }
      }
      .recoveryCodeSheet(shownHere: { $0 })
  }
}

private struct RecoveryCodeSheet: ViewModifier {
  let shownHere: (Bool) -> Bool
  @Environment(AppModel.self) private var model

  func body(content: Content) -> some View {
    content.sheet(
      item: Binding(
        get: { model.needsCode.flatMap { shownHere(model.isOpen($0.session)) ? $0 : nil } },
        // Closed only by Restore or Cancel (interactive dismiss is off).
        set: { _ in })
    ) { _ in RecoveryCodeEntry() }
  }
}
