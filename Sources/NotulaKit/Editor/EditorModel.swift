import CoreGraphics
import Foundation

public final class EditorModel {
  private static let toggleableStyles: [InlineStyle] = [
    .bold, .italic, .strike, .highlight, .code,
  ]

  public let document: NoteDocument
  public let history: History
  public private(set) var marked: MarkedText?
  public private(set) var lastError: Error?
  public private(set) var pendingStyles: Set<InlineStyle>?
  public private(set) var revision = 0
  public private(set) var structureScanCount = 0
  public var onEdit: (() -> Void)?
  private var isSuppressingInputRules = false
  private var caretPosition: ModelPosition
  private var anchorPosition: ModelPosition?
  private var markedSelection: ModelSelection?

  // MARK: Positions

  public var caret: TextPosition {
    get { textPosition(caretPosition) }
    set { caretPosition = modelPosition(clamped(newValue)) }
  }

  public var anchor: TextPosition? {
    anchorPosition.map(textPosition)
  }

  public var selection: (start: TextPosition, end: TextPosition)? {
    guard let anchor, anchor != caret else { return nil }
    return (min(anchor, caret), max(anchor, caret))
  }

  private var modelSelection: ModelSelection {
    ModelSelection(anchor: anchorPosition ?? caretPosition, head: caretPosition)
  }

  public var currentParagraph: Paragraph { document.paragraphs[caret.paragraph] }

  public var activeStyles: Set<InlineStyle> {
    if let pendingStyles { return pendingStyles }
    if let range = selection {
      let ranges = selectedTextRanges(in: range)
      guard !ranges.isEmpty else { return [] }
      return Set(
        Self.toggleableStyles.filter { style in
          ranges.allSatisfy { document.paragraphs[$0.0].content.isCovered($0.1, by: style) }
        })
    }
    return currentParagraph.content.typingStyles(at: caret.offset)
  }

  public var partialStyles: Set<InlineStyle> {
    guard marked == nil, let range = selection else { return [] }
    let ranges = selectedTextRanges(in: range)
    guard !ranges.isEmpty else { return [] }
    return Set(
      Self.toggleableStyles.filter { style in
        let isCovered = ranges.allSatisfy {
          document.paragraphs[$0.0].content.isCovered($0.1, by: style)
        }
        guard !isCovered else { return false }
        return ranges.contains {
          document.paragraphs[$0.0].content.hasOverlap($0.1, with: style)
        }
      })
  }

  public var displayCaret: TextPosition {
    if let marked {
      return TextPosition(paragraph: marked.paragraph, offset: marked.selectedRange.upperBound)
    }
    return caret
  }

  public var linearLength: Int { document.textLength + markedLinearDelta }

  public var linearSelection: Range<Int> {
    if let marked {
      let start = linearStart(of: marked.paragraph)
      return (start + marked.selectedRange.lowerBound)..<(start + marked.selectedRange.upperBound)
    }
    if let range = selection { return linear(range.start)..<linear(range.end) }
    let value = linear(caret)
    return value..<value
  }

  public var linearMarked: Range<Int>? {
    guard let marked else { return nil }
    let start = linearStart(of: marked.paragraph)
    return (start + marked.range.lowerBound)..<(start + marked.range.upperBound)
  }

  private var markedLinearDelta: Int {
    guard let marked else { return 0 }
    guard let end = marked.replacedEnd else { return marked.units.count }
    let startLinear = document.lineStart(of: marked.paragraph) + marked.offset
    let endLinear = document.lineStart(of: end.paragraph) + end.offset
    return marked.units.count - max(0, endLinear - startLinear)
  }

  public init(document: NoteDocument, history: History) {
    self.document = document
    self.history = history
    caretPosition = ModelPosition(id: document.paragraphs[0].id, offset: 0)
  }

  public func clamped(_ position: TextPosition) -> TextPosition {
    let paragraph = min(max(position.paragraph, 0), document.count - 1)
    let text = document.paragraphs[paragraph].content.text
    var offset = min(max(position.offset, 0), text.count)
    if offset > 0, offset < text.count, UTF16.isTrailSurrogate(text[offset]) { offset -= 1 }
    return TextPosition(paragraph: paragraph, offset: offset)
  }

  public func setCaret(_ position: TextPosition, extending: Bool = false) {
    commitMarked()
    let target = clamped(position)
    if extending {
      if anchorPosition == nil { anchorPosition = caretPosition }
    } else {
      anchorPosition = nil
    }
    caretPosition = modelPosition(target)
    if anchorPosition == caretPosition { anchorPosition = nil }
    pendingStyles = nil
  }

  public func select(anchor: TextPosition, head: TextPosition) {
    commitMarked()
    let start = clamped(anchor)
    let end = clamped(head)
    caretPosition = modelPosition(end)
    anchorPosition = start == end ? nil : modelPosition(start)
    pendingStyles = nil
  }

