import Foundation

public struct EditorLocalization: Sendable {
  private enum Storage: Sendable {
    case `default`
    case bundle(Bundle, tableName: String?)
    case custom(@Sendable (_ key: String, _ defaultValue: String) -> String?)
  }

  private static let missingSentinel = "\u{0000}__notulakit_missing_localization__\u{0000}"

  public static let `default` = EditorLocalization(storage: .default)

  private let storage: Storage

  public static func bundle(_ bundle: Bundle, tableName: String? = nil) -> EditorLocalization {
    EditorLocalization(storage: .bundle(bundle, tableName: tableName))
  }

  public static func custom(
    _ resolver: @escaping @Sendable (_ key: String, _ defaultValue: String) -> String?
  ) -> EditorLocalization {
    EditorLocalization(storage: .custom(resolver))
  }

  package func resolve(
    key: String,
    defaultValue: String,
    fallback: @autoclosure () -> String
  ) -> String {
    switch storage {
    case .default:
      return fallback()
    case .bundle(let bundle, let tableName):
      let resolved = bundle.localizedString(
        forKey: key, value: Self.missingSentinel, table: tableName)
      return resolved == Self.missingSentinel ? fallback() : resolved
    case .custom(let resolver):
      return resolver(key, defaultValue) ?? fallback()
    }
  }
}
