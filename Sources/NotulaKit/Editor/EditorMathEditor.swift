import CoreGraphics
import Foundation

public enum EditorMathEditor {
  public static func targets(
    in visibleRect: CGRect, model: EditorModel, layout: NoteLayout
  ) -> [EditorMathTarget] {
    let paragraphs = model.document.paragraphs
    guard !paragraphs.isEmpty, layout.count == paragraphs.count else { return [] }
    let visible = layout.visibleRange(visibleRect)
    return collectTargets(in: model, layout: layout).filter { target in
      target.paragraphRange.overlaps(visible)
        && (target.rect.isEmpty || target.rect.intersects(visibleRect))
    }
  }

  public static func targets(in model: EditorModel, layout: NoteLayout) -> [EditorMathTarget] {
    collectTargets(in: model, layout: layout)
  }

  public static func targets(in model: EditorModel) -> [EditorMathTarget] {
    collectTargets(in: model, layout: nil)
  }

  public static func target(
    at position: TextPosition, in model: EditorModel, layout: NoteLayout
  ) -> EditorMathTarget? {
    guard model.marked == nil,
      position.paragraph >= 0,
      position.paragraph < model.document.paragraphs.count
    else { return nil }
    return findTarget(at: position, in: collectTargets(in: model, layout: layout))
  }

  public static func target(at position: TextPosition, in model: EditorModel) -> EditorMathTarget? {
    guard model.marked == nil,
      position.paragraph >= 0,
      position.paragraph < model.document.paragraphs.count
    else { return nil }
    return findTarget(at: position, in: collectTargets(in: model, layout: nil))
  }

  public static func target(
    at point: CGPoint, in model: EditorModel, layout: NoteLayout
  ) -> EditorMathTarget? {
    guard model.marked == nil else { return nil }
    let paragraphs = model.document.paragraphs
    guard !paragraphs.isEmpty, layout.count == paragraphs.count else { return nil }
    let all = collectTargets(in: model, layout: layout)
    return all.first { !$0.rect.isEmpty && $0.rect.contains(point) }
  }

  @discardableResult
  public static func replaceLatex(
    of target: EditorMathTarget,
    with newLatex: String,
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    guard !isReadOnly else { return .rejected(.readOnly) }
    guard model.marked == nil else { return .rejected(.composing) }
    guard model.revision == target.revision else { return .rejected(.staleRevision) }

    let paragraphs = model.document.paragraphs
    let resolvedStart = model.document.indexOf(target.paragraphID)
    guard resolvedStart == target.paragraphRange.lowerBound,
      target.paragraphRange.lowerBound >= 0,
      target.paragraphRange.upperBound < paragraphs.count
    else {
      return .rejected(.staleRevision)
    }

    if target.isMultiline {
      return replaceMultilineDisplayMath(target: target, newLatex: newLatex, in: model)
    }
    return replaceSingleParagraphMath(target: target, newLatex: newLatex, in: model)
  }

  // MARK: - Private methods

  private static func findTarget(
    at position: TextPosition, in targets: [EditorMathTarget]
  ) -> EditorMathTarget? {
    targets.first { target in
      guard target.paragraphRange.contains(position.paragraph) else { return false }
      if let range = target.inlineRange {
        return range.lowerBound <= position.offset && position.offset <= range.upperBound
      }
      return true
    }
  }

