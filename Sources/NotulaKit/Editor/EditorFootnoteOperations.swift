import Foundation

public enum EditorFootnoteOperations {
  // MARK: - Public methods

  @discardableResult
  public static func insertFootnote(
    label: String? = nil,
    definition: String,
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    if isReadOnly { return .rejected(.readOnly) }
    if model.marked != nil { return .rejected(.composing) }

    let paragraphs = model.document.paragraphs
    guard !paragraphs.isEmpty else { return .rejected(.invalidRange) }

    let existingDefinitions = EditorFootnoteQuery.allDefinitionIdentifiers(in: model)
    let resolvedLabel: String
    if let label, !label.isEmpty {
      guard FootnoteReference.isValidIdentifier(label) else {
        return .rejected(.invalidRange)
      }
      resolvedLabel = label
    } else {
      let existingReferences = Set(
        EditorFootnoteQuery.allReferences(in: model).map(\.identifier))
      let usedIdentifiers = existingDefinitions.union(existingReferences)
      resolvedLabel = nextAvailableLabel(excluding: usedIdentifiers)
    }

    let referenceUnits = Array("[^\(resolvedLabel)]".utf16)
    var operations: [Operation] = []
    let startParagraph: Paragraph
    let startOffset: Int
    let survivingLastID: Int
    let removedRange: ClosedRange<Int>?

    if let selection = model.selection {
      let startIndex = selection.start.paragraph
      let endIndex = selection.end.paragraph
      startParagraph = paragraphs[startIndex]
      startOffset = min(max(selection.start.offset, 0), startParagraph.length)

      if startIndex == endIndex {
        let endOffset = min(max(selection.end.offset, startOffset), startParagraph.length)
        operations.append(
          .replaceText(
            id: startParagraph.id,
            from: startOffset,
            to: endOffset,
            insert: referenceUnits,
            styles: nil))
        survivingLastID = paragraphs[paragraphs.count - 1].id
        removedRange = nil
      } else {
        let endParagraph = paragraphs[endIndex]
        let endOffset = min(max(selection.end.offset, 0), endParagraph.length)
        if endOffset > 0 {
          operations.append(
            .replaceText(
              id: endParagraph.id,
              from: 0,
              to: endOffset,
              insert: [],
              styles: nil))
        }
        operations.append(
          .replaceText(
            id: startParagraph.id,
            from: startOffset,
            to: startParagraph.length,
            insert: referenceUnits,
            styles: nil))
        if endIndex - startIndex > 1 {
          let middleIDs = paragraphs[(startIndex + 1)..<endIndex].map(\.id)
          operations.append(.removeParagraphs(ids: middleIDs))
        }
        operations.append(.join(id: startParagraph.id, nextID: endParagraph.id, restoring: nil))
        survivingLastID =
          endIndex == paragraphs.count - 1 ? startParagraph.id : paragraphs[paragraphs.count - 1].id
        removedRange = (startIndex + 1)...endIndex
      }
    } else {
      startParagraph = paragraphs[model.caret.paragraph]
      startOffset = min(max(model.caret.offset, 0), startParagraph.length)
      operations.append(
        .replaceText(
          id: startParagraph.id,
          from: startOffset,
          to: startOffset,
          insert: referenceUnits,
          styles: nil))
      survivingLastID = paragraphs[paragraphs.count - 1].id
      removedRange = nil
    }

    if !existingDefinitions.contains(resolvedLabel) {
      let definitionContents = buildDefinitionContents(
        label: resolvedLabel, text: definition, leadingIndent: "")
      let definitionItems = definitionContents.map { content in
        ParagraphItem(id: model.document.allocateID(), content: content)
      }

      let lastDefEnd = EditorFootnoteQuery.lastDefinitionEndIndex(in: model)
      let validDefEnd: Int? = lastDefEnd.flatMap { endIndex in
        if let removedRange, removedRange.contains(endIndex) { return nil }
        return endIndex
      }

      if let validDefEnd {
        operations.append(
          .insertParagraphs(afterID: paragraphs[validDefEnd].id, items: definitionItems))
      } else {
        let lastIndex = paragraphs.count - 1
        let isLastParagraphTargeted = survivingLastID == startParagraph.id
        let isLastParagraphCurrentlyBlank =
          !isLastParagraphTargeted
          && paragraphs[lastIndex].content.block.kind == .paragraph
          && paragraphs[lastIndex].content.block.quote == 0
          && isBlank(paragraphs[lastIndex].content.text)
        var itemsToInsert: [ParagraphItem] = []
        if !isLastParagraphCurrentlyBlank {
          itemsToInsert.append(
            ParagraphItem(id: model.document.allocateID(), content: LineContent()))
        }
        itemsToInsert.append(contentsOf: definitionItems)
        operations.append(.insertParagraphs(afterID: survivingLastID, items: itemsToInsert))
      }
    }

    let caretAfter = ModelPosition(
      id: startParagraph.id, offset: startOffset + referenceUnits.count)
    return model.run(operations, origin: .command, caretAfter: caretAfter) != nil
      ? .applied : .rejected(.noChange)
  }

