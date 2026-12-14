import Foundation

/// W3C Trace Context (record 0020, o11y item 4). The SDK sends `traceparent` on each
/// request. All requests of one flow have the same trace ID.
enum Trace {
  /// A new trace ID: 16 random bytes as 32 lowercase hex digits, not all zero.
  static func newTraceID() -> String {
    hex(nonZeroBytes(16))
  }

  /// The `traceparent` header for the trace ID, with a new parent ID.
  static func traceparent(traceID: String) -> String {
    "00-\(traceID)-\(hex(nonZeroBytes(8)))-01"
  }

  private static func nonZeroBytes(_ count: Int) -> [UInt8] {
    while true {
      var generator = SystemRandomNumberGenerator()
      let bytes = (0..<count).map { _ in UInt8.random(in: 0...255, using: &generator) }
      if bytes.contains(where: { $0 != 0 }) { return bytes }
    }
  }

  private static func hex(_ bytes: [UInt8]) -> String {
    bytes.map { byte in
      let text = String(byte, radix: 16)
      return byte < 16 ? "0" + text : text
    }.joined()
  }
}
