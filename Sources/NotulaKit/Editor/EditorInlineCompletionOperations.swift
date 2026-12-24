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

    if !trigger.terminatorUTF16.isEmpty,
      hasDelimiterOverlap(prefix: prefixUnits, terminator: trigger.terminatorUTF16)
    {
      return matchPairedTrigger(
        trigger: trigger,
        prefixUnits: prefixUnits,
        segmentStart: segmentBounds.lowerBound,
        earliestStart: earliestStart,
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

  private static func matchPairedTrigger(
    trigger: EditorInlineTrigger,
    prefixUnits: [UInt16],
    segmentStart: Int,
    earliestStart: Int,
    caretOffset: Int,
    isBlockCodeContext: Bool,
    paragraph: Paragraph,
    paragraphIndex: Int,
    model: EditorModel,
    documentID: UUID
  ) -> EditorInlineCompletionMatch? {
    let units = paragraph.content.text
    let terminatorUnits = trigger.terminatorUTF16
    let codeSpans =
      trigger.allowsInsideCode
      ? [] : paragraph.content.spans.filter { $0.style == .code }
    var openStart: Int?
    var cursor = segmentStart
    while cursor < caretOffset {
      if openStart != nil {
        if cursor + terminatorUnits.count <= caretOffset,
          matchesPrefix(terminatorUnits, in: units, at: cursor),
          !overlapsCodeSpan(cursor..<(cursor + terminatorUnits.count), in: codeSpans)
        {
          openStart = nil
          cursor += terminatorUnits.count
          continue
        }
        if !trigger.allowsWhitespaceInQuery, isWhitespaceUnit(units[cursor]) {
          openStart = nil
        }
        cursor += 1
        continue
      }
      if cursor + prefixUnits.count <= caretOffset,
        matchesPrefix(prefixUnits, in: units, at: cursor),
        !overlapsCodeSpan(cursor..<(cursor + prefixUnits.count), in: codeSpans),
        isValidTriggerStart(
          trigger: trigger, candidateStart: cursor, segmentStart: segmentStart, units: units)
      {
        openStart = cursor
        cursor += prefixUnits.count
        continue
      }
      cursor += 1
    }
    guard let candidateStart = openStart, candidateStart >= earliestStart else { return nil }
    return makeMatchIfValid(
      trigger: trigger,
      prefixUnits: prefixUnits,
      candidateStart: candidateStart,
      segmentStart: segmentStart,
      caretOffset: caretOffset,
      isBlockCodeContext: isBlockCodeContext,
      paragraph: paragraph,
      paragraphIndex: paragraphIndex,
      model: model,
      documentID: documentID
    )
  }

  private static func hasDelimiterOverlap(prefix: [UInt16], terminator: [UInt16]) -> Bool {
    guard !prefix.isEmpty, !terminator.isEmpty else { return false }
    if prefix == terminator { return true }
    if containsSequence(prefix, in: terminator[...]) { return true }
    return containsSequence(terminator, in: prefix[...])
  }

  private static func isValidTriggerStart(
    trigger: EditorInlineTrigger,
    candidateStart: Int,
    segmentStart: Int,
    units: [UInt16]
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
    return true
  }

  private static func overlapsCodeSpan(_ range: Range<Int>, in codeSpans: [InlineSpan]) -> Bool {
    codeSpans.contains { $0.range.overlaps(range) }
  }

  private static func hasInlineCodeContext(
    in content: LineContent,
    range: Range<Int>,
    activeStyles: Set<InlineStyle>
  ) -> Bool {
    if activeStyles.contains(.code) {
      return true
    }
    return content.spans.contains { span in
      span.style == .code && span.range.overlaps(range)
    }
  }

  private static func isValidMatch(
    trigger: EditorInlineTrigger,
    candidateStart: Int,
    segmentStart: Int,
    units: [UInt16],
    queryUnits: ArraySlice<UInt16>
  ) -> Bool {
    guard
      isValidTriggerStart(
        trigger: trigger, candidateStart: candidateStart, segmentStart: segmentStart, units: units)
    else { return false }
    if !trigger.allowsWhitespaceInQuery, queryUnits.contains(where: isWhitespaceUnit) {
      return false
    }
    if containsSequence(trigger.terminatorUTF16, in: queryUnits) {
      return false
    }
    return true
  }

  private static func containsSequence(
    _ sequence: [UInt16],
    in units: ArraySlice<UInt16>
  ) -> Bool {
    guard !sequence.isEmpty, units.count >= sequence.count else { return false }
    var start = units.startIndex
    while start + sequence.count <= units.endIndex {
      if units[start..<(start + sequence.count)].elementsEqual(sequence) {
        return true
      }
      start += 1
    }
    return false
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
