import Foundation

public enum EditorInsertionCoordinator {
  public static func capture(
    from model: EditorModel,
    documentID: UUID,
    at explicitPosition: TextPosition? = nil
  ) -> EditorInsertionAnchor {
    let targetPosition: TextPosition
    let endParagraphID: Int?
    let endOffset: Int?
    if let explicitPosition {
      targetPosition = model.clamped(explicitPosition)
      endParagraphID = nil
      endOffset = nil
    } else if let selection = model.selection {
      targetPosition = selection.start
      endParagraphID = model.document.paragraphs[selection.end.paragraph].id
      endOffset = selection.end.offset
    } else {
      targetPosition = model.caret
      endParagraphID = nil
      endOffset = nil
    }
    let paragraph = model.document.paragraphs[targetPosition.paragraph]
    let blockKind = paragraph.content.block.kind
    let isCode = blockKind.isVerbatim || paragraph.content.isAutomaticFormattingDisabled
    return EditorInsertionAnchor(
      documentID: documentID,
      paragraphID: paragraph.id,
      offset: targetPosition.offset,
      selectionEndParagraphID: endParagraphID,
      selectionEndOffset: endOffset,
      revision: model.revision,
      isInCodeContext: isCode,
      isComposingAtCapture: model.marked != nil
    )
  }

  @discardableResult
  public static func apply(
    _ payload: EditorInsertionPayload,
    at anchor: EditorInsertionAnchor,
    in model: EditorModel,
    documentID: UUID,
    adapters: [any AttachmentSyntaxAdapterProtocol] = [],
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    if isReadOnly { return .rejected(.readOnly) }
    guard documentID == anchor.documentID else { return .rejected(.inactiveDocument) }
    if case .cancelled = payload { return .rejected(.noChange) }
    if model.marked != nil || anchor.isComposingAtCapture { return .rejected(.composing) }
    guard model.document.paragraph(withID: anchor.paragraphID) != nil else {
      return .rejected(.invalidRange)
    }
    guard anchor.revision == model.revision else { return .rejected(.staleRevision) }
    if let endID = anchor.selectionEndParagraphID,
      model.document.paragraph(withID: endID) == nil
    {
      return .rejected(.invalidRange)
    }
    if let rejection = validatePayload(payload, anchor: anchor, in: model, adapters: adapters) {
      return .rejected(rejection)
    }
    return performAtomic(in: model) { appliedTransactions in
      applyResolved(
        payload, at: anchor, in: model, adapters: adapters,
        appliedTransactions: &appliedTransactions
      )
    }
  }

  package static func preflightRejection(
    for payload: EditorInsertionPayload,
    at anchor: EditorInsertionAnchor,
    in model: EditorModel,
    adapters: [any AttachmentSyntaxAdapterProtocol]
  ) -> EditorCommandRejection? {
    validatePayload(payload, anchor: anchor, in: model, adapters: adapters)
  }

  private static func performAtomic(
    in model: EditorModel,
    body: (inout [AppliedTransaction]) -> EditorCommandOutcome
  ) -> EditorCommandOutcome {
    let savedHistory = model.history.snapshot()
    let savedRevision = model.revision
    let savedCaret = model.caret
    let savedAnchor = model.anchor
    let savedOnEdit = model.onEdit
    model.onEdit = nil
    var appliedTransactions: [AppliedTransaction] = []
    let outcome = body(&appliedTransactions)
    if outcome.isApplied {
      if appliedTransactions.count > 1 {
        for _ in 0..<(appliedTransactions.count - 1) {
          model.history.mergeLastTwo()
        }
      }
      model.onEdit = savedOnEdit
      model.onEdit?()
      return .applied
    }
    if !appliedTransactions.isEmpty {
      for transaction in appliedTransactions.reversed() {
        do {
          _ = try model.document.apply(
            TransactionSpecification(operations: transaction.inverse, origin: .undo)
          )
        } catch {
          break
        }
      }
      model.history.restore(savedHistory)
      model.restoreRevision(savedRevision)
      if let savedAnchor {
        model.select(anchor: savedAnchor, head: savedCaret)
      } else {
        model.setCaret(savedCaret)
      }
    }
    model.onEdit = savedOnEdit
    return outcome
  }

