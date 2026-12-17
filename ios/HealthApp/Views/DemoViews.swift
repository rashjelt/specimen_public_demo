// Demo mode's screens (docs/demo-mode-plan.md, step 1): its section on the
// sign-in screen and Settings → Developer, the screen while a demo is made
// at an app start or from Settings, and the screen when a demo-only build's
// couldn't be made.
import SwiftUI

/// Last on the first screen: "Try out a demo of the app".
struct DemoSignInSection: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    let making = if case .makingDemo = model.phase { true } else { false }
    Section {
      Button {
        model.startDemo(fromButton: true)
      } label: {
        HStack {
          Text(making ? "Making the demo…" : "Try out a demo of the app")
          if making { Spacer(); ProgressView() }
        }
      }
      .disabled(making)
      .accessibilityIdentifier("signIn.demo")
    } footer: {
      if let error = model.demoError { CardFooter { Text(error).foregroundStyle(.red) } }
    }
  }
}

/// Settings → Developer (not in the demo): the demo over the phone's data,
/// until Leave the demo or the app closes. Not while a sign-in or restore question is open.
/// Its own screen since 2026-11-25; `close` closes the Settings sheet.
struct DeveloperSection: View {
  let close: () -> Void
  @Environment(AppModel.self) private var model

  var body: some View {
    SettingsCard {
      Button("Try out a demo of the app") {
        close()
        model.enterDemo()
      }
      .disabled(!model.canEnterDemo)
      .accessibilityIdentifier("settings.demo")
    }
  }
}

/// An app start in the demo: its year is made again, up to today.
struct DemoMakingView: View {
  var body: some View {
    VStack(spacing: 12) {
      ProgressView()
      Text("Making the demo…").foregroundStyle(.secondary)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    // As the failure screen it swaps with on Try again, so nothing flashes white.
    .background(Theme.background)
  }
}

/// A demo-only build whose demo couldn't be made: it has no first screen to
/// show the reason on, so this takes its place.
struct DemoFailedView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    ContentUnavailableView {
      Label("The demo couldn't be made.", systemImage: "exclamationmark.triangle")
    } description: {
      if let error = model.demoError { Text(error) }
    } actions: {
      TryAgainButton(id: "demo.tryAgain") { model.startDemo(fromButton: false) }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Theme.background)
  }
}

/// A whole screen that can't show (DESIGN.md): its plain Try again, here
/// and on "The app couldn't open its data." (`RootView`).
struct TryAgainButton: View {
  let id: String
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      // A 44 pt tap area around the plain words.
      Text("Try again").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
    }
    .accessibilityIdentifier(id)
  }
}
