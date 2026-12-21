import Foundation

public enum Edits {
  static func ordered(_ document: NoteDocument, _ a: ModelPosition, _ b: ModelPosition) -> (
    ModelPosition, ModelPosition
  ) {
    let i = document.indexOf(a.id)
    let j = document.indexOf(b.id)
    if i < j || (i == j && a.offset <= b.offset) { return (a, b) }
    return (b, a)
  }

  public static func deleteRange(_ document: NoteDocument, _ selection: ModelSelection)
    -> [Operation]
  {
    let (start, end) = ordered(document, selection.anchor, selection.head)
    if start.id == end.id {
      return start.offset == end.offset
        ? []
        : [.replaceText(id: start.id, from: start.offset, to: end.offset, insert: [], styles: nil)]
    }
    let i = document.indexOf(start.id)
    let j = document.indexOf(end.id)
    var operations: [Operation] = []
    let first = document.paragraphs[i]
    let startLength = first.length
    if first.content.block.kind.isAttachment || first.content.block.kind == .rule {
      var empty = LineContent()
      empty.hasLeadingBOM = first.content.hasLeadingBOM
      operations.append(.setContent(id: start.id, content: empty))
    } else if start.offset < startLength {
      operations.append(
        .replaceText(id: start.id, from: start.offset, to: startLength, insert: [], styles: nil))
    }
    if end.offset > 0 {
      operations.append(.replaceText(id: end.id, from: 0, to: end.offset, insert: [], styles: nil))
    }
    if j - i > 1 {
      operations.append(.removeParagraphs(ids: document.paragraphs[(i + 1)..<j].map(\.id)))
    }
    operations.append(.join(id: start.id, nextID: end.id, restoring: nil))
    return operations
  }

  public static func insertPlain(
    _ document: NoteDocument, at: ModelPosition, _ text: String, styles: Set<InlineStyle>?
  ) -> (operations: [Operation], caret: ModelPosition) {
    let lines = text.split(
      omittingEmptySubsequences: false,
      whereSeparator: {
        $0 == "\n" || $0 == "\r" || $0 == "\r\n"
      }
    ).map { Array($0.utf16) }
    if lines.count == 1 {
      let units = lines[0]
      if units.isEmpty { return ([], at) }
      return (
        [.replaceText(id: at.id, from: at.offset, to: at.offset, insert: units, styles: styles)],
        ModelPosition(id: at.id, offset: at.offset + units.count)
      )
    }
    let tailID = document.allocateID()
    var operations: [Operation] = [.split(id: at.id, at: at.offset, newID: tailID, parts: nil)]
    if !lines[0].isEmpty {
      operations.append(
        .replaceText(id: at.id, from: at.offset, to: at.offset, insert: lines[0], styles: styles))
    }
    let middle = lines[1..<(lines.count - 1)]
    if !middle.isEmpty {
      let original = document.paragraph(withID: at.id)?.content
      let isLiteral = original?.isAutomaticFormattingDisabled == true
      let middleBlock =
        isLiteral || original?.block.kind == .code
        ? original?.block.continuation ?? .paragraph : .paragraph
      operations.append(
        .insertParagraphs(
          afterID: at.id,
          items: middle.map {
            var line = LineContent(text: $0, block: middleBlock)
            if isLiteral { line.literalContext = .continuing }
            return ParagraphItem(id: document.allocateID(), content: line)
          }
        ))
    }
    let last = lines[lines.count - 1]
    if !last.isEmpty {
      operations.append(.replaceText(id: tailID, from: 0, to: 0, insert: last, styles: styles))
    }
    return (operations, ModelPosition(id: tailID, offset: last.count))
  }

  public static func insertLines(
    _ document: NoteDocument, at: ModelPosition, _ lines: [LineContent]
  ) -> (operations: [Operation], caret: ModelPosition) {
    guard let first = lines.first, let paragraph = document.paragraph(withID: at.id) else {
      return ([], at)
    }
    let current = paragraph.content
    if current.isAutomaticFormattingDisabled || current.block.kind == .code {
      let plain = lines.map(\.string).joined(separator: "\n")
      return insertPlain(document, at: at, plain, styles: nil)
    }
    let quoteOffset = current.block.quote
    func applyingQuoteOffset(_ line: LineContent) -> LineContent {
      guard quoteOffset > 0 else { return line }
      var block = line.block
      block.quote += quoteOffset
      return line.withBlock(block)
    }
    if StructureRules.needsFollowingParagraph(paragraph, in: document) {
      let items = lines.map { line in
        ParagraphItem(id: document.allocateID(), content: applyingQuoteOffset(line))
      }
      let last = items[items.count - 1]
      return (
        [.insertParagraphs(afterID: at.id, items: items)],
        ModelPosition(id: last.id, offset: last.content.length)
      )
    }
    let headPart = current.slice(0..<at.offset)
    let tailPart = current.slice(at.offset..<current.length)
    let lastLine = lines[lines.count - 1]
    let needsHeadSplit = !headPart.isEmpty && isBlockOnlyKind(first.block.kind)
    let needsTailSplit = !tailPart.isEmpty && isBlockOnlyKind(lastLine.block.kind)
    if needsHeadSplit || needsTailSplit {
      return insertBlockBoundaryLines(
        document,
        at: at,
        current: current,
        lines: lines,
        headIsEmpty: headPart.isEmpty,
        tailIsEmpty: tailPart.isEmpty,
        applyingQuoteOffset: applyingQuoteOffset
      )
    }
    func joined(_ left: LineContent, _ right: LineContent, block: BlockStyle) -> LineContent {
      var result = left.withBlock(block)
      result.append(right)
      return result
    }
    let firstBlock: BlockStyle
    if headPart.isEmpty && first.block != .paragraph {
      var adopted = first.block
      adopted.quote += quoteOffset
      firstBlock = adopted
    } else {
      firstBlock = current.block
    }
    if lines.count == 1 {
      var merged = joined(joined(headPart, first, block: firstBlock), tailPart, block: firstBlock)
      merged.hasLeadingBOM = current.hasLeadingBOM
      merged.originalLineEnding = current.originalLineEnding
      return (
        [.setContent(id: at.id, content: merged)],
        ModelPosition(id: at.id, offset: headPart.length + first.length)
      )
    }
    let last = applyingQuoteOffset(lines[lines.count - 1])
    var head = joined(headPart, first, block: firstBlock)
    head.hasLeadingBOM = current.hasLeadingBOM
    var tail = joined(last, tailPart, block: last.block)
    tail.originalLineEnding = current.originalLineEnding
    let tailID = document.allocateID()
    var operations: [Operation] = [
      .split(id: at.id, at: at.offset, newID: tailID, parts: SplitParts(head: head, tail: tail))
    ]
    let middle = lines[1..<(lines.count - 1)]
    if !middle.isEmpty {
      operations.append(
        .insertParagraphs(
          afterID: at.id,
          items: middle.map {
            ParagraphItem(id: document.allocateID(), content: applyingQuoteOffset($0))
          }))
    }
    return (operations, ModelPosition(id: tailID, offset: last.length))
  }

