import Foundation

enum DeviceLocale {
  /// The first preferred language of the device as a BCP 47 tag (record 0020, i18n
  /// item 1), with a maximum of 35 characters. `nil` if the device has none.
  static func preferred(_ languages: [String] = Locale.preferredLanguages) -> String? {
    guard let first = languages.first, !first.isEmpty, first.count <= 35 else { return nil }
    return first.replacingOccurrences(of: "_", with: "-")
  }

  /// The `Accept-Language` header for the preferred languages, with q values.
  static func acceptLanguage(_ languages: [String] = Locale.preferredLanguages) -> String? {
    let tags = languages.prefix(5).map { $0.replacingOccurrences(of: "_", with: "-") }
    guard !tags.isEmpty else { return nil }
    return tags.enumerated().map { index, tag in
      index == 0 ? tag : "\(tag);q=\(String(format: "%.1f", max(0.1, 1.0 - Double(index) * 0.1)))"
    }.joined(separator: ", ")
  }
}