  private static func collectTargets(
    in model: EditorModel, layout: NoteLayout?
  ) -> [EditorMathTarget] {
    let paragraphs = model.document.paragraphs
    var results: [EditorMathTarget] = []
    var index = 0

    while index < paragraphs.count {
      let paragraph = paragraphs[index]
      let content = paragraph.content
      let block = content.block

      if content.isAutomaticFormattingDisabled,
        !(block.kind == .paragraph && isMathFenceParagraph(content))
      {
        let literalQuote = block.quote
        if content.literalContext == .continuing {
          index += 1
          while index < paragraphs.count {
            let candidate = paragraphs[index].content
            if candidate.block.quote < literalQuote || candidate.literalContext == .none {
              break
            }
            index += 1
            if candidate.literalContext == .final {
              break
            }
          }
        } else {
          index += 1
        }
        continue
      }

      if block.kind == .paragraph, isMathFenceParagraph(content) {
        let quote = block.quote
        var closeIndex: Int?
        var cursor = index + 1
        while cursor < paragraphs.count {
          let candidate = paragraphs[cursor].content
          if candidate.block.quote < quote { break }
          if candidate.block.kind == .paragraph, candidate.block.quote == quote,
            isMathFenceParagraph(candidate)
          {
            closeIndex = cursor
            break
          }
          cursor += 1
        }
        if let close = closeIndex {
          if close > index + 1 {
            let bodyLines = ((index + 1)..<close).map { paragraphs[$0].content.string }
            let joined = bodyLines.joined(separator: "\n")
            if !joined.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
              let range = index...close
              let rect = paragraphRangeRect(range, paragraphs: paragraphs, layout: layout)
              results.append(
                EditorMathTarget(
                  paragraphID: paragraph.id,
                  paragraphRange: range,
                  inlineRange: nil,
                  latex: joined,
                  isDisplay: true,
                  isMultiline: true,
                  revision: model.revision,
                  rect: rect))
            }
          }
          index = close + 1
          continue
        }
      }

      if content.isAutomaticFormattingDisabled {
        index += 1
        continue
      }

      if block.kind == .paragraph, let single = extractSingleLineDisplayMath(in: content) {
        let rect = singleParagraphRect(
          paragraphIndex: index, inlineRange: single.range, paragraphs: paragraphs, layout: layout,
          isDisplay: true)
        results.append(
          EditorMathTarget(
            paragraphID: paragraph.id,
            paragraphRange: index...index,
            inlineRange: single.range,
            latex: single.latex,
            isDisplay: true,
            isMultiline: false,
            revision: model.revision,
            rect: rect))
        index += 1
        continue
      }

      let supportsInlineMath =
        !block.kind.isVerbatim && !block.kind.isTable && block.kind != .rule
        && !block.kind.isAttachment && !content.text.isEmpty
      if supportsInlineMath {
        let codeRanges = content.spans.compactMap { $0.style == .code ? $0.range : nil }
        let rawTokens = ParagraphLayout.scanInlineMathTokens(
          in: content.text, excluding: codeRanges)
        let tokens =
          content.original.map { filterEscapedInlineTokens(rawTokens, original: $0) } ?? rawTokens
        for token in tokens {
          let rect = singleParagraphRect(
            paragraphIndex: index, inlineRange: token.range, paragraphs: paragraphs, layout: layout,
            isDisplay: false)
          results.append(
            EditorMathTarget(
              paragraphID: paragraph.id,
              paragraphRange: index...index,
              inlineRange: token.range,
              latex: token.latex,
              isDisplay: false,
              isMultiline: false,
              revision: model.revision,
              rect: rect))
        }
      }

      index += 1
    }

