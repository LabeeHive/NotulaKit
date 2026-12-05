public struct FootnoteReference: Hashable, Sendable {
  public var identifier: String

  public init(identifier: String) {
    self.identifier = identifier
  }

  public static func isValidIdentifier(_ identifier: String) -> Bool {
    guard !identifier.isEmpty else { return false }
    return identifier.unicodeScalars.allSatisfy { scalar in
      scalar.value >= 0x20 && scalar.value != 0x7F && !scalar.properties.isWhitespace
        && scalar != "]" && scalar != "^" && scalar != "["
    }
  }
}
