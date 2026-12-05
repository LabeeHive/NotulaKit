import Foundation

public enum EditorFootnoteQuery {
  private struct DefinitionEntry {
    var identifier: String
    var paragraphRange: ClosedRange<Int>
    var paragraphID: Int
    var body: [String]
  }

  private struct ReferenceOccurrence {
    var identifier: String
    var reference: FootnoteReference
    var position: TextPosition
    var paragraphID: Int
    var range: Range<Int>
  }

  private struct OriginalBracketToken {
    var identifier: String
    var isEscaped: Bool
  }

  public static func activation(at position: TextPosition, in model: EditorModel)
    -> FootnoteActivation?
  {
    guard model.marked == nil,
      position.paragraph >= 0,
      position.paragraph < model.document.paragraphs.count
    else { return nil }
    let paragraph = model.document.paragraphs[position.paragraph]
    guard !paragraph.content.block.kind.isVerbatim else { return nil }
    let hasShortcutLinkCandidate = paragraph.content.spans.contains { span in
      guard case .link = span.style,
        span.range.lowerBound >= 0,
        span.range.upperBound <= paragraph.content.text.count,
        span.range.count >= 2
      else { return false }
      return paragraph.content.text[span.range.lowerBound] == 0x5E
    }
    let definedIdentifiers =
      hasShortcutLinkCandidate
      ? Set(
        collectDefinitions(
          in: model.document.paragraphs, syntaxAdapter: model.document.syntaxAdapter
        ).keys)
      : Set<String>()
    let occurrences = scanValidReferences(
      in: paragraph,
      paragraphIndex: position.paragraph,
      definedIdentifiers: definedIdentifiers,
      syntaxAdapter: model.document.syntaxAdapter
    )
    guard let match = occurrences.first(where: { $0.range.contains(position.offset) }) else {
      return nil
    }
    return FootnoteActivation(
      identifier: match.identifier,
      paragraphIndex: position.paragraph,
      range: match.range
    )
  }

  public static func resolve(at position: TextPosition, in model: EditorModel)
    -> EditorFootnoteInfo?
  {
    let snapshot = collectSnapshot(in: model)
    guard
      let match = snapshot.references.first(where: { occurrence in
        occurrence.position.paragraph == position.paragraph
          && occurrence.range.lowerBound <= position.offset
          && position.offset <= occurrence.range.upperBound
      })
    else { return nil }
    return buildInfo(for: match, snapshot: snapshot, revision: model.revision)
  }

  public static func allReferences(in model: EditorModel) -> [EditorFootnoteInfo] {
    let snapshot = collectSnapshot(in: model)
    return snapshot.references.map {
      buildInfo(for: $0, snapshot: snapshot, revision: model.revision)
    }
  }

  public static func references(for identifier: String, in model: EditorModel)
    -> [EditorFootnoteInfo]
  {
    let snapshot = collectSnapshot(in: model)
    return snapshot.references
      .filter { $0.identifier == identifier }
      .map { buildInfo(for: $0, snapshot: snapshot, revision: model.revision) }
  }

  public static func definitionRange(for identifier: String, in model: EditorModel)
    -> ClosedRange<Int>?
  {
    let definitions = collectDefinitions(
      in: model.document.paragraphs, syntaxAdapter: model.document.syntaxAdapter)
    return definitions[identifier]?.first?.paragraphRange
  }

  package static func allDefinitionIdentifiers(in model: EditorModel) -> Set<String> {
    let definitions = collectDefinitions(
      in: model.document.paragraphs, syntaxAdapter: model.document.syntaxAdapter)
    return Set(definitions.keys)
  }

  package static func definitionRanges(for identifier: String, in model: EditorModel)
    -> [ClosedRange<Int>]
  {
    let definitions = collectDefinitions(
      in: model.document.paragraphs, syntaxAdapter: model.document.syntaxAdapter)
    return definitions[identifier]?.map(\.paragraphRange) ?? []
  }

  package static func lastDefinitionEndIndex(in model: EditorModel) -> Int? {
    let definitions = collectDefinitions(
      in: model.document.paragraphs, syntaxAdapter: model.document.syntaxAdapter)
    return definitions.values.flatMap { $0 }.map(\.paragraphRange.upperBound).max()
  }

