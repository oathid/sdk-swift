import AuthenticationServices
import Foundation
import OathID
import OathIDTesting
import UIKit

/// The state of the sample app. The app shows the nodes of the current step with its
/// own screens. The SDK contains no UI.
@MainActor
final class AppModel: ObservableObject {
  @Published var flow: Flow?
  @Published var errorCode: String?
  @Published var traceID: String?
  @Published var signedIn = false
  @Published var subject: String?
  @Published var acr: String?
  /// The result of the last action, for example `refreshed` or `sessions:2`.
  @Published var status = ""
  @Published var busy = false

  let client: OathIDClient
  /// The client of the browser sign-in: a client with the redirect URI of the app.
  let browserClient: OathIDClient
  private let browserSession: SystemWebAuthenticationSession
  /// The passkey authenticator: the platform authenticator, or the software
  /// authenticator of OathIDTesting for the end-to-end tests on the simulator. An app for
  /// persons uses the platform authenticator only.
  let passkeys: any PasskeyAuthenticator

  /// The configuration comes from the launch environment, with the values of the test
  /// stack as the default.
  init(environment: [String: String] = ProcessInfo.processInfo.environment) {
    let issuer = URL(string: environment["OATHID_ISSUER"] ?? "http://localhost:8000")
    let configuration = OathIDConfiguration(
      // The default is a constant URL.
      issuer: issuer ?? URL(fileURLWithPath: "/"),
      clientID: environment["OATHID_CLIENT_ID"] ?? "cli_sample",
      scopes: ["openid", "email", "offline_access"],
      locale: environment["OATHID_LOCALE"] ?? "en")
    // A test gives each run its own Keychain service, thus each test starts without
    // tokens and without flows.
    let store = KeychainStore(service: environment["OATHID_STORE_SERVICE"] ?? "dev.oathid.sample")
    client = OathIDClient(configuration: configuration, store: store)
    var browserConfiguration = configuration
    browserConfiguration.clientID = environment["OATHID_BROWSER_CLIENT_ID"] ?? "cli_sample_browser"
    browserConfiguration.redirectURI = environment["OATHID_REDIRECT_URI"] ?? "dev.oathid.sample:/callback"
    browserClient = OathIDClient(configuration: browserConfiguration, store: store)
    browserSession = SystemWebAuthenticationSession(anchor: { AppModel.keyWindow() })
    if environment["OATHID_SOFTWARE_PASSKEYS"] == "1" {
      passkeys = SoftwarePasskeyAuthenticator()
    } else {
      passkeys = PlatformPasskeyAuthenticator(anchor: { AppModel.keyWindow() })
    }
  }

  /// The window of the app, for the system sheet of a passkey ceremony.
  private static func keyWindow() -> ASPresentationAnchor {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let windows = scenes.filter { $0.activationState == .foregroundActive }.flatMap(\.windows)
    return windows.first { $0.isKeyWindow } ?? windows.first ?? ASPresentationAnchor()
  }

  /// Reads the session and continues an active flow after a restart of the app.
  func load() async {
    await updateSession()
    for type in [FlowType.signIn, .registration, .recovery, .verification, .settings, .stepUp] {
      if let resumed = await run({ try await self.client.resume(type) }), let resumed {
        flow = resumed
        status = "resumed:\(type.rawValue)"
        return
      }
    }
  }

  func start(_ type: FlowType, options: FlowStartOptions = FlowStartOptions()) async {
    if let started = await run({ try await self.client.start(type, options: options) }) {
      flow = started
    }
  }

  func submit(_ values: SubmitValues) async {
    guard let current = flow else { return }
    if let next = await run({ try await self.client.submit(current, values: values) }) {
      await show(next)
    }
  }

  /// Does the ceremony of the passkey node, and sends its result.
  func passkey(_ node: PasskeyNode) async {
    guard let current = flow else { return }
    let authenticator = passkeys
    if let next = await run({
      try await self.client.submitPasskey(current, node: node, authenticator: authenticator)
    }) {
      await show(next)
    }
  }

  /// Signs in through the authorize endpoint in the system browser (RFC 8252).
  func browserSignIn() async {
    let browser = browserClient
    let session = browserSession
    let options = BrowserSignInOptions(ephemeral: true)
    if let credentials = await run({ try await browser.signInWithBrowser(options: options, session: session) }
    ) {
      signedIn = true
      subject = credentials.idToken?.subject
      acr = credentials.idToken?.acr
      status = "browser:signed-in"
    }
  }

  func cancel() async {
    guard let current = flow else { return }
    _ = await run({ try await self.client.cancel(current) })
    flow = nil
    status = "cancelled"
  }

  func refresh() async {
    if await run({ try await self.client.session.refresh() }) != nil {
      status = "refreshed"
      await updateSession()
    }
  }

  func listSessions() async {
    if let page = await run({ try await self.client.session.sessions() }) {
      status = "sessions:\(page.data.count)"
    }
  }

  func readSession() async {
    if let info = await run({ try await self.client.session.info() }) {
      status = "session:\(info.acr)"
    }
  }

  func signOut() async {
    let outcome = await client.signOut()
    flow = nil
    status = outcome == .complete ? "signed_out" : "signed_out_locally"
    await updateSession()
  }

  private func show(_ next: Flow) async {
    if next.result != nil {
      flow = nil
      status = "result:\(next.result?.type ?? "")"
      await updateSession()
    } else {
      flow = next
    }
  }

  private func updateSession() async {
    let credentials = try? await client.session.credentials()
    signedIn = credentials != nil
    subject = credentials?.idToken?.subject
    acr = credentials?.idToken?.acr
  }

  /// Runs an action of the SDK, and keeps the code and the trace ID of an error.
  private func run<T: Sendable>(_ action: @escaping @Sendable () async throws -> T) async -> T? {
    busy = true
    defer { busy = false }
    do {
      let value = try await action()
      errorCode = nil
      traceID = nil
      return value
    } catch let error as any OathIDError {
      errorCode = error.code
      traceID = error.traceID
    } catch {
      errorCode = "unknown_error"
    }
    return nil
  }
}
