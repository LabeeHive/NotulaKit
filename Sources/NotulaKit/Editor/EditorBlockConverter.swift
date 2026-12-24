import Foundation

public enum EditorBlockConverter {
  // MARK: - Public methods

  public static func availableTargets(
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> [EditorBlockTarget] {
    guard !isReadOnly, model.marked == nil else { return [] }
    guard isConvertibleContext(in: model) else { return [] }

    var targets: [EditorBlockTarget] = []
    if model.currentParagraph.content.block != .paragraph {
      targets.append(.paragraph)
    }
    targets.append(contentsOf: [
      .heading(level: 1),
      .heading(level: 2),
      .heading(level: 3),
      .heading(level: 4),
      .heading(level: 5),
      .heading(level: 6),
      .bullet,
      .ordered,
      .task,
      .quote,
      .codeBlock(language: ""),
      .table(columns: 2),
      .displayMath,
      .rule,
    ])

    if !isInsideObsidianCallout(in: model) {
      targets.append(contentsOf: AlertKind.allCases.map { .alert($0) })
    }

    return targets
  }

  @discardableResult
  public static func convert(
    _ target: EditorBlockTarget,
    in model: EditorModel,
    consuming range: Range<Int>? = nil,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    if isReadOnly { return .rejected(.readOnly) }
    if model.marked != nil { return .rejected(.composing) }
    if target == .paragraph {
      return convertToParagraph(in: model, consuming: range)
    }
    guard isConvertibleContext(in: model) else { return .rejected(.unsupportedContext) }

    let paragraphIndex = model.caret.paragraph
    let paragraph = model.document.paragraphs[paragraphIndex]
    let content = paragraph.content
    if content.isAutomaticFormattingDisabled {
      return .rejected(.unsupportedContext)
    }

    if let range {
      guard range.lowerBound >= 0, range.upperBound <= content.length else {
        return .rejected(.invalidRange)
      }
    }

    var remaining = content
    if let range, !range.isEmpty {
      remaining.replace(range, with: [], styles: nil)
    }
    let baseOffset =
      range.map { min($0.lowerBound, remaining.length) }
      ?? min(model.caret.offset, remaining.length)

    let block = content.block
    switch target {
    case .paragraph:
      return convertToParagraph(in: model, consuming: range)

    case .heading(let level):
      guard (1...6).contains(level) else { return .rejected(.invalidRange) }
      let nextBlock = BlockStyle(kind: .heading(level: level), depth: 0, quote: block.quote)
      return applySingleParagraph(
        id: paragraph.id, content: remaining.withBlock(nextBlock), original: content,
        caretOffset: baseOffset, in: model)

    case .bullet:
      let nextBlock = BlockStyle(
        kind: .bullet(marker: 0x2D, task: nil), depth: block.depth, quote: block.quote)
      return applySingleParagraph(
        id: paragraph.id, content: remaining.withBlock(nextBlock), original: content,
        caretOffset: baseOffset, in: model)

    case .ordered:
      let nextBlock = BlockStyle(
        kind: .ordered(number: 1, delimiter: 0x2E, task: nil), depth: block.depth,
        quote: block.quote)
      return applySingleParagraph(
        id: paragraph.id, content: remaining.withBlock(nextBlock), original: content,
        caretOffset: baseOffset, in: model)

    case .task:
      let nextBlock = BlockStyle(
        kind: .bullet(marker: 0x2D, task: .open), depth: block.depth, quote: block.quote)
      return applySingleParagraph(
        id: paragraph.id, content: remaining.withBlock(nextBlock), original: content,
        caretOffset: baseOffset, in: model)

    case .quote:
      return convertToQuote(
        paragraphIndex: paragraphIndex, paragraph: paragraph, remaining: remaining,
        baseOffset: baseOffset, in: model)

    case .codeBlock(let language):
      let trimmed = language.trimmingCharacters(in: .whitespaces)
      if trimmed.contains("`") || trimmed.contains("\n") || trimmed.contains("\r") {
        return .rejected(.invalidRange)
      }
      return convertToCodeBlock(
        language: trimmed, paragraph: paragraph, remaining: remaining, baseOffset: baseOffset,
        in: model)

    case .table(let columns):
      guard columns >= 1 else { return .rejected(.invalidRange) }
      return convertToTable(
        columns: columns, paragraphIndex: paragraphIndex, paragraph: paragraph,
        remaining: remaining, baseOffset: baseOffset, in: model)

    case .alert(let kind):
      return convertToAlert(
        kind: kind, paragraphIndex: paragraphIndex, paragraph: paragraph, remaining: remaining,
        baseOffset: baseOffset, hasConsumed: range.map { !$0.isEmpty } ?? false, in: model)

    case .displayMath:
      return convertToDisplayMath(
        paragraph: paragraph, remaining: remaining, baseOffset: baseOffset, in: model)

    case .rule:
      return convertToRule(
        paragraph: paragraph, remaining: remaining, baseOffset: baseOffset, in: model)
    }
  }

  // MARK: - Private methods

  private static func isConvertibleContext(in model: EditorModel) -> Bool {
    guard model.document.count > 0 else { return false }
    if let selection = model.selection, selection.start.paragraph != selection.end.paragraph {
      return false
    }
    let content = model.currentParagraph.content
    guard !content.isAutomaticFormattingDisabled else { return false }
    let kind = content.block.kind
    switch kind {
    case .code, .fence, .tableHeader, .tableDelimiter, .tableRow, .attachment, .alert:
      return false
    case .paragraph, .heading, .bullet, .ordered, .rule:
      return true
    }
  }

  private static func isInsideObsidianCallout(in model: EditorModel) -> Bool {
    let index = model.caret.paragraph
    guard let alertIndex = model.alertContext(of: index) else { return false }
    return isObsidianCalloutHeader(
      model.document.paragraphs[alertIndex].content,
      syntaxAdapter: model.document.syntaxAdapter
    )
  }

  private static func isObsidianCalloutHeader(
    _ content: LineContent,
    syntaxAdapter: (any DocumentSyntaxAdapterProtocol)?
  ) -> Bool {
    guard case .alert = content.block.kind else { return false }
    if !content.isEmpty { return true }
    guard let original = content.original else { return false }
    let stripped = stripLeadingQuoteMarkers(original)
    guard let header = syntaxAdapter?.parseCalloutHeader(Array(stripped.utf16)) else {
      return false
    }
    return header.fold != .none || header.hasTitle
  }

  private static func stripLeadingQuoteMarkers(_ line: String) -> String {
    var cursor = line.startIndex
    while cursor < line.endIndex {
      let char = line[cursor]
      guard char == " " || char == "\t" || char == ">" else { break }
      cursor = line.index(after: cursor)
    }
    return String(line[cursor...])
  }

  private static func applySingleParagraph(
    id: Int,
    content updated: LineContent,
    original: LineContent,
    caretOffset: Int,
    in model: EditorModel
  ) -> EditorCommandOutcome {
    if updated == original && updated.hasSameOriginal(as: original) {
      return .rejected(.noChange)
    }
    return model.run(
      [.setContent(id: id, content: updated)],
      origin: .command,
      caretAfter: ModelPosition(id: id, offset: caretOffset)
    ) != nil ? .applied : .rejected(.noChange)
  }

  private static func convertToParagraph(
    in model: EditorModel,
    consuming range: Range<Int>?
  ) -> EditorCommandOutcome {
    guard model.document.count > 0 else { return .rejected(.unsupportedContext) }
    if let selection = model.selection, selection.start.paragraph != selection.end.paragraph {
      return .rejected(.unsupportedContext)
    }

    let paragraphIndex = model.caret.paragraph
    let paragraph = model.document.paragraphs[paragraphIndex]
    let content = paragraph.content
    if content.isAutomaticFormattingDisabled {
      return .rejected(.unsupportedContext)
    }

    if let range {
      guard range.lowerBound >= 0, range.upperBound <= content.length else {
        return .rejected(.invalidRange)
      }
    }

    var remaining = content
    if let range, !range.isEmpty {
      remaining.replace(range, with: [], styles: nil)
    }
    let hasConsumed = range.map { !$0.isEmpty } ?? false
    let baseOffset =
      range.map { min($0.lowerBound, remaining.length) }
      ?? min(model.caret.offset, remaining.length)

    let block = content.block
    if case .alert = block.kind {
      return convertAlertToParagraph(
        alertIndex: paragraphIndex, paragraphIndex: paragraphIndex, remaining: remaining,
        baseOffset: baseOffset, hasConsumed: hasConsumed, in: model)
    }
    if let alertIndex = model.alertContext(of: paragraphIndex) {
      return convertAlertToParagraph(
        alertIndex: alertIndex, paragraphIndex: paragraphIndex, remaining: remaining,
        baseOffset: baseOffset, hasConsumed: hasConsumed, in: model)
    }

    switch block.kind {
    case .tableHeader, .tableDelimiter, .tableRow, .attachment:
      return .rejected(.unsupportedContext)

    case .code, .fence:
      return convertCodeBlockToParagraph(
        paragraphIndex: paragraphIndex, remaining: remaining, baseOffset: baseOffset,
        hasConsumed: hasConsumed, in: model)

    case .paragraph:
      if block == .paragraph && !hasConsumed {
        return .rejected(.noChange)
      }
      return applySingleParagraphToPlain(
        paragraphIndex: paragraphIndex, id: paragraph.id, content: remaining.withBlock(.paragraph),
        original: content, caretOffset: baseOffset, in: model)

    case .heading, .bullet, .ordered, .rule:
      return applySingleParagraphToPlain(
        paragraphIndex: paragraphIndex, id: paragraph.id, content: remaining.withBlock(.paragraph),
        original: content, caretOffset: baseOffset, in: model)

    case .alert:
      return .rejected(.unsupportedContext)
    }
  }

  private static func convertAlertToParagraph(
    alertIndex: Int,
    paragraphIndex: Int,
    remaining: LineContent,
    baseOffset: Int,
    hasConsumed: Bool,
    in model: EditorModel
  ) -> EditorCommandOutcome {
    let paragraphs = model.document.paragraphs
    let headerParagraph = paragraphs[alertIndex]
    if isObsidianCalloutHeader(
      headerParagraph.content, syntaxAdapter: model.document.syntaxAdapter)
    {
      return .rejected(.unsupportedContext)
    }

    var endParagraph = alertIndex
    while endParagraph + 1 < paragraphs.count {
      let nextBlock = paragraphs[endParagraph + 1].content.block
      if nextBlock.quote == 0 || nextBlock.kind.isAlert { break }
      endParagraph += 1
    }

    if endParagraph == alertIndex {
      var replacement = LineContent(block: .paragraph)
      replacement.hasLeadingBOM = headerParagraph.content.hasLeadingBOM
      replacement.originalLineEnding = headerParagraph.content.originalLineEnding
      return model.run(
        [.setContent(id: headerParagraph.id, content: replacement)],
        origin: .command,
        caretAfter: ModelPosition(id: headerParagraph.id, offset: 0)
      ) != nil ? .applied : .rejected(.noChange)
    }

    var operations: [Operation] = [.removeParagraphs(ids: [headerParagraph.id])]
    var updatedFirstBody: LineContent?
    var updatedLastBody: LineContent?
    for index in (alertIndex + 1)...endParagraph {
      let bodyParagraph = paragraphs[index]
      let base = index == paragraphIndex && hasConsumed ? remaining : bodyParagraph.content
      let nextBlock = BlockStyle(
        kind: base.block.kind,
        depth: base.block.depth,
        quote: max(0, base.block.quote - 1),
        hardBreak: base.block.hardBreak,
        isListContinuation: base.block.isListContinuation)
      var updated = base.withBlock(nextBlock)
      if index == alertIndex + 1, alertIndex == 0, headerParagraph.content.hasLeadingBOM {
        updated.hasLeadingBOM = true
      }
      if index == alertIndex + 1 {
        updatedFirstBody = updated
      }
      if index == endParagraph {
        updatedLastBody = updated
      }
      operations.append(.setContent(id: bodyParagraph.id, content: updated))
    }

    if alertIndex > 0, let updatedFirstBody,
      EditorBlockBoundary.needsBlockSeparator(
        between: paragraphs[alertIndex - 1].content, and: updatedFirstBody)
    {
      operations.append(
        .insertParagraphs(
          afterID: paragraphs[alertIndex - 1].id,
          items: [ParagraphItem(id: model.document.allocateID(), content: LineContent())]))
    }

    if endParagraph + 1 < paragraphs.count, let updatedLastBody,
      EditorBlockBoundary.needsBlockSeparator(
        between: updatedLastBody, and: paragraphs[endParagraph + 1].content)
    {
      operations.append(
        .insertParagraphs(
          afterID: paragraphs[endParagraph].id,
          items: [ParagraphItem(id: model.document.allocateID(), content: LineContent())]))
    }

    let caretAfter: ModelPosition
    if paragraphIndex == alertIndex {
      caretAfter = ModelPosition(id: paragraphs[alertIndex + 1].id, offset: 0)
    } else {
      caretAfter = ModelPosition(id: paragraphs[paragraphIndex].id, offset: baseOffset)
    }
    return model.run(operations, origin: .command, caretAfter: caretAfter) != nil
      ? .applied : .rejected(.noChange)
  }

  private static func convertCodeBlockToParagraph(
    paragraphIndex: Int,
    remaining: LineContent,
    baseOffset: Int,
    hasConsumed: Bool,
    in model: EditorModel
  ) -> EditorCommandOutcome {
    let paragraphs = model.document.paragraphs
    guard let range = EditorBlockBoundary.fenceRange(containing: paragraphIndex, in: paragraphs)
    else {
      let current = paragraphs[paragraphIndex]
      var replacement = LineContent(text: remaining.text, block: .paragraph)
      replacement.hasLeadingBOM = current.content.hasLeadingBOM
      replacement.originalLineEnding = current.content.originalLineEnding
      return applySingleParagraphToPlain(
        paragraphIndex: paragraphIndex, id: current.id, content: replacement,
        original: current.content, caretOffset: baseOffset, in: model)
    }

    let opening = paragraphs[range.lowerBound]
    let hasClosingFence =
      range.upperBound > range.lowerBound
      && isFence(paragraphs[range.upperBound].content.block.kind)
    let bodyLower = range.lowerBound + 1
    let bodyUpper = hasClosingFence ? range.upperBound - 1 : range.upperBound

    if bodyLower > bodyUpper {
      var replacement = LineContent(block: .paragraph)
      replacement.hasLeadingBOM = opening.content.hasLeadingBOM
      if hasClosingFence {
        replacement.originalLineEnding = paragraphs[range.upperBound].content.originalLineEnding
      } else {
        replacement.originalLineEnding = opening.content.originalLineEnding
      }
      var operations: [Operation] = [.setContent(id: opening.id, content: replacement)]
      if hasClosingFence {
        operations.append(.removeParagraphs(ids: [paragraphs[range.upperBound].id]))
      }
      return model.run(
        operations,
        origin: .command,
        caretAfter: ModelPosition(id: opening.id, offset: 0)
      ) != nil ? .applied : .rejected(.noChange)
    }

    var operations: [Operation] = []
    var firstBodyContent: LineContent?
    for index in bodyLower...bodyUpper {
      let bodyParagraph = paragraphs[index]
      let text =
        index == paragraphIndex && hasConsumed ? remaining.text : bodyParagraph.content.text
      var updated = LineContent(text: text, block: .paragraph)
      if index == bodyLower, range.lowerBound == 0, opening.content.hasLeadingBOM {
        updated.hasLeadingBOM = true
      }
      if index == bodyUpper, hasClosingFence {
        updated.originalLineEnding = paragraphs[range.upperBound].content.originalLineEnding
      } else {
        updated.originalLineEnding = bodyParagraph.content.originalLineEnding
      }
      if index == bodyLower {
        firstBodyContent = updated
      }
      operations.append(.setContent(id: bodyParagraph.id, content: updated))
    }
    if hasClosingFence {
      operations.append(.removeParagraphs(ids: [paragraphs[range.upperBound].id]))
    }
    operations.append(.removeParagraphs(ids: [opening.id]))
    if range.lowerBound > 0, let firstBodyContent,
      EditorBlockBoundary.needsBlockSeparator(
        between: paragraphs[range.lowerBound - 1].content, and: firstBodyContent)
    {
      operations.append(
        .insertParagraphs(
          afterID: paragraphs[range.lowerBound - 1].id,
          items: [ParagraphItem(id: model.document.allocateID(), content: LineContent())]))
    }

    let caretAfter: ModelPosition
    if paragraphIndex == range.lowerBound {
      caretAfter = ModelPosition(id: paragraphs[bodyLower].id, offset: 0)
    } else if hasClosingFence && paragraphIndex == range.upperBound {
      caretAfter = ModelPosition(
        id: paragraphs[bodyUpper].id, offset: paragraphs[bodyUpper].content.length)
    } else {
      caretAfter = ModelPosition(id: paragraphs[paragraphIndex].id, offset: baseOffset)
    }
    return model.run(operations, origin: .command, caretAfter: caretAfter) != nil
      ? .applied : .rejected(.noChange)
  }

  private static func applySingleParagraphToPlain(
    paragraphIndex: Int,
    id: Int,
    content updated: LineContent,
    original: LineContent,
    caretOffset: Int,
    in model: EditorModel
  ) -> EditorCommandOutcome {
    if updated == original && updated.hasSameOriginal(as: original) {
      return .rejected(.noChange)
    }
    let paragraphs = model.document.paragraphs
    var operations: [Operation] = [.setContent(id: id, content: updated)]
    if paragraphIndex > 0,
      EditorBlockBoundary.needsBlockSeparator(
        between: paragraphs[paragraphIndex - 1].content, and: updated)
    {
      operations.append(
        .insertParagraphs(
          afterID: paragraphs[paragraphIndex - 1].id,
          items: [ParagraphItem(id: model.document.allocateID(), content: LineContent())]))
    }
    return model.run(
      operations,
      origin: .command,
      caretAfter: ModelPosition(id: id, offset: caretOffset)
    ) != nil ? .applied : .rejected(.noChange)
  }

  private static func isFence(_ kind: BlockKind) -> Bool {
    if case .fence = kind { return true }
    return false
  }

  private static func convertToCodeBlock(
    language: String,
    paragraph: Paragraph,
    remaining: LineContent,
    baseOffset: Int,
    in model: EditorModel
  ) -> EditorCommandOutcome {
    let quote = paragraph.content.block.quote
    var opening = LineContent(
      text: Array(language.utf16),
      block: BlockStyle(kind: .fence(marker: "```"), quote: quote))
    opening.hasLeadingBOM = paragraph.content.hasLeadingBOM

    let codeLine = LineContent(
      text: remaining.text,
      block: BlockStyle(kind: .code, quote: quote))

    var closing = LineContent(block: BlockStyle(kind: .fence(marker: "```"), quote: quote))
    closing.originalLineEnding = paragraph.content.originalLineEnding

    let codeID = model.document.allocateID()
    let closeID = model.document.allocateID()
    let operations: [Operation] = [
      .setContent(id: paragraph.id, content: opening),
      .insertParagraphs(
        afterID: paragraph.id,
        items: [
          ParagraphItem(id: codeID, content: codeLine),
          ParagraphItem(id: closeID, content: closing),
        ]),
    ]
    return model.run(
      operations, origin: .command, caretAfter: ModelPosition(id: codeID, offset: baseOffset))
      != nil ? .applied : .rejected(.noChange)
  }

  private static func convertToTable(
    columns: Int,
    paragraphIndex: Int,
    paragraph: Paragraph,
    remaining: LineContent,
    baseOffset: Int,
    in model: EditorModel
  ) -> EditorCommandOutcome {
    let quote = paragraph.content.block.quote
    var headerText = remaining.text.map { $0 == TableCellLayout.separator ? UInt16(0x20) : $0 }
    if columns > 1 {
      headerText.append(
        contentsOf: [UInt16](repeating: TableCellLayout.separator, count: columns - 1))
    }
    var header = LineContent(
      text: headerText,
      spans: remaining.spans,
      block: BlockStyle(kind: .tableHeader, quote: quote))
    header.hasLeadingBOM = paragraph.content.hasLeadingBOM

    let delimiter = LineContent(
      block: BlockStyle(
        kind: .tableDelimiter(alignments: [TableAlignment](repeating: .none, count: columns)),
        quote: quote))

    var row = LineContent(
      text: [UInt16](repeating: TableCellLayout.separator, count: max(0, columns - 1)),
      block: BlockStyle(kind: .tableRow, quote: quote))
    row.originalLineEnding = paragraph.content.originalLineEnding

    let paragraphs = model.document.paragraphs
    let delimiterID = model.document.allocateID()
    let rowID = model.document.allocateID()
    var insertedItems: [ParagraphItem] = [
      ParagraphItem(id: delimiterID, content: delimiter),
      ParagraphItem(id: rowID, content: row),
    ]
    if paragraphIndex + 1 < paragraphs.count {
      let nextContent = paragraphs[paragraphIndex + 1].content
      if nextContent.block.quote == quote,
        nextContent.block.kind.isTable || nextContent.block.kind.isAttachment
          || (nextContent.block.kind == .paragraph
            && !EditorBlockBoundary.isWhitespaceOnlyBlankLine(nextContent, quote: quote))
      {
        insertedItems.append(
          ParagraphItem(
            id: model.document.allocateID(),
            content: LineContent(block: BlockStyle(kind: .paragraph, quote: quote))))
      }
    }

    var operations: [Operation] = [
      .setContent(id: paragraph.id, content: header),
      .insertParagraphs(afterID: paragraph.id, items: insertedItems),
    ]
    if paragraphIndex > 0 {
      let prevContent = paragraphs[paragraphIndex - 1].content
      if prevContent.block.kind.isTable, prevContent.block.quote == quote {
        operations.append(
          .insertParagraphs(
            afterID: paragraphs[paragraphIndex - 1].id,
            items: [
              ParagraphItem(
                id: model.document.allocateID(),
                content: LineContent(block: BlockStyle(kind: .paragraph, quote: quote)))
            ]))
      }
    }
    return model.run(
      operations, origin: .command, caretAfter: ModelPosition(id: paragraph.id, offset: baseOffset))
      != nil ? .applied : .rejected(.noChange)
  }

  private static func convertToQuote(
    paragraphIndex: Int,
    paragraph: Paragraph,
    remaining: LineContent,
    baseOffset: Int,
    in model: EditorModel
  ) -> EditorCommandOutcome {
    let block = paragraph.content.block
    let nextKind = block.kind.isList ? block.kind : .paragraph
    let nextDepth = block.kind.isList ? block.depth : 0
    let nextBlock = BlockStyle(kind: nextKind, depth: nextDepth, quote: block.quote + 1)
    let updated = remaining.withBlock(nextBlock)

    let paragraphs = model.document.paragraphs
    let boundarySeparators = EditorBlockBoundary.quoteBoundarySeparatorOperations(
      around: paragraphIndex...paragraphIndex,
      in: paragraphs,
      document: model.document)
    var operations: [Operation] = [.setContent(id: paragraph.id, content: updated)]
    if let afterSeparator = boundarySeparators.after {
      operations.append(afterSeparator)
    }
    if let beforeSeparator = boundarySeparators.before {
      operations.append(beforeSeparator)
    }
    return model.run(
      operations, origin: .command, caretAfter: ModelPosition(id: paragraph.id, offset: baseOffset))
      != nil ? .applied : .rejected(.noChange)
  }

  private static func convertToAlert(
    kind: AlertKind,
    paragraphIndex: Int,
    paragraph: Paragraph,
    remaining: LineContent,
    baseOffset: Int,
    hasConsumed: Bool,
    in model: EditorModel
  ) -> EditorCommandOutcome {
    if let alertIndex = model.alertContext(of: paragraphIndex) {
      let alertParagraph = model.document.paragraphs[alertIndex]
      if isObsidianCalloutHeader(
        alertParagraph.content, syntaxAdapter: model.document.syntaxAdapter)
      {
        return .rejected(.unsupportedContext)
      }
      if case .alert(let existing) = alertParagraph.content.block.kind, existing == kind,
        !hasConsumed
      {
        return .rejected(.noChange)
      }
      var operations: [Operation] = []
      var updatedHeader = LineContent(block: BlockStyle(kind: .alert(kind), quote: 1))
      updatedHeader.hasLeadingBOM = alertParagraph.content.hasLeadingBOM
      updatedHeader.originalLineEnding = alertParagraph.content.originalLineEnding
      operations.append(.setContent(id: alertParagraph.id, content: updatedHeader))
      if hasConsumed {
        operations.append(.setContent(id: paragraph.id, content: remaining))
      }
      return model.run(
        operations, origin: .command,
        caretAfter: ModelPosition(id: paragraph.id, offset: baseOffset)) != nil
        ? .applied : .rejected(.noChange)
    }

    let paragraphs = model.document.paragraphs
    let boundarySeparators = EditorBlockBoundary.quoteBoundarySeparatorOperations(
      around: paragraphIndex...paragraphIndex,
      in: paragraphs,
      document: model.document,
      includeExistingQuoteBoundaries: true)

    var alertHeader = LineContent(block: BlockStyle(kind: .alert(kind), quote: 1))
    alertHeader.hasLeadingBOM = paragraph.content.hasLeadingBOM

    var bodyContent = LineContent(
      text: remaining.text,
      spans: remaining.spans,
      block: BlockStyle(kind: .paragraph, quote: 1))
    bodyContent.originalLineEnding = paragraph.content.originalLineEnding

    let bodyID = model.document.allocateID()
    var operations: [Operation] = [.setContent(id: paragraph.id, content: alertHeader)]
    if let afterSeparator = boundarySeparators.after {
      operations.append(afterSeparator)
    }
    operations.append(
      .insertParagraphs(
        afterID: paragraph.id,
        items: [ParagraphItem(id: bodyID, content: bodyContent)]))
    if let beforeSeparator = boundarySeparators.before {
      operations.append(beforeSeparator)
    }
    return model.run(
      operations, origin: .command, caretAfter: ModelPosition(id: bodyID, offset: baseOffset))
      != nil ? .applied : .rejected(.noChange)
  }

  private static func convertToDisplayMath(
    paragraph: Paragraph,
    remaining: LineContent,
    baseOffset: Int,
    in model: EditorModel
  ) -> EditorCommandOutcome {
    if containsDoubleDollar(remaining.text) {
      return .rejected(.unsupportedContext)
    }
    let quote = paragraph.content.block.quote
    let delimiterUnits = Array("$$".utf16)

    var opening = LineContent(
      text: delimiterUnits, block: BlockStyle(kind: .paragraph, quote: quote))
    opening.hasLeadingBOM = paragraph.content.hasLeadingBOM
    opening.literalContext = .continuing

    var body = LineContent(
      text: remaining.text, block: BlockStyle(kind: .paragraph, quote: quote))
    body.literalContext = .continuing

    var closing = LineContent(
      text: delimiterUnits, block: BlockStyle(kind: .paragraph, quote: quote))
    closing.originalLineEnding = paragraph.content.originalLineEnding
    closing.literalContext = .final

    let bodyID = model.document.allocateID()
    let closeID = model.document.allocateID()
    let operations: [Operation] = [
      .setContent(id: paragraph.id, content: opening),
      .insertParagraphs(
        afterID: paragraph.id,
        items: [
          ParagraphItem(id: bodyID, content: body),
          ParagraphItem(id: closeID, content: closing),
        ]),
    ]
    return model.run(
      operations, origin: .command, caretAfter: ModelPosition(id: bodyID, offset: baseOffset))
      != nil ? .applied : .rejected(.noChange)
  }

  private static func convertToRule(
    paragraph: Paragraph,
    remaining: LineContent,
    baseOffset: Int,
    in model: EditorModel
  ) -> EditorCommandOutcome {
    let quote = paragraph.content.block.quote
    var ruleContent = LineContent(block: BlockStyle(kind: .rule, quote: quote))
    ruleContent.hasLeadingBOM = paragraph.content.hasLeadingBOM

    var followingContent = LineContent(
      text: remaining.text,
      spans: remaining.spans,
      block: BlockStyle(kind: .paragraph, quote: quote))
    followingContent.originalLineEnding = paragraph.content.originalLineEnding

    let nextID = model.document.allocateID()
    let operations: [Operation] = [
      .setContent(id: paragraph.id, content: ruleContent),
      .insertParagraphs(
        afterID: paragraph.id, items: [ParagraphItem(id: nextID, content: followingContent)]),
    ]
    return model.run(
      operations, origin: .command, caretAfter: ModelPosition(id: nextID, offset: baseOffset))
      != nil ? .applied : .rejected(.noChange)
  }

  private static func containsDoubleDollar(_ units: [UInt16]) -> Bool {
    guard units.count >= 2 else { return false }
    for index in 0..<(units.count - 1) {
      if units[index] == 0x24 && units[index + 1] == 0x24 {
        return true
      }
    }
    return false
  }
}
