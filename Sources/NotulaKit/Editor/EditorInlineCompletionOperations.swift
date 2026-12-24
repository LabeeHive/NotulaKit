import Foundation

public enum EditorInlineCompletionOperations {
  // MARK: - Public methods

  public static func match(
    for triggers: [EditorInlineTrigger],
    in model: EditorModel,
    documentID: UUID
  ) -> EditorInlineCompletionMatch? {
    guard !triggers.isEmpty, model.marked == nil, model.selection == nil else {
      return nil
    }
    let caret = model.caret
    let paragraphs = model.document.paragraphs
    guard caret.paragraph >= 0, caret.paragraph < paragraphs.count else { return nil }
    let paragraph = paragraphs[caret.paragraph]
    let blockKind = paragraph.content.block.kind
    guard !isDisallowedBlock(blockKind) else { return nil }

    let units = paragraph.content.text
    let caretOffset = clampedOffset(caret.offset, in: units)
    let segmentBounds = activeSegmentBounds(
      for: blockKind, units: units, caretOffset: caretOffset)
    guard caretOffset >= segmentBounds.lowerBound, caretOffset <= segmentBounds.upperBound else {
      return nil
    }

    var bestMatch: EditorInlineCompletionMatch?
    for trigger in triggers {
      guard
        let candidate = matchSingleTrigger(
          trigger,
          blockKind: blockKind,
          paragraph: paragraph,
          paragraphIndex: caret.paragraph,
          segmentBounds: segmentBounds,
          caretOffset: caretOffset,
          model: model,
          documentID: documentID
        )
      else { continue }
      if let existing = bestMatch {
        let isCloserQuery = candidate.queryRange.lowerBound > existing.queryRange.lowerBound
        let isSameQueryLongerPrefix =
          candidate.queryRange.lowerBound == existing.queryRange.lowerBound
          && candidate.trigger.prefixUTF16.count > existing.trigger.prefixUTF16.count
        if isCloserQuery || isSameQueryLongerPrefix {
          bestMatch = candidate
        }
      } else {
        bestMatch = candidate
      }
    }
    return bestMatch
  }

  @discardableResult
  public static func apply(
    _ payload: EditorInsertionPayload,
    replacing match: EditorInlineCompletionMatch,
    in model: EditorModel,
    documentID: UUID,
    adapters: [any AttachmentSyntaxAdapterProtocol] = [],
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    EditorInsertionCoordinator.apply(
      payload,
      at: match.anchor,
      in: model,
      documentID: documentID,
      adapters: adapters,
      isReadOnly: isReadOnly
    )
  }

  // MARK: - Private methods

  private static func matchSingleTrigger(
    _ trigger: EditorInlineTrigger,
    blockKind: BlockKind,
    paragraph: Paragraph,
    paragraphIndex: Int,
    segmentBounds: Range<Int>,
    caretOffset: Int,
    model: EditorModel,
    documentID: UUID
  ) -> EditorInlineCompletionMatch? {
    let prefixUnits = trigger.prefixUTF16
    let prefixLength = prefixUnits.count
    guard prefixLength > 0, caretOffset - segmentBounds.lowerBound >= prefixLength else {
      return nil
    }
    let isBlockCodeContext = blockKind == .code || paragraph.content.isAutomaticFormattingDisabled
    if isBlockCodeContext, !trigger.allowsInsideCode {
      return nil
    }

    let units = paragraph.content.text
    let earliestStart =
      trigger.requiresLineStart
      ? segmentBounds.lowerBound
      : max(segmentBounds.lowerBound, caretOffset - prefixLength - trigger.maxQueryLength)

    if trigger.requiresLineStart {
      guard caretOffset - earliestStart - prefixLength <= trigger.maxQueryLength else {
        return nil
      }
      return makeMatchIfValid(
        trigger: trigger,
        prefixUnits: prefixUnits,
        candidateStart: earliestStart,
        segmentStart: segmentBounds.lowerBound,
        caretOffset: caretOffset,
        isBlockCodeContext: isBlockCodeContext,
        paragraph: paragraph,
        paragraphIndex: paragraphIndex,
        model: model,
        documentID: documentID
      )
    }

    var candidateStart = caretOffset - prefixLength
    while candidateStart >= earliestStart {
      if !trigger.allowsWhitespaceInQuery,
        candidateStart + prefixLength < caretOffset,
        isWhitespaceUnit(units[candidateStart + prefixLength])
      {
        break
      }
      if let match = makeMatchIfValid(
        trigger: trigger,
        prefixUnits: prefixUnits,
        candidateStart: candidateStart,
        segmentStart: segmentBounds.lowerBound,
        caretOffset: caretOffset,
        isBlockCodeContext: isBlockCodeContext,
        paragraph: paragraph,
        paragraphIndex: paragraphIndex,
        model: model,
        documentID: documentID
      ) {
        return match
      }
      if candidateStart == earliestStart {
        break
      }
      candidateStart -= 1
    }
    return nil
  }

