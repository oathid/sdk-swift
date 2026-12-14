import Foundation
import OathID

/// A secure store in the memory of the process, for tests. Do not use it in an app for
/// persons: the values do not stay after a restart of the app.
public final class InMemorySecureStore: SecureStore, @unchecked Sendable {
  private let lock = NSLock()
  private var values: [String: Data] = [:]

  public init() {}

  public func read(_ key: String) throws -> Data? {
    lock.withLock { values[key] }
  }

  public func write(_ value: Data, for key: String) throws {
    lock.withLock { values[key] = value }
  }

  public func delete(_ key: String) throws {
    lock.withLock { values[key] = nil }
  }

  /// The keys of the values in the store.
  public var keys: [String] {
    lock.withLock { Array(values.keys) }
  }
}