  private static func validatePayload(
    _ payload: EditorInsertionPayload,
    anchor: EditorInsertionAnchor,
    in model: EditorModel,
    adapters: [any AttachmentSyntaxAdapterProtocol]
  ) -> EditorCommandRejection? {
    switch payload {
    case .cancelled:
      return .noChange
    case .declined(let fallback):
      guard let fallback, !fallback.isEmpty else { return .noChange }
      return tableDelimiterRejection(for: anchor, in: model)
    case .text(let string):
      guard !string.isEmpty else { return .noChange }
      return tableDelimiterRejection(for: anchor, in: model)
    case .markdown(let markdown):
      guard !markdown.isEmpty else { return .noChange }
      return tableDelimiterRejection(for: anchor, in: model)
    case .link(_, let url):
      guard !url.isEmpty else { return .invalidRange }
      return tableDelimiterRejection(for: anchor, in: model)
    case .attachment(let source):
      guard let position = resolvedStartPosition(for: anchor, in: model) else {
        return .invalidRange
      }
      guard isAttachmentSupported(at: position, anchor: anchor, in: model),
        model.document.parseAttachmentLine(source, adapters: adapters) != nil
      else {
        return .unsupportedContext
      }
      return nil
    case .items(let items):
      let flattened = flatten(items)
      guard !flattened.isEmpty else { return .noChange }
      let startPosition = resolvedStartPosition(for: anchor, in: model)
      let startParagraph = startPosition.flatMap { model.document.paragraph(withID: $0.id) }
      let canTextEscapeBlock: Bool
      let canMarkdownEscapeBlock: Bool
      if let startParagraph {
        let content = startParagraph.content
        canTextEscapeBlock =
          content.block.kind.isAlert
          || StructureRules.needsFollowingParagraph(startParagraph, in: model.document)
        canMarkdownEscapeBlock =
          !(content.block.kind.isTable || content.block.kind == .code
          || content.isAutomaticFormattingDisabled)
      } else {
        canTextEscapeBlock = false
        canMarkdownEscapeBlock = false
      }
      var hasEscapedInitialBlock = false
      for item in flattened {
        switch item {
        case .attachment(let source):
          if !hasEscapedInitialBlock {
            guard let startPosition else {
              return .invalidRange
            }
            if !isAttachmentSupported(at: startPosition, anchor: anchor, in: model) {
              return .unsupportedContext
            }
          }
          if model.document.parseAttachmentLine(source, adapters: adapters) == nil {
            return .unsupportedContext
          }
        case .markdown:
          if let rejection = validatePayload(item, anchor: anchor, in: model, adapters: adapters) {
            return rejection
          }
          if canMarkdownEscapeBlock {
            hasEscapedInitialBlock = true
          }
        case .text, .declined, .link:
          if let rejection = validatePayload(item, anchor: anchor, in: model, adapters: adapters) {
            return rejection
          }
          if canTextEscapeBlock {
            hasEscapedInitialBlock = true
          }
        case .cancelled, .items:
          if let rejection = validatePayload(item, anchor: anchor, in: model, adapters: adapters) {
            return rejection
          }
        }
      }
      return nil
    }
  }

  private static func applyResolved(
    _ payload: EditorInsertionPayload,
    at anchor: EditorInsertionAnchor,
    in model: EditorModel,
    adapters: [any AttachmentSyntaxAdapterProtocol],
    appliedTransactions: inout [AppliedTransaction]
  ) -> EditorCommandOutcome {
    guard let targetPosition = resolvedStartPosition(for: anchor, in: model) else {
      return .rejected(.invalidRange)
    }
    switch payload {
    case .cancelled:
      return .rejected(.noChange)
    case .declined(let fallback):
      guard let fallback, !fallback.isEmpty else { return .rejected(.noChange) }
      return insertText(
        fallback, at: targetPosition, anchor: anchor, in: model,
        appliedTransactions: &appliedTransactions
      )
    case .text(let string):
      guard !string.isEmpty else { return .rejected(.noChange) }
      return insertText(
        string, at: targetPosition, anchor: anchor, in: model,
        appliedTransactions: &appliedTransactions
      )
    case .markdown(let markdown):
      guard !markdown.isEmpty else { return .rejected(.noChange) }
      return insertMarkdown(
        markdown, at: targetPosition, anchor: anchor, in: model,
        appliedTransactions: &appliedTransactions
      )
    case .link(let title, let url):
      guard !url.isEmpty else { return .rejected(.invalidRange) }
      let label = title.isEmpty ? url : title
      return insertLink(
        label: label, url: url, at: targetPosition, anchor: anchor, in: model,
        appliedTransactions: &appliedTransactions
      )
    case .attachment(let source):
      return insertAttachments(
        [source], at: targetPosition, anchor: anchor, in: model, adapters: adapters,
        appliedTransactions: &appliedTransactions
      )
    case .items(let items):
      return insertItems(
        items, at: targetPosition, anchor: anchor, in: model, adapters: adapters,
        appliedTransactions: &appliedTransactions
      )
    }
  }