  package static func referenceOccurrences(for identifier: String, in model: EditorModel) -> [(
    paragraphIndex: Int, paragraphID: Int, range: Range<Int>
  )] {
    let snapshot = collectSnapshot(in: model)
    return snapshot.references
      .filter { $0.identifier == identifier }
      .map {
        (paragraphIndex: $0.position.paragraph, paragraphID: $0.paragraphID, range: $0.range)
      }
  }

  @discardableResult
  public static func jumpToDefinition(from info: EditorFootnoteInfo, in model: EditorModel)
    -> TextPosition?
  {
    let targetParagraphIndex: Int
    if let definitionID = info.definitionParagraphID {
      let resolved = model.document.indexOf(definitionID)
      guard resolved >= 0 else { return nil }
      targetParagraphIndex = resolved
    } else if let range = definitionRange(for: info.identifier, in: model) {
      targetParagraphIndex = range.lowerBound
    } else {
      return nil
    }
    let target = TextPosition(paragraph: targetParagraphIndex, offset: 0)
    model.setCaret(target)
    return model.caret
  }

  @discardableResult
  public static func returnToReference(_ info: EditorFootnoteInfo, in model: EditorModel)
    -> TextPosition?
  {
    let paragraphIndex = model.document.indexOf(info.referenceParagraphID)
    guard paragraphIndex >= 0, paragraphIndex < model.document.count else { return nil }
    let paragraph = model.document.paragraphs[paragraphIndex]
    let definitions = collectDefinitions(
      in: model.document.paragraphs, syntaxAdapter: model.document.syntaxAdapter)
    let occurrences = scanValidReferences(
      in: paragraph, paragraphIndex: paragraphIndex, definedIdentifiers: Set(definitions.keys),
      syntaxAdapter: model.document.syntaxAdapter
    )
    .filter { $0.identifier == info.identifier }
    let targetOffset: Int
    if let best = occurrences.min(by: {
      abs($0.range.lowerBound - info.referenceRange.lowerBound)
        < abs($1.range.lowerBound - info.referenceRange.lowerBound)
    }) {
      targetOffset = best.range.lowerBound
    } else {
      targetOffset = min(info.referencePosition.offset, paragraph.length)
    }
    let target = TextPosition(paragraph: paragraphIndex, offset: targetOffset)
    model.setCaret(target)
    return model.caret
  }

  // MARK: - Private methods

  private static func collectSnapshot(in model: EditorModel) -> (
    definitions: [String: [DefinitionEntry]], references: [ReferenceOccurrence]
  ) {
    let paragraphs = model.document.paragraphs
    let syntaxAdapter = model.document.syntaxAdapter
    let definitions = collectDefinitions(in: paragraphs, syntaxAdapter: syntaxAdapter)
    var references: [ReferenceOccurrence] = []
    for (index, paragraph) in paragraphs.enumerated() {
      guard !paragraph.content.block.kind.isVerbatim else { continue }
      references.append(
        contentsOf: scanValidReferences(
          in: paragraph, paragraphIndex: index, definedIdentifiers: Set(definitions.keys),
          syntaxAdapter: syntaxAdapter))
    }
    return (definitions: definitions, references: references)
  }

  private static func buildInfo(
    for occurrence: ReferenceOccurrence,
    snapshot: (definitions: [String: [DefinitionEntry]], references: [ReferenceOccurrence]),
    revision: Int
  ) -> EditorFootnoteInfo {
    let entries = snapshot.definitions[occurrence.identifier] ?? []
    let primary = entries.first
    let sameIdentifierRefs = snapshot.references.filter { $0.identifier == occurrence.identifier }
    return EditorFootnoteInfo(
      identifier: occurrence.identifier,
      reference: occurrence.reference,
      referencePosition: occurrence.position,
      referenceParagraphID: occurrence.paragraphID,
      referenceRange: occurrence.range,
      definitionParagraphRange: primary?.paragraphRange,
      definitionParagraphID: primary?.paragraphID,
      definitionBody: primary?.body ?? [],
      isDefined: primary != nil,
      isDuplicateDefinition: entries.count > 1,
      duplicateDefinitionRanges: entries.map(\.paragraphRange),
      allReferencePositions: sameIdentifierRefs.map(\.position),
      allReferenceParagraphIDs: sameIdentifierRefs.map(\.paragraphID),
      revision: revision)
  }

