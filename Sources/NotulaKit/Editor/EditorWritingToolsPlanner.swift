import Foundation

public enum EditorWritingToolsPlanner {
  public struct FontSegment: Equatable, Sendable {
    public let range: Range<Int>
    public let isBold: Bool
    public let isItalic: Bool
    public let isCode: Bool

    public init(range: Range<Int>, isBold: Bool, isItalic: Bool, isCode: Bool) {
      self.range = range
      self.isBold = isBold
      self.isItalic = isItalic
      self.isCode = isCode
    }
  }

  public struct StyledLine: Equatable, Sendable {
    public let units: [UInt16]
    public let spans: [InlineSpan]

    public init(units: [UInt16], spans: [InlineSpan]) {
      self.units = units
      self.spans = spans
    }
  }

  public struct ReplacementPlan: Equatable, Sendable {
    public let operations: [Operation]
    public let caretAfter: ModelPosition?

    public init(operations: [Operation], caretAfter: ModelPosition?) {
      self.operations = operations
      self.caretAfter = caretAfter
    }
  }

  public static func isRestrictedBlock(_ kind: BlockKind) -> Bool {
    switch kind {
    case .fence, .code, .tableDelimiter, .rule, .attachment, .alert:
      return true
    default:
      return false
    }
  }

  public static func clampedLinearRange(_ range: Range<Int>, in model: EditorModel) -> Range<Int> {
    let total = model.linearLength
    let lower = min(max(range.lowerBound, 0), total)
    let upper = min(max(range.upperBound, lower), total)
    return lower..<upper
  }

  public static func fontSegments(
    in spans: [InlineSpan],
    bounds: Range<Int>
  ) -> [FontSegment] {
    guard !bounds.isEmpty else { return [] }
    struct Event {
      let offset: Int
      let delta: Int
      let kind: Int
    }
    var events: [Event] = []
    events.reserveCapacity(spans.count * 2)
    for span in spans {
      let kind: Int
      switch span.style {
      case .bold: kind = 0
      case .italic: kind = 1
      case .code: kind = 2
      default: continue
      }
      let clipped = span.range.clamped(to: bounds)
      guard !clipped.isEmpty else { continue }
      events.append(Event(offset: clipped.lowerBound, delta: 1, kind: kind))
      events.append(Event(offset: clipped.upperBound, delta: -1, kind: kind))
    }
    guard !events.isEmpty else { return [] }
    events.sort { $0.offset < $1.offset }

    var segments: [FontSegment] = []
    var boldCount = 0
    var italicCount = 0
    var codeCount = 0
    var cursor = bounds.lowerBound
    var eventIndex = 0

    while eventIndex < events.count {
      let offset = events[eventIndex].offset
      if offset > cursor, boldCount > 0 || italicCount > 0 || codeCount > 0 {
        segments.append(
          FontSegment(
            range: cursor..<offset,
            isBold: boldCount > 0,
            isItalic: italicCount > 0,
            isCode: codeCount > 0
          )
        )
      }
      while eventIndex < events.count, events[eventIndex].offset == offset {
        let event = events[eventIndex]
        switch event.kind {
        case 0: boldCount += event.delta
        case 1: italicCount += event.delta
        case 2: codeCount += event.delta
        default: break
        }
        eventIndex += 1
      }
      cursor = offset
    }
    return segments
  }

  public static func applyReplacement(
    plainText: String,
    styledLines: [StyledLine]?,
    to target: Range<Int>,
    in model: EditorModel,
    isReadOnly: Bool
  ) -> Bool {
    guard !isReadOnly else { return false }
    model.commitMarked()
    let clamped = clampedLinearRange(target, in: model)
    let lower = safePosition(forLinear: clamped.lowerBound, in: model)
    let upper = safePosition(forLinear: clamped.upperBound, in: model)
    let safeLinear = model.linear(lower)..<model.linear(upper)

    if let styledLines,
      !plainText.isEmpty,
      canApplyFormattedReplacement(lines: styledLines, lower: lower, upper: upper, in: model)
    {
      let plan = replacementPlan(for: styledLines, lower: lower, upper: upper, in: model)
      if !plan.operations.isEmpty {
        return model.run(plan.operations, origin: .command, caretAfter: plan.caretAfter) != nil
      }
    }

    let revisionBefore = model.revision
    let hadTargetText = !safeLinear.isEmpty
    if !hadTargetText && plainText.isEmpty {
      return false
    }
    let rangeContainsOnlyTableDelimiter = (lower.paragraph...upper.paragraph).allSatisfy { index in
      if case .tableDelimiter = model.document.paragraphs[index].content.block.kind {
        return true
      }
      return false
    }
    if rangeContainsOnlyTableDelimiter {
      return false
    }
    model.replaceText(linear: safeLinear, with: plainText)
    return model.revision != revisionBefore
  }

  public static func canApplyFormattedReplacement(
    lines: [StyledLine],
    lower: TextPosition,
    upper: TextPosition,
    in model: EditorModel
  ) -> Bool {
    guard !lines.isEmpty,
      lower.paragraph >= 0,
      upper.paragraph < model.document.count,
      lower.paragraph <= upper.paragraph
    else { return false }

    if lower.paragraph == upper.paragraph {
      let paragraph = model.document.paragraphs[lower.paragraph]
      let clampedLower = clampedOffset(lower.offset, in: paragraph)
      let clampedUpper = clampedOffset(upper.offset, in: paragraph)
      guard clampedLower <= clampedUpper else { return false }
    }

    var isIntersectingTable = false
    for index in lower.paragraph...upper.paragraph {
      let kind = model.document.paragraphs[index].content.block.kind
      if isRestrictedBlock(kind) {
        return false
      }
      if kind.isTableCells {
        isIntersectingTable = true
      }
    }

    if isIntersectingTable {
      if lower.paragraph != upper.paragraph || lines.count != 1 {
        return false
      }
      let paragraph = model.document.paragraphs[lower.paragraph]
      let clampedLower = clampedOffset(lower.offset, in: paragraph)
      let clampedUpper = clampedOffset(upper.offset, in: paragraph)
      if paragraph.content.text[clampedLower..<clampedUpper].contains(TableCellLayout.separator) {
        return false
      }
      let units = lines[0].units
      if units.contains(TableCellLayout.separator) || units.contains(0x0A) || units.contains(0x0D) {
        return false
      }
    }
    return true
  }