  private static func clampedOffset(_ offset: Int, in paragraph: Paragraph) -> Int {
    let text = paragraph.content.text
    var clamped = min(max(0, offset), text.count)
    if clamped > 0, clamped < text.count, UTF16.isTrailSurrogate(text[clamped]) {
      clamped -= 1
    }
    return clamped
  }

  private static func resolvedStartPosition(
    for anchor: EditorInsertionAnchor,
    in model: EditorModel
  ) -> ModelPosition? {
    guard let startParagraph = model.document.paragraph(withID: anchor.paragraphID) else {
      return nil
    }
    let start = ModelPosition(
      id: startParagraph.id, offset: clampedOffset(anchor.offset, in: startParagraph)
    )
    guard let endID = anchor.selectionEndParagraphID, let endOffset = anchor.selectionEndOffset
    else {
      return start
    }
    guard let endParagraph = model.document.paragraph(withID: endID) else {
      return nil
    }
    let end = ModelPosition(id: endParagraph.id, offset: clampedOffset(endOffset, in: endParagraph))
    return Edits.ordered(model.document, start, end).0
  }

  private static func deleteSelectionOperations(
    for anchor: EditorInsertionAnchor,
    in model: EditorModel
  ) -> [Operation] {
    guard let endID = anchor.selectionEndParagraphID,
      let endOffset = anchor.selectionEndOffset,
      let startParagraph = model.document.paragraph(withID: anchor.paragraphID),
      let endParagraph = model.document.paragraph(withID: endID)
    else { return [] }
    let start = ModelPosition(
      id: startParagraph.id, offset: clampedOffset(anchor.offset, in: startParagraph)
    )
    let end = ModelPosition(
      id: endParagraph.id, offset: clampedOffset(endOffset, in: endParagraph)
    )
    guard start != end else { return [] }
    return Edits.deleteRange(model.document, ModelSelection(anchor: start, head: end))
  }

  private static func replaceSelectionIfNeeded(
    for anchor: EditorInsertionAnchor,
    target: ModelPosition,
    in model: EditorModel,
    appliedTransactions: inout [AppliedTransaction]
  ) -> Bool {
    let deleteOps = deleteSelectionOperations(for: anchor, in: model)
    guard !deleteOps.isEmpty else { return true }
    guard let deleted = model.run(deleteOps, origin: .paste, caretAfter: target) else {
      return false
    }
    appliedTransactions.append(deleted)
    return true
  }

  private static func insertText(
    _ string: String,
    at position: ModelPosition,
    anchor: EditorInsertionAnchor,
    in model: EditorModel,
    appliedTransactions: inout [AppliedTransaction]
  ) -> EditorCommandOutcome {
    guard !isTableDelimiter(position, in: model) else {
      return .rejected(.unsupportedContext)
    }
    guard
      replaceSelectionIfNeeded(
        for: anchor, target: position, in: model, appliedTransactions: &appliedTransactions
      )
    else { return .rejected(.invalidRange) }
    guard let paragraph = model.document.paragraph(withID: position.id) else {
      return .rejected(.invalidRange)
    }
    if let outcome = insertIntoFollowingParagraphIfNeeded(
      string,
      styles: nil,
      paragraph: paragraph,
      in: model,
      appliedTransactions: &appliedTransactions
    ) {
      return outcome
    }
    let sanitized =
      paragraph.content.block.kind.isTableCells
      ? EditorModel.sanitizeForTableCell(string) : string
    let result = Edits.insertPlain(model.document, at: position, sanitized, styles: nil)
    guard !result.operations.isEmpty else { return .rejected(.noChange) }
    guard let applied = model.run(result.operations, origin: .paste, caretAfter: result.caret)
    else { return .rejected(.invalidRange) }
    appliedTransactions.append(applied)
    return .applied
  }