  public func selectAll() {
    let last = document.count - 1
    select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: last, offset: document.paragraphs[last].length))
  }

  package func modelPosition(_ position: TextPosition) -> ModelPosition {
    let index = min(max(position.paragraph, 0), document.count - 1)
    return ModelPosition(id: document.paragraphs[index].id, offset: max(0, position.offset))
  }

  package func restoreRevision(_ value: Int) {
    revision = value
  }

  package static func sanitizeForTableCell(_ text: String) -> String {
    text
      .replacingOccurrences(of: "\r\n", with: " ")
      .replacingOccurrences(of: "\r", with: " ")
      .replacingOccurrences(of: "\n", with: " ")
      .replacingOccurrences(of: "\t", with: " ")
  }

  // MARK: Transactions

  @discardableResult
  package func run(
    _ operations: [Operation], origin: Origin, caretAfter: ModelPosition?
  ) -> AppliedTransaction? {
    if operations.isEmpty { return nil }
    var specification = TransactionSpecification(
      operations: operations, selectionBefore: modelSelection, origin: origin)
    if let caretAfter { specification.selectionAfter = ModelSelection(collapsed: caretAfter) }
    var applied: AppliedTransaction
    do {
      applied = try document.apply(specification)
      for _ in 0..<(canChangeStructure(operations) ? 4 : 0) {
        structureScanCount += 1
        let fixups = StructureRules.fixups(document)
        if fixups.isEmpty { break }
        let repaired: AppliedTransaction
        do {
          repaired = try document.apply(
            TransactionSpecification(operations: fixups, origin: specification.origin))
        } catch {
          _ = try document.apply(
            TransactionSpecification(operations: applied.inverse, origin: .undo))
          throw error
        }
        specification.operations += fixups
        applied = AppliedTransaction(
          specification: specification, applied: applied.applied + repaired.applied,
          inverse: repaired.inverse + applied.inverse)
      }
    } catch {
      lastError = error
      return nil
    }
    let mapped = mapSelection(modelSelection, applied.applied)
    if caretAfter == nil {
      var recorded = applied.specification
      recorded.selectionAfter = mapped
      applied = AppliedTransaction(
        specification: recorded, applied: applied.applied, inverse: applied.inverse)
    }
    history.record(applied)
    revision += 1
    if let caretAfter {
      caretPosition = caretAfter
      anchorPosition = nil
    } else {
      caretPosition = mapped.head
      anchorPosition = mapped.anchor == mapped.head ? nil : mapped.anchor
    }
    clampCaret()
    onEdit?()
    return applied
  }

  public func undo() {
    commitMarked()
    do {
      if let step = try history.undo(document) { afterHistory(step) }
    } catch {
      lastError = error
    }
  }

  public func redo() {
    commitMarked()
    do {
      if let step = try history.redo(document) { afterHistory(step) }
    } catch {
      lastError = error
    }
  }

  @discardableResult
  public func applyExternal<Codec: DocumentCodecProtocol>(
    source: Codec.Encoded, codec: Codec
  ) -> Bool {
    if marked != nil { return false }
    let decoded = codec.decode(source)
    document.setLineEnding(decoded.metadata.lineEnding)
    let operations = Edits.diffOperations(document, contents: decoded.lines)
    if operations.isEmpty { return true }
    let callback = onEdit
    onEdit = nil
    let applied = run(operations, origin: .external, caretAfter: nil)
    onEdit = callback
    return applied != nil
  }

  @discardableResult
  public func applyExternalCancelingMarked<Codec: DocumentCodecProtocol>(
    source: Codec.Encoded, codec: Codec
  ) -> Bool {
    cancelComposition()
    return applyExternal(source: source, codec: codec)
  }

  // MARK: Typing

  public func insert(_ text: String) {
    let targetIndex = marked?.paragraph ?? (selection?.start.paragraph ?? caret.paragraph)
    let targetKind = document.paragraphs[targetIndex].content.block.kind
    if case .tableDelimiter = targetKind {
      marked = nil
      markedSelection = nil
      return
    }
    let text = targetKind.isTableCells ? Self.sanitizeForTableCell(text) : text
    var origin = Origin.input
    var operations: [Operation] = []
    var at = caretPosition
    if let marked {
      self.marked = nil
      let replaced = markedSelection
      markedSelection = nil
      if let replaced {
        caretPosition = replaced.head
        anchorPosition = replaced.isCollapsed ? nil : replaced.anchor
        operations = Edits.deleteRange(document, replaced)
      }
      at = ModelPosition(id: document.paragraphs[marked.paragraph].id, offset: marked.offset)
      origin = .ime
    } else if let range = selection {
      operations = Edits.deleteRange(document, modelSelection)
      at = modelPosition(range.start)
    }
    let styles = pendingStyles
    if !text.isEmpty, operations.isEmpty, let paragraph = document.paragraph(withID: at.id) {
      if paragraph.content.block.kind.isAlert {
        guard let existingBody = existingEmptyAlertBody(after: paragraph) else {
          insertFollowingParagraphs(
            after: paragraph.id,
            text: text,
            quote: 1,
            styles: styles,
            origin: (text.contains("\n") || text.contains("\r")) ? .paste : origin,
            appliesInputRules: !(text.contains("\n") || text.contains("\r")))
          return
        }
        at = ModelPosition(id: existingBody.id, offset: 0)
      } else if StructureRules.needsFollowingParagraph(paragraph, in: document) {
        insertFollowingParagraphs(
          after: paragraph.id,
          text: text,
          quote: paragraph.content.block.quote,
          styles: styles,
          origin: (text.contains("\n") || text.contains("\r")) ? .paste : origin,
          appliesInputRules: !(text.contains("\n") || text.contains("\r")))
        return
      }
    }
    if text.contains("\n") || text.contains("\r") {
      let result = Edits.insertPlain(document, at: at, text, styles: styles)
      run(operations + result.operations, origin: .paste, caretAfter: result.caret)
      return
    }
    let units = Array(text.utf16)
    if units.isEmpty {
      if !operations.isEmpty { run(operations, origin: origin, caretAfter: at) }
      return
    }
    operations.append(
      .replaceText(id: at.id, from: at.offset, to: at.offset, insert: units, styles: styles))
    let after = ModelPosition(id: at.id, offset: at.offset + units.count)
    guard run(operations, origin: origin, caretAfter: after) != nil else { return }
    pendingStyles = styles
    guard !isSuppressingInputRules else { return }
    applyInputRules(paragraphID: at.id, typedAt: after.offset)
  }

  public func replaceText(linear range: Range<Int>, with text: String) {
    commitMarked()
    let lower = position(linear: range.lowerBound)
    let upper = position(linear: range.upperBound)
    if lower == upper {
      setCaret(lower)
    } else {
      select(anchor: lower, head: upper)
      let content = document.paragraphs[lower.paragraph].content
      if lower.offset < content.length { pendingStyles = content.styles(at: lower.offset) }
    }
    isSuppressingInputRules = true
    defer { isSuppressingInputRules = false }
    insert(text)
  }

  @discardableResult
  public func insertAttachment(
    _ source: String, adapters: [any AttachmentSyntaxAdapterProtocol]
  ) -> Bool {
    guard !adapters.isEmpty, !source.isEmpty, marked == nil, selection == nil,
      let target = document.paragraph(withID: caretPosition.id),
      target.content.isEmpty, target.content.block == .paragraph,
      !target.content.isAutomaticFormattingDisabled, !source.contains(where: { $0.isNewline })
    else { return false }
    guard var line = document.parseAttachmentLine(source, adapters: adapters) else {
      return false
    }
    line.hasLeadingBOM = target.content.hasLeadingBOM
    line.originalLineEnding = target.content.originalLineEnding
    return run(
      [.setContent(id: target.id, content: line)], origin: .paste,
      caretAfter: ModelPosition(id: target.id, offset: line.length)) != nil
  }

  public func insertPlainText(_ text: String) {
    guard !text.isEmpty else { return }
    commitMarked()
    let targetIndex = selection?.start.paragraph ?? caret.paragraph
    let targetKind = document.paragraphs[targetIndex].content.block.kind
    if case .tableDelimiter = targetKind {
      return
    }
    let sanitized = targetKind.isTableCells ? Self.sanitizeForTableCell(text) : text
    var operations: [Operation] = []
    var at = caretPosition
    if let range = selection {
      operations = Edits.deleteRange(document, modelSelection)
      at = modelPosition(range.start)
    }
    let styles = pendingStyles
    if operations.isEmpty, let paragraph = document.paragraph(withID: at.id) {
      if paragraph.content.block.kind.isAlert {
        guard let existingBody = existingEmptyAlertBody(after: paragraph) else {
          insertFollowingParagraphs(
            after: paragraph.id,
            text: sanitized,
            quote: 1,
            styles: styles,
            origin: .paste,
            appliesInputRules: false)
          return
        }
        at = ModelPosition(id: existingBody.id, offset: 0)
      } else if StructureRules.needsFollowingParagraph(paragraph, in: document) {
        insertFollowingParagraphs(
          after: paragraph.id,
          text: sanitized,
          quote: paragraph.content.block.quote,
          styles: styles,
          origin: .paste,
          appliesInputRules: false)
        return
      }
    }
    let result = Edits.insertPlain(document, at: at, sanitized, styles: styles)
    guard run(operations + result.operations, origin: .paste, caretAfter: result.caret) != nil
    else { return }
    pendingStyles = styles
  }

  public func newline() {
    commitMarked()
    let savedOnEdit = onEdit
    onEdit = nil
    let revisionBefore = revision
    let hasReplacedSelection = deleteSelection()
    let revisionAfterDelete = revision
    performNewline()
    let newlineSteps = revision - revisionAfterDelete
    if hasReplacedSelection, revisionAfterDelete > revisionBefore, newlineSteps > 0 {
      for _ in 0..<newlineSteps { history.mergeLastTwo() }
    }
    onEdit = savedOnEdit
    if revision != revisionBefore { onEdit?() }
  }

  public func insertLineBreak() {
    commitMarked()
    let targetIndex = selection?.start.paragraph ?? caret.paragraph
    guard targetIndex >= 0, targetIndex < document.count else { return }
    let targetKind = document.paragraphs[targetIndex].content.block.kind
    if case .tableDelimiter = targetKind { return }
    guard targetKind.isTableCells else {
      newline()
      return
    }
    let savedOnEdit = onEdit
    onEdit = nil
    let revisionBefore = revision
    let hasCrossParagraphSelection =
      selection.map { $0.start.paragraph != $0.end.paragraph } ?? false
    let hasReplacedSelection = hasCrossParagraphSelection ? deleteSelection() : false
    let revisionAfterDelete = revision
    if selection == nil {
      flushPendingInputRule()
    }
    let paragraphIndex = selection?.start.paragraph ?? caret.paragraph
    guard paragraphIndex >= 0, paragraphIndex < document.count else {
      onEdit = savedOnEdit
      if revision != revisionBefore { onEdit?() }
      return
    }
    let paragraph = document.paragraphs[paragraphIndex]
    guard paragraph.content.block.kind.isTableCells else {
      onEdit = savedOnEdit
      if revision != revisionBefore { onEdit?() }
      return
    }
    let replaceRange =
      selection.map { $0.start.offset..<$0.end.offset } ?? (caret.offset..<caret.offset)
    let insertOffset = replaceRange.lowerBound
    let breakTagUnits = Array("<br>".utf16)
    let baseStyles = pendingStyles ?? paragraph.content.typingStyles(at: insertOffset)
    let breakStyles = baseStyles.subtracting([.code])
    var updated = paragraph.content
    updated.replace(replaceRange, with: breakTagUnits, styles: breakStyles)
    var sources = updated.inlineSources
    sources.append(
      InlineSourceAnnotation(
        insertOffset..<(insertOffset + breakTagUnits.count), source: "<br>"))
    updated.preservation.inlineSources = sources
    updated.preservation.canonicalize(
      spans: updated.spans, text: updated.text, block: updated.block)
    let caretAfter = ModelPosition(id: paragraph.id, offset: insertOffset + breakTagUnits.count)
    _ = run(
      [.setContent(id: paragraph.id, content: updated)], origin: .input, caretAfter: caretAfter)
    let stepsAfterDelete = revision - revisionAfterDelete
    if hasReplacedSelection, revisionAfterDelete > revisionBefore, stepsAfterDelete > 0 {
      for _ in 0..<stepsAfterDelete { history.mergeLastTwo() }
    } else if !hasReplacedSelection, revision - revisionBefore > 1 {
      for _ in 0..<(revision - revisionBefore - 1) { history.mergeLastTwo() }
    }
    if baseStyles.contains(.code) {
      pendingStyles = breakStyles
    }
    onEdit = savedOnEdit
    if revision != revisionBefore { onEdit?() }
  }

  @discardableResult
  public func deleteSelection() -> Bool {
    guard let range = selection else { return false }
    let start = modelPosition(range.start)
    run(Edits.deleteRange(document, modelSelection), origin: .input, caretAfter: start)
    return true
  }

  public func deleteBackward() {
    if marked != nil {
      cancelComposition()
      return
    }
    if deleteSelection() { return }
    if tableBackspace() { return }
    if alertBackspace() { return }
    let position = caret
    let paragraph = document.paragraphs[position.paragraph]
    if position.offset > 0 {
      let start = previousBoundary(in: paragraph.content.text, from: position.offset)
      run(
        [.replaceText(id: paragraph.id, from: start, to: position.offset, insert: [], styles: nil)],
        origin: .input, caretAfter: ModelPosition(id: paragraph.id, offset: start))
      return
    }
    let block = paragraph.content.block
    let isHeading: Bool
    if case .heading = block.kind { isHeading = true } else { isHeading = false }
    if block.kind.isList || isHeading || (block.kind == .paragraph && block.quote > 0) {
      if block.kind.isList && block.depth > 0 {
        let downgraded = BlockStyle(kind: block.kind, depth: block.depth - 1, quote: block.quote)
        let normalized = ListContext.renumberOrderedLists(
          in: document.paragraphs, changes: [position.paragraph: downgraded])
        let operations: [Operation] = normalized.keys.sorted().compactMap { index in
          let item = document.paragraphs[index]
          guard let updated = normalized[index], updated != item.content.block else { return nil }
          return .setContent(id: item.id, content: item.content.withBlock(updated))
        }
        run(operations, origin: .input, caretAfter: ModelPosition(id: paragraph.id, offset: 0))
        return
      }
      let downgraded: BlockStyle
      if block.kind != .paragraph {
        downgraded = BlockStyle(kind: .paragraph, quote: block.quote)
      } else {
        downgraded = BlockStyle(kind: .paragraph, quote: block.quote - 1)
      }
      run(
        [.setContent(id: paragraph.id, content: paragraph.content.withBlock(downgraded))],
        origin: .input, caretAfter: ModelPosition(id: paragraph.id, offset: 0))
      return
    }
    guard position.paragraph > 0 else { return }
    let previousIndex = position.paragraph - 1
    let previous = document.paragraphs[previousIndex]
    if block.kind == .rule || block.kind.isAttachment {
      var operations: [Operation] = [.removeParagraphs(ids: [paragraph.id])]
      if block.quote == 0,
        let separator = EditorBlockBoundary.postDeleteQuoteSeparatorOperation(
          removing: position.paragraph...position.paragraph, in: document.paragraphs,
          document: document)
      {
        operations.append(separator)
      }
      let target = skippingDelimiter(
        TextPosition(paragraph: previousIndex, offset: previous.length), forward: false)
      run(operations, origin: .input, caretAfter: modelPosition(target))
      return
    }
    if case .fence = block.kind { return }
    if previous.content.block.kind == .rule || previous.content.block.kind.isAttachment {
      var operations: [Operation] = [.removeParagraphs(ids: [previous.id])]
      if let bom = EditorBlockBoundary.leadingBOMTransferOperation(
        removing: previousIndex...previousIndex, in: document.paragraphs)
      {
        operations.append(bom)
      }
      if previous.content.block.quote == 0,
        let separator = EditorBlockBoundary.postDeleteQuoteSeparatorOperation(
          removing: previousIndex...previousIndex, in: document.paragraphs, document: document)
      {
        operations.append(separator)
      }
      run(operations, origin: .input, caretAfter: ModelPosition(id: paragraph.id, offset: 0))
      return
    }
    switch previous.content.block.kind {
    case .tableDelimiter, .fence, .alert:
      return
    default:
      break
    }
    run(
      [.join(id: previous.id, nextID: paragraph.id, restoring: nil)], origin: .input,
      caretAfter: ModelPosition(id: previous.id, offset: previous.length))
  }

  public func deleteForward() {
    if marked != nil {
      cancelComposition()
      return
    }
    if deleteSelection() { return }
    if tableDeleteForwardBlocked() { return }
    if tableDeleteForward() { return }
    let position = caret
    let paragraph = document.paragraphs[position.paragraph]
    if paragraph.content.block.kind.isAlert { return }
    if case .fence = paragraph.content.block.kind,
      StructureRules.needsFollowingParagraph(paragraph, in: document)
        || position.offset == paragraph.length
    {
      return
    }
    if position.offset < paragraph.length {
      let end = nextBoundary(in: paragraph.content.text, from: position.offset)
      run(
        [.replaceText(id: paragraph.id, from: position.offset, to: end, insert: [], styles: nil)],
        origin: .input, caretAfter: caretPosition)
    } else if position.paragraph + 1 < document.count {
      let nextIndex = position.paragraph + 1
      let next = document.paragraphs[nextIndex]
      if paragraph.content.block.kind.isAttachment || paragraph.content.block.kind == .rule {
        var operations: [Operation] = [.removeParagraphs(ids: [paragraph.id])]
        if let bom = EditorBlockBoundary.leadingBOMTransferOperation(
          removing: position.paragraph...position.paragraph, in: document.paragraphs)
        {
          operations.append(bom)
        }
        if paragraph.content.block.quote == 0,
          let separator = EditorBlockBoundary.postDeleteQuoteSeparatorOperation(
            removing: position.paragraph...position.paragraph, in: document.paragraphs,
            document: document)
        {
          operations.append(separator)
        }
        run(operations, origin: .input, caretAfter: ModelPosition(id: next.id, offset: 0))
        return
      }
      switch next.content.block.kind {
      case .tableHeader, .tableDelimiter, .tableRow, .fence, .alert:
        return
      case .rule, .attachment:
        var operations: [Operation] = [.removeParagraphs(ids: [next.id])]
        if next.content.block.quote == 0,
          let separator = EditorBlockBoundary.postDeleteQuoteSeparatorOperation(
            removing: nextIndex...nextIndex, in: document.paragraphs, document: document)
        {
          operations.append(separator)
        }
        run(operations, origin: .input, caretAfter: caretPosition)
        return
      default:
        break
      }
      run(
        [.join(id: paragraph.id, nextID: next.id, restoring: nil)], origin: .input,
        caretAfter: caretPosition)
    }
  }

  // MARK: Commands

  public func toggle(_ style: InlineStyle) {
    commitMarked()
    guard let range = selection else {
      var styles = pendingStyles ?? currentParagraph.content.typingStyles(at: caret.offset)
      if styles.contains(style) { styles.remove(style) } else { styles.insert(style) }
      pendingStyles = styles
      return
    }
    let ranges = selectedTextRanges(in: range)
    guard !ranges.isEmpty else { return }
    let covered = ranges.allSatisfy { document.paragraphs[$0.0].content.isCovered($0.1, by: style) }
    var operations: [Operation] = []
    for (index, sub) in ranges {
      let paragraph = document.paragraphs[index]
      let content = paragraph.content
      let isOn = content.isCovered(sub, by: style)
      if isOn == !covered { continue }
      operations.append(.setContent(id: paragraph.id, content: content.toggling(style, in: sub)))
    }
    run(operations, origin: .command, caretAfter: nil)
  }

  public func setBlock(_ make: (BlockStyle) -> BlockStyle) {
    commitMarked()
    let targetRange = selectedParagraphRange()
    var operations: [Operation] = []
    var promotedQuotes: [Int: Int] = [:]
    for index in targetRange {
      let paragraph = document.paragraphs[index]
      let updated = make(paragraph.content.block)
      if updated != paragraph.content.block {
        if paragraph.content.block.quote == 0 && updated.quote > 0 {
          promotedQuotes[index] = updated.quote
        }
        operations.append(
          .setContent(id: paragraph.id, content: paragraph.content.withBlock(updated)))
      }
    }
    guard !operations.isEmpty else { return }
    if !promotedQuotes.isEmpty {
      let separators = EditorBlockBoundary.quoteBoundarySeparatorOperations(
        around: targetRange, in: document.paragraphs, document: document)
      if let before = separators.before, promotedQuotes[targetRange.lowerBound] != nil {
        operations.append(before)
      }
      if let after = separators.after, promotedQuotes[targetRange.upperBound] != nil {
        operations.append(after)
      }
    }
    run(operations, origin: .command, caretAfter: nil)
  }

  public func toggleTask(paragraph index: Int) {
    commitMarked()
    guard index >= 0, index < document.count else { return }
    let paragraph = document.paragraphs[index]
    let block = paragraph.content.block
    guard let task = block.kind.task else { return }
    let updated = BlockStyle(
      kind: block.kind.withTask(task == .open ? .done : .open), depth: block.depth,
      quote: block.quote)
    run(
      [.setContent(id: paragraph.id, content: paragraph.content.withBlock(updated))],
      origin: .command, caretAfter: nil)
  }

  public func indent(by delta: Int) {
    commitMarked()
    guard delta != 0 else { return }
    var listChanges: [Int: BlockStyle] = [:]
    var codeOperations: [Operation] = []
    for index in selectedParagraphRange() {
      let paragraph = document.paragraphs[index]
      let block = paragraph.content.block
      if block.kind.isList {
        let updated = BlockStyle(kind: block.kind, depth: block.depth + delta, quote: block.quote)
        if updated != block {
          listChanges[index] = updated
        }
      } else if block.kind == .code {
        if let operation = codeIndentOperation(for: paragraph, delta: delta) {
          codeOperations.append(operation)
        }
      }
    }
    var operations: [Operation] = []
    if !listChanges.isEmpty {
      let normalized = ListContext.renumberOrderedLists(
        in: document.paragraphs, changes: listChanges)
      operations.append(
        contentsOf: normalized.keys.sorted().compactMap { index in
          let paragraph = document.paragraphs[index]
          guard let block = normalized[index], block != paragraph.content.block else { return nil }
          return .setContent(id: paragraph.id, content: paragraph.content.withBlock(block))
        })
    }
    operations.append(contentsOf: codeOperations)
    guard !operations.isEmpty else { return }
    run(operations, origin: .command, caretAfter: nil)
  }

  // MARK: Clipboard

  public func selectedContent<Encoder: DocumentEncoderProtocol>(
    using encoder: Encoder
  ) -> Encoder.Encoded? {
    guard let lines = selectedLines() else { return nil }
    return encoder.encodeFragment(lines)
  }

  package func selectedLines() -> [LineContent]? {
    guard let range = selection else { return nil }
    var lines: [LineContent] = []
    for index in range.start.paragraph...range.end.paragraph {
      let content = document.paragraphs[index].content
      let lower = index == range.start.paragraph ? range.start.offset : 0
      let upper = index == range.end.paragraph ? range.end.offset : content.length
      if lower == 0 && upper == content.length {
        lines.append(content)
      } else {
        let slice = content.slice(lower..<upper)
        lines.append(lower > 0 ? slice.withBlock(.paragraph) : slice)
      }
    }
    return document.stripUnresolvedLinkReferences(in: lines)
  }

  public func selectedPlainText() -> String? {
    guard let range = selection else { return nil }
    return String(decoding: text(from: range.start, to: range.end), as: UTF16.self)
  }

  public func cut<Encoder: DocumentEncoderProtocol>(
    using encoder: Encoder
  ) -> Encoder.Encoded? {
    guard let encoded = selectedContent(using: encoder) else { return nil }
    deleteSelectionForCut()
    return encoded
  }

  func deleteSelectionForCut() {
    guard let range = selection else { return }
    run(
      Edits.deleteRange(document, modelSelection), origin: .cut,
      caretAfter: modelPosition(range.start))
  }

  // MARK: Composition

  public func setMarked(_ text: String, selected: Range<Int>) {
    if marked == nil, selection == nil, !text.isEmpty,
      let paragraph = document.paragraph(withID: caretPosition.id),
      paragraph.content.block.kind.isAlert,
      let existingBody = existingEmptyAlertBody(after: paragraph)
    {
      caretPosition = ModelPosition(id: existingBody.id, offset: 0)
    }
    let targetIndex = marked?.paragraph ?? (selection?.start.paragraph ?? caret.paragraph)
    if case .tableDelimiter = document.paragraphs[targetIndex].content.block.kind {
      marked = nil
      markedSelection = nil
      return
    }
    let units = Array(text.utf16)
    if units.isEmpty {
      cancelComposition()
      return
    }
    let paragraph: Int
    let offset: Int
    let replacedEnd: TextPosition?
    if let existing = marked {
      paragraph = existing.paragraph
      offset = existing.offset
      replacedEnd = existing.replacedEnd
    } else if let range = selection {
      markedSelection = modelSelection
      paragraph = range.start.paragraph
      offset = range.start.offset
      replacedEnd = range.end
    } else {
      markedSelection = nil
      paragraph = caret.paragraph
      offset = caret.offset
      replacedEnd = nil
    }
    let lower = min(max(selected.lowerBound, 0), units.count)
    let upper = min(max(selected.upperBound, lower), units.count)
    marked = MarkedText(
      paragraph: paragraph, offset: offset, units: units, selected: lower..<upper,
      replacedEnd: replacedEnd)
    caretPosition = ModelPosition(id: document.paragraphs[paragraph].id, offset: offset)
    anchorPosition = nil
  }

  public func cancelComposition() {
    guard let marked else { return }
    self.marked = nil
    if let restored = markedSelection {
      markedSelection = nil
      caretPosition = restored.head
      anchorPosition = restored.isCollapsed ? nil : restored.anchor
      clampCaret()
      return
    }
    caretPosition = ModelPosition(
      id: document.paragraphs[marked.paragraph].id, offset: marked.offset)
  }

  public func commitMarked() {
    guard let marked else { return }
    insert(String(decoding: marked.units, as: UTF16.self))
  }

  public func displayedUnits(paragraph index: Int) -> [UInt16] {
    if isElidedByMarked(index) { return [] }
    var units = document.paragraphs[index].content.text
    if let marked, marked.paragraph == index {
      let insertAt = min(marked.offset, units.count)
      if let end = marked.replacedEnd {
        if end.paragraph == index {
          let removeEnd = min(max(end.offset, insertAt), units.count)
          units.replaceSubrange(insertAt..<removeEnd, with: marked.units)
        } else {
          let tailParagraph = document.paragraphs[end.paragraph].content.text
          let tailStart = min(end.offset, tailParagraph.count)
          units.replaceSubrange(
            insertAt..<units.count, with: marked.units + tailParagraph[tailStart...])
        }
      } else {
        units.insert(contentsOf: marked.units, at: insertAt)
      }
    }
    return units
  }

  // MARK: Linear positions

  public func linearStart(of paragraph: Int) -> Int {
    let bounded = min(max(paragraph, 0), document.count)
    let start = document.lineStart(of: bounded)
    if let marked {
      let endParagraph = marked.replacedEnd?.paragraph ?? marked.paragraph
      if bounded > endParagraph { return start + markedLinearDelta }
      if bounded > marked.paragraph {
        return document.lineStart(of: marked.paragraph) + displayedLength(marked.paragraph)
      }
    }
    return start
  }

  public func displayedLength(_ index: Int) -> Int {
    if isElidedByMarked(index) { return 0 }
    let base = document.paragraphs[index].length
    if let marked, marked.paragraph == index {
      if let end = marked.replacedEnd {
        if end.paragraph == index {
          return base - max(0, end.offset - marked.offset) + marked.units.count
        }
        let tailLength = max(0, document.paragraphs[end.paragraph].length - end.offset)
        return marked.offset + marked.units.count + tailLength
      }
      return base + marked.units.count
    }
    return base
  }

  public func linear(_ position: TextPosition) -> Int {
    linearStart(of: position.paragraph) + position.offset
  }

  public func position(linear value: Int) -> TextPosition {
    var remaining = max(0, value)
    if let marked {
      let start = document.lineStart(of: marked.paragraph)
      let end = start + displayedLength(marked.paragraph)
      if start <= remaining, remaining <= end {
        return TextPosition(paragraph: marked.paragraph, offset: remaining - start)
      }
      if remaining > end { remaining -= markedLinearDelta }
    }
    if remaining > document.textLength {
      let last = document.count - 1
      if isElidedByMarked(last), let marked {
        return TextPosition(
          paragraph: marked.paragraph, offset: displayedLength(marked.paragraph))
      }
      return TextPosition(paragraph: last, offset: displayedLength(last))
    }
    let index = document.paragraphIndex(atTextOffset: remaining)
    return TextPosition(paragraph: index, offset: remaining - document.lineStart(of: index))
  }

  public func text(from start: TextPosition, to end: TextPosition) -> [UInt16] {
    var result: [UInt16] = []
    var hasEmitted = false
    for index in start.paragraph...end.paragraph {
      if isElidedByMarked(index) { continue }
      let units = displayedUnits(paragraph: index)
      let lower = index == start.paragraph ? min(start.offset, units.count) : 0
      let upper = index == end.paragraph ? min(end.offset, units.count) : units.count
      if hasEmitted { result.append(0x0A) }
      if lower < upper { result.append(contentsOf: units[lower..<upper]) }
      hasEmitted = true
    }
    return result
  }

  public func plainText() -> String {
    var lines: [String] = []
    for index in 0..<document.count where !isElidedByMarked(index) {
      lines.append(String(decoding: displayedUnits(paragraph: index), as: UTF16.self))
    }
    return lines.joined(separator: "\n")
  }

  // MARK: Movement

  public func moveHorizontally(forward: Bool, extending: Bool) {
    commitMarked()
    if !extending, let range = selection {
      setCaret(forward ? range.end : range.start)
      return
    }
    var position = caret
    let content = document.paragraphs[position.paragraph].content
    let text = content.text
    let breakRanges = tableBreakRanges(in: content)
    if forward {
      if position.offset < text.count {
        if let breakRange = breakRanges.first(where: {
          $0.lowerBound <= position.offset && position.offset < $0.upperBound
        }) {
          position.offset = breakRange.upperBound
        } else {
          position.offset = nextBoundary(in: text, from: position.offset)
        }
      } else if position.paragraph + 1 < document.count {
        position = TextPosition(paragraph: position.paragraph + 1, offset: 0)
      }
    } else {
      if position.offset > 0 {
        if let breakRange = breakRanges.first(where: {
          $0.lowerBound < position.offset && position.offset <= $0.upperBound
        }) {
          position.offset = breakRange.lowerBound
        } else {
          position.offset = previousBoundary(in: text, from: position.offset)
        }
      } else if position.paragraph > 0 {
        position = TextPosition(
          paragraph: position.paragraph - 1,
          offset: document.paragraphs[position.paragraph - 1].length)
      }
    }
    setCaret(skippingDelimiter(position, forward: forward), extending: extending)
  }

  public func wordRange(at position: TextPosition) -> Range<Int> {
    let text = document.paragraphs[position.paragraph].content.string as NSString
    if text.length == 0 { return 0..<0 }
    var result = position.offset..<position.offset
    let probe = min(position.offset, text.length - 1)
    text.enumerateSubstrings(
      in: NSRange(location: 0, length: text.length), options: .byWords
    ) { _, range, _, stop in
      if NSLocationInRange(probe, range) || range.location + range.length == position.offset {
        result = range.location..<(range.location + range.length)
        if NSLocationInRange(probe, range) { stop.pointee = true }
      }
    }
    return result
  }

  public func isElidedByMarked(_ index: Int) -> Bool {
    guard let marked, let end = marked.replacedEnd, end.paragraph > marked.paragraph else {
      return false
    }
    return index > marked.paragraph && index <= end.paragraph
  }

  private func selectedParagraphRange() -> ClosedRange<Int> {
    guard let range = selection else { return caret.paragraph...caret.paragraph }
    let endParagraph =
      range.end.paragraph > range.start.paragraph && range.end.offset == 0
      ? range.end.paragraph - 1
      : range.end.paragraph
    return range.start.paragraph...endParagraph
  }

  private func selectedTextRanges(
    in range: (start: TextPosition, end: TextPosition)
  ) -> [(Int, Range<Int>)] {
    (range.start.paragraph...range.end.paragraph).compactMap { index -> (Int, Range<Int>)? in
      let length = document.paragraphs[index].length
      let lower = index == range.start.paragraph ? range.start.offset : 0
      let upper = index == range.end.paragraph ? range.end.offset : length
      return lower < upper ? (index, lower..<upper) : nil
    }
  }

  private func performNewline() {
    flushPendingInputRule()
    let at = caretPosition
    if alertNewline(at: at) { return }
    if tableNewline(at: at) { return }
    guard let paragraph = document.paragraph(withID: at.id) else { return }
    let content = paragraph.content
    let block = content.block
    if !content.isAutomaticFormattingDisabled,
      let fence = document.applyFenceInputRule(to: content),
      at.offset == content.length
    {
      let codeID = document.allocateID()
      let closeID = document.allocateID()
      var opening = LineContent(
        text: Array(fence.info.utf16),
        block: BlockStyle(kind: .fence(marker: fence.marker), quote: block.quote))
      opening.hasLeadingBOM = content.hasLeadingBOM
      opening.originalLineEnding = content.originalLineEnding
      let closing = LineContent(
        block: BlockStyle(kind: .fence(marker: fence.marker), quote: block.quote))
      run(
        [
          .setContent(id: at.id, content: opening),
          .insertParagraphs(
            afterID: at.id,
            items: [
              ParagraphItem(
                id: codeID, content: LineContent(block: BlockStyle(kind: .code, quote: block.quote))
              ),
              ParagraphItem(id: closeID, content: closing),
            ]),
        ], origin: .inputRule, caretAfter: ModelPosition(id: codeID, offset: 0))
      return
    }
    if content.isEmpty {
      if block.kind.isList {
        let outdented =
          block.depth > 0
          ? BlockStyle(kind: block.kind, depth: block.depth - 1, quote: block.quote)
          : BlockStyle(kind: .paragraph, quote: block.quote)
        run(
          [.setContent(id: at.id, content: content.withBlock(outdented))], origin: .input,
          caretAfter: at)
        return
      }
      if block.kind == .paragraph && block.quote > 0 {
        run(
          [
            .setContent(
              id: at.id,
              content: content.withBlock(BlockStyle(kind: .paragraph, quote: block.quote - 1)))
          ],
          origin: .input, caretAfter: at)
        return
      }
    }
    if StructureRules.needsFollowingParagraph(paragraph, in: document) {
      let newID = document.allocateID()
      let item = ParagraphItem(
        id: newID, content: LineContent(block: BlockStyle(quote: block.quote)))
      run(
        [.insertParagraphs(afterID: at.id, items: [item])], origin: .input,
        caretAfter: ModelPosition(id: newID, offset: 0))
      return
    }
    let newID = document.allocateID()
    let codeIndent =
      block.kind == .code ? leadingCodeIndent(in: content.text, limit: at.offset) : []
    let parts: SplitParts
    if at.offset == 0 && !content.isEmpty && !block.kind.isVerbatim {
      var emptyHead = LineContent(
        block: block.kind.isList ? block.continuationKeepingNumber : BlockStyle(quote: block.quote))
      if content.isAutomaticFormattingDisabled, paragraph.position > 0,
        document.paragraphs[paragraph.position - 1].content.literalContext == .continuing
      {
        emptyHead.literalContext = .continuing
      }
      parts = SplitParts(head: emptyHead, tail: content)
    } else if at.offset == content.length {
      var tail = LineContent(text: codeIndent, block: block.continuation)
      if content.literalContext == .continuing { tail.literalContext = .continuing }
      parts = SplitParts(head: content, tail: tail)
    } else {
      let split = content.split(at: at.offset, tailBlock: block.continuation)
      var tail = split.1
      if !codeIndent.isEmpty {
        tail.replace(0..<0, with: codeIndent)
      }
      parts = SplitParts(head: split.0, tail: tail)
    }
    run(
      [.split(id: at.id, at: at.offset, newID: newID, parts: parts)], origin: .input,
      caretAfter: ModelPosition(id: newID, offset: codeIndent.count))
  }

  private func textPosition(_ position: ModelPosition) -> TextPosition {
    TextPosition(paragraph: max(0, document.indexOf(position.id)), offset: position.offset)
  }

  private func clampCaret() {
    guard let paragraph = document.paragraph(withID: caretPosition.id) else {
      caretPosition = ModelPosition(id: document.paragraphs[0].id, offset: 0)
      anchorPosition = nil
      return
    }
    caretPosition.offset = min(caretPosition.offset, paragraph.length)
    if let anchor = anchorPosition {
      if let anchorParagraph = document.paragraph(withID: anchor.id) {
        anchorPosition?.offset = min(anchor.offset, anchorParagraph.length)
      } else {
        anchorPosition = nil
      }
    }
  }

  private func afterHistory(_ step: HistoryStep) {
    revision += 1
    if let selection = step.selection {
      caretPosition = selection.head
      anchorPosition = selection.isCollapsed ? nil : selection.anchor
    } else {
      let mapped = mapSelection(modelSelection, step.applied.applied)
      caretPosition = mapped.head
      anchorPosition = mapped.anchor == mapped.head ? nil : mapped.anchor
    }
    clampCaret()
    pendingStyles = nil
    onEdit?()
  }

  private func applyInputRules(paragraphID: Int, typedAt offset: Int) {
    guard let paragraph = document.paragraph(withID: paragraphID) else { return }
    let content = paragraph.content
    guard !content.isAutomaticFormattingDisabled else { return }
    let index = document.indexOf(paragraphID)
    if content.block.kind == .paragraph, content.block.quote == 1, content.spans.isEmpty,
      offset == content.length, content.text.last == 0x5D,
      index == 0 || document.paragraphs[index - 1].content.block.quote == 0,
      let kind = AlertKind.parse(content.text)
    {
      var alertContent = LineContent(block: BlockStyle(kind: .alert(kind), quote: 1))
      alertContent.hasLeadingBOM = content.hasLeadingBOM
      alertContent.originalLineEnding = content.originalLineEnding
      run(
        [.setContent(id: paragraphID, content: alertContent)],
        origin: .inputRule, caretAfter: ModelPosition(id: paragraphID, offset: 0))
      pendingStyles = nil
      return
    }
    let result = document.applyBlockOrInlineInputRule(to: paragraph.content, caret: offset)
    guard let result else { return }
    var updated = result.content
    if updated.originalLineEnding == nil { updated.originalLineEnding = content.originalLineEnding }
    if content.hasLeadingBOM { updated.hasLeadingBOM = true }
    run(
      [.setContent(id: paragraphID, content: updated)], origin: .inputRule,
      caretAfter: ModelPosition(id: paragraphID, offset: result.caretOffset))
    pendingStyles = nil
  }

  private func insertFollowingParagraphs(
    after anchorID: Int,
    text: String,
    quote: Int,
    styles: Set<InlineStyle>?,
    origin: Origin,
    appliesInputRules: Bool
  ) {
    let rawLines = text.split(
      omittingEmptySubsequences: false,
      whereSeparator: { $0 == "\n" || $0 == "\r" || $0 == "\r\n" }
    ).map { Array($0.utf16) }
    var items: [ParagraphItem] = []
    items.reserveCapacity(rawLines.count)
    for units in rawLines {
      let spans =
        styles.flatMap { set in
          units.isEmpty ? nil : set.map { InlineSpan(0..<units.count, $0) }
        } ?? []
      let content = LineContent(text: units, spans: spans, block: BlockStyle(quote: quote))
      items.append(ParagraphItem(id: document.allocateID(), content: content))
    }
    guard let last = items.last else { return }
    let after = ModelPosition(id: last.id, offset: last.content.length)
    guard
      run([.insertParagraphs(afterID: anchorID, items: items)], origin: origin, caretAfter: after)
        != nil
    else { return }
    pendingStyles = styles
    guard appliesInputRules, items.count == 1, !isSuppressingInputRules else { return }
    applyInputRules(paragraphID: last.id, typedAt: after.offset)
  }

  private func canChangeStructure(_ operations: [Operation]) -> Bool {
    operations.contains { operation in
      guard case .replaceText(let id, _, _, _, _) = operation,
        let paragraph = document.paragraph(withID: id)
      else { return true }
      switch paragraph.content.block.kind {
      case .paragraph, .heading, .bullet, .ordered:
        return false
      case .code, .fence, .rule, .alert, .tableHeader, .tableDelimiter, .tableRow, .attachment:
        return true
      }
    }
  }

  private func previousBoundary(in text: [UInt16], from offset: Int) -> Int {
    let string = String(decoding: text, as: UTF16.self) as NSString
    return string.rangeOfComposedCharacterSequence(at: offset - 1).location
  }

  private func nextBoundary(in text: [UInt16], from offset: Int) -> Int {
    let string = String(decoding: text, as: UTF16.self) as NSString
    let range = string.rangeOfComposedCharacterSequence(at: offset)
    return range.location + range.length
  }

  private func codeIndentOperation(for paragraph: Paragraph, delta: Int) -> Operation? {
    if delta > 0 {
      let spaces = [UInt16](repeating: 0x20, count: 2 * delta)
      return .replaceText(id: paragraph.id, from: 0, to: 0, insert: spaces, styles: nil)
    }
    let removeCount = codeOutdentRemovalCount(in: paragraph.content.text, steps: -delta)
    guard removeCount > 0 else { return nil }
    return .replaceText(id: paragraph.id, from: 0, to: removeCount, insert: [], styles: nil)
  }

  private func codeOutdentRemovalCount(in text: [UInt16], steps: Int) -> Int {
    guard steps > 0 else { return 0 }
    var index = 0
    for _ in 0..<steps {
      guard index < text.count else { break }
      if text[index] == 0x09 {
        index += 1
      } else {
        var spaces = 0
        while spaces < 2, index < text.count, text[index] == 0x20 {
          index += 1
          spaces += 1
        }
        if spaces == 0 { break }
      }
    }
    return index
  }

  private func leadingCodeIndent(in text: [UInt16], limit: Int) -> [UInt16] {
    let bound = min(max(limit, 0), text.count)
    var end = 0
    while end < bound, text[end] == 0x20 || text[end] == 0x09 {
      end += 1
    }
    return end > 0 ? Array(text[0..<end]) : []
  }
}