  public static func replacementPlan(
    for lines: [StyledLine],
    lower: TextPosition,
    upper: TextPosition,
    in model: EditorModel
  ) -> ReplacementPlan {
    guard
      let firstLine = lines.first,
      let lastLine = lines.last,
      lower.paragraph >= 0,
      upper.paragraph < model.document.count,
      lower.paragraph <= upper.paragraph
    else {
      return ReplacementPlan(operations: [], caretAfter: nil)
    }

    let firstParagraph = model.document.paragraphs[lower.paragraph]
    let lastParagraph = model.document.paragraphs[upper.paragraph]
    let clampedLower = clampedOffset(lower.offset, in: firstParagraph)
    let clampedUpper = clampedOffset(upper.offset, in: lastParagraph)
    guard lower.paragraph < upper.paragraph || clampedLower <= clampedUpper else {
      return ReplacementPlan(operations: [], caretAfter: nil)
    }

    if lower.paragraph == upper.paragraph && lines.count == 1 {
      var updated = firstParagraph.content
      updated.replace(clampedLower..<clampedUpper, with: firstLine.units, styles: [])
      let shiftedSpans = firstLine.spans.map {
        InlineSpan($0.range.shifted(by: clampedLower), $0.style)
      }
      let finalContent = updated.withSpans(updated.spans + shiftedSpans)
      return ReplacementPlan(
        operations: [.setContent(id: firstParagraph.id, content: finalContent)],
        caretAfter: ModelPosition(
          id: firstParagraph.id, offset: clampedLower + firstLine.units.count)
      )
    }

    let head = firstParagraph.content.slice(0..<clampedLower)
    let tail = lastParagraph.content.slice(clampedUpper..<lastParagraph.length)
    var operations: [Operation] = []

    if lines.count == 1 {
      var merged = head.withBlock(firstParagraph.content.block)
      merged.append(
        LineContent(
          text: firstLine.units, spans: firstLine.spans, block: firstParagraph.content.block))
      merged.append(tail)
      merged.hasLeadingBOM = firstParagraph.content.hasLeadingBOM
      merged.originalLineEnding = lastParagraph.content.originalLineEnding
      operations.append(.setContent(id: firstParagraph.id, content: merged))
      let removedIDs = model.document.paragraphs[(lower.paragraph + 1)...upper.paragraph].map(\.id)
      if !removedIDs.isEmpty {
        operations.append(.removeParagraphs(ids: removedIDs))
      }
      return ReplacementPlan(
        operations: operations,
        caretAfter: ModelPosition(
          id: firstParagraph.id, offset: head.length + firstLine.units.count)
      )
    }

    var mergedFirst = head.withBlock(firstParagraph.content.block)
    mergedFirst.append(
      LineContent(
        text: firstLine.units, spans: firstLine.spans, block: firstParagraph.content.block))
    mergedFirst.hasLeadingBOM = firstParagraph.content.hasLeadingBOM
    mergedFirst.originalLineEnding = nil
    operations.append(.setContent(id: firstParagraph.id, content: mergedFirst))

    if upper.paragraph > lower.paragraph {
      let removedIDs = model.document.paragraphs[(lower.paragraph + 1)...upper.paragraph].map(\.id)
      operations.append(.removeParagraphs(ids: removedIDs))
    }

    let continuationBlock = BlockStyle(quote: firstParagraph.content.block.quote)
    var insertedItems: [ParagraphItem] = []
    if lines.count > 2 {
      for middle in lines[1..<(lines.count - 1)] {
        let content = LineContent(
          text: middle.units, spans: middle.spans, block: continuationBlock)
        insertedItems.append(ParagraphItem(id: model.document.allocateID(), content: content))
      }
    }
    var mergedLast = LineContent(
      text: lastLine.units, spans: lastLine.spans, block: continuationBlock)
    mergedLast.append(tail)
    mergedLast.originalLineEnding = lastParagraph.content.originalLineEnding
    let lastID = model.document.allocateID()
    insertedItems.append(ParagraphItem(id: lastID, content: mergedLast))
    operations.append(.insertParagraphs(afterID: firstParagraph.id, items: insertedItems))
    return ReplacementPlan(
      operations: operations,
      caretAfter: ModelPosition(id: lastID, offset: lastLine.units.count)
    )
  }

  // MARK: - Private methods

  private static func safePosition(forLinear linear: Int, in model: EditorModel) -> TextPosition {
    let raw = model.position(linear: linear)
    let paragraph = model.document.paragraphs[raw.paragraph]
    return TextPosition(
      paragraph: raw.paragraph,
      offset: clampedOffset(raw.offset, in: paragraph)
    )
  }

  private static func clampedOffset(_ offset: Int, in paragraph: Paragraph) -> Int {
    let text = paragraph.content.text
    var clamped = min(max(0, offset), text.count)
    if clamped > 0, clamped < text.count, UTF16.isTrailSurrogate(text[clamped]) {
      clamped -= 1
    }
    return clamped
  }
}
