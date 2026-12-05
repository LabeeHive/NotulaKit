public struct EditorCaretParagraphContext: Equatable, Hashable, Sendable {
  // MARK: - Properties

  public let paragraphIndex: Int
  public let paragraphID: Int
  public let text: String
  public let caretOffset: Int
  public let hasSelection: Bool
  public let blockKind: BlockKind
  public let quoteDepth: Int
  public let isInCodeContext: Bool
  public let isInMathContext: Bool
  public let isInTableCell: Bool
  public let isComposing: Bool
  public let markedText: String?
  public let markedRange: Range<Int>?

  // MARK: - Initialization

  public init(
    paragraphIndex: Int,
    paragraphID: Int,
    text: String,
    caretOffset: Int,
    hasSelection: Bool = false,
    blockKind: BlockKind = .paragraph,
    quoteDepth: Int = 0,
    isInCodeContext: Bool = false,
    isInMathContext: Bool = false,
    isInTableCell: Bool = false,
    isComposing: Bool = false,
    markedText: String? = nil,
    markedRange: Range<Int>? = nil
  ) {
    self.paragraphIndex = paragraphIndex
    self.paragraphID = paragraphID
    self.text = text
    self.caretOffset = caretOffset
    self.hasSelection = hasSelection
    self.blockKind = blockKind
    self.quoteDepth = quoteDepth
    self.isInCodeContext = isInCodeContext
    self.isInMathContext = isInMathContext
    self.isInTableCell = isInTableCell
    self.isComposing = isComposing
    self.markedText = markedText
    self.markedRange = markedRange
  }
}
