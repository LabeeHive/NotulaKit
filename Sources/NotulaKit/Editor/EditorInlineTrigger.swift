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
    allowsInsideCode: false,
    terminator: "]]"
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
  public let terminator: String?
  package let prefixUTF16: [UInt16]
  package let terminatorUTF16: [UInt16]

  // MARK: - Initialization

  public init(
    prefix: String,
    requiresLineStart: Bool = false,
    requiresLeadingBoundary: Bool = true,
    allowsWhitespaceInQuery: Bool = false,
    allowsInsideCode: Bool = false,
    maxQueryLength: Int = 64,
    terminator: String? = nil
  ) {
    self.prefix = prefix
    self.requiresLineStart = requiresLineStart
    self.requiresLeadingBoundary = requiresLeadingBoundary
    self.allowsWhitespaceInQuery = allowsWhitespaceInQuery
    self.allowsInsideCode = allowsInsideCode
    self.maxQueryLength = max(0, maxQueryLength)
    self.terminator = terminator.flatMap { $0.isEmpty ? nil : $0 }
    prefixUTF16 = Array(prefix.utf16)
    terminatorUTF16 = Array((self.terminator ?? "").utf16)
  }
}