extension BlockStyle {
  var continuationKeepingNumber: BlockStyle {
    BlockStyle(kind: kind.withTask(kind.task == nil ? nil : .open), depth: depth, quote: quote)
  }
}

extension EditorModel {
  func existingEmptyAlertBody(after paragraph: Paragraph) -> Paragraph? {
    let index = document.indexOf(paragraph.id)
    guard index >= 0, index + 1 < document.count else { return nil }
    let next = document.paragraphs[index + 1]
    guard next.content.block.quote > 0, !next.content.block.kind.isAlert, next.content.isEmpty
    else { return nil }
    return next
  }

  @discardableResult
  func moveOffAlertTitle() -> Bool {
    guard marked == nil, selection == nil else { return false }
    let index = caret.paragraph
    let paragraph = document.paragraphs[index]
    guard paragraph.content.block.kind.isAlert else { return false }
    if let next = existingEmptyAlertBody(after: paragraph) {
      setCaret(TextPosition(paragraph: document.indexOf(next.id), offset: 0))
      return false
    }
    let bodyID = document.allocateID()
    return run(
      [
        .insertParagraphs(
          afterID: paragraph.id,
          items: [ParagraphItem(id: bodyID, content: LineContent(block: BlockStyle(quote: 1)))])
      ], origin: .input, caretAfter: ModelPosition(id: bodyID, offset: 0)) != nil
  }

