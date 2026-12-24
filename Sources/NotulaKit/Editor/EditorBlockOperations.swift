import Foundation

public enum EditorBlockOperations {
  // MARK: - Nested types

  private struct ParentContext: Equatable {
    let quote: Int
    let listParentIndex: Int?
  }

  private enum MovedBlock {
    case first
    case second
  }

  // MARK: - Public methods

  public static func resolveRange(
    in model: EditorModel
  ) -> Result<EditorBlockRange, EditorCommandRejection> {
    let paragraphs = model.document.paragraphs
    guard !paragraphs.isEmpty else { return .failure(.invalidRange) }

    guard let selection = model.selection else {
      let resolved = unitRange(containing: model.caret.paragraph, in: paragraphs)
      return .success(EditorBlockRange(paragraphRange: resolved))
    }

    let startParagraph = selection.start.paragraph
    let endParagraph =
      selection.end.paragraph > startParagraph
        && selection.end.offset == 0
        && paragraphs[selection.end.paragraph].length > 0
      ? selection.end.paragraph - 1
      : selection.end.paragraph

    if startParagraph == endParagraph {
      let resolved = unitRange(containing: startParagraph, in: paragraphs)
      return .success(EditorBlockRange(paragraphRange: resolved))
    }

    let startUnit = unitRange(containing: startParagraph, in: paragraphs)
    let endUnit = unitRange(containing: endParagraph, in: paragraphs)

    guard startParagraph == startUnit.lowerBound, endParagraph == endUnit.upperBound else {
      return .failure(.unsupportedContext)
    }

    let startParent = parentContext(of: startUnit, in: paragraphs)
    let endParent = parentContext(of: endUnit, in: paragraphs)
    guard startParent == endParent else {
      return .failure(.unsupportedContext)
    }

    var cursor = startUnit.lowerBound
    while cursor <= endUnit.upperBound {
      let unit = unitRange(containing: cursor, in: paragraphs)
      guard unit.lowerBound == cursor, unit.upperBound <= endUnit.upperBound else {
        return .failure(.unsupportedContext)
      }
      if parentContext(of: unit, in: paragraphs) != startParent {
        return .failure(.unsupportedContext)
      }
      cursor = unit.upperBound + 1
    }

    return .success(EditorBlockRange(paragraphRange: startUnit.lowerBound...endUnit.upperBound))
  }

