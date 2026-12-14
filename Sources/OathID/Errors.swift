import Foundation

/// The protocol of each error of the SDK.
///
/// ``code`` is a stable string. Use it in the logic of the app, never a text.
/// ``traceID`` is the trace ID of the request: the `trace_id` of the problem, else the
/// trace ID of the `traceparent` header that the SDK sent. Show it as a reference for
/// support.
public protocol OathIDError: Error, Sendable {
  var code: String { get }
  var traceID: String? { get }
  /// The HTTP status of the response, or `nil` for an error without a response.
  var status: Int? { get }
}

extension OathIDError {
  public var status: Int? { nil }
}

/// The server returned a problem (RFC 9457) or an OAuth error that the SDK has no
/// other type for.
public struct ProblemError: OathIDError, CustomStringConvertible {
  public let httpStatus: Int
  public var status: Int? { httpStatus }
  public let problem: Problem
  public let code: String
  public let traceID: String?

  init(status: Int, problem: Problem, fallbackTraceID: String?) {
    self.httpStatus = status
    self.problem = problem
    self.code = problem.code ?? "http_\(status)"
    self.traceID = problem.traceID ?? fallbackTraceID
  }

  public var description: String { "ProblemError(\(httpStatus), \(code))" }
}

/// `409 step_mismatch`: the step of the submit is not the current step. Read the flow
/// again with ``OathIDClient/reload(_:)``.
public struct StepMismatchError: OathIDError {
  public let code: String
  public let traceID: String?
  public let status: Int?
  public let problem: Problem
}

/// `410 flow_expired`: the flow expired. Start a new flow.
public struct FlowExpiredError: OathIDError {
  public let code: String
  public let traceID: String?
  public let status: Int?
  public let problem: Problem
}

/// `429 rate_limited`: the risk engine or a rate limit stopped the request.
public struct RateLimitedError: OathIDError {
  public let code: String
  public let traceID: String?
  public let status: Int?
  /// The wait time from the `Retry-After` header, in seconds, if the server sent it.
  public let retryAfter: Int?
  public let problem: Problem
}

/// `429 email_code_locked`: too many incorrect email codes for the address. Release 0.1
/// of the server only. A passkey sign-in stays possible.
public struct EmailCodeLockedError: OathIDError {
  public let code: String
  public let traceID: String?
  public let status: Int?
  /// The wait time from the `Retry-After` header, in seconds, if the server sent it.
  public let retryAfter: Int?
  public let problem: Problem
}

/// `403 reauthentication_required`: the request needs a recent sign-in. Start a
/// `step_up` flow with ``maxAge``.
public struct ReauthenticationRequiredError: OathIDError {
  public let code: String
  public let traceID: String?
  public let status: Int?
  /// The `max_age` member of the problem, in seconds, if the server sent it.
  public let maxAge: Int?
  public let problem: Problem
}

/// The session ended: the refresh failed with `invalid_grant`, or the server refused the
/// access token and the refresh. Then the SDK removed the tokens from the store: start a
/// new sign-in. For `invalid_grant` of an authorization code (a sign-in or a step-up),
/// the SDK keeps the tokens of an earlier session.
///
/// ``code`` is the code of the server response, for example `invalid_grant` or
/// `unauthenticated`, or a code of the SDK: `no_session` (the app is not signed in),
/// `no_refresh_token` (the session has no refresh token) or `signed_out` (a sign-out
/// occurred during the request).
public struct SessionEndedError: OathIDError {
  public let code: String
  public let traceID: String?
  public let status: Int?

  public init(code: String, traceID: String? = nil, status: Int? = nil) {
    self.code = code
    self.traceID = traceID
    self.status = status
  }
}

/// An API of the enterprise returned the challenge `insufficient_user_authentication`
/// of RFC 9470. Start a step-up with ``acrValues`` and ``maxAge``.
public struct StepUpRequiredError: OathIDError {
  public let code = "insufficient_user_authentication"
  public let traceID: String?
  public let status: Int?
  /// The `acr_values` of the challenge, in the sequence of preference.
  public let acrValues: [String]
  /// The `max_age` of the challenge, in seconds.
  public let maxAge: Int?

  public init(acrValues: [String], maxAge: Int?, traceID: String? = nil, status: Int? = 401) {
    self.acrValues = acrValues
    self.maxAge = maxAge
    self.traceID = traceID
    self.status = status
  }
}

/// The request did not get a response, for example because the network is down.
public struct NetworkError: OathIDError {
  public let code = "network_error"
  public let traceID: String?
  /// The `URLError` code of the failure, if there is one.
  public let urlErrorCode: URLError.Code?
}

/// A passkey ceremony did not complete.
public struct PasskeyError: OathIDError {
  /// The cause of a passkey error.
  public enum Code: String, Sendable {
    /// The device or the app cannot do passkey ceremonies.
    case unsupported = "passkey_unsupported"
    /// The person cancelled the ceremony.
    case cancelled = "passkey_cancelled"
    /// The app stopped the ceremony.
    case aborted = "passkey_aborted"
    /// The authenticator has a credential of the excluded list.
    case exists = "passkey_exists"
    /// The relying party ID or the associated domain is not correct.
    case security = "passkey_security"
    /// The options of the node are not correct.
    case invalidOptions = "passkey_invalid_options"
    /// The ceremony failed for a different cause.
    case failed = "passkey_failed"
  }

