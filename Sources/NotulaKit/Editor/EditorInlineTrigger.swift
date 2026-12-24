public struct EditorInlineTrigger: Hashable, Sendable {
  // MARK: - Properties

  public static let slashCommand = Self(
    prefix: "/",
    requiresLineStart: true,
    requiresLeadingBoundary: true,
    allowsWhitespaceInQuery: false,
    allowsInsideCode: false
  )

  public static let mention = Self(
    prefix: "@",
    requiresLineStart: false,
    requiresLeadingBoundary: true,
    allowsWhitespaceInQuery: false,
    allowsInsideCode: false
  )

  public static let wikiLink = Self(
    prefix: "[[",
    requiresLineStart: false,
    requiresLeadingBoundary: false,
    allowsWhitespaceInQuery: true,
    allowsInsideCode: false
  )

  public static let tag = Self(
    prefix: "#",
    requiresLineStart: false,
    requiresLeadingBoundary: true,
    allowsWhitespaceInQuery: false,
    allowsInsideCode: false
  )

  public let prefix: String
  public let requiresLineStart: Bool
  public let requiresLeadingBoundary: Bool
  public let allowsWhitespaceInQuery: Bool
  public let allowsInsideCode: Bool
  public let maxQueryLength: Int
  package let prefixUTF16: [UInt16]

  // MARK: - Initialization

  public init(
    prefix: String,
    requiresLineStart: Bool = false,
    requiresLeadingBoundary: Bool = true,
    allowsWhitespaceInQuery: Bool = false,
    allowsInsideCode: Bool = false,
    maxQueryLength: Int = 64
  ) {
    self.prefix = prefix
    self.requiresLineStart = requiresLineStart
    self.requiresLeadingBoundary = requiresLeadingBoundary
    self.allowsWhitespaceInQuery = allowsWhitespaceInQuery
    self.allowsInsideCode = allowsInsideCode
    self.maxQueryLength = max(0, maxQueryLength)
    prefixUTF16 = Array(prefix.utf16)
  }
}