  private static func insertMarkdown(
    _ markdown: String,
    at position: ModelPosition,
    anchor: EditorInsertionAnchor,
    in model: EditorModel,
    appliedTransactions: inout [AppliedTransaction]
  ) -> EditorCommandOutcome {
    guard !isTableDelimiter(position, in: model) else {
      return .rejected(.unsupportedContext)
    }
    guard
      replaceSelectionIfNeeded(
        for: anchor, target: position, in: model, appliedTransactions: &appliedTransactions
      )
    else { return .rejected(.invalidRange) }
    guard let paragraph = model.document.paragraph(withID: position.id) else {
      return .rejected(.invalidRange)
    }
    let fallbackText =
      paragraph.content.block.kind.isTableCells
      ? EditorModel.sanitizeForTableCell(markdown) : markdown
    let result =
      model.document.syntaxAdapter?.insertRichSource(model.document, at: position, markdown)
      ?? Edits.insertPlain(model.document, at: position, fallbackText, styles: nil)
    guard !result.operations.isEmpty else { return .rejected(.noChange) }
    guard let applied = model.run(result.operations, origin: .paste, caretAfter: result.caret)
    else { return .rejected(.invalidRange) }
    appliedTransactions.append(applied)
    return .applied
  }

  private static func insertLink(
    label: String,
    url: String,
    at position: ModelPosition,
    anchor: EditorInsertionAnchor,
    in model: EditorModel,
    appliedTransactions: inout [AppliedTransaction]
  ) -> EditorCommandOutcome {
    guard !isTableDelimiter(position, in: model) else {
      return .rejected(.unsupportedContext)
    }
    guard
      replaceSelectionIfNeeded(
        for: anchor, target: position, in: model, appliedTransactions: &appliedTransactions
      )
    else { return .rejected(.invalidRange) }
    guard let paragraph = model.document.paragraph(withID: position.id) else {
      return .rejected(.invalidRange)
    }
    let sanitized = sanitizeLinkLabel(label, inTable: paragraph.content.block.kind.isTableCells)
    let styles: Set<InlineStyle> = [.link(url)]
    if let outcome = insertIntoFollowingParagraphIfNeeded(
      sanitized,
      styles: styles,
      paragraph: paragraph,
      in: model,
      appliedTransactions: &appliedTransactions
    ) {
      return outcome
    }
    let units = Array(sanitized.utf16)
    let insertOp = Operation.replaceText(
      id: position.id, from: position.offset, to: position.offset, insert: units, styles: styles
    )
    let caretAfter = ModelPosition(id: position.id, offset: position.offset + units.count)
    guard let applied = model.run([insertOp], origin: .paste, caretAfter: caretAfter) else {
      return .rejected(.invalidRange)
    }
    appliedTransactions.append(applied)
    return .applied
  }

  private static func insertIntoFollowingParagraphIfNeeded(
    _ string: String,
    styles: Set<InlineStyle>?,
    paragraph: Paragraph,
    in model: EditorModel,
    appliedTransactions: inout [AppliedTransaction]
  ) -> EditorCommandOutcome? {
    let targetQuote: Int
    if paragraph.content.block.kind.isAlert {
      if let existingBody = model.existingEmptyAlertBody(after: paragraph) {
        let bodyPos = ModelPosition(id: existingBody.id, offset: 0)
        let result = Edits.insertPlain(model.document, at: bodyPos, string, styles: styles)
        guard !result.operations.isEmpty else { return .rejected(.noChange) }
        guard let applied = model.run(result.operations, origin: .paste, caretAfter: result.caret)
        else { return .rejected(.invalidRange) }
        appliedTransactions.append(applied)
        return .applied
      }
      targetQuote = 1
    } else if StructureRules.needsFollowingParagraph(paragraph, in: model.document) {
      targetQuote = paragraph.content.block.quote
    } else {
      return nil
    }
    let rawLines = string.split(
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
      let content = LineContent(text: units, spans: spans, block: BlockStyle(quote: targetQuote))
      items.append(ParagraphItem(id: model.document.allocateID(), content: content))
    }
    guard let last = items.last else { return .rejected(.noChange) }
    let caretAfter = ModelPosition(id: last.id, offset: last.content.length)
    guard
      let applied = model.run(
        [.insertParagraphs(afterID: paragraph.id, items: items)],
        origin: .paste,
        caretAfter: caretAfter)
    else { return .rejected(.invalidRange) }
    appliedTransactions.append(applied)
    return .applied
  }