  func alertNewline(at position: ModelPosition) -> Bool {
    guard let paragraph = document.paragraph(withID: position.id) else { return false }
    let content = paragraph.content
    if content.block.kind.isAlert {
      moveOffAlertTitle()
      return true
    }
    guard !content.isAutomaticFormattingDisabled,
      content.block.kind == .paragraph, content.block.quote == 1, content.spans.isEmpty,
      position.offset == content.length, let kind = AlertKind.parse(content.text)
    else { return false }
    let index = document.indexOf(paragraph.id)
    if index > 0, document.paragraphs[index - 1].content.block.quote > 0 { return false }
    let bodyID = document.allocateID()
    var alertContent = LineContent(block: BlockStyle(kind: .alert(kind), quote: 1))
    alertContent.hasLeadingBOM = content.hasLeadingBOM
    alertContent.originalLineEnding = content.originalLineEnding
    run(
      [
        .setContent(id: paragraph.id, content: alertContent),
        .insertParagraphs(
          afterID: paragraph.id,
          items: [ParagraphItem(id: bodyID, content: LineContent(block: BlockStyle(quote: 1)))]),
      ], origin: .inputRule, caretAfter: ModelPosition(id: bodyID, offset: 0))
    return true
  }

  func alertBackspace() -> Bool {
    let paragraph = document.paragraphs[caret.paragraph]
    guard paragraph.content.block.kind.isAlert else { return false }
    guard isStandardGitHubAlert(paragraph.content) else { return true }
    var replacement = LineContent(block: BlockStyle(quote: 1))
    replacement.hasLeadingBOM = paragraph.content.hasLeadingBOM
    replacement.originalLineEnding = paragraph.content.originalLineEnding
    run(
      [.setContent(id: paragraph.id, content: replacement)],
      origin: .input, caretAfter: ModelPosition(id: paragraph.id, offset: 0))
    return true
  }