  public let reason: Code
  public var code: String { reason.rawValue }
  public let traceID: String? = nil

  public init(_ reason: Code) {
    self.reason = reason
  }
}

/// The SDK found a problem in a response or in its own state.
public struct ClientError: OathIDError, CustomStringConvertible {
  /// The cause of a client error.
  public enum Code: String, Sendable {
    /// The response has a body that the SDK cannot decode.
    case invalidResponse = "invalid_response"
    /// The flow has no current step.
    case noStep = "no_step"
    /// The SDK has no stored state for the flow, for example after a sign-out.
    case flowNotFound = "flow_not_found"
    /// The `state` of the response is not the `state` of the request.
    case stateMismatch = "state_mismatch"
    /// The `nonce` of the ID token is not the `nonce` of the request.
    case nonceMismatch = "nonce_mismatch"
    /// The issuer of a response is not the configured issuer.
    case issuerMismatch = "issuer_mismatch"
    /// The ID token is not valid.
    case invalidIDToken = "id_token_invalid"
    /// The secure store did not read or write a value.
    case storeFailed = "store_failed"
    /// The random source of the platform did not give bytes.
    case randomFailed = "random_failed"
    /// The request is not possible in this state, for example a refresh without a
    /// refresh token.
    case invalidState = "invalid_state"
    /// The configuration of the client is not correct.
    case invalidConfiguration = "invalid_configuration"
    /// The browser sign-in did not complete.
    case browserCancelled = "browser_cancelled"
    /// The browser sign-in failed for a different cause.
    case browserFailed = "browser_failed"
  }

  public let reason: Code
  public var code: String { reason.rawValue }
  public let traceID: String?

  public init(_ reason: Code, traceID: String? = nil) {
    self.reason = reason
    self.traceID = traceID
  }

  public var description: String { "ClientError(\(code))" }
}

enum ErrorMapping {
  /// The typed error for a response that is not a success.
  static func error(status: Int, body: Data, headers: [AnyHashable: Any], fallbackTraceID: String?)
    -> any OathIDError
  {
    var problem = (try? JSONDecoder().decode(Problem.self, from: body)).flatMap { $0.isProblem ? $0 : nil }
    if problem == nil, let oauth = try? JSONDecoder().decode(OAuthErrorBody.self, from: body) {
      problem = Problem(status: status, code: oauth.error, traceID: nil)
    }
    let resolved = problem ?? Problem(status: status, code: nil, traceID: nil)
    let traceID = resolved.traceID ?? fallbackTraceID
    let retryAfter = RetryAfter.seconds(header(headers, "Retry-After"))
    // The code of the response, else "http_" and the status (contract vectors).
    let code = resolved.code ?? "http_\(status)"
    switch resolved.code {
    case "step_mismatch":
      return StepMismatchError(code: code, traceID: traceID, status: status, problem: resolved)
    case "flow_expired":
      return FlowExpiredError(code: code, traceID: traceID, status: status, problem: resolved)
    case "reauthentication_required":
      return ReauthenticationRequiredError(
        code: code, traceID: traceID, status: status, maxAge: resolved.maxAge, problem: resolved)
    case "email_code_locked":
      return EmailCodeLockedError(
        code: code, traceID: traceID, status: status, retryAfter: retryAfter, problem: resolved)
    case "rate_limited":
      return RateLimitedError(
        code: code, traceID: traceID, status: status, retryAfter: retryAfter, problem: resolved)
    case nil where status == 410:
      return FlowExpiredError(code: code, traceID: traceID, status: status, problem: resolved)
    case nil where status == 429:
      return RateLimitedError(
        code: code, traceID: traceID, status: status, retryAfter: retryAfter, problem: resolved)
    default:
      return ProblemError(status: status, problem: resolved, fallbackTraceID: fallbackTraceID)
    }
  }

  /// The typed error for a response of the token endpoint (RFC 6749, section 5.2):
  /// `invalid_grant` gives ``SessionEndedError``.
  static func tokenError(status: Int, body: Data, headers: [AnyHashable: Any], fallbackTraceID: String?)
    -> any OathIDError
  {
    let error = self.error(status: status, body: body, headers: headers, fallbackTraceID: fallbackTraceID)
    if error.code == "invalid_grant" {
      return SessionEndedError(code: "invalid_grant", traceID: error.traceID, status: status)
    }
    return error
  }

  /// The value of a header, with a name that ignores the case.
  static func header(_ headers: [AnyHashable: Any], _ name: String) -> String? {
    for (key, value) in headers {
      if let key = key as? String, key.caseInsensitiveCompare(name) == .orderedSame {
        return value as? String
      }
    }
    return nil
  }
}

/// The error body of an OAuth endpoint (RFC 6749, section 5.2).
struct OAuthErrorBody: Decodable {
  let error: String
}

/// The `Retry-After` header: a number of seconds or an HTTP date (RFC 9110).
enum RetryAfter {
  static func seconds(_ value: String?, now: Date = Date()) -> Int? {
    guard let value = value?.trimmingCharacters(in: .whitespaces), !value.isEmpty else { return nil }
    if value.allSatisfy(\.isASCII), value.allSatisfy(\.isNumber) {
      return Int(value)
    }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(identifier: "GMT")
    formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
    guard let date = formatter.date(from: value) else { return nil }
    return max(0, Int((date.timeIntervalSince(now)).rounded(.up)))
  }
}