  private static func collectDefinitions(
    in paragraphs: [Paragraph],
    syntaxAdapter: (any DocumentSyntaxAdapterProtocol)?
  ) -> [String: [DefinitionEntry]] {
    guard let syntaxAdapter else { return [:] }
    var definitions: [String: [DefinitionEntry]] = [:]
    var fenceOpener: LineContent?
    var index = 0

    while index < paragraphs.count {
      let content = paragraphs[index].content
      if let opener = fenceOpener, StructureRules.leavesContainer(content, openedBy: opener) {
        fenceOpener = nil
      }
      if case .fence = content.block.kind {
        fenceOpener = fenceOpener == nil ? content : nil
        index += 1
        continue
      }
      if fenceOpener != nil {
        index += 1
        continue
      }
      guard content.block.kind == .paragraph, content.block.quote == 0,
        let header = syntaxAdapter.parseFootnoteDefinitionHeader(content.string)
      else {
        index += 1
        continue
      }

      var bodyLines = header.body.isEmpty ? [] : [header.body]
      var endIndex = index
      var pendingBlankCount = 0
      var cursor = index + 1

      while cursor < paragraphs.count {
        let candidate = paragraphs[cursor].content
        if case .fence = candidate.block.kind { break }
        if candidate.block.quote != 0 { break }
        if candidate.block.kind == .paragraph, isBlank(candidate.text) {
          pendingBlankCount += 1
          cursor += 1
          continue
        }
        if let continuation = continuationLineText(for: candidate) {
          if pendingBlankCount > 0 {
            for _ in 0..<pendingBlankCount { bodyLines.append("") }
            pendingBlankCount = 0
          }
          bodyLines.append(continuation)
          endIndex = cursor
          cursor += 1
          continue
        }
        break
      }

      let entry = DefinitionEntry(
        identifier: header.identifier,
        paragraphRange: index...endIndex,
        paragraphID: paragraphs[index].id,
        body: bodyLines)
      definitions[header.identifier, default: []].append(entry)
      index = endIndex + 1
    }

    return definitions
  }

  private static func continuationLineText(for content: LineContent) -> String? {
    if content.block.kind == .code {
      return content.string
    }
    guard content.block.kind == .paragraph else { return nil }
    let text = content.string
    if text.hasPrefix("    ") {
      return String(text.dropFirst(4))
    }
    if text.hasPrefix("\t") {
      return String(text.dropFirst(1))
    }
    if let original = content.original {
      if original.hasPrefix("    ") {
        return String(original.dropFirst(4))
      }
      if original.hasPrefix("\t") {
        return String(original.dropFirst(1))
      }
    }
    return nil
  }

  private static func scanValidReferences(
    in paragraph: Paragraph,
    paragraphIndex: Int,
    definedIdentifiers: Set<String>,
    syntaxAdapter: (any DocumentSyntaxAdapterProtocol)?
  ) -> [ReferenceOccurrence] {
    guard let syntaxAdapter else { return [] }
    let content = paragraph.content
    let codeRanges = content.spans.compactMap { $0.style == .code ? $0.range : nil }
    let rawMatches = syntaxAdapter.scanFootnoteReferences(in: content.string)
    var combined = rawMatches.filter { match in
      !codeRanges.contains { $0.overlaps(match.range) }
    }

    // NOTE: Single-token footnote definitions may be resolved as shortcut link references during inline parsing.
    let linkMatches = scanLinkResolvedReferences(
      in: content, definedIdentifiers: definedIdentifiers, excluding: codeRanges)
    for linkMatch in linkMatches {
      let overlapsExisting = combined.contains { $0.range.overlaps(linkMatch.range) }
      if !overlapsExisting {
        combined.append(linkMatch)
      }
    }
    guard !combined.isEmpty else { return [] }
    combined.sort { $0.range.lowerBound < $1.range.lowerBound }

    let filteredMatches: [(range: Range<Int>, reference: FootnoteReference)]
    if let original = content.original {
      filteredMatches = filterEscapedUsingOriginal(
        combined, original: original, syntaxAdapter: syntaxAdapter)
    } else {
      filteredMatches = combined
    }

    return filteredMatches.map { match in
      ReferenceOccurrence(
        identifier: match.reference.identifier,
        reference: match.reference,
        position: TextPosition(paragraph: paragraphIndex, offset: match.range.lowerBound),
        paragraphID: paragraph.id,
        range: match.range)
    }
  }