    return results
  }

  private static func replaceSingleParagraphMath(
    target: EditorMathTarget, newLatex: String, in model: EditorModel
  ) -> EditorCommandOutcome {
    guard let range = target.inlineRange else { return .rejected(.invalidRange) }
    let paragraph = model.document.paragraphs[target.paragraphRange.lowerBound]
    let units = paragraph.content.text
    guard range.lowerBound >= 0, range.upperBound <= units.count, range.count >= 3 else {
      return .rejected(.invalidRange)
    }

    let isDoubleDelimiter =
      range.count >= 5 && units[range.lowerBound] == 0x24 && units[range.lowerBound + 1] == 0x24
      && units[range.upperBound - 2] == 0x24 && units[range.upperBound - 1] == 0x24
    let isSingleDelimiter =
      !isDoubleDelimiter && units[range.lowerBound] == 0x24 && units[range.upperBound - 1] == 0x24
    guard isDoubleDelimiter || isSingleDelimiter else { return .rejected(.invalidRange) }

    guard isValidSingleLineLatex(newLatex, isDoubleDelimiter: isDoubleDelimiter) else {
      return .rejected(.invalidRange)
    }

    let delimiterLength = isDoubleDelimiter ? 2 : 1
    let innerLower = range.lowerBound + delimiterLength
    let innerUpper = range.upperBound - delimiterLength
    let currentInner = String(decoding: units[innerLower..<innerUpper], as: UTF16.self)
    if currentInner == newLatex {
      return .rejected(.noChange)
    }

    let newUnits = Array(newLatex.utf16)
    let operation = Operation.replaceText(
      id: paragraph.id, from: innerLower, to: innerUpper, insert: newUnits, styles: nil)
    let caretAfter = ModelPosition(id: paragraph.id, offset: innerLower + newUnits.count)
    guard model.run([operation], origin: .command, caretAfter: caretAfter) != nil else {
      return .rejected(.invalidRange)
    }
    return .applied
  }

  private static func replaceMultilineDisplayMath(
    target: EditorMathTarget, newLatex: String, in model: EditorModel
  ) -> EditorCommandOutcome {
    let paragraphs = model.document.paragraphs
    let openIndex = target.paragraphRange.lowerBound
    let closeIndex = target.paragraphRange.upperBound
    guard closeIndex > openIndex + 1,
      isMathFenceLine(paragraphs[openIndex].content.text),
      isMathFenceLine(paragraphs[closeIndex].content.text)
    else {
      return .rejected(.invalidRange)
    }

    guard isValidMultilineLatex(newLatex) else {
      return .rejected(.invalidRange)
    }

    let normalized = newLatex.replacingOccurrences(of: "\r\n", with: "\n")
      .replacingOccurrences(of: "\r", with: "\n")
    let newLines = normalized.split(separator: "\n", omittingEmptySubsequences: false).map(
      String.init)
    let existingRange = (openIndex + 1)..<closeIndex
    let existingLines = existingRange.map { paragraphs[$0].content.string }
    if existingLines == newLines {
      return .rejected(.noChange)
    }

    let quote = paragraphs[openIndex].content.block.quote
    let bodyBlock = BlockStyle(kind: .paragraph, depth: 0, quote: quote)
    var operations: [Operation] = []
    let commonCount = min(existingRange.count, newLines.count)

    for offset in 0..<commonCount {
      let existingParagraph = paragraphs[openIndex + 1 + offset]
      if existingParagraph.content.string != newLines[offset]
        || existingParagraph.content.block != bodyBlock || !existingParagraph.content.spans.isEmpty
        || existingParagraph.content.literalContext != .continuing
      {
        var updated = LineContent(newLines[offset], block: bodyBlock)
        updated.literalContext = .continuing
        updated.originalLineEnding = existingParagraph.content.originalLineEnding
        operations.append(.setContent(id: existingParagraph.id, content: updated))
      }
    }

    var lastBodyID =
      commonCount > 0 ? paragraphs[openIndex + commonCount].id : paragraphs[openIndex].id
    if newLines.count > existingRange.count {
      var insertedItems: [ParagraphItem] = []
      for line in newLines[commonCount...] {
        let newID = model.document.allocateID()
        var content = LineContent(line, block: bodyBlock)
        content.literalContext = .continuing
        insertedItems.append(ParagraphItem(id: newID, content: content))
        lastBodyID = newID
      }
      let anchorID =
        existingRange.isEmpty ? paragraphs[openIndex].id : paragraphs[closeIndex - 1].id
      operations.append(.insertParagraphs(afterID: anchorID, items: insertedItems))
    } else if newLines.count < existingRange.count {
      let removedIDs = ((openIndex + 1 + commonCount)..<closeIndex).map { paragraphs[$0].id }
      operations.append(.removeParagraphs(ids: removedIDs))
    }

    guard !operations.isEmpty else { return .rejected(.noChange) }
    let caretOffset = newLines.last?.utf16.count ?? 0
    let caretAfter = ModelPosition(id: lastBodyID, offset: caretOffset)
    guard model.run(operations, origin: .command, caretAfter: caretAfter) != nil else {
      return .rejected(.invalidRange)
    }
    return .applied
  }

  private static func isValidSingleLineLatex(_ latex: String, isDoubleDelimiter: Bool) -> Bool {
    guard !latex.contains("\n"), !latex.contains("\r") else { return false }
    guard !latex.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
    let units = Array(latex.utf16)
    if hasTrailingOddBackslashes(units) { return false }
    if isDoubleDelimiter {
      var index = 0
      while index + 1 < units.count {
        if units[index] == 0x24, units[index + 1] == 0x24, !isEscaped(units, at: index) {
          return false
        }
        index += 1
      }
      return true
    }
    if UTF16Class.isWhitespace(units[0]) || UTF16Class.isWhitespace(units[units.count - 1]) {
      return false
    }
    for index in 0..<units.count {
      if units[index] == 0x24, !isEscaped(units, at: index) {
        return false
      }
    }
    return true
  }

  private static func isValidMultilineLatex(_ latex: String) -> Bool {
    guard !latex.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
    let normalized = latex.replacingOccurrences(of: "\r\n", with: "\n")
      .replacingOccurrences(of: "\r", with: "\n")
    let lines = normalized.split(separator: "\n", omittingEmptySubsequences: false)
    for line in lines {
      let units = Array(line.utf16)
      if isMathFenceLine(units) { return false }
      var index = 0
      while index + 1 < units.count {
        if units[index] == 0x24, units[index + 1] == 0x24, !isEscaped(units, at: index) {
          return false
        }
        index += 1
      }
    }
    return true
  }

  private static func hasTrailingOddBackslashes(_ units: [UInt16]) -> Bool {
    var count = 0
    var cursor = units.count - 1
    while cursor >= 0, units[cursor] == 0x5C {
      count += 1
      cursor -= 1
    }
    return count % 2 == 1
  }

  private static func isMathFenceParagraph(_ content: LineContent) -> Bool {
    guard isMathFenceLine(content.text) else { return false }
    guard !content.spans.contains(where: { $0.style == .code }) else { return false }
    if let original = content.original {
      let stripped = stripQuoteMarkers(Array(original.utf16), quoteDepth: content.block.quote)
      return isMathFenceLine(stripped)
    }
    return true
  }

  private static func extractSingleLineDisplayMath(
    in content: LineContent
  ) -> (range: Range<Int>, latex: String)? {
    guard let single = extractSingleLineDisplayMath(content.text) else { return nil }
    let hasOverlappingCode = content.spans.contains {
      $0.style == .code && $0.range.overlaps(single.range)
    }
    guard !hasOverlappingCode else { return nil }
    if let original = content.original {
      let stripped = stripQuoteMarkers(Array(original.utf16), quoteDepth: content.block.quote)
      guard extractSingleLineDisplayMath(stripped) != nil else { return nil }
    }
    return single
  }

  private static func stripQuoteMarkers(_ units: [UInt16], quoteDepth: Int) -> [UInt16] {
    guard quoteDepth > 0 else { return units }
    var cursor = 0
    var remaining = quoteDepth
    while remaining > 0, cursor < units.count {
      var spaces = 0
      while cursor < units.count, spaces < 3, units[cursor] == 0x20 {
        cursor += 1
        spaces += 1
      }
      guard cursor < units.count, units[cursor] == 0x3E else { break }
      cursor += 1
      if cursor < units.count, units[cursor] == 0x20 || units[cursor] == 0x09 {
        cursor += 1
      }
      remaining -= 1
    }
    return Array(units[cursor...])
  }

  private static func isMathFenceLine(_ units: [UInt16]) -> Bool {
    var start = 0
    while start < units.count, start < 3, units[start] == 0x20 { start += 1 }
    guard start + 1 < units.count, units[start] == 0x24, units[start + 1] == 0x24 else {
      return false
    }
    var cursor = start + 2
    while cursor < units.count {
      if units[cursor] != 0x20 && units[cursor] != 0x09 { return false }
      cursor += 1
    }
    return true
  }

  private static func extractSingleLineDisplayMath(
    _ units: [UInt16]
  ) -> (range: Range<Int>, latex: String)? {
    var start = 0
    while start < units.count, units[start] == 0x20 || units[start] == 0x09 { start += 1 }
    var end = units.count
    while end > start, units[end - 1] == 0x20 || units[end - 1] == 0x09 { end -= 1 }
    guard end - start >= 5 else { return nil }
    guard units[start] == 0x24, units[start + 1] == 0x24,
      units[end - 2] == 0x24, units[end - 1] == 0x24
    else { return nil }
    var cursor = start + 2
    while cursor + 1 < end - 2 {
      if units[cursor] == 0x24, units[cursor + 1] == 0x24, !isEscaped(units, at: cursor) {
        return nil
      }
      cursor += 1
    }
    guard !isEscaped(units, at: end - 2) else { return nil }
    let inner = String(decoding: units[(start + 2)..<(end - 2)], as: UTF16.self)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    guard !inner.isEmpty else { return nil }
    return (range: start..<end, latex: inner)
  }

  private static func isEscaped(_ units: [UInt16], at index: Int) -> Bool {
    var backslashes = 0
    var cursor = index - 1
    while cursor >= 0, units[cursor] == 0x5C {
      backslashes += 1
      cursor -= 1
    }
    return backslashes % 2 == 1
  }

  private static func filterEscapedInlineTokens(
    _ tokens: [ParagraphLayout.InlineMathToken],
    original: String
  ) -> [ParagraphLayout.InlineMathToken] {
    guard !tokens.isEmpty else { return [] }
    let units = Array(original.utf16)
    let originalCodeRanges = backtickCodeRanges(in: units)
    let originalTokens = ParagraphLayout.scanInlineMathTokens(
      in: units, excluding: originalCodeRanges)
    guard !originalTokens.isEmpty else { return [] }
    var kept: [ParagraphLayout.InlineMathToken] = []
    var originalCursor = 0
    for token in tokens {
      guard originalCursor < originalTokens.count else { break }
      if token.latex == originalTokens[originalCursor].latex {
        kept.append(token)
        originalCursor += 1
      }
    }
    return kept
  }

  private static func backtickCodeRanges(in units: [UInt16]) -> [Range<Int>] {
    var ranges: [Range<Int>] = []
    var index = 0
    let count = units.count
    while index < count {
      if units[index] == 0x5C, index + 1 < count {
        index += 2
        continue
      }
      guard units[index] == 0x60 else {
        index += 1
        continue
      }
      var run = 0
      while index + run < count, units[index + run] == 0x60 { run += 1 }
      var cursor = index + run
      var closeStart: Int?
      while cursor < count {
        if units[cursor] == 0x60 {
          var closeRun = 0
          while cursor + closeRun < count, units[cursor + closeRun] == 0x60 { closeRun += 1 }
          if closeRun == run {
            closeStart = cursor
            break
          }
          cursor += closeRun
        } else {
          cursor += 1
        }
      }
      if let closeStart {
        ranges.append(index..<(closeStart + run))
        index = closeStart + run
      } else {
        index += run
      }
    }
    return ranges
  }

  private static func paragraphRangeRect(
    _ range: ClosedRange<Int>, paragraphs: [Paragraph], layout: NoteLayout?
  ) -> CGRect {
    guard let layout, layout.count == paragraphs.count else { return .zero }
    var minY: CGFloat?
    var maxY: CGFloat?
    for index in range {
      guard !layout.isCollapsed(paragraphID: paragraphs[index].id) else { continue }
      let top = layout.top(of: index)
      let bottom = top + layout.layout(index).height
      minY = minY.map { min($0, top) } ?? top
      maxY = maxY.map { max($0, bottom) } ?? bottom
    }
    guard let top = minY, let bottom = maxY else { return .zero }
    let width = max(0, layout.width - layout.padding * 2)
    return CGRect(x: layout.padding, y: top, width: width, height: max(0, bottom - top))
  }

  private static func singleParagraphRect(
    paragraphIndex: Int,
    inlineRange: Range<Int>,
    paragraphs: [Paragraph],
    layout: NoteLayout?,
    isDisplay: Bool
  ) -> CGRect {
    guard let layout, layout.count == paragraphs.count else { return .zero }
    if isDisplay {
      return paragraphRangeRect(
        paragraphIndex...paragraphIndex, paragraphs: paragraphs, layout: layout)
    }
    let paragraphLayout = layout.layout(paragraphIndex)
    let rects = paragraphLayout.rects(for: inlineRange)
    guard let first = rects.first else { return .zero }
    let combined = rects.dropFirst().reduce(first) { $0.union($1) }
    return combined.offsetBy(dx: layout.padding, dy: layout.top(of: paragraphIndex))
  }
}
