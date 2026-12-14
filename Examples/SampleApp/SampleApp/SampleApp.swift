import OathID
import SwiftUI

@main
struct SampleApp: App {
  @StateObject private var model = AppModel()

  var body: some Scene {
    WindowGroup {
      ContentView()
        .environmentObject(model)
        .task { await model.load() }
    }
  }
}

/// The home screen: the state of the session and the actions.
struct ContentView: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    NavigationView {
      List {
        if let flow = model.flow {
          FlowSection(flow: flow)
        } else {
          Section("Flows") {
            action("Sign in", id: "start.sign_in") { await model.start(.signIn) }
            action("Register", id: "start.registration") { await model.start(.registration) }
            action("Sign in with the browser", id: "start.browser") { await model.browserSignIn() }
            action("Recover the account", id: "start.recovery") { await model.start(.recovery) }
            action("Verify an email address", id: "start.verification") { await model.start(.verification) }
            action("Account settings", id: "start.settings") { await model.start(.settings) }
            action("Step up to AAL2", id: "start.step_up") {
              await model.start(.stepUp, options: FlowStartOptions(acrValues: ["urn:oathid:aal2"]))
            }
          }
          Section("Session actions") {
            action("Read the session", id: "session.read") { await model.readSession() }
            action("Refresh the tokens", id: "session.refresh") { await model.refresh() }
            action("List the sessions", id: "session.list") { await model.listSessions() }
            action("Sign out", id: "session.sign_out") { await model.signOut() }
          }
        }
      }
      .navigationTitle("OathID Sample")
      .disabled(model.busy)
      // The state is always visible: the list makes its cells only near the visible
      // part, and the UI tests read these values after each action.
      .safeAreaInset(edge: .bottom) { StatusBar() }
    }
  }

  private func action(_ title: String, id: String, _ run: @escaping @MainActor () async -> Void) -> some View
  {
    Button(title) { Task { await run() } }.accessibilityIdentifier(id)
  }
}

/// The state of the session and of the last action.
struct StatusBar: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack {
        Text(model.signedIn ? "signed-in" : "signed-out").accessibilityIdentifier("session.state")
        Text(model.acr ?? "").accessibilityIdentifier("session.acr")
        // The UI tests wait for "idle" after each action.
        Text(model.busy ? "busy" : "idle").accessibilityIdentifier("busy")
      }
      Text(model.subject ?? "").accessibilityIdentifier("session.subject")
      Text(model.status).accessibilityIdentifier("status")
      if let code = model.errorCode {
        Text("\(code) \(model.traceID ?? "")").foregroundColor(.red).accessibilityIdentifier("error.code")
      }
    }
    .font(.caption)
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(8)
    .background(.bar)
  }
}
