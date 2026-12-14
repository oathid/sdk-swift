import Foundation

/// A problem of the server (RFC 9457), with the members `code` and `trace_id`.
public struct Problem: Sendable, Hashable, Decodable {
  public let type: String?
  public let title: String?
  public let status: Int?
  public let detail: String?
  public let instance: String?
  /// A stable code, for example `flow_expired`.
  public let code: String?
  public let traceID: String?
  /// The field errors of a validation problem.
  public let errors: [FieldError]
  /// Only in the problem `reauthentication_required`: the maximum age of the last
  /// authentication, in seconds.
  public let maxAge: Int?
  /// The JSON object of the problem, with all extension members.
  public let json: JSONValue

  /// A field error of a validation problem.
  public struct FieldError: Sendable, Hashable, Decodable {
    /// A JSON Pointer (RFC 6901) to the field.
    public let pointer: String
    public let code: String
    public let detail: String?
  }

  enum CodingKeys: String, CodingKey {
    case type, title, status, detail, instance, code, errors
    case traceID = "trace_id"
    case maxAge = "max_age"
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    type = try? container.decodeIfPresent(String.self, forKey: .type)
    title = try? container.decodeIfPresent(String.self, forKey: .title)
    status = try? container.decodeIfPresent(Int.self, forKey: .status)
    detail = try? container.decodeIfPresent(String.self, forKey: .detail)
    instance = try? container.decodeIfPresent(String.self, forKey: .instance)
    code = try? container.decodeIfPresent(String.self, forKey: .code)
    traceID = try? container.decodeIfPresent(String.self, forKey: .traceID)
    errors = (try? container.decodeIfPresent([FieldError].self, forKey: .errors)) ?? []
    maxAge = try? container.decodeIfPresent(Int.self, forKey: .maxAge)
    json = (try? JSONValue(from: decoder)) ?? .object([:])
  }

  init(status: Int, code: String?, traceID: String?) {
    self.type = nil
    self.title = nil
    self.status = status
    self.detail = nil
    self.instance = nil
    self.code = code
    self.traceID = traceID
    self.errors = []
    self.maxAge = nil
    var object: [String: JSONValue] = ["status": .number(Double(status))]
    if let code { object["code"] = .string(code) }
    if let traceID { object["trace_id"] = .string(traceID) }
    self.json = .object(object)
  }

  /// True if the JSON object has the form of a problem.
  var isProblem: Bool {
    code != nil || title != nil || (type != nil && status != nil)
  }
}