  private func isStandardGitHubAlert(_ content: LineContent) -> Bool {
    guard case .alert = content.block.kind else { return false }
    if let original = content.original,
      let header = document.syntaxAdapter?.parseCalloutHeader(
        Array(Self.stripLeadingQuoteMarkers(original).utf16))
    {
      return !header.hasTitle && header.fold == .none
    }
    return content.isEmpty
  }

  private static func stripLeadingQuoteMarkers(_ line: String) -> String {
    var cursor = line.startIndex
    while cursor < line.endIndex {
      let character = line[cursor]
      guard character == " " || character == "\t" || character == ">" else { break }
      cursor = line.index(after: cursor)
    }
    return String(line[cursor...])
  }

  public func alertContext(of index: Int) -> Int? {
    var cursor = index
    while cursor >= 0 {
      let block = document.paragraphs[cursor].content.block
      if block.kind.isAlert { return cursor }
      if block.quote == 0 { return nil }
      cursor -= 1
    }
    return nil
  }

  public func setAlert(_ kind: AlertKind) {
    commitMarked()
    _ = EditorAlertOperations.setAlertKind(kind, in: self)
  }
}

extension EditorModel {
  public var isInTable: Bool { currentParagraph.content.block.kind.isTable }

  func flushPendingInputRule() {
    guard marked == nil, selection == nil else { return }
    let position = caret
    let paragraph = document.paragraphs[position.paragraph]
    guard !paragraph.content.isAutomaticFormattingDisabled,
      let result = document.applyPendingInputRule(to: paragraph.content, at: position.offset)
    else { return }
    var updated = result.content
    if updated.originalLineEnding == nil {
      updated.originalLineEnding = paragraph.content.originalLineEnding
    }
    if paragraph.content.hasLeadingBOM { updated.hasLeadingBOM = true }
    run(
      [.setContent(id: paragraph.id, content: updated)], origin: .inputRule,
      caretAfter: ModelPosition(id: paragraph.id, offset: result.caretOffset))
  }

