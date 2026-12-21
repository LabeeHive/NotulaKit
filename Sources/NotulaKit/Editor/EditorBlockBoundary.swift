import Foundation

enum EditorBlockBoundary {
  static func isPlainTopLevelBlankLine(_ content: LineContent) -> Bool {
    content.block.kind == .paragraph
      && content.block.quote == 0
      && !content.block.isListContinuation
      && content.isEmpty
      && content.literalContext == .none
  }

  static func isWhitespaceOnlyTopLevelBlankLine(_ content: LineContent) -> Bool {
    isWhitespaceOnlyBlankLine(content, quote: 0)
  }

  static func isWhitespaceOnlyBlankLine(_ content: LineContent, quote: Int) -> Bool {
    content.block.kind == .paragraph
      && content.block.quote == quote
      && !content.block.isListContinuation
      && content.literalContext == .none
      && content.text.allSatisfy { $0 == 0x20 || $0 == 0x09 }
  }

  static func removalRangeWithSeparatorCleanup(
    for range: ClosedRange<Int>,
    in paragraphs: [Paragraph],
    isBlankSeparator: (Int) -> Bool
  ) -> ClosedRange<Int> {
    if range.lowerBound == 0 {
      guard range.upperBound + 1 < paragraphs.count,
        isBlankSeparator(range.upperBound + 1),
        range.upperBound + 2 < paragraphs.count
      else {
        return range
      }
      return range.lowerBound...(range.upperBound + 1)
    }

    if range.upperBound == paragraphs.count - 1 {
      guard range.lowerBound > 0,
        isBlankSeparator(range.lowerBound - 1),
        range.lowerBound - 1 > 0
      else {
        return range
      }
      return (range.lowerBound - 1)...range.upperBound
    }

    if range.lowerBound > 0,
      range.upperBound + 1 < paragraphs.count,
      isBlankSeparator(range.lowerBound - 1),
      isBlankSeparator(range.upperBound + 1)
    {
      return range.lowerBound...(range.upperBound + 1)
    }

    return range
  }

  static func leadingBOMTransferOperation(
    removing removalRange: ClosedRange<Int>,
    in paragraphs: [Paragraph]
  ) -> Operation? {
    guard removalRange.lowerBound == 0,
      !paragraphs.isEmpty,
      paragraphs[0].content.hasLeadingBOM,
      removalRange.upperBound + 1 < paragraphs.count
    else {
      return nil
    }
    let nextFirst = paragraphs[removalRange.upperBound + 1]
    var content = nextFirst.content
    content.hasLeadingBOM = true
    return .setContent(id: nextFirst.id, content: content)
  }

  static func postDeleteQuoteSeparatorOperation(
    removing removalRange: ClosedRange<Int>,
    in paragraphs: [Paragraph],
    document: NoteDocument
  ) -> Operation? {
    guard removalRange.lowerBound > 0,
      removalRange.upperBound + 1 < paragraphs.count
    else {
      return nil
    }
    let beforeNeighbor = paragraphs[removalRange.lowerBound - 1]
    let afterNeighbor = paragraphs[removalRange.upperBound + 1]
    guard beforeNeighbor.content.block.quote > 0,
      afterNeighbor.content.block.quote > 0,
      !afterNeighbor.content.block.kind.isAlert
    else {
      return nil
    }
    return .insertParagraphs(
      afterID: beforeNeighbor.id,
      items: [ParagraphItem(id: document.allocateID(), content: LineContent())])
  }

  static func quoteBoundarySeparatorOperations(
    around targetRange: ClosedRange<Int>,
    in paragraphs: [Paragraph],
    document: NoteDocument
  ) -> (before: Operation?, after: Operation?) {
    guard targetRange.allSatisfy({ paragraphs[$0].content.block.quote == 0 }) else {
      return (nil, nil)
    }

    var before: Operation?
    if targetRange.lowerBound > 0,
      paragraphs[targetRange.lowerBound - 1].content.block.quote > 0
    {
      before = .insertParagraphs(
        afterID: paragraphs[targetRange.lowerBound - 1].id,
        items: [ParagraphItem(id: document.allocateID(), content: LineContent())])
    }

    var after: Operation?
    if targetRange.upperBound + 1 < paragraphs.count,
      paragraphs[targetRange.upperBound + 1].content.block.quote > 0
    {
      after = .insertParagraphs(
        afterID: paragraphs[targetRange.upperBound].id,
        items: [ParagraphItem(id: document.allocateID(), content: LineContent())])
    }

    return (before, after)
  }
}