  @discardableResult
  public static func updateDefinition(
    label: String,
    text: String,
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    if isReadOnly { return .rejected(.readOnly) }
    if model.marked != nil { return .rejected(.composing) }
    guard FootnoteReference.isValidIdentifier(label) else {
      return .rejected(.invalidRange)
    }

    guard let range = EditorFootnoteQuery.definitionRanges(for: label, in: model).first else {
      return .rejected(.noChange)
    }

    let paragraphs = model.document.paragraphs
    let headerParagraph = paragraphs[range.lowerBound]
    let leadingIndent = leadingHeaderIndent(in: headerParagraph.content.string)
    let newContents = buildDefinitionContents(
      label: label, text: text, leadingIndent: leadingIndent)

    let isUnchanged =
      paragraphs[range].count == newContents.count
      && zip(paragraphs[range], newContents).allSatisfy { existing, updated in
        existing.content.block == updated.block && existing.content.text == updated.text
      }
    if isUnchanged {
      return .rejected(.noChange)
    }

    var newHeaderContent = newContents[0]
    newHeaderContent.hasLeadingBOM = headerParagraph.content.hasLeadingBOM
    newHeaderContent.originalLineEnding = headerParagraph.content.originalLineEnding

    var operations: [Operation] = [
      .setContent(id: headerParagraph.id, content: newHeaderContent)
    ]

    if range.count > 1 {
      let oldContinuationIDs = paragraphs[(range.lowerBound + 1)...range.upperBound].map(\.id)
      operations.append(.removeParagraphs(ids: oldContinuationIDs))
    }

    if newContents.count > 1 {
      let newContinuationItems = newContents.dropFirst().map { content in
        ParagraphItem(id: model.document.allocateID(), content: content)
      }
      operations.append(
        .insertParagraphs(afterID: headerParagraph.id, items: newContinuationItems))
    }

    let caretAfter: ModelPosition?
    if model.selection == nil, range.contains(model.caret.paragraph),
      model.caret.paragraph > range.lowerBound
    {
      caretAfter = ModelPosition(id: headerParagraph.id, offset: newHeaderContent.length)
    } else {
      caretAfter = nil
    }

    return model.run(operations, origin: .command, caretAfter: caretAfter) != nil
      ? .applied : .rejected(.noChange)
  }

  @discardableResult
  public static func deleteReference(
    _ info: EditorFootnoteInfo,
    removeDefinitionIfUnused: Bool = true,
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    if isReadOnly { return .rejected(.readOnly) }
    if model.marked != nil { return .rejected(.composing) }
    guard FootnoteReference.isValidIdentifier(info.identifier) else {
      return .rejected(.invalidRange)
    }

    let allForLabel = EditorFootnoteQuery.referenceOccurrences(for: info.identifier, in: model)
    guard
      let match = allForLabel.first(where: {
        $0.paragraphID == info.referenceParagraphID && $0.range == info.referenceRange
      })
    else {
      return info.revision != model.revision ? .rejected(.staleRevision) : .rejected(.invalidRange)
    }

    let shouldRemoveDefinition = removeDefinitionIfUnused && allForLabel.count == 1
    let definitionRanges =
      shouldRemoveDefinition
      ? EditorFootnoteQuery.definitionRanges(for: info.identifier, in: model)
      : []

    let operations = buildDeletionOperations(
      references: [match],
      definitionRanges: definitionRanges,
      in: model.document.paragraphs)

    guard !operations.isEmpty else { return .rejected(.noChange) }
    return model.run(operations, origin: .command, caretAfter: nil) != nil
      ? .applied : .rejected(.noChange)
  }

  @discardableResult
  public static func deleteFootnote(
    label: String,
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    if isReadOnly { return .rejected(.readOnly) }
    if model.marked != nil { return .rejected(.composing) }
    guard FootnoteReference.isValidIdentifier(label) else {
      return .rejected(.invalidRange)
    }

    let occurrences = EditorFootnoteQuery.referenceOccurrences(for: label, in: model)
    let definitionRanges = EditorFootnoteQuery.definitionRanges(for: label, in: model)
    guard !occurrences.isEmpty || !definitionRanges.isEmpty else {
      return .rejected(.noChange)
    }

    let operations = buildDeletionOperations(
      references: occurrences,
      definitionRanges: definitionRanges,
      in: model.document.paragraphs)

    guard !operations.isEmpty else { return .rejected(.noChange) }
    return model.run(operations, origin: .command, caretAfter: nil) != nil
      ? .applied : .rejected(.noChange)
  }

  // MARK: - Private methods

  private static func nextAvailableLabel(excluding usedIdentifiers: Set<String>) -> String {
    var candidate = 1
    while usedIdentifiers.contains(String(candidate)) {
      candidate += 1
    }
    return String(candidate)
  }

