public struct FindOptions: Equatable, Hashable, Sendable {
  public static let `default` = FindOptions()

  public var isCaseSensitive: Bool
  public var isWholeWord: Bool
  public var isRegularExpression: Bool

  public init(
    isCaseSensitive: Bool = false,
    isWholeWord: Bool = false,
    isRegularExpression: Bool = false
  ) {
    self.isCaseSensitive = isCaseSensitive
    self.isWholeWord = isWholeWord
    self.isRegularExpression = isRegularExpression
  }
}
