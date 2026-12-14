import Foundation
import os

/// A log event of the SDK.
///
/// The SDK logs only the values of ``Field``: IDs, names, status codes and error codes.
/// The logs contain no personal data, no codes and no tokens (record 0020, o11y item
/// 3). Thus a log sink can send the events to any log system.
public struct LogEvent: Sendable, Hashable, CustomStringConvertible {
  /// The level of an event.
  public enum Level: String, Sendable {
    case debug, info, error
  }

  /// A field of an event. Each case holds only a value that is not secret and not
  /// personal data.
  public enum Field: Sendable, Hashable {
    /// The HTTP method of a request.
    case method(String)
    /// The path of a request, without the query.
    case path(String)
    /// The HTTP status of a response.
    case status(Int)
    /// The ID of a flow (prefix `flw_`).
    case flowID(String)
    /// The type of a flow.
    case flowType(String)
    /// The name of a step.
    case step(String)
    /// The type of a result.
    case result(String)
    /// The stable code of an error.
    case errorCode(String)
    /// The trace ID of a request.
    case traceID(String)
    /// A duration in milliseconds.
    case milliseconds(Int)

    /// The name and the value of the field.
    public var pair: (name: String, value: String) {
      switch self {
      case .method(let value): ("method", value)
      case .path(let value): ("path", value)
      case .status(let value): ("status", String(value))
      case .flowID(let value): ("flow_id", value)
      case .flowType(let value): ("flow_type", value)
      case .step(let value): ("step", value)
      case .result(let value): ("result", value)
      case .errorCode(let value): ("error_code", value)
      case .traceID(let value): ("trace_id", value)
      case .milliseconds(let value): ("ms", String(value))
      }
    }
  }

  public let level: Level
  /// The name of the event, for example `flow.started`.
  public let name: String
  public let fields: [Field]

  public init(level: Level, name: String, fields: [Field]) {
    self.level = level
    self.name = name
    self.fields = fields
  }

  /// The event as one line: the name, then each field as `name=value`.
  public var description: String {
    ([name] + fields.map { "\($0.pair.name)=\($0.pair.value)" }).joined(separator: " ")
  }
}

/// A receiver of the log events of the SDK.
public protocol LogSink: Sendable {
  func log(_ event: LogEvent)
}

/// The default log sink: the unified logging system of Apple, with the subsystem
/// `dev.oathid.sdk`.
public struct OSLogSink: LogSink {
  private let logger = Logger(subsystem: "dev.oathid.sdk", category: "OathID")

  public init() {}

  public func log(_ event: LogEvent) {
    let line = event.description
    switch event.level {
    case .debug: logger.debug("\(line, privacy: .public)")
    case .info: logger.info("\(line, privacy: .public)")
    case .error: logger.error("\(line, privacy: .public)")
    }
  }
}

/// A log sink that ignores all events.
public struct NoLogSink: LogSink {
  public init() {}
  public func log(_ event: LogEvent) {}
}

extension LogSink {
  func debug(_ name: String, _ fields: LogEvent.Field...) {
    log(LogEvent(level: .debug, name: name, fields: fields))
  }

  func info(_ name: String, _ fields: LogEvent.Field...) {
    log(LogEvent(level: .info, name: name, fields: fields))
  }

  func error(_ name: String, _ fields: LogEvent.Field...) {
    log(LogEvent(level: .error, name: name, fields: fields))
  }
}