  func isDelimiter(_ index: Int) -> Bool {
    guard index >= 0, index < document.count else { return false }
    if case .tableDelimiter = document.paragraphs[index].content.block.kind { return true }
    return false
  }

  func skippingDelimiter(_ position: TextPosition, forward: Bool) -> TextPosition {
    guard isDelimiter(position.paragraph) else { return position }
    let target = position.paragraph + (forward ? 1 : -1)
    guard target >= 0, target < document.count else { return position }
    return TextPosition(paragraph: target, offset: forward ? 0 : document.paragraphs[target].length)
  }

  func emptyRow(columns: Int, quote: Int) -> LineContent {
    LineContent(
      text: [UInt16](repeating: TableCellLayout.separator, count: max(0, columns - 1)),
      block: BlockStyle(kind: .tableRow, quote: quote))
  }

  func tableNewline(at position: ModelPosition) -> Bool {
    let index = document.indexOf(position.id)
    guard index >= 0 else { return false }
    let paragraph = document.paragraphs[index]
    let content = paragraph.content
    let block = content.block
    if block.kind == .paragraph, !content.isAutomaticFormattingDisabled,
      position.offset == content.length,
      content.text.first == 0x7C, content.spans.isEmpty,
      let parsed = document.makeTableHeaderRow(fromPipeText: content.text, quote: block.quote),
      parsed.columnCount >= 2
    {
      var headerContent = parsed.content
      headerContent.hasLeadingBOM = content.hasLeadingBOM
      headerContent.originalLineEnding = content.originalLineEnding
      let rowID = document.allocateID()
      run(
        [
          .setContent(id: paragraph.id, content: headerContent),
          .insertParagraphs(
            afterID: paragraph.id,
            items: [
              ParagraphItem(
                id: document.allocateID(),
                content: LineContent(
                  block: BlockStyle(
                    kind: .tableDelimiter(
                      alignments: [TableAlignment](repeating: .none, count: parsed.columnCount)),
                    quote: block.quote))),
              ParagraphItem(
                id: rowID, content: emptyRow(columns: parsed.columnCount, quote: block.quote)),
            ]),
        ], origin: .inputRule, caretAfter: ModelPosition(id: rowID, offset: 0))
      return true
    }
    guard block.kind.isTable else { return false }
    let columns = TableCellLayout.cellRanges(content.text).count
    if block.kind == .tableRow, content.text.allSatisfy({ $0 == TableCellLayout.separator }) {
      var replacement = LineContent(block: BlockStyle(quote: block.quote))
      replacement.hasLeadingBOM = content.hasLeadingBOM
      replacement.originalLineEnding = content.originalLineEnding
      run(
        [.setContent(id: paragraph.id, content: replacement)],
        origin: .input, caretAfter: ModelPosition(id: paragraph.id, offset: 0))
      return true
    }
    var anchorID = paragraph.id
    var width = columns
    if block.kind == .tableHeader, index + 1 < document.count, isDelimiter(index + 1) {
      anchorID = document.paragraphs[index + 1].id
    }
    if case .tableDelimiter(let alignments) = block.kind { width = alignments.count }
    let rowID = document.allocateID()
    run(
      [
        .insertParagraphs(
          afterID: anchorID,
          items: [ParagraphItem(id: rowID, content: emptyRow(columns: width, quote: block.quote))])
      ], origin: .input, caretAfter: ModelPosition(id: rowID, offset: 0))
    return true
  }