  private static func scanLinkResolvedReferences(
    in content: LineContent,
    definedIdentifiers: Set<String>,
    excluding codeRanges: [Range<Int>]
  ) -> [(range: Range<Int>, reference: FootnoteReference)] {
    let units = content.text
    var results: [(range: Range<Int>, reference: FootnoteReference)] = []
    for span in content.spans {
      guard case .link = span.style else { continue }
      guard !codeRanges.contains(where: { $0.overlaps(span.range) }) else { continue }
      guard span.range.lowerBound >= 0, span.range.upperBound <= units.count,
        span.range.count >= 2, units[span.range.lowerBound] == 0x5E
      else { continue }
      let identifier = String(
        decoding: units[(span.range.lowerBound + 1)..<span.range.upperBound], as: UTF16.self)
      guard FootnoteReference.isValidIdentifier(identifier),
        definedIdentifiers.contains(identifier)
      else { continue }
      results.append((range: span.range, reference: FootnoteReference(identifier: identifier)))
    }
    return results
  }

  private static func filterEscapedUsingOriginal(
    _ matches: [(range: Range<Int>, reference: FootnoteReference)],
    original: String,
    syntaxAdapter: any DocumentSyntaxAdapterProtocol
  ) -> [(range: Range<Int>, reference: FootnoteReference)] {
    let originalMatches = syntaxAdapter.scanFootnoteReferences(in: original)
    if originalMatches.isEmpty {
      return []
    }
    let tokens = scanOriginalBracketTokens(in: original)
    var tokenCursor = 0
    var kept: [(range: Range<Int>, reference: FootnoteReference)] = []
    for match in matches {
      while tokenCursor < tokens.count
        && tokens[tokenCursor].identifier != match.reference.identifier
      {
        tokenCursor += 1
      }
      if tokenCursor < tokens.count {
        if !tokens[tokenCursor].isEscaped {
          kept.append(match)
        }
        tokenCursor += 1
      } else {
        kept.append(match)
      }
    }
    return kept
  }

  private static func scanOriginalBracketTokens(in original: String) -> [OriginalBracketToken] {
    let units = Array(original.utf16)
    let count = units.count
    var tokens: [OriginalBracketToken] = []
    var index = 0
    while index < count {
      let unit = units[index]
      if unit == 0x60 {
        var run = 0
        while index + run < count, units[index + run] == 0x60 { run += 1 }
        if let close = findBacktickRun(units, from: index + run, length: run) {
          index = close + run
          continue
        }
        index += run
        continue
      }
      if unit == 0x5B, index + 2 < count, units[index + 1] == 0x5E,
        let close = findClosingBracket(units, from: index + 2)
      {
        let end = close + 1
        let identifier = String(decoding: units[(index + 2)..<close], as: UTF16.self)
        let isFollowedByLinkOrDef =
          end < count && (units[end] == 0x28 || units[end] == 0x5B || units[end] == 0x3A)
        if FootnoteReference.isValidIdentifier(identifier), !isFollowedByLinkOrDef {
          tokens.append(
            OriginalBracketToken(
              identifier: identifier, isEscaped: isEscaped(units, at: index)))
          index = end
          continue
        }
      }
      index += 1
    }
    return tokens
  }

  private static func findBacktickRun(_ units: [UInt16], from start: Int, length: Int) -> Int? {
    var cursor = start
    while cursor < units.count {
      if units[cursor] == 0x60 {
        var run = 0
        while cursor + run < units.count, units[cursor + run] == 0x60 { run += 1 }
        if run == length { return cursor }
        cursor += run
      } else {
        cursor += 1
      }
    }
    return nil
  }

  private static func findClosingBracket(_ units: [UInt16], from start: Int) -> Int? {
    var cursor = start
    while cursor < units.count {
      let unit = units[cursor]
      if unit == 0x5D { return cursor }
      if unit == 0x5B || unit == 0x5E || unit == 0x0A || unit == 0x0D || unit == 0x20
        || unit == 0x09
      {
        return nil
      }
      cursor += 1
    }
    return nil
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

  private static func isBlank(_ units: [UInt16]) -> Bool {
    units.allSatisfy { $0 == 0x20 || $0 == 0x09 }
  }
}
