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
        guard !isUnsupportedInsertTarget(startParagraph, in: model.document) else {
          return .rejected(.unsupportedContext)
        }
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
        for index in startIndex...endIndex {
          switch paragraphs[index].content.block.kind {
          case .tableDelimiter, .alert, .fence:
            return .rejected(.unsupportedContext)
          default:
            break
          }
        }
        let endParagraph = paragraphs[endIndex]
        let endOffset = min(max(selection.end.offset, 0), endParagraph.length)
        let startPosition = ModelPosition(id: startParagraph.id, offset: startOffset)
        let endPosition = ModelPosition(id: endParagraph.id, offset: endOffset)
        operations.append(
          contentsOf: Edits.deleteRange(
            model.document, ModelSelection(anchor: startPosition, head: endPosition)))
        operations.append(
          .replaceText(
            id: startParagraph.id,
            from: startOffset,
            to: startOffset,
            insert: referenceUnits,
            styles: nil))
        survivingLastID =
          endIndex == paragraphs.count - 1 ? startParagraph.id : paragraphs[paragraphs.count - 1].id
        removedRange = (startIndex + 1)...endIndex
      }
    } else {
      startParagraph = paragraphs[model.caret.paragraph]
      guard !isUnsupportedInsertTarget(startParagraph, in: model.document) else {
        return .rejected(.unsupportedContext)
      }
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
          && EditorBlockBoundary.isWhitespaceOnlyTopLevelBlankLine(paragraphs[lastIndex].content)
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
    newHeaderContent.originalLineEnding =
      newContents.count == 1
      ? paragraphs[range.upperBound].content.originalLineEnding
      : headerParagraph.content.originalLineEnding

    var operations: [Operation] = [
      .setContent(id: headerParagraph.id, content: newHeaderContent)
    ]

    let commonCount = min(range.count, newContents.count)
    for offset in 1..<commonCount {
      let existingParagraph = paragraphs[range.lowerBound + offset]
      var updatedContent = newContents[offset]
      let isNewLastLine = offset == newContents.count - 1 && newContents.count < range.count
      updatedContent.originalLineEnding =
        isNewLastLine
        ? paragraphs[range.upperBound].content.originalLineEnding
        : existingParagraph.content.originalLineEnding
      operations.append(.setContent(id: existingParagraph.id, content: updatedContent))
    }

    if range.count > newContents.count {
      let removedIDs = paragraphs[(range.lowerBound + newContents.count)...range.upperBound]
        .map(\.id)
      operations.append(.removeParagraphs(ids: removedIDs))
    } else if newContents.count > range.count {
      var newContinuationItems = newContents[commonCount...].map { content in
        ParagraphItem(id: model.document.allocateID(), content: content)
      }
      if !newContinuationItems.isEmpty {
        newContinuationItems[newContinuationItems.count - 1].content.originalLineEnding =
          paragraphs[range.upperBound].content.originalLineEnding
      }
      operations.append(
        .insertParagraphs(afterID: paragraphs[range.upperBound].id, items: newContinuationItems))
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

  private static func isUnsupportedInsertTarget(
    _ paragraph: Paragraph,
    in document: NoteDocument
  ) -> Bool {
    switch paragraph.content.block.kind {
    case .tableDelimiter, .attachment, .rule, .alert:
      return true
    case .fence:
      return StructureRules.needsFollowingParagraph(paragraph, in: document)
    default:
      return false
    }
  }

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
      guard character == " " && count < 3 else { break }
      count += 1
    }
    return String(repeating: " ", count: count)
  }

  private static func buildDeletionOperations(
    references: [(paragraphIndex: Int, paragraphID: Int, range: Range<Int>)],
    definitionRanges: [ClosedRange<Int>],
    in paragraphs: [Paragraph]
  ) -> [Operation] {
    var mergedRanges: [ClosedRange<Int>] = []
    for range in definitionRanges.sorted(by: { $0.lowerBound < $1.lowerBound }) {
      if let previous = mergedRanges.last {
        let gapRange = (previous.upperBound + 1)..<range.lowerBound
        let hasOnlyBlankGap = gapRange.allSatisfy {
          EditorBlockBoundary.isWhitespaceOnlyTopLevelBlankLine(paragraphs[$0].content)
        }
        if hasOnlyBlankGap {
          mergedRanges[mergedRanges.count - 1] = previous.lowerBound...range.upperBound
          continue
        }
      }
      mergedRanges.append(range)
    }

    var indicesToRemove: Set<Int> = []
    for range in mergedRanges {
      let cleaned = EditorBlockBoundary.removalRangeWithSeparatorCleanup(
        for: range,
        in: paragraphs
      ) { index in
        EditorBlockBoundary.isWhitespaceOnlyTopLevelBlankLine(paragraphs[index].content)
      }
      for index in cleaned {
        indicesToRemove.insert(index)
      }
    }

    var operations: [Operation] = []
    let keepFirstAsEmpty = indicesToRemove.count == paragraphs.count && !paragraphs.isEmpty
    if keepFirstAsEmpty {
      indicesToRemove.remove(0)
    }

    let removedIDs = Set(indicesToRemove.map { paragraphs[$0].id })

    if keepFirstAsEmpty {
      var empty = LineContent()
      empty.hasLeadingBOM = paragraphs[0].content.hasLeadingBOM
      operations.append(.setContent(id: paragraphs[0].id, content: empty))
    } else if indicesToRemove.contains(0),
      let firstSurvivingIndex = (0..<paragraphs.count).first(where: {
        !indicesToRemove.contains($0)
      }),
      let bomOperation = EditorBlockBoundary.leadingBOMTransferOperation(
        removing: 0...(firstSurvivingIndex - 1), in: paragraphs)
    {
      operations.append(bomOperation)
    }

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