  public func moveCell(forward: Bool) -> Bool {
    commitMarked()
    guard currentParagraph.content.block.kind.isTableCells else { return false }
    flushPendingInputRule()
    let position = caret
    let content = document.paragraphs[position.paragraph].content
    guard content.block.kind.isTableCells else { return false }
    let cells = TableCellLayout.cellRanges(content.text)
    let current =
      cells.firstIndex { $0.lowerBound <= position.offset && position.offset <= $0.upperBound } ?? 0
    if forward {
      if current + 1 < cells.count {
        select(
          anchor: TextPosition(
            paragraph: position.paragraph, offset: cells[current + 1].lowerBound),
          head: TextPosition(paragraph: position.paragraph, offset: cells[current + 1].upperBound))
        return true
      }
      var next = position.paragraph + 1
      if isDelimiter(next) { next += 1 }
      if next < document.count, document.paragraphs[next].content.block.kind == .tableRow {
        let first = TableCellLayout.cellRanges(document.paragraphs[next].content.text)[0]
        select(
          anchor: TextPosition(paragraph: next, offset: first.lowerBound),
          head: TextPosition(paragraph: next, offset: first.upperBound))
        return true
      }
      let rowID = document.allocateID()
      run(
        [
          .insertParagraphs(
            afterID: document.paragraphs[next - 1].id,
            items: [
              ParagraphItem(
                id: rowID, content: emptyRow(columns: cells.count, quote: content.block.quote))
            ])
        ], origin: .input, caretAfter: ModelPosition(id: rowID, offset: 0))
      return true
    }
    if current > 0 {
      select(
        anchor: TextPosition(paragraph: position.paragraph, offset: cells[current - 1].lowerBound),
        head: TextPosition(paragraph: position.paragraph, offset: cells[current - 1].upperBound))
      return true
    }
    var previous = position.paragraph - 1
    if isDelimiter(previous) { previous -= 1 }
    if previous >= 0, document.paragraphs[previous].content.block.kind.isTableCells,
      let last = TableCellLayout.cellRanges(document.paragraphs[previous].content.text).last
    {
      select(
        anchor: TextPosition(paragraph: previous, offset: last.lowerBound),
        head: TextPosition(paragraph: previous, offset: last.upperBound))
    }
    return true
  }

  public func insertTable(columns: Int = 2) {
    guard columns >= 1 else { return }
    commitMarked()
    let index = caret.paragraph
    let paragraph = document.paragraphs[index]
    let block = paragraph.content.block
    guard !block.kind.isTable, !block.kind.isVerbatim,
      !paragraph.content.isAutomaticFormattingDisabled
    else { return }
    let quote = block.quote
    let isDirectlyAfterSameQuoteTable =
      index > 0
      && document.paragraphs[index - 1].content.block.kind.isTable
      && document.paragraphs[index - 1].content.block.quote == quote
    let canReuse =
      block.kind == .paragraph && paragraph.content.isEmpty && !isDirectlyAfterSameQuoteTable
    let headerID = canReuse ? paragraph.id : document.allocateID()
    let headerText = [UInt16](repeating: TableCellLayout.separator, count: columns - 1)
    var header = LineContent(text: headerText, block: BlockStyle(kind: .tableHeader, quote: quote))
    if canReuse {
      header.hasLeadingBOM = paragraph.content.hasLeadingBOM
      header.originalLineEnding = paragraph.content.originalLineEnding
    }
    let delimiter = LineContent(
      block: BlockStyle(
        kind: .tableDelimiter(alignments: [TableAlignment](repeating: .none, count: columns)),
        quote: quote))
    let rowID = document.allocateID()
    var items = [
      ParagraphItem(id: document.allocateID(), content: delimiter),
      ParagraphItem(id: rowID, content: emptyRow(columns: columns, quote: quote)),
    ]
    if index + 1 < document.count {
      let next = document.paragraphs[index + 1].content
      let needsTrailingBlank =
        next.block.quote == quote
        && (next.block.kind == .tableHeader
          || next.block.kind.isAttachment
          || (next.block.kind == .paragraph && !next.isEmpty))
      if needsTrailingBlank {
        items.append(
          ParagraphItem(
            id: document.allocateID(), content: LineContent(block: BlockStyle(quote: quote))))
      }
    }
    var operations: [Operation] = []
    if canReuse {
      operations.append(.setContent(id: headerID, content: header))
    } else {
      items.insert(ParagraphItem(id: headerID, content: header), at: 0)
    }
    operations.append(
      .insertParagraphs(afterID: canReuse ? headerID : paragraph.id, items: items))
    run(operations, origin: .command, caretAfter: ModelPosition(id: rowID, offset: 0))
  }

  func tableBackspace() -> Bool {
    let position = caret
    let paragraph = document.paragraphs[position.paragraph]
    let content = paragraph.content
    guard content.block.kind.isTable else { return false }
    if position.offset > 0, content.text[position.offset - 1] == TableCellLayout.separator {
      setCaret(TextPosition(paragraph: position.paragraph, offset: position.offset - 1))
      return true
    }
    if let breakRange = tableBreakRanges(in: content).first(where: {
      $0.lowerBound < position.offset && position.offset <= $0.upperBound
    }) {
      run(
        [
          .replaceText(
            id: paragraph.id, from: breakRange.lowerBound, to: breakRange.upperBound, insert: [],
            styles: nil)
        ],
        origin: .input, caretAfter: ModelPosition(id: paragraph.id, offset: breakRange.lowerBound))
      return true
    }
    guard position.offset == 0 else { return false }
    if content.block.kind == .tableRow, content.text.allSatisfy({ $0 == TableCellLayout.separator })
    {
      var replacement = LineContent(block: BlockStyle(quote: content.block.quote))
      replacement.hasLeadingBOM = content.hasLeadingBOM
      replacement.originalLineEnding = content.originalLineEnding
      run(
        [.setContent(id: paragraph.id, content: replacement)],
        origin: .input, caretAfter: ModelPosition(id: paragraph.id, offset: 0))
      return true
    }
    if position.paragraph > 0 {
      setCaret(
        skippingDelimiter(
          TextPosition(
            paragraph: position.paragraph - 1,
            offset: document.paragraphs[position.paragraph - 1].length), forward: false))
    }
    return true
  }

  func tableDeleteForwardBlocked() -> Bool {
    let position = caret
    let content = document.paragraphs[position.paragraph].content
    guard content.block.kind.isTable else { return false }
    if case .tableDelimiter = content.block.kind { return true }
    if position.offset < content.length, content.text[position.offset] == TableCellLayout.separator
    {
      return true
    }
    return position.offset == content.length
  }

  func tableDeleteForward() -> Bool {
    let position = caret
    let paragraph = document.paragraphs[position.paragraph]
    let content = paragraph.content
    guard
      let breakRange = tableBreakRanges(in: content).first(where: {
        $0.lowerBound <= position.offset && position.offset < $0.upperBound
      })
    else { return false }
    run(
      [
        .replaceText(
          id: paragraph.id, from: breakRange.lowerBound, to: breakRange.upperBound, insert: [],
          styles: nil)
      ],
      origin: .input, caretAfter: ModelPosition(id: paragraph.id, offset: breakRange.lowerBound))
    return true
  }

  func tableBreakRanges(in content: LineContent) -> [Range<Int>] {
    guard content.block.kind.isTableCells else { return [] }
    let codeRanges = content.spans.compactMap { $0.style == .code ? $0.range : nil }
    return ParagraphLayout.scanTableCellBreakRanges(
      in: content.text, excluding: codeRanges, inlineSources: content.inlineSources)
  }
}

extension EditorModel {
  public func selectionSnapshot(
    documentID: UUID,
    layout: NoteLayout,
    isFocused: Bool,
    isReadOnly: Bool,
    upstream: Bool = false
  ) -> EditorSelectionSnapshot {
    selectionSnapshot(
      documentID: documentID,
      layout: layout,
      isFocused: isFocused,
      isReadOnly: isReadOnly,
      upstream: upstream,
      viewRectTransform: nil
    )
  }

  public func selectionSnapshot(
    documentID: UUID,
    layout: NoteLayout,
    isFocused: Bool,
    isReadOnly: Bool,
    upstream: Bool = false,
    viewRectTransform: ((CGRect) -> CGRect)?
  ) -> EditorSelectionSnapshot {
    let range = marked == nil ? selection : nil
    let caretFrame = layout.caretRect(displayCaret, upstream: upstream && marked == nil)
    let resolvedSelectionRect: CGRect?
    if let range {
      let rects = layout.selectionRects(from: range.start, to: range.end, model: self)
      let union = rects.reduce(CGRect.null) { $0.union($1) }
      resolvedSelectionRect = union.isNull ? nil : union
    } else {
      resolvedSelectionRect = nil
    }
    let caretViewFrame = viewRectTransform?(caretFrame) ?? .zero
    let selectionViewFrame = resolvedSelectionRect.flatMap { viewRectTransform?($0) }
    return EditorSelectionSnapshot(
      documentID: documentID,
      revision: revision,
      caret: displayCaret,
      selectionStart: range?.start,
      selectionEnd: range?.end,
      linearSelection: linearSelection,
      activeStyles: activeStyles,
      partialStyles: partialStyles,
      selectedLinkURL: selectedLinkURL,
      caretRect: caretFrame,
      selectionRect: resolvedSelectionRect,
      caretViewRect: caretViewFrame,
      selectionViewRect: selectionViewFrame,
      isFocused: isFocused,
      isComposing: marked != nil,
      isReadOnly: isReadOnly,
      canUndo: !isReadOnly && history.canUndo,
      canRedo: !isReadOnly && history.canRedo
    )
  }

  public func viewportAnchor(
    documentID: UUID,
    layout: NoteLayout,
    visibleRect: CGRect
  ) -> EditorViewportAnchor {
    let clampedTop = max(0, visibleRect.minY)
    let topPosition = layout.position(at: CGPoint(x: layout.padding, y: clampedTop))
    let topCaretRect = layout.caretRect(topPosition)
    let lineOffset = max(0, clampedTop - topCaretRect.minY)
    let visible = layout.visibleRange(visibleRect)
    return EditorViewportAnchor(
      documentID: documentID,
      revision: revision,
      topParagraph: topPosition.paragraph,
      topOffset: topPosition.offset,
      topLineOffset: lineOffset,
      markdownLine: markdownLine(forParagraph: topPosition.paragraph),
      caret: displayCaret,
      caretMarkdownLine: markdownLine(forParagraph: displayCaret.paragraph),
      visibleParagraphRange: visible
    )
  }

