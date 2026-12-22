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
      afterNeighbor.content.block.quote > 0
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
    document: NoteDocument,
    includeExistingQuoteBoundaries: Bool = false,
    separateFollowingQuote: Bool = true
  ) -> (before: Operation?, after: Operation?) {
    if !includeExistingQuoteBoundaries,
      !targetRange.allSatisfy({ paragraphs[$0].content.block.quote == 0 })
    {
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
    if targetRange.upperBound + 1 < paragraphs.count {
      let afterContent = paragraphs[targetRange.upperBound + 1].content
      let needsAfterForQuote =
        afterContent.block.quote > 0
        && (separateFollowingQuote || afterContent.block.kind.isAlert)
      let needsAfterForLazyContinuation =
        afterContent.block.quote == 0
        && afterContent.block.kind == .paragraph
        && !isWhitespaceOnlyTopLevelBlankLine(afterContent)
      if needsAfterForQuote || needsAfterForLazyContinuation {
        after = .insertParagraphs(
          afterID: paragraphs[targetRange.upperBound].id,
          items: [ParagraphItem(id: document.allocateID(), content: LineContent())])
      }
    }

    return (before, after)
  }

  static func needsBlockSeparator(
    between previous: LineContent,
    and next: LineContent
  ) -> Bool {
    if isWhitespaceOnlyTopLevelBlankLine(previous) || isWhitespaceOnlyTopLevelBlankLine(next) {
      return false
    }
    if previous.block.quote > 0, next.block.quote > 0 {
      return true
    }
    if previous.block.quote > 0,
      next.block.kind == .paragraph,
      next.block.quote < previous.block.quote,
      !isWhitespaceOnlyBlankLine(next, quote: next.block.quote)
    {
      return true
    }
    if previous.block.kind.isTable, previous.block.quote == next.block.quote {
      if next.block.kind.isTable || next.block.kind.isAttachment {
        return true
      }
      if next.block.kind == .paragraph,
        !isWhitespaceOnlyBlankLine(next, quote: next.block.quote)
      {
        return true
      }
    }
    if previous.literalContext != .none,
      previous.block.quote == next.block.quote,
      !isWhitespaceOnlyBlankLine(next, quote: next.block.quote)
    {
      return true
    }
    return false
  }

  static func leadingFrontmatterRange(in paragraphs: [Paragraph]) -> ClosedRange<Int>? {
    guard paragraphs.count >= 3 else { return nil }
    let first = paragraphs[0].content
    guard first.literalContext == .continuing,
      first.block.kind == .paragraph,
      first.block.quote == 0,
      isFrontmatterOpeningDelimiter(first.text)
    else {
      return nil
    }

    var upper = 0
    while upper + 1 < paragraphs.count {
      let next = paragraphs[upper + 1].content
      guard next.literalContext != .none,
        next.block.kind == .paragraph,
        next.block.quote == 0
      else {
        return nil
      }
      upper += 1
      if next.literalContext == .final {
        return upper >= 2 && isFrontmatterClosingDelimiter(next.text) ? 0...upper : nil
      }
    }
    return nil
  }

  static func fenceRange(
    containing index: Int,
    in paragraphs: [Paragraph]
  ) -> ClosedRange<Int>? {
    var opener: (index: Int, content: LineContent)?
    for current in 0..<paragraphs.count {
      let content = paragraphs[current].content
      if let active = opener, StructureRules.leavesContainer(content, openedBy: active.content) {
        if active.index <= index && index <= current - 1 {
          return active.index...(current - 1)
        }
        opener = nil
      }
      if case .fence = content.block.kind {
        if let active = opener {
          if active.index <= index && index <= current {
            return active.index...current
          }
          opener = nil
        } else {
          opener = (current, content)
        }
      }
    }
    if let active = opener, active.index <= index {
      return active.index...(paragraphs.count - 1)
    }
    return nil
  }

  static func tableRange(
    containing index: Int,
    in paragraphs: [Paragraph]
  ) -> ClosedRange<Int>? {
    let block = paragraphs[index].content.block
    guard block.kind.isTable else { return nil }
    let quote = block.quote
    var lower = index
    while lower > 0 {
      let prev = paragraphs[lower - 1].content.block
      guard prev.kind.isTable, prev.quote == quote else { break }
      if prev.kind == .tableHeader {
        lower -= 1
        break
      }
      lower -= 1
    }
    var upper = index
    while upper + 1 < paragraphs.count {
      let next = paragraphs[upper + 1].content.block
      guard next.kind.isTable, next.quote == quote, next.kind != .tableHeader else { break }
      upper += 1
    }
    return lower...upper
  }

  // MARK: - Private methods

  private static func isFrontmatterOpeningDelimiter(_ units: [UInt16]) -> Bool {
    var start = 0
    if units.first == 0xFEFF {
      start = 1
    }
    let trimmed = stripTrailingHorizontalWhitespace(units[start...])
    return trimmed.count == 3 && trimmed.allSatisfy { $0 == 0x2D }
  }

  private static func isFrontmatterClosingDelimiter(_ units: [UInt16]) -> Bool {
    let trimmed = stripTrailingHorizontalWhitespace(units[...])
    guard trimmed.count == 3 else { return false }
    return trimmed.allSatisfy { $0 == 0x2D } || trimmed.allSatisfy { $0 == 0x2E }
  }

  private static func stripTrailingHorizontalWhitespace(_ units: ArraySlice<UInt16>)
    -> ArraySlice<UInt16>
  {
    var end = units.endIndex
    while end > units.startIndex {
      let before = units.index(before: end)
      let ch = units[before]
      guard ch == 0x20 || ch == 0x09 || ch == 0x0D else { break }
      end = before
    }
    return units[..<end]
  }
}
