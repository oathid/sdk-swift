import Foundation
import Testing

@testable import OathID

/// The error model of the SDK plan, section 5.5.
@Suite("Error model")
struct ErrorModelTests {
  private func submitError(_ response: MockResponse) async throws -> any Error {
    let transport = MockTransport()
    transport.always("POST", "/v1/flows", .json(201, Fixtures.flow(flowToken: "ft")))
    transport.always("POST", "/v1/flows/flw_01/submit", response)
    let oathid = OathIDClient(
      configuration: Fixtures.configuration, store: MemoryStore(), transport: transport, logSink: NoLogSink())
    let flow = try await oathid.start(.signIn)
    do {
      _ = try await oathid.submit(flow, values: ["identifier": "a@example.com"])
    } catch {
      return error
    }
    Issue.record("No error.")
    return ClientError(.invalidState)
  }

  @Test func stepMismatch() async throws {
    let error = try await submitError(.problem(409, code: "step_mismatch"))
    let typed = try #require(error as? StepMismatchError)
    #expect(typed.code == "step_mismatch")
    #expect(typed.traceID == "srv-trace")
  }

  @Test func flowExpired() async throws {
    let error = try await submitError(.problem(410, code: "flow_expired"))
    #expect(error is FlowExpiredError)
  }

  @Test func flowExpiredWithoutACode() async throws {
    let error = try await submitError(.empty(410))
    #expect(error is FlowExpiredError)
  }

  @Test func rateLimitedWithSeconds() async throws {
    let error = try await submitError(.problem(429, code: "rate_limited", headers: ["Retry-After": "120"]))
    let typed = try #require(error as? RateLimitedError)
    #expect(typed.retryAfter == 120)
  }

  @Test func rateLimitedWithAnHTTPDate() async throws {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(identifier: "GMT")
    formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
    let date = formatter.string(from: Date().addingTimeInterval(60))
    let error = try await submitError(.problem(429, code: "rate_limited", headers: ["Retry-After": date]))
    let typed = try #require(error as? RateLimitedError)
    #expect((55...61).contains(typed.retryAfter ?? 0))
  }

  @Test func emailCodeLocked() async throws {
    let error = try await submitError(
      .problem(429, code: "email_code_locked", headers: ["Retry-After": "900"]))
    let typed = try #require(error as? EmailCodeLockedError)
    #expect(typed.retryAfter == 900)
  }

  @Test func reauthenticationRequired() async throws {
    let error = try await submitError(
      .problem(403, code: "reauthentication_required", extra: #","max_age":900"#))
    let typed = try #require(error as? ReauthenticationRequiredError)
    #expect(typed.maxAge == 900)
  }

  @Test func otherProblem() async throws {
    let error = try await submitError(.problem(403, code: "first_party_required"))
    let typed = try #require(error as? ProblemError)
    #expect(typed.code == "first_party_required")
    #expect(typed.status == 403)
  }

  @Test func badRequestProblemIsAnError() async throws {
    let error = try await submitError(.problem(400, code: "invalid_request"))
    #expect((error as? ProblemError)?.code == "invalid_request")
  }

  @Test func responseWithoutAProblemUsesTheStatus() async throws {
    let error = try await submitError(
      MockResponse(status: 502, headers: ["Content-Type": "text/html"], body: Data("<html>".utf8)))
    let typed = try #require(error as? ProblemError)
    #expect(typed.code == "http_502")
    // The trace ID of the request, because the response has none.
    #expect(typed.traceID?.count == 32)
  }

  @Test func networkError() async throws {
    let transport = MockTransport()
    transport.always("POST", "/v1/flows") { _ in throw URLError(.notConnectedToInternet) }
    let oathid = OathIDClient(
      configuration: Fixtures.configuration, store: MemoryStore(), transport: transport, logSink: NoLogSink())
    await #expect {
      try await oathid.start(.signIn)
    } throws: { error in
      (error as? NetworkError)?.urlErrorCode == .notConnectedToInternet
        && (error as? NetworkError)?.traceID?.count == 32
    }
  }

  @Test func eachErrorHasACodeAndATraceID() {
    let problem = Problem(status: 400, code: "x", traceID: "t")
    let errors: [any OathIDError] = [
      ProblemError(status: 400, problem: problem, fallbackTraceID: nil),
      StepMismatchError(code: "step_mismatch", traceID: "t", status: 409, problem: problem),
      FlowExpiredError(code: "flow_expired", traceID: "t", status: 410, problem: problem),
      RateLimitedError(code: "rate_limited", traceID: "t", status: 429, retryAfter: 1, problem: problem),
      EmailCodeLockedError(
        code: "email_code_locked", traceID: "t", status: 429, retryAfter: 1, problem: problem),
      ReauthenticationRequiredError(
        code: "reauthentication_required", traceID: "t", status: 403, maxAge: 1, problem: problem),
      SessionEndedError(code: "invalid_grant", traceID: "t", status: 400),
      StepUpRequiredError(acrValues: ["a"], maxAge: nil, traceID: "t"),
      NetworkError(traceID: "t", urlErrorCode: nil),
    ]
    let codes = errors.map(\.code)
    #expect(
      codes == [
        "x", "step_mismatch", "flow_expired", "rate_limited", "email_code_locked",
        "reauthentication_required",
        "invalid_grant", "insufficient_user_authentication", "network_error",
      ])
    #expect(errors.allSatisfy { $0.traceID == "t" })
    #expect(PasskeyError(.cancelled).code == "passkey_cancelled")
  }
}