  public func markdownLine(forParagraph index: Int) -> Int {
    let clamped = min(max(index, 0), max(0, document.count - 1))
    var line = 0
    for current in 0..<clamped {
      line += Self.physicalLineCount(of: document.paragraphs[current].content)
    }
    return line
  }

  public func paragraphIndex(forMarkdownLine targetLine: Int) -> Int? {
    guard targetLine >= 0, document.count > 0 else { return nil }
    var currentLine = 0
    for index in 0..<document.count {
      let span = Self.physicalLineCount(of: document.paragraphs[index].content)
      if targetLine < currentLine + span {
        return index
      }
      currentLine += span
    }
    return nil
  }

  public func toggleStyleCommand(_ style: InlineStyle, isReadOnly: Bool) -> EditorCommandOutcome {
    if isReadOnly { return .rejected(.readOnly) }
    if marked != nil { return .rejected(.composing) }
    toggle(style)
    return .applied
  }

  public func setLinkCommand(_ url: String?, isReadOnly: Bool) -> EditorCommandOutcome {
    if isReadOnly { return .rejected(.readOnly) }
    if marked != nil { return .rejected(.composing) }
    let trimmed = url?.trimmingCharacters(in: .whitespacesAndNewlines)
    if selection == nil {
      guard let linkRange = linkRange(at: caret) else {
        return .rejected(.emptySelection)
      }
      select(
        anchor: TextPosition(paragraph: caret.paragraph, offset: linkRange.lowerBound),
        head: TextPosition(paragraph: caret.paragraph, offset: linkRange.upperBound)
      )
    }
    let beforeRevision = revision
    setLink(trimmed?.isEmpty == true ? nil : trimmed)
    return revision != beforeRevision ? .applied : .rejected(.noChange)
  }

  public func undoCommand(isReadOnly: Bool) -> EditorCommandOutcome {
    if isReadOnly { return .rejected(.readOnly) }
    if marked != nil { return .rejected(.composing) }
    guard history.canUndo else { return .rejected(.noChange) }
    let beforeRevision = revision
    undo()
    return revision != beforeRevision ? .applied : .rejected(.noChange)
  }

  public func redoCommand(isReadOnly: Bool) -> EditorCommandOutcome {
    if isReadOnly { return .rejected(.readOnly) }
    if marked != nil { return .rejected(.composing) }
    guard history.canRedo else { return .rejected(.noChange) }
    let beforeRevision = revision
    redo()
    return revision != beforeRevision ? .applied : .rejected(.noChange)
  }

  public func resolveScrollTarget(
    _ target: EditorScrollTarget,
    documentID: UUID,
    layout: NoteLayout
  ) -> Result<(position: TextPosition, topOffset: CGFloat), EditorCommandRejection> {
    guard document.count > 0 else { return .failure(.invalidRange) }
    switch target {
    case .position(let position, let topOffset):
      guard position.paragraph >= 0, position.paragraph < document.count else {
        return .failure(.invalidRange)
      }
      let paragraph = document.paragraphs[position.paragraph]
      guard position.offset >= 0, position.offset <= paragraph.length else {
        return .failure(.invalidRange)
      }
      guard !layout.isCollapsed(paragraphID: paragraph.id) else {
        return .failure(.invalidRange)
      }
      return .success((clamped(position), topOffset))
    case .markdownLine(let line):
      guard let index = paragraphIndex(forMarkdownLine: line) else {
        return .failure(.invalidRange)
      }
      let paragraph = document.paragraphs[index]
      guard !layout.isCollapsed(paragraphID: paragraph.id) else {
        return .failure(.invalidRange)
      }
      return .success((TextPosition(paragraph: index, offset: 0), 0))
    case .anchor(let anchor):
      guard anchor.documentID == documentID else {
        return .failure(.inactiveDocument)
      }
      guard anchor.topParagraph >= 0, anchor.topParagraph < document.count else {
        return .failure(.invalidRange)
      }
      let paragraph = document.paragraphs[anchor.topParagraph]
      guard !layout.isCollapsed(paragraphID: paragraph.id) else {
        return .failure(.invalidRange)
      }
      let position = clamped(
        TextPosition(paragraph: anchor.topParagraph, offset: anchor.topOffset)
      )
      return .success((position, anchor.topLineOffset))
    }
  }

  private func linkRange(at position: TextPosition) -> Range<Int>? {
    guard position.paragraph >= 0, position.paragraph < document.count else { return nil }
    let content = document.paragraphs[position.paragraph].content
    for span in content.spans {
      guard case .link = span.style else { continue }
      if span.range.contains(position.offset)
        || (position.offset > 0 && span.range.contains(position.offset - 1))
      {
        return span.range
      }
    }
    return nil
  }

  private static func physicalLineCount(of content: LineContent) -> Int {
    guard let original = content.original else { return 1 }
    let bytes = Array(original.utf8)
    var count = 1
    var index = 0
    while index < bytes.count {
      if bytes[index] == 0x0D {
        count += 1
        if index + 1 < bytes.count, bytes[index + 1] == 0x0A {
          index += 2
          continue
        }
      } else if bytes[index] == 0x0A {
        count += 1
      }
      index += 1
    }
    return count
  }
}

extension EditorModel {
  public func linkActivation(at position: TextPosition) -> LinkActivation? {
    guard marked == nil,
      position.paragraph >= 0,
      position.paragraph < document.paragraphs.count
    else { return nil }
    let content = document.paragraphs[position.paragraph].content
    for span in content.spans where span.range.contains(position.offset) {
      guard case .link(let destination, _) = span.style,
        let url = URL(string: destination),
        span.range.lowerBound >= 0,
        span.range.upperBound <= content.text.count
      else { continue }
      let displayText = String(decoding: content.text[span.range], as: UTF16.self)
      return LinkActivation(
        url: url,
        rawURL: destination,
        displayText: displayText,
        paragraphIndex: position.paragraph,
        range: span.range
      )
    }
    return nil
  }

  public func caretParagraphContext() -> EditorCaretParagraphContext {
    let paragraphIndex = min(max(marked?.paragraph ?? caret.paragraph, 0), document.count - 1)
    let paragraph = document.paragraphs[paragraphIndex]
    let content = paragraph.content
    let block = content.block
    let caretOffset = min(max(marked?.offset ?? caret.offset, 0), content.length)
    let hasSelection = marked == nil && selection != nil
    let isInCodeContext = block.kind.isVerbatim || activeStyles.contains(.code)
    let isInMathContext = isPositionInMathContext(
      paragraphIndex: paragraphIndex, offset: caretOffset)
    let markedText = marked.map { String(decoding: $0.units, as: UTF16.self) }
    return EditorCaretParagraphContext(
      paragraphIndex: paragraphIndex,
      paragraphID: paragraph.id,
      text: content.string,
      caretOffset: caretOffset,
      hasSelection: hasSelection,
      blockKind: block.kind,
      quoteDepth: block.quote,
      isInCodeContext: isInCodeContext,
      isInMathContext: isInMathContext,
      isInTableCell: block.kind.isTableCells,
      isComposing: marked != nil,
      markedText: markedText,
      markedRange: marked?.range
    )
  }

  private func isPositionInMathContext(paragraphIndex: Int, offset: Int) -> Bool {
    if isParagraphInDisplayMathBlock(paragraphIndex) {
      return true
    }
    let content = document.paragraphs[paragraphIndex].content
    if content.isAutomaticFormattingDisabled { return false }
    let block = content.block
    let supportsInlineMath =
      !block.kind.isVerbatim && !block.kind.isTable && block.kind != .rule
      && !block.kind.isAttachment && !content.text.isEmpty
    guard supportsInlineMath else { return false }
    let codeRanges = content.spans.compactMap { $0.style == .code ? $0.range : nil }
    let rawTokens = ParagraphLayout.scanInlineMathTokens(in: content.text, excluding: codeRanges)
    let tokens =
      content.original.map { Self.filterEscapedInlineMathTokens(rawTokens, original: $0) }
      ?? rawTokens
    return tokens.contains { token in
      token.range.lowerBound < offset && offset < token.range.upperBound
    }
  }

  private func isParagraphInDisplayMathBlock(_ targetIndex: Int) -> Bool {
    let paragraphs = document.paragraphs
    var index = 0
    while index <= targetIndex, index < paragraphs.count {
      let content = paragraphs[index].content
      if content.isAutomaticFormattingDisabled,
        !(content.block.kind == .paragraph && Self.isMathFenceLine(content.text))
      {
        let literalQuote = content.block.quote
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
      if content.block.kind == .paragraph, Self.isMathFenceLine(content.text) {
        let quote = content.block.quote
        var closeIndex: Int?
        var cursor = index + 1
        while cursor < paragraphs.count {
          let candidate = paragraphs[cursor].content
          if candidate.block.quote < quote { break }
          if candidate.block.kind == .paragraph, candidate.block.quote == quote,
            Self.isMathFenceLine(candidate.text)
          {
            closeIndex = cursor
            break
          }
          cursor += 1
        }
        if let close = closeIndex {
          if index <= targetIndex && targetIndex <= close {
            return true
          }
          index = close + 1
          continue
        }
      }
      index += 1
    }
    return false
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

  private static func filterEscapedInlineMathTokens(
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
}