  private static func makeMatchIfValid(
    trigger: EditorInlineTrigger,
    prefixUnits: [UInt16],
    candidateStart: Int,
    segmentStart: Int,
    caretOffset: Int,
    isBlockCodeContext: Bool,
    paragraph: Paragraph,
    paragraphIndex: Int,
    model: EditorModel,
    documentID: UUID
  ) -> EditorInlineCompletionMatch? {
    let units = paragraph.content.text
    guard matchesPrefix(prefixUnits, in: units, at: candidateStart) else { return nil }
    let queryStart = candidateStart + prefixUnits.count
    let queryUnits = units[queryStart..<caretOffset]
    guard
      isValidMatch(
        trigger: trigger,
        candidateStart: candidateStart,
        segmentStart: segmentStart,
        units: units,
        queryUnits: queryUnits
      )
    else { return nil }

    let hasInlineCode = hasInlineCodeContext(
      in: paragraph.content,
      range: candidateStart..<caretOffset,
      caretOffset: caretOffset,
      activeStyles: model.activeStyles
    )
    let isCodeContext = isBlockCodeContext || hasInlineCode
    if isCodeContext, !trigger.allowsInsideCode {
      return nil
    }

    let anchor = EditorInsertionAnchor(
      documentID: documentID,
      paragraphID: paragraph.id,
      offset: candidateStart,
      selectionEndParagraphID: paragraph.id,
      selectionEndOffset: caretOffset,
      revision: model.revision,
      isInCodeContext: isCodeContext,
      isComposingAtCapture: false
    )
    return EditorInlineCompletionMatch(
      trigger: trigger,
      paragraphIndex: paragraphIndex,
      paragraphID: paragraph.id,
      triggerRange: candidateStart..<caretOffset,
      queryRange: queryStart..<caretOffset,
      query: String(decoding: queryUnits, as: UTF16.self),
      anchor: anchor
    )
  }

  private static func hasInlineCodeContext(
    in content: LineContent,
    range: Range<Int>,
    caretOffset: Int,
    activeStyles: Set<InlineStyle>
  ) -> Bool {
    if activeStyles.contains(.code) {
      return true
    }
    return content.spans.contains { span in
      guard span.style == .code else { return false }
      if span.range.overlaps(range) {
        return true
      }
      return span.range.lowerBound < caretOffset && caretOffset <= span.range.upperBound
    }
  }

  private static func isValidMatch(
    trigger: EditorInlineTrigger,
    candidateStart: Int,
    segmentStart: Int,
    units: [UInt16],
    queryUnits: ArraySlice<UInt16>
  ) -> Bool {
    if candidateStart > 0, candidateStart < units.count,
      UTF16.isTrailSurrogate(units[candidateStart])
    {
      return false
    }
    if trigger.requiresLineStart, candidateStart != segmentStart {
      return false
    }
    if trigger.requiresLeadingBoundary, candidateStart > segmentStart {
      guard isLeadingBoundaryUnit(units[candidateStart - 1]) else { return false }
    }
    if !trigger.allowsWhitespaceInQuery, queryUnits.contains(where: isWhitespaceUnit) {
      return false
    }
    return true
  }

  private static func matchesPrefix(
    _ prefix: [UInt16],
    in units: [UInt16],
    at start: Int
  ) -> Bool {
    guard start >= 0, start + prefix.count <= units.count else { return false }
    return (0..<prefix.count).allSatisfy { units[start + $0] == prefix[$0] }
  }

  private static func activeSegmentBounds(
    for blockKind: BlockKind,
    units: [UInt16],
    caretOffset: Int
  ) -> Range<Int> {
    guard blockKind.isTableCells else { return 0..<units.count }
    let ranges = TableCellLayout.cellRanges(units)
    if let cellRange = ranges.first(where: {
      $0.lowerBound <= caretOffset && caretOffset <= $0.upperBound
    }) {
      return cellRange
    }
    return 0..<units.count
  }

  private static func isDisallowedBlock(_ kind: BlockKind) -> Bool {
    switch kind {
    case .fence, .tableDelimiter, .rule, .attachment, .alert:
      return true
    default:
      return false
    }
  }

  private static func clampedOffset(_ offset: Int, in units: [UInt16]) -> Int {
    var clamped = min(max(0, offset), units.count)
    if clamped > 0, clamped < units.count, UTF16.isTrailSurrogate(units[clamped]) {
      clamped -= 1
    }
    return clamped
  }

  private static func isWhitespaceUnit(_ unit: UInt16) -> Bool {
    unit == 0x20 || unit == 0x09 || unit == 0x0A || unit == 0x0D || unit == 0x3000
  }

  private static func isLeadingBoundaryUnit(_ unit: UInt16) -> Bool {
    if isWhitespaceUnit(unit) { return true }
    switch unit {
    case 0x28, 0x5B, 0x7B, 0xFF08, 0x300C, 0x300E, 0x3010:
      return true
    default:
      return false
    }
  }
}
