public struct CodeHighlightFontStyle: OptionSet, Hashable, Sendable {
  public static let bold = Self(rawValue: 1 << 0)
  public static let italic = Self(rawValue: 1 << 1)

  public let rawValue: UInt8

  public init(rawValue: UInt8) {
    self.rawValue = rawValue
  }
}