  private static func isTableDelimiter(_ position: ModelPosition, in model: EditorModel) -> Bool {
    guard let paragraph = model.document.paragraph(withID: position.id) else {
      return false
    }
    if case .tableDelimiter = paragraph.content.block.kind {
      return true
    }
    return false
  }

  private static func isTableCells(_ position: ModelPosition, in model: EditorModel) -> Bool {
    guard let paragraph = model.document.paragraph(withID: position.id) else {
      return false
    }
    return paragraph.content.block.kind.isTableCells
  }

  private static func tableDelimiterRejection(
    for anchor: EditorInsertionAnchor,
    in model: EditorModel
  ) -> EditorCommandRejection? {
    guard let position = resolvedStartPosition(for: anchor, in: model) else {
      return .invalidRange
    }
    return isTableDelimiter(position, in: model) ? .unsupportedContext : nil
  }

  private static func sanitizeLinkLabel(_ label: String, inTable: Bool) -> String {
    var sanitized =
      label
      .replacingOccurrences(of: "\r\n", with: " ")
      .replacingOccurrences(of: "\r", with: " ")
      .replacingOccurrences(of: "\n", with: " ")
    if inTable {
      sanitized = sanitized.replacingOccurrences(of: "\t", with: " ")
    }
    return sanitized
  }

  private static func isAttachmentSupported(
    at position: ModelPosition,
    anchor: EditorInsertionAnchor,
    in model: EditorModel
  ) -> Bool {
    guard let paragraph = model.document.paragraph(withID: position.id) else {
      return false
    }
    let content = paragraph.content
    return
      !(anchor.isInCodeContext || content.block.kind.isVerbatim
      || content.isAutomaticFormattingDisabled || content.block.kind.isTable
      || content.block.kind.isAlert)
  }