  public static func capabilities(
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorBlockCapabilities {
    let resolvedRange: ClosedRange<Int>?
    switch resolveRange(in: model) {
    case .success(let resolved):
      resolvedRange = resolved.paragraphRange
    case .failure:
      resolvedRange = nil
    }

    guard !isReadOnly, model.marked == nil, let range = resolvedRange else {
      return EditorBlockCapabilities(
        targetRange: resolvedRange,
        canMoveUp: false,
        canMoveDown: false,
        canDuplicate: false,
        canDelete: false,
        isReadOnly: isReadOnly
      )
    }

    let paragraphs = model.document.paragraphs
    let canMoveUp = previousSiblingRange(before: range, in: paragraphs) != nil
    let canMoveDown = nextSiblingRange(after: range, in: paragraphs) != nil
    let canDuplicate = !containsLeadingFrontmatter(range, in: paragraphs)
    let isSingleEmptyParagraph =
      range == 0...(paragraphs.count - 1)
      && paragraphs.count == 1
      && paragraphs[0].content.isEmpty
      && paragraphs[0].content.block == .paragraph
    let canDelete = !isSingleEmptyParagraph

    return EditorBlockCapabilities(
      targetRange: range,
      canMoveUp: canMoveUp,
      canMoveDown: canMoveDown,
      canDuplicate: canDuplicate,
      canDelete: canDelete,
      isReadOnly: isReadOnly
    )
  }

  public static func canMoveUp(in model: EditorModel, isReadOnly: Bool = false) -> Bool {
    guard !isReadOnly, model.marked == nil else { return false }
    guard case .success(let resolved) = resolveRange(in: model) else { return false }
    return previousSiblingRange(before: resolved.paragraphRange, in: model.document.paragraphs)
      != nil
  }

  public static func canMoveDown(in model: EditorModel, isReadOnly: Bool = false) -> Bool {
    guard !isReadOnly, model.marked == nil else { return false }
    guard case .success(let resolved) = resolveRange(in: model) else { return false }
    return nextSiblingRange(after: resolved.paragraphRange, in: model.document.paragraphs) != nil
  }

  public static func canDuplicate(in model: EditorModel, isReadOnly: Bool = false) -> Bool {
    guard !isReadOnly, model.marked == nil else { return false }
    guard case .success(let resolved) = resolveRange(in: model) else { return false }
    return !containsLeadingFrontmatter(resolved.paragraphRange, in: model.document.paragraphs)
  }

  public static func canDelete(in model: EditorModel, isReadOnly: Bool = false) -> Bool {
    guard !isReadOnly, model.marked == nil else { return false }
    guard case .success(let resolved) = resolveRange(in: model) else { return false }
    let paragraphs = model.document.paragraphs
    if resolved.paragraphRange == 0...(paragraphs.count - 1),
      paragraphs.count == 1,
      paragraphs[0].content.isEmpty,
      paragraphs[0].content.block == .paragraph
    {
      return false
    }
    return true
  }

  @discardableResult
  public static func moveUp(
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    if isReadOnly { return .rejected(.readOnly) }
    if model.marked != nil { return .rejected(.composing) }

    let resolved: EditorBlockRange
    switch resolveRange(in: model) {
    case .success(let range): resolved = range
    case .failure(let rejection): return .rejected(rejection)
    }

    let paragraphs = model.document.paragraphs
    guard let previousRange = previousSiblingRange(before: resolved.paragraphRange, in: paragraphs)
    else {
      return .rejected(.noChange)
    }

    return swapBlocks(
      firstRange: previousRange,
      secondRange: resolved.paragraphRange,
      moving: .second,
      in: model
    )
  }

  @discardableResult
  public static func moveDown(
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    if isReadOnly { return .rejected(.readOnly) }
    if model.marked != nil { return .rejected(.composing) }

    let resolved: EditorBlockRange
    switch resolveRange(in: model) {
    case .success(let range): resolved = range
    case .failure(let rejection): return .rejected(rejection)
    }

    let paragraphs = model.document.paragraphs
    guard let nextRange = nextSiblingRange(after: resolved.paragraphRange, in: paragraphs) else {
      return .rejected(.noChange)
    }

    return swapBlocks(
      firstRange: resolved.paragraphRange,
      secondRange: nextRange,
      moving: .first,
      in: model
    )
  }

  @discardableResult
  public static func duplicate(
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    if isReadOnly { return .rejected(.readOnly) }
    if model.marked != nil { return .rejected(.composing) }

    let resolved: EditorBlockRange
    switch resolveRange(in: model) {
    case .success(let range): resolved = range
    case .failure(let rejection): return .rejected(rejection)
    }

    let paragraphs = model.document.paragraphs
    if containsLeadingFrontmatter(resolved.paragraphRange, in: paragraphs) {
      return .rejected(.unsupportedContext)
    }
    let source = Array(paragraphs[resolved.paragraphRange])
    let caretRelativeIndex = max(
      0, min(model.caret.paragraph - resolved.lowerBound, source.count - 1))
    let caretOffset = min(model.caret.offset, source[caretRelativeIndex].length)

    let duplicatedItems = source.map { paragraph -> ParagraphItem in
      var content = paragraph.content
      content.hasLeadingBOM = false
      return ParagraphItem(id: model.document.allocateID(), content: content)
    }

    var itemsToInsert = duplicatedItems
    if needsDuplicateSeparator(for: resolved.paragraphRange, in: paragraphs) {
      itemsToInsert.insert(
        ParagraphItem(id: model.document.allocateID(), content: LineContent()), at: 0)
    }

    let insertAfterID = paragraphs[resolved.upperBound].id
    let operations: [Operation] = [
      .insertParagraphs(afterID: insertAfterID, items: itemsToInsert)
    ]
    let caretAfter = ModelPosition(id: duplicatedItems[caretRelativeIndex].id, offset: caretOffset)
    return model.run(operations, origin: .command, caretAfter: caretAfter) != nil
      ? .applied : .rejected(.noChange)
  }

  @discardableResult
  public static func delete(
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    if isReadOnly { return .rejected(.readOnly) }
    if model.marked != nil { return .rejected(.composing) }

    let resolved: EditorBlockRange
    switch resolveRange(in: model) {
    case .success(let range): resolved = range
    case .failure(let rejection): return .rejected(rejection)
    }

    let paragraphs = model.document.paragraphs
    let removalRange = resolved.paragraphRange

    if removalRange.lowerBound == 0, removalRange.upperBound == paragraphs.count - 1 {
      let first = paragraphs[0]
      if paragraphs.count == 1, first.content.isEmpty, first.content.block == .paragraph {
        return .rejected(.noChange)
      }
      var empty = LineContent()
      empty.hasLeadingBOM = first.content.hasLeadingBOM
      var operations: [Operation] = [.setContent(id: first.id, content: empty)]
      if paragraphs.count > 1 {
        operations.append(.removeParagraphs(ids: Array(paragraphs.dropFirst().map(\.id))))
      }
      return model.run(
        operations, origin: .command, caretAfter: ModelPosition(id: first.id, offset: 0)) != nil
        ? .applied : .rejected(.noChange)
    }

    let isSingleTopLevelBlank =
      removalRange.lowerBound == removalRange.upperBound
      && isTopLevelBlankSeparator(at: removalRange.lowerBound, in: paragraphs)
    let removing = Array(paragraphs[removalRange])
    var operations: [Operation] = [.removeParagraphs(ids: removing.map(\.id))]

    if let bomOperation = EditorBlockBoundary.leadingBOMTransferOperation(
      removing: removalRange, in: paragraphs)
    {
      operations.append(bomOperation)
    }

    if !isSingleTopLevelBlank,
      let quoteSeparator = EditorBlockBoundary.postDeleteQuoteSeparatorOperation(
        removing: removalRange, in: paragraphs, document: model.document)
    {
      operations.append(quoteSeparator)
    }

    let caretAfter: ModelPosition
    if removalRange.upperBound + 1 < paragraphs.count {
      let next = paragraphs[removalRange.upperBound + 1]
      caretAfter = ModelPosition(id: next.id, offset: 0)
    } else {
      let previous = paragraphs[removalRange.lowerBound - 1]
      caretAfter = ModelPosition(id: previous.id, offset: previous.length)
    }

    return model.run(operations, origin: .command, caretAfter: caretAfter) != nil
      ? .applied : .rejected(.noChange)
  }

  // MARK: - Private methods

  private static func swapBlocks(
    firstRange: ClosedRange<Int>,
    secondRange: ClosedRange<Int>,
    moving: MovedBlock,
    in model: EditorModel
  ) -> EditorCommandOutcome {
    let paragraphs = model.document.paragraphs
    let firstParagraphs = Array(paragraphs[firstRange])
    let secondParagraphs = Array(paragraphs[secondRange])
    let movedRange = moving == .first ? firstRange : secondRange
    let movedSource = moving == .first ? firstParagraphs : secondParagraphs
    let caretRelativeIndex = max(
      0, min(model.caret.paragraph - movedRange.lowerBound, movedSource.count - 1))
    let caretOffset = min(model.caret.offset, movedSource[caretRelativeIndex].length)

    if firstRange.upperBound + 1 == secondRange.lowerBound {
      return swapAdjacentBlocks(
        firstRange: firstRange,
        secondRange: secondRange,
        moving: moving,
        caretRelativeIndex: caretRelativeIndex,
        caretOffset: caretOffset,
        in: model
      )
    }

    var firstItems = firstParagraphs.map { ParagraphItem(id: $0.id, content: $0.content) }
    var secondItems = secondParagraphs.map { ParagraphItem(id: $0.id, content: $0.content) }

    if firstRange.lowerBound == 0, firstParagraphs[0].content.hasLeadingBOM {
      var updatedFirst = firstItems[0].content
      updatedFirst.hasLeadingBOM = false
      firstItems[0] = ParagraphItem(id: firstItems[0].id, content: updatedFirst)

      var updatedSecond = secondItems[0].content
      updatedSecond.hasLeadingBOM = true
      secondItems[0] = ParagraphItem(id: secondItems[0].id, content: updatedSecond)
    }

    let beforeParagraph = firstRange.lowerBound > 0 ? paragraphs[firstRange.lowerBound - 1] : nil
    let afterParagraph =
      secondRange.upperBound + 1 < paragraphs.count ? paragraphs[secondRange.upperBound + 1] : nil
    let needsBeforeSeparator =
      beforeParagraph.map {
        EditorBlockBoundary.needsBlockSeparator(between: $0.content, and: secondItems[0].content)
      } ?? false
    let needsAfterSeparator =
      afterParagraph.map {
        EditorBlockBoundary.needsBlockSeparator(
          between: firstItems[firstItems.count - 1].content, and: $0.content)
      } ?? false

    var secondInsertItems = secondItems
    if needsBeforeSeparator {
      secondInsertItems.insert(
        ParagraphItem(id: model.document.allocateID(), content: LineContent()), at: 0)
    }
    var firstInsertItems = firstItems
    if needsAfterSeparator {
      firstInsertItems.append(
        ParagraphItem(id: model.document.allocateID(), content: LineContent()))
    }

    let firstSlotAfterID = beforeParagraph?.id
    let lastSeparatorID = paragraphs[secondRange.lowerBound - 1].id
    let operations: [Operation] = [
      .removeParagraphs(ids: secondParagraphs.map(\.id)),
      .removeParagraphs(ids: firstParagraphs.map(\.id)),
      .insertParagraphs(afterID: firstSlotAfterID, items: secondInsertItems),
      .insertParagraphs(afterID: lastSeparatorID, items: firstInsertItems),
    ]

    let movedItems = moving == .first ? firstItems : secondItems
    let caretAfter = ModelPosition(id: movedItems[caretRelativeIndex].id, offset: caretOffset)
    return model.run(operations, origin: .command, caretAfter: caretAfter) != nil
      ? .applied : .rejected(.noChange)
  }

  private static func swapAdjacentBlocks(
    firstRange: ClosedRange<Int>,
    secondRange: ClosedRange<Int>,
    moving: MovedBlock,
    caretRelativeIndex: Int,
    caretOffset: Int,
    in model: EditorModel
  ) -> EditorCommandOutcome {
    let paragraphs = model.document.paragraphs
    let firstParagraphs = Array(paragraphs[firstRange])
    let secondParagraphs = Array(paragraphs[secondRange])
    let beforeParagraph = firstRange.lowerBound > 0 ? paragraphs[firstRange.lowerBound - 1] : nil
    let afterParagraph =
      secondRange.upperBound + 1 < paragraphs.count ? paragraphs[secondRange.upperBound + 1] : nil
    let needsBeforeSeparator =
      beforeParagraph.map {
        EditorBlockBoundary.needsBlockSeparator(
          between: $0.content, and: secondParagraphs[0].content)
      } ?? false
    let needsMiddleSeparator = EditorBlockBoundary.needsBlockSeparator(
      between: secondParagraphs[secondParagraphs.count - 1].content,
      and: firstParagraphs[0].content)
    let needsAfterSeparator =
      afterParagraph.map {
        EditorBlockBoundary.needsBlockSeparator(
          between: firstParagraphs[firstParagraphs.count - 1].content, and: $0.content)
      } ?? false

    switch moving {
    case .second:
      var movedItems = secondParagraphs.map { ParagraphItem(id: $0.id, content: $0.content) }
      var operations: [Operation] = [.removeParagraphs(ids: secondParagraphs.map(\.id))]

      if firstRange.lowerBound == 0, firstParagraphs[0].content.hasLeadingBOM {
        var newFirst = movedItems[0].content
        newFirst.hasLeadingBOM = true
        movedItems[0] = ParagraphItem(id: movedItems[0].id, content: newFirst)

        var shiftedFirst = firstParagraphs[0].content
        shiftedFirst.hasLeadingBOM = false
        operations.append(.setContent(id: firstParagraphs[0].id, content: shiftedFirst))
      }

      var itemsToInsert = movedItems
      if needsBeforeSeparator {
        itemsToInsert.insert(
          ParagraphItem(id: model.document.allocateID(), content: LineContent()), at: 0)
      }
      if needsMiddleSeparator {
        itemsToInsert.append(
          ParagraphItem(id: model.document.allocateID(), content: LineContent()))
      }

      let insertAfterID = beforeParagraph?.id
      operations.append(.insertParagraphs(afterID: insertAfterID, items: itemsToInsert))
      if needsAfterSeparator {
        operations.append(
          .insertParagraphs(
            afterID: paragraphs[firstRange.upperBound].id,
            items: [ParagraphItem(id: model.document.allocateID(), content: LineContent())]))
      }

      let caretAfter = ModelPosition(id: movedItems[caretRelativeIndex].id, offset: caretOffset)
      return model.run(operations, origin: .command, caretAfter: caretAfter) != nil
        ? .applied : .rejected(.noChange)

    case .first:
      var movedItems = firstParagraphs.map { ParagraphItem(id: $0.id, content: $0.content) }
      var operations: [Operation] = [.removeParagraphs(ids: firstParagraphs.map(\.id))]

      if firstRange.lowerBound == 0, firstParagraphs[0].content.hasLeadingBOM {
        var movedFirst = movedItems[0].content
        movedFirst.hasLeadingBOM = false
        movedItems[0] = ParagraphItem(id: movedItems[0].id, content: movedFirst)

        var newFirst = secondParagraphs[0].content
        newFirst.hasLeadingBOM = true
        operations.append(.setContent(id: secondParagraphs[0].id, content: newFirst))
      }

      if needsBeforeSeparator, let beforeParagraph {
        operations.append(
          .insertParagraphs(
            afterID: beforeParagraph.id,
            items: [ParagraphItem(id: model.document.allocateID(), content: LineContent())]))
      }

      var itemsToInsert = movedItems
      if needsMiddleSeparator {
        itemsToInsert.insert(
          ParagraphItem(id: model.document.allocateID(), content: LineContent()), at: 0)
      }
      if needsAfterSeparator {
        itemsToInsert.append(
          ParagraphItem(id: model.document.allocateID(), content: LineContent()))
      }

      let insertAfterID = paragraphs[secondRange.upperBound].id
      operations.append(.insertParagraphs(afterID: insertAfterID, items: itemsToInsert))

      let caretAfter = ModelPosition(id: movedItems[caretRelativeIndex].id, offset: caretOffset)
      return model.run(operations, origin: .command, caretAfter: caretAfter) != nil
        ? .applied : .rejected(.noChange)
    }
  }

  private static func needsDuplicateSeparator(
    for range: ClosedRange<Int>,
    in paragraphs: [Paragraph]
  ) -> Bool {
    let first = paragraphs[range.lowerBound].content
    let last = paragraphs[range.upperBound].content
    if isNonEmptyTopLevelParagraph(first), isNonEmptyTopLevelParagraph(last) {
      return true
    }
    return EditorBlockBoundary.needsBlockSeparator(between: last, and: first)
  }

  private static func containsLeadingFrontmatter(
    _ range: ClosedRange<Int>,
    in paragraphs: [Paragraph]
  ) -> Bool {
    guard let frontmatter = EditorBlockBoundary.leadingFrontmatterRange(in: paragraphs) else {
      return false
    }
    return range.overlaps(frontmatter)
  }

  private static func isNonEmptyTopLevelParagraph(_ content: LineContent) -> Bool {
    content.block.kind == .paragraph
      && content.block.quote == 0
      && !content.block.isListContinuation
      && !content.isEmpty
  }

  private static func isTopLevelBlankSeparator(
    at index: Int,
    in paragraphs: [Paragraph]
  ) -> Bool {
    guard index >= 0, index < paragraphs.count else { return false }
    guard isBlankListSeparator(at: index, in: paragraphs) else { return false }
    guard fenceRange(containing: index, in: paragraphs) == nil else { return false }
    guard enclosingListItemForBlankLine(at: index, in: paragraphs) == nil else { return false }
    return !isInsideLooseList(at: index, in: paragraphs)
  }

  private static func isBlankListSeparator(
    at index: Int,
    in paragraphs: [Paragraph]
  ) -> Bool {
    EditorBlockBoundary.isPlainTopLevelBlankLine(paragraphs[index].content)
  }

  private static func isInsideLooseList(
    at index: Int,
    in paragraphs: [Paragraph]
  ) -> Bool {
    guard index > 0, index + 1 < paragraphs.count else { return false }
    guard isBlankListSeparator(at: index, in: paragraphs) else { return false }
    var nextIndex = index + 1
    while nextIndex < paragraphs.count, isBlankListSeparator(at: nextIndex, in: paragraphs) {
      nextIndex += 1
    }
    guard nextIndex < paragraphs.count else { return false }
    let nextBlock = paragraphs[nextIndex].content.block
    guard nextBlock.quote == 0, nextBlock.kind.isList, nextBlock.depth > 0 else { return false }
    return enclosingListParentIndex(for: nextIndex, in: paragraphs) != nil
  }

  private static func parentContext(
    of range: ClosedRange<Int>,
    in paragraphs: [Paragraph]
  ) -> ParentContext {
    let firstBlock = paragraphs[range.lowerBound].content.block
    guard firstBlock.quote == 0, firstBlock.kind.isList, firstBlock.depth > 0 else {
      return ParentContext(quote: 0, listParentIndex: nil)
    }
    let parentIndex = enclosingListParentIndex(for: range.lowerBound, in: paragraphs)
    return ParentContext(quote: 0, listParentIndex: parentIndex)
  }

  private static func enclosingListParentIndex(
    for index: Int,
    in paragraphs: [Paragraph]
  ) -> Int? {
    let targetDepth = paragraphs[index].content.block.depth
    guard targetDepth > 0 else { return nil }
    var cursor = index - 1
    while cursor >= 0 {
      let content = paragraphs[cursor].content
      let block = content.block
      if block.quote != 0 { return nil }
      if block.kind.isList {
        if block.depth < targetDepth { return cursor }
      } else if block.kind == .paragraph {
        if !block.isListContinuation, !content.isEmpty { return nil }
      } else {
        return nil
      }
      cursor -= 1
    }
    return nil
  }

  private static func previousSiblingRange(
    before range: ClosedRange<Int>,
    in paragraphs: [Paragraph]
  ) -> ClosedRange<Int>? {
    guard range.lowerBound > 0 else { return nil }
    if containsLeadingFrontmatter(range, in: paragraphs) {
      return nil
    }
    if range.lowerBound == range.upperBound,
      isTopLevelBlankSeparator(at: range.lowerBound, in: paragraphs)
        || isInsideLooseList(at: range.lowerBound, in: paragraphs)
    {
      return nil
    }

    let targetBlock = paragraphs[range.lowerBound].content.block
    if targetBlock.quote == 0, targetBlock.kind.isList, targetBlock.depth > 0 {
      let targetParent = parentContext(of: range, in: paragraphs)
      var cursor = range.lowerBound - 1
      while cursor >= 0 {
        if isBlankListSeparator(at: cursor, in: paragraphs) {
          cursor -= 1
          continue
        }
        let candidateUnit = unitRange(containing: cursor, in: paragraphs)
        if candidateUnit.upperBound < range.lowerBound {
          let candidateBlock = paragraphs[candidateUnit.lowerBound].content.block
          if candidateBlock.quote == 0, candidateBlock.kind.isList {
            if candidateBlock.depth == targetBlock.depth,
              parentContext(of: candidateUnit, in: paragraphs) == targetParent
            {
              return candidateUnit
            }
            if candidateBlock.depth > targetBlock.depth {
              cursor = candidateUnit.lowerBound - 1
              continue
            }
            return nil
          }
          return nil
        }
        cursor = candidateUnit.lowerBound - 1
      }
      return nil
    }

    var cursor = range.lowerBound - 1
    while cursor >= 0, isTopLevelBlankSeparator(at: cursor, in: paragraphs) {
      cursor -= 1
    }
    guard cursor >= 0 else { return nil }
    let candidate = topLevelUnitRange(containing: cursor, in: paragraphs)
    if containsLeadingFrontmatter(candidate, in: paragraphs) {
      return nil
    }
    return candidate.upperBound < range.lowerBound ? candidate : nil
  }

  private static func nextSiblingRange(
    after range: ClosedRange<Int>,
    in paragraphs: [Paragraph]
  ) -> ClosedRange<Int>? {
    guard range.upperBound + 1 < paragraphs.count else { return nil }
    if containsLeadingFrontmatter(range, in: paragraphs) {
      return nil
    }
    if range.lowerBound == range.upperBound,
      isTopLevelBlankSeparator(at: range.lowerBound, in: paragraphs)
        || isInsideLooseList(at: range.lowerBound, in: paragraphs)
    {
      return nil
    }

    let targetBlock = paragraphs[range.lowerBound].content.block
    if targetBlock.quote == 0, targetBlock.kind.isList, targetBlock.depth > 0 {
      let targetParent = parentContext(of: range, in: paragraphs)
      var cursor = range.upperBound + 1
      while cursor < paragraphs.count, isBlankListSeparator(at: cursor, in: paragraphs) {
        cursor += 1
      }
      guard cursor < paragraphs.count else { return nil }
      let candidateUnit = unitRange(containing: cursor, in: paragraphs)
      let candidateBlock = paragraphs[candidateUnit.lowerBound].content.block
      if candidateBlock.quote == 0, candidateBlock.kind.isList,
        candidateBlock.depth == targetBlock.depth,
        parentContext(of: candidateUnit, in: paragraphs) == targetParent
      {
        return candidateUnit
      }
      return nil
    }

    var cursor = range.upperBound + 1
    while cursor < paragraphs.count, isTopLevelBlankSeparator(at: cursor, in: paragraphs) {
      cursor += 1
    }
    guard cursor < paragraphs.count else { return nil }
    let candidate = topLevelUnitRange(containing: cursor, in: paragraphs)
    return candidate.lowerBound > range.upperBound ? candidate : nil
  }

  private static func topLevelUnitRange(
    containing index: Int,
    in paragraphs: [Paragraph]
  ) -> ClosedRange<Int> {
    if let range = quoteRange(containing: index, in: paragraphs) { return range }
    if let range = fenceRange(containing: index, in: paragraphs) { return range }
    if let range = tableRange(containing: index, in: paragraphs) { return range }
    if let range = protectedLiteralRange(containing: index, in: paragraphs) { return range }

    let block = paragraphs[index].content.block
    if block.kind.isList || block.isListContinuation {
      let root = topLevelListItemStart(containing: index, in: paragraphs)
      return listSubtreeRange(startingAt: root, in: paragraphs)
    }

    return index...index
  }

  private static func unitRange(
    containing index: Int,
    in paragraphs: [Paragraph]
  ) -> ClosedRange<Int> {
    if let range = quoteRange(containing: index, in: paragraphs) { return range }
    if let range = fenceRange(containing: index, in: paragraphs) { return range }
    if let range = tableRange(containing: index, in: paragraphs) { return range }
    if let range = protectedLiteralRange(containing: index, in: paragraphs) { return range }

    let block = paragraphs[index].content.block
    if block.kind.isList {
      return listSubtreeRange(startingAt: index, in: paragraphs)
    }
    if block.isListContinuation, let owner = listContinuationOwner(for: index, in: paragraphs) {
      return listSubtreeRange(startingAt: owner, in: paragraphs)
    }
    if block.kind == .paragraph, paragraphs[index].content.isEmpty,
      let owner = enclosingListItemForBlankLine(at: index, in: paragraphs)
    {
      return listSubtreeRange(startingAt: owner, in: paragraphs)
    }

    return index...index
  }

  private static func quoteRange(
    containing index: Int,
    in paragraphs: [Paragraph]
  ) -> ClosedRange<Int>? {
    guard paragraphs[index].content.block.quote > 0 else { return nil }
    var lower = index
    while !paragraphs[lower].content.block.kind.isAlert,
      lower > 0,
      paragraphs[lower - 1].content.block.quote > 0
    {
      lower -= 1
    }
    var upper = index
    while upper + 1 < paragraphs.count,
      paragraphs[upper + 1].content.block.quote > 0,
      !paragraphs[upper + 1].content.block.kind.isAlert
    {
      upper += 1
    }
    return lower...upper
  }

  private static func fenceRange(
    containing index: Int,
    in paragraphs: [Paragraph]
  ) -> ClosedRange<Int>? {
    EditorBlockBoundary.fenceRange(containing: index, in: paragraphs)
  }

  private static func tableRange(
    containing index: Int,
    in paragraphs: [Paragraph]
  ) -> ClosedRange<Int>? {
    EditorBlockBoundary.tableRange(containing: index, in: paragraphs)
  }

  private static func protectedLiteralRange(
    containing index: Int,
    in paragraphs: [Paragraph]
  ) -> ClosedRange<Int>? {
    let context = paragraphs[index].content.literalContext
    guard context != .none else { return nil }
    let quote = paragraphs[index].content.block.quote

    var lower = index
    while lower > 0 {
      let prev = paragraphs[lower - 1].content
      guard prev.literalContext == .continuing, prev.block.quote == quote else { break }
      lower -= 1
    }

    var upper = index
    if paragraphs[upper].content.literalContext == .continuing {
      while upper + 1 < paragraphs.count {
        let next = paragraphs[upper + 1].content
        guard next.literalContext != .none, next.block.quote == quote else { break }
        upper += 1
        if next.literalContext == .final { break }
      }
    }

    return lower < upper ? lower...upper : nil
  }

  private static func listSubtreeRange(
    startingAt startIndex: Int,
    in paragraphs: [Paragraph]
  ) -> ClosedRange<Int> {
    let rootBlock = paragraphs[startIndex].content.block
    let rootDepth = rootBlock.depth
    let rootQuote = rootBlock.quote
    var upper = startIndex
    var cursor = startIndex + 1

    while cursor < paragraphs.count {
      let content = paragraphs[cursor].content
      let block = content.block
      if block.quote != rootQuote { break }

      if block.kind.isList {
        if block.depth > rootDepth {
          upper = cursor
          cursor += 1
          continue
        }
        break
      }

      if block.isListContinuation {
        if block.depth >= rootDepth {
          upper = cursor
          cursor += 1
          continue
        }
        break
      }

      if block.kind == .paragraph, content.isEmpty {
        var lookahead = cursor + 1
        while lookahead < paragraphs.count,
          paragraphs[lookahead].content.block.quote == rootQuote,
          paragraphs[lookahead].content.block.kind == .paragraph,
          paragraphs[lookahead].content.isEmpty
        {
          lookahead += 1
        }
        if lookahead < paragraphs.count {
          let nextBlock = paragraphs[lookahead].content.block
          let isChildContinuation =
            nextBlock.quote == rootQuote
            && ((nextBlock.kind.isList && nextBlock.depth > rootDepth)
              || (nextBlock.isListContinuation && nextBlock.depth >= rootDepth))
          if isChildContinuation {
            upper = lookahead
            cursor = lookahead + 1
            continue
          }
        }
        break
      }

      break
    }

    return startIndex...upper
  }

  private static func listContinuationOwner(
    for index: Int,
    in paragraphs: [Paragraph]
  ) -> Int? {
    let targetBlock = paragraphs[index].content.block
    let targetDepth = targetBlock.depth
    let targetQuote = targetBlock.quote
    var cursor = index - 1
    while cursor >= 0 {
      let content = paragraphs[cursor].content
      let block = content.block
      if block.quote != targetQuote { return nil }
      if block.kind.isList, block.depth <= targetDepth {
        return cursor
      }
      if block.kind != .paragraph && !block.kind.isList {
        return nil
      }
      if block.kind == .paragraph, !block.isListContinuation, !content.isEmpty {
        return nil
      }
      cursor -= 1
    }
    return nil
  }

  private static func topLevelListItemStart(
    containing index: Int,
    in paragraphs: [Paragraph]
  ) -> Int {
    let quote = paragraphs[index].content.block.quote
    var candidate = index
    var cursor = index
    while cursor >= 0 {
      let content = paragraphs[cursor].content
      let block = content.block
      if block.quote != quote { break }
      if block.kind.isList {
        candidate = cursor
        if block.depth == 0 { return cursor }
      } else if block.kind == .paragraph {
        if !block.isListContinuation, !content.isEmpty { break }
      } else {
        break
      }
      cursor -= 1
    }
    return candidate
  }

  private static func enclosingListItemForBlankLine(
    at index: Int,
    in paragraphs: [Paragraph]
  ) -> Int? {
    guard index > 0, index + 1 < paragraphs.count else { return nil }
    let quote = paragraphs[index].content.block.quote
    var nextIndex = index + 1
    while nextIndex < paragraphs.count,
      paragraphs[nextIndex].content.block.quote == quote,
      paragraphs[nextIndex].content.block.kind == .paragraph,
      paragraphs[nextIndex].content.isEmpty
    {
      nextIndex += 1
    }
    guard nextIndex < paragraphs.count else { return nil }
    let nextBlock = paragraphs[nextIndex].content.block
    guard nextBlock.quote == quote, nextBlock.isListContinuation else { return nil }
    return listContinuationOwner(for: nextIndex, in: paragraphs)
  }
}