  private static func buildDefinitionContents(
    label: String,
    text: String,
    leadingIndent: String
  ) -> [LineContent] {
    let normalized =
      text
      .replacingOccurrences(of: "\r\n", with: "\n")
      .replacingOccurrences(of: "\r", with: "\n")
    let rawLines = normalized.split(separator: "\n", omittingEmptySubsequences: false).map(
      String.init)
    let firstLine = rawLines.first ?? ""
    let header =
      firstLine.isEmpty
      ? "\(leadingIndent)[^\(label)]:"
      : "\(leadingIndent)[^\(label)]: \(firstLine)"
    var contents = [LineContent(header)]
    for line in rawLines.dropFirst() {
      if line.isEmpty {
        contents.append(LineContent())
      } else {
        contents.append(LineContent(line, block: BlockStyle(kind: .code)))
      }
    }
    return contents
  }

  private static func leadingHeaderIndent(in line: String) -> String {
    var count = 0
    for character in line {
      if character == " " && count < 3 {
        count += 1
      } else {
        break
      }
    }
    return String(repeating: " ", count: count)
  }

  private static func isBlank(_ units: [UInt16]) -> Bool {
    units.allSatisfy { $0 == 0x20 || $0 == 0x09 }
  }

  private static func buildDeletionOperations(
    references: [(paragraphIndex: Int, paragraphID: Int, range: Range<Int>)],
    definitionRanges: [ClosedRange<Int>],
    in paragraphs: [Paragraph]
  ) -> [Operation] {
    var indicesToRemove: Set<Int> = []
    for range in definitionRanges {
      for index in range {
        indicesToRemove.insert(index)
      }
    }

    for range in definitionRanges.sorted(by: { $0.lowerBound < $1.lowerBound }) {
      let precedingIndex = range.lowerBound - 1
      guard precedingIndex >= 0, !indicesToRemove.contains(precedingIndex) else { continue }
      let preceding = paragraphs[precedingIndex].content
      guard preceding.block.kind == .paragraph, preceding.block.quote == 0,
        isBlank(preceding.text)
      else {
        continue
      }
      var nextSurviving = range.upperBound + 1
      while nextSurviving < paragraphs.count, indicesToRemove.contains(nextSurviving) {
        nextSurviving += 1
      }
      let isAtEndOrFollowedByBlank: Bool
      if nextSurviving >= paragraphs.count {
        isAtEndOrFollowedByBlank = true
      } else {
        let nextContent = paragraphs[nextSurviving].content
        isAtEndOrFollowedByBlank =
          nextContent.block.kind == .paragraph && nextContent.block.quote == 0
          && isBlank(nextContent.text)
      }
      if isAtEndOrFollowedByBlank {
        indicesToRemove.insert(precedingIndex)
      }
    }

    var operations: [Operation] = []
    let keepFirstAsEmpty = indicesToRemove.count == paragraphs.count && !paragraphs.isEmpty
    if keepFirstAsEmpty {
      indicesToRemove.remove(0)
    }

    let removedIDs = Set(indicesToRemove.map { paragraphs[$0].id })

    var groupedReferences: [Int: [Range<Int>]] = [:]
    for ref in references where !removedIDs.contains(ref.paragraphID) {
      if keepFirstAsEmpty && ref.paragraphIndex == 0 { continue }
      groupedReferences[ref.paragraphID, default: []].append(ref.range)
    }

    for (paragraphID, ranges) in groupedReferences {
      for range in ranges.sorted(by: { $0.lowerBound > $1.lowerBound }) {
        operations.append(
          .replaceText(
            id: paragraphID,
            from: range.lowerBound,
            to: range.upperBound,
            insert: [],
            styles: nil))
      }
    }

    if keepFirstAsEmpty {
      var empty = LineContent()
      empty.hasLeadingBOM = paragraphs[0].content.hasLeadingBOM
      operations.append(.setContent(id: paragraphs[0].id, content: empty))
    } else if indicesToRemove.contains(0), paragraphs[0].content.hasLeadingBOM,
      let firstSurvivingIndex = (0..<paragraphs.count).first(where: {
        !indicesToRemove.contains($0)
      })
    {
      var content = paragraphs[firstSurvivingIndex].content
      content.hasLeadingBOM = true
      operations.append(.setContent(id: paragraphs[firstSurvivingIndex].id, content: content))
    }

    if !indicesToRemove.isEmpty {
      let sortedIndices = indicesToRemove.sorted()
      var chunk: [Int] = []
      var previousIndex: Int?
      for index in sortedIndices {
        if let previousIndex, index != previousIndex + 1 {
          operations.append(.removeParagraphs(ids: chunk))
          chunk = []
        }
        chunk.append(paragraphs[index].id)
        previousIndex = index
      }
      if !chunk.isEmpty {
        operations.append(.removeParagraphs(ids: chunk))
      }
    }

    return operations
  }
}