  public static func diffOperations(_ document: NoteDocument, contents: [LineContent])
    -> [Operation]
  {
    let old = document.paragraphs
    let target = contents.isEmpty ? [LineContent()] : contents
    var prefix = 0
    while prefix < old.count, prefix < target.count,
      old[prefix].content == target[prefix],
      old[prefix].content.hasSameOriginal(as: target[prefix])
    {
      prefix += 1
    }
    var suffix = 0
    while suffix < old.count - prefix, suffix < target.count - prefix,
      old[old.count - 1 - suffix].content == target[target.count - 1 - suffix],
      old[old.count - 1 - suffix].content.hasSameOriginal(as: target[target.count - 1 - suffix])
    {
      suffix += 1
    }
    let removedCount = old.count - prefix - suffix
    let insertedCount = target.count - prefix - suffix
    var operations: [Operation] = []
    for j in 0..<min(removedCount, insertedCount) {
      operations.append(.setContent(id: old[prefix + j].id, content: target[prefix + j]))
    }
    if insertedCount > removedCount {
      let anchorIndex = prefix + removedCount - 1
      operations.append(
        .insertParagraphs(
          afterID: anchorIndex >= 0 ? old[anchorIndex].id : nil,
          items: target[(prefix + removedCount)..<(prefix + insertedCount)].map {
            ParagraphItem(id: document.allocateID(), content: $0)
          }))
    } else if removedCount > insertedCount {
      operations.append(
        .removeParagraphs(
          ids: old[(prefix + insertedCount)..<(prefix + removedCount)].map(\.id)))
    }
    return operations
  }

  private static func isBlockOnlyKind(_ kind: BlockKind) -> Bool {
    switch kind {
    case .fence, .tableHeader, .tableDelimiter, .tableRow, .alert, .rule, .attachment:
      return true
    case .paragraph, .heading, .bullet, .ordered, .code:
      return false
    }
  }

  private static func insertBlockBoundaryLines(
    _ document: NoteDocument,
    at: ModelPosition,
    current: LineContent,
    lines: [LineContent],
    headIsEmpty: Bool,
    tailIsEmpty: Bool,
    applyingQuoteOffset: (LineContent) -> LineContent
  ) -> (operations: [Operation], caret: ModelPosition) {
    if headIsEmpty {
      var head = applyingQuoteOffset(lines[0])
      head.hasLeadingBOM = current.hasLeadingBOM
      var tail = current
      tail.hasLeadingBOM = false
      let tailID = document.allocateID()
      var operations: [Operation] = [
        .split(id: at.id, at: at.offset, newID: tailID, parts: SplitParts(head: head, tail: tail))
      ]
      let remaining = lines.dropFirst().map {
        ParagraphItem(id: document.allocateID(), content: applyingQuoteOffset($0))
      }
      if !remaining.isEmpty {
        operations.append(.insertParagraphs(afterID: at.id, items: remaining))
        let last = remaining[remaining.count - 1]
        return (operations, ModelPosition(id: last.id, offset: last.content.length))
      }
      return (operations, ModelPosition(id: at.id, offset: head.length))
    }

    let items = lines.map {
      ParagraphItem(id: document.allocateID(), content: applyingQuoteOffset($0))
    }
    let last = items[items.count - 1]
    let caret = ModelPosition(id: last.id, offset: last.content.length)
    if tailIsEmpty {
      return ([.insertParagraphs(afterID: at.id, items: items)], caret)
    }

    let (head, tail) = current.split(at: at.offset, tailBlock: current.block.continuation)
    let tailID = document.allocateID()
    let operations: [Operation] = [
      .split(id: at.id, at: at.offset, newID: tailID, parts: SplitParts(head: head, tail: tail)),
      .insertParagraphs(afterID: at.id, items: items),
    ]
    return (operations, caret)
  }
}
