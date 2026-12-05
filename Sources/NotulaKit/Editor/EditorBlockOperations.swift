import Foundation

public enum EditorBlockOperations {
  // MARK: - Nested types

  private struct ParentContext: Equatable {
    let quote: Int
    let listParentIndex: Int?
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
      canDuplicate: true,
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
    if case .success = resolveRange(in: model) { return true }
    return false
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

    let moving = Array(paragraphs[resolved.paragraphRange])
    let previous = Array(paragraphs[previousRange])
    let caretRelativeIndex = max(
      0, min(model.caret.paragraph - resolved.lowerBound, moving.count - 1))
    let caretOffset = min(model.caret.offset, moving[caretRelativeIndex].length)

    var movedItems = moving.map { ParagraphItem(id: $0.id, content: $0.content) }
    var operations: [Operation] = [.removeParagraphs(ids: moving.map(\.id))]

    if previousRange.lowerBound == 0, previous[0].content.hasLeadingBOM {
      var newFirst = movedItems[0].content
      newFirst.hasLeadingBOM = true
      movedItems[0] = ParagraphItem(id: movedItems[0].id, content: newFirst)

      var shiftedFirst = previous[0].content
      shiftedFirst.hasLeadingBOM = false
      operations.append(.setContent(id: previous[0].id, content: shiftedFirst))
    }

    let insertAfterID =
      previousRange.lowerBound > 0 ? paragraphs[previousRange.lowerBound - 1].id : nil
    operations.append(.insertParagraphs(afterID: insertAfterID, items: movedItems))

    let caretAfter = ModelPosition(id: movedItems[caretRelativeIndex].id, offset: caretOffset)
    return model.run(operations, origin: .command, caretAfter: caretAfter) != nil
      ? .applied : .rejected(.noChange)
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

    let moving = Array(paragraphs[resolved.paragraphRange])
    let next = Array(paragraphs[nextRange])
    let caretRelativeIndex = max(
      0, min(model.caret.paragraph - resolved.lowerBound, moving.count - 1))
    let caretOffset = min(model.caret.offset, moving[caretRelativeIndex].length)

    var movedItems = moving.map { ParagraphItem(id: $0.id, content: $0.content) }
    var operations: [Operation] = [.removeParagraphs(ids: moving.map(\.id))]

    if resolved.lowerBound == 0, moving[0].content.hasLeadingBOM {
      var movedFirst = movedItems[0].content
      movedFirst.hasLeadingBOM = false
      movedItems[0] = ParagraphItem(id: movedItems[0].id, content: movedFirst)

      var newFirst = next[0].content
      newFirst.hasLeadingBOM = true
      operations.append(.setContent(id: next[0].id, content: newFirst))
    }

    let insertAfterID = paragraphs[nextRange.upperBound].id
    operations.append(.insertParagraphs(afterID: insertAfterID, items: movedItems))

    let caretAfter = ModelPosition(id: movedItems[caretRelativeIndex].id, offset: caretOffset)
    return model.run(operations, origin: .command, caretAfter: caretAfter) != nil
      ? .applied : .rejected(.noChange)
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
    let source = Array(paragraphs[resolved.paragraphRange])
    let caretRelativeIndex = max(
      0, min(model.caret.paragraph - resolved.lowerBound, source.count - 1))
    let caretOffset = min(model.caret.offset, source[caretRelativeIndex].length)

    let duplicatedItems = source.map { paragraph -> ParagraphItem in
      var content = paragraph.content
      content.hasLeadingBOM = false
      return ParagraphItem(id: model.document.allocateID(), content: content)
    }

    let insertAfterID = paragraphs[resolved.upperBound].id
    let operations: [Operation] = [
      .insertParagraphs(afterID: insertAfterID, items: duplicatedItems)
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
    if resolved.lowerBound == 0, resolved.upperBound == paragraphs.count - 1 {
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

    let removing = Array(paragraphs[resolved.paragraphRange])
    var operations: [Operation] = [.removeParagraphs(ids: removing.map(\.id))]

    if resolved.lowerBound == 0, paragraphs[0].content.hasLeadingBOM {
      let nextFirst = paragraphs[resolved.upperBound + 1]
      var content = nextFirst.content
      content.hasLeadingBOM = true
      operations.append(.setContent(id: nextFirst.id, content: content))
    }

    let caretAfter: ModelPosition
    if resolved.upperBound + 1 < paragraphs.count {
      let next = paragraphs[resolved.upperBound + 1]
      caretAfter = ModelPosition(id: next.id, offset: 0)
    } else {
      let previous = paragraphs[resolved.lowerBound - 1]
      caretAfter = ModelPosition(id: previous.id, offset: previous.length)
    }

    return model.run(operations, origin: .command, caretAfter: caretAfter) != nil
      ? .applied : .rejected(.noChange)
  }

  // MARK: - Private methods

  private static func parentContext(
    of range: ClosedRange<Int>,
    in paragraphs: [Paragraph]
  ) -> ParentContext {
    let firstBlock = paragraphs[range.lowerBound].content.block
    guard firstBlock.quote == 0, firstBlock.kind.isList, firstBlock.depth > 0 else {
      return ParentContext(quote: firstBlock.quote, listParentIndex: nil)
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
    let targetBlock = paragraphs[range.lowerBound].content.block
    if targetBlock.quote == 0, targetBlock.kind.isList, targetBlock.depth > 0 {
      let targetParent = parentContext(of: range, in: paragraphs)
      let candidateIndex = range.lowerBound - 1
      var cursor = candidateIndex
      while cursor >= 0 {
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

    let previousEnd = range.lowerBound - 1
    return topLevelUnitRange(containing: previousEnd, in: paragraphs)
  }

  private static func nextSiblingRange(
    after range: ClosedRange<Int>,
    in paragraphs: [Paragraph]
  ) -> ClosedRange<Int>? {
    guard range.upperBound + 1 < paragraphs.count else { return nil }
    let targetBlock = paragraphs[range.lowerBound].content.block
    let nextStart = range.upperBound + 1

    if targetBlock.quote == 0, targetBlock.kind.isList, targetBlock.depth > 0 {
      let targetParent = parentContext(of: range, in: paragraphs)
      let candidateUnit = unitRange(containing: nextStart, in: paragraphs)
      let candidateBlock = paragraphs[candidateUnit.lowerBound].content.block
      if candidateBlock.quote == 0, candidateBlock.kind.isList,
        candidateBlock.depth == targetBlock.depth,
        parentContext(of: candidateUnit, in: paragraphs) == targetParent
      {
        return candidateUnit
      }
      return nil
    }

    return topLevelUnitRange(containing: nextStart, in: paragraphs)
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
    while lower > 0, paragraphs[lower - 1].content.block.quote > 0 {
      lower -= 1
    }
    var upper = index
    while upper + 1 < paragraphs.count, paragraphs[upper + 1].content.block.quote > 0 {
      upper += 1
    }
    return lower...upper
  }

  private static func fenceRange(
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

  private static func tableRange(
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