  private static func insertAttachments(
    _ sources: [String],
    at position: ModelPosition,
    anchor: EditorInsertionAnchor,
    in model: EditorModel,
    adapters: [any AttachmentSyntaxAdapterProtocol],
    appliedTransactions: inout [AppliedTransaction]
  ) -> EditorCommandOutcome {
    guard !sources.isEmpty else { return .rejected(.noChange) }
    guard model.document.paragraph(withID: position.id) != nil else {
      return .rejected(.invalidRange)
    }
    guard isAttachmentSupported(at: position, anchor: anchor, in: model) else {
      return .rejected(.unsupportedContext)
    }
    var attachmentLines: [LineContent] = []
    attachmentLines.reserveCapacity(sources.count)
    for source in sources {
      guard let line = model.document.parseAttachmentLine(source, adapters: adapters) else {
        return .rejected(.unsupportedContext)
      }
      attachmentLines.append(line)
    }
    guard
      replaceSelectionIfNeeded(
        for: anchor, target: position, in: model, appliedTransactions: &appliedTransactions
      )
    else { return .rejected(.invalidRange) }
    guard let paragraph = model.document.paragraph(withID: position.id) else {
      return .rejected(.invalidRange)
    }
    let content = paragraph.content
    let quote = content.block.quote
    if quote > 0 {
      attachmentLines = attachmentLines.map { attachment in
        attachment.withBlock(BlockStyle(kind: attachment.block.kind, quote: quote))
      }
    }
    var operations: [Operation] = []
    let lastCaret: ModelPosition

    if content.isEmpty && content.block == BlockStyle(quote: quote) {
      var firstAttachment = attachmentLines[0]
      firstAttachment.hasLeadingBOM = content.hasLeadingBOM
      if attachmentLines.count == 1 {
        firstAttachment.originalLineEnding = content.originalLineEnding
      }
      operations.append(.setContent(id: paragraph.id, content: firstAttachment))
      if attachmentLines.count > 1 {
        var extra = attachmentLines.dropFirst().map {
          ParagraphItem(id: model.document.allocateID(), content: $0)
        }
        extra[extra.count - 1].content.originalLineEnding = content.originalLineEnding
        operations.append(.insertParagraphs(afterID: paragraph.id, items: extra))
        let last = extra[extra.count - 1]
        lastCaret = ModelPosition(id: last.id, offset: last.content.length)
      } else {
        lastCaret = ModelPosition(id: paragraph.id, offset: firstAttachment.length)
      }
    } else if position.offset == 0 {
      let index = model.document.indexOf(paragraph.id)
      let afterID = index > 0 ? model.document.paragraphs[index - 1].id : nil
      var items = attachmentLines.map {
        ParagraphItem(id: model.document.allocateID(), content: $0)
      }
      if index == 0, content.hasLeadingBOM {
        items[0].content.hasLeadingBOM = true
        var updatedExisting = content
        updatedExisting.hasLeadingBOM = false
        operations.append(.setContent(id: paragraph.id, content: updatedExisting))
      }
      operations.append(.insertParagraphs(afterID: afterID, items: items))
      let last = items[items.count - 1]
      lastCaret = ModelPosition(id: last.id, offset: last.content.length)
    } else if position.offset >= content.length {
      let items = attachmentLines.map {
        ParagraphItem(id: model.document.allocateID(), content: $0)
      }
      operations.append(.insertParagraphs(afterID: paragraph.id, items: items))
      let last = items[items.count - 1]
      lastCaret = ModelPosition(id: last.id, offset: last.content.length)
    } else {
      let split = content.split(at: position.offset, tailBlock: content.block.continuation)
      let tailID = model.document.allocateID()
      let items = attachmentLines.map {
        ParagraphItem(id: model.document.allocateID(), content: $0)
      }
      operations.append(
        .split(
          id: paragraph.id, at: position.offset, newID: tailID,
          parts: SplitParts(head: split.0, tail: split.1)
        )
      )
      operations.append(.insertParagraphs(afterID: paragraph.id, items: items))
      lastCaret = ModelPosition(id: tailID, offset: 0)
    }

    guard let applied = model.run(operations, origin: .paste, caretAfter: lastCaret) else {
      return .rejected(.invalidRange)
    }
    appliedTransactions.append(applied)
    return .applied
  }

  private static func insertItems(
    _ items: [EditorInsertionPayload],
    at position: ModelPosition,
    anchor: EditorInsertionAnchor,
    in model: EditorModel,
    adapters: [any AttachmentSyntaxAdapterProtocol],
    appliedTransactions: inout [AppliedTransaction]
  ) -> EditorCommandOutcome {
    let flattened = flatten(items)
    guard !flattened.isEmpty else { return .rejected(.noChange) }
    var attachmentSources: [String] = []
    var isAllAttachments = true
    for item in flattened {
      guard case .attachment(let source) = item else {
        isAllAttachments = false
        break
      }
      attachmentSources.append(source)
    }
    if isAllAttachments {
      return insertAttachments(
        attachmentSources, at: position, anchor: anchor, in: model, adapters: adapters,
        appliedTransactions: &appliedTransactions
      )
    }
    var currentAnchor = anchor
    for item in flattened {
      let outcome = applyResolved(
        item, at: currentAnchor, in: model, adapters: adapters,
        appliedTransactions: &appliedTransactions
      )
      guard outcome.isApplied else {
        return outcome
      }
      let caret = model.caret
      let paragraph = model.document.paragraphs[caret.paragraph]
      let blockKind = paragraph.content.block.kind
      let isCode = blockKind.isVerbatim || paragraph.content.isAutomaticFormattingDisabled
      currentAnchor = EditorInsertionAnchor(
        documentID: anchor.documentID,
        paragraphID: paragraph.id,
        offset: caret.offset,
        revision: model.revision,
        isInCodeContext: isCode,
        isComposingAtCapture: false
      )
    }
    return .applied
  }

  private static func flatten(_ items: [EditorInsertionPayload]) -> [EditorInsertionPayload] {
    var result: [EditorInsertionPayload] = []
    for item in items {
      switch item {
      case .items(let nested):
        result.append(contentsOf: flatten(nested))
      case .cancelled:
        continue
      default:
        result.append(item)
      }
    }
    return result
  }
}
