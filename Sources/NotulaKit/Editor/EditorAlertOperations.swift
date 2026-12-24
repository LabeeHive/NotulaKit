import Foundation

public enum EditorAlertOperations {
  // MARK: - Public methods

  package static func calloutHeaderIndex(
    containing index: Int,
    in document: NoteDocument
  ) -> Int? {
    let paragraphs = document.paragraphs
    guard index >= 0, index < paragraphs.count else { return nil }
    var cursor = index
    var maxQuote = paragraphs[index].content.block.quote
    guard maxQuote > 0 else { return nil }
    while cursor >= 0 {
      let block = paragraphs[cursor].content.block
      if block.quote == 0 { return nil }
      if block.quote <= maxQuote {
        maxQuote = block.quote
        if block.kind.isAlert { return cursor }
        let isQuoteStart = cursor == 0 || paragraphs[cursor - 1].content.block.quote < block.quote
        if isQuoteStart,
          document.syntaxAdapter?.parseCalloutHeader(paragraphs[cursor].content.text) != nil
        {
          return cursor
        }
      }
      cursor -= 1
    }
    return nil
  }

  public static func currentAlert(in model: EditorModel) -> EditorAlertInfo? {
    let paragraphs = model.document.paragraphs
    guard !paragraphs.isEmpty else { return nil }

    let targetRange = selectedParagraphRange(in: model)
    guard let startAlert = model.alertContext(of: targetRange.lowerBound),
      let endAlert = model.alertContext(of: targetRange.upperBound),
      startAlert == endAlert
    else {
      return nil
    }

    return alertInfo(startingAt: startAlert, in: model.document)
  }

  @discardableResult
  public static func setAlertKind(
    _ kind: AlertKind,
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    if isReadOnly { return .rejected(.readOnly) }
    if model.marked != nil { return .rejected(.composing) }

    let paragraphs = model.document.paragraphs
    guard !paragraphs.isEmpty else { return .rejected(.invalidRange) }

    let targetRange = selectedParagraphRange(in: model)
    let startAlert = model.alertContext(of: targetRange.lowerBound)
    let endAlert = model.alertContext(of: targetRange.upperBound)

    if startAlert != endAlert {
      return .rejected(.unsupportedContext)
    }

    if let alertIndex = startAlert {
      guard let info = alertInfo(startingAt: alertIndex, in: model.document) else {
        return .rejected(.unsupportedContext)
      }
      if !info.isStandardGitHubAlert {
        return .rejected(.unsupportedContext)
      }
      if info.kind == kind {
        return .rejected(.noChange)
      }

      let alertParagraph = paragraphs[alertIndex]
      var updatedHeader = LineContent(block: BlockStyle(kind: .alert(kind), quote: 1))
      updatedHeader.hasLeadingBOM = alertParagraph.content.hasLeadingBOM
      updatedHeader.originalLineEnding = alertParagraph.content.originalLineEnding

      return model.run(
        [.setContent(id: alertParagraph.id, content: updatedHeader)],
        origin: .command,
        caretAfter: nil
      ) != nil ? .applied : .rejected(.noChange)
    }

    if hasUnsupportedSelection(targetRange, in: model) {
      return .rejected(.unsupportedContext)
    }

    var operations: [Operation] = []
    let firstIndex = targetRange.lowerBound
    let firstParagraph = paragraphs[firstIndex]
    let hadLeadingBOM = firstIndex == 0 && firstParagraph.content.hasLeadingBOM
    let isConvertingWholeQuoteFromStart =
      model.selection == nil
      && firstParagraph.content.block.quote > 0
      && (firstIndex == 0 || paragraphs[firstIndex - 1].content.block.quote == 0)
    let boundarySeparators = EditorBlockBoundary.quoteBoundarySeparatorOperations(
      around: targetRange,
      in: paragraphs,
      document: model.document,
      includeExistingQuoteBoundaries: true,
      separateFollowingQuote: !isConvertingWholeQuoteFromStart)

    for index in targetRange {
      let paragraph = paragraphs[index]
      let block = paragraph.content.block
      let needsQuote = block.quote == 0
      let needsClearBOM = index == firstIndex && hadLeadingBOM
      if needsQuote || needsClearBOM {
        var updated =
          needsQuote
          ? paragraph.content.withBlock(
            BlockStyle(
              kind: block.kind,
              depth: block.depth,
              quote: 1,
              hardBreak: block.hardBreak,
              isListContinuation: block.isListContinuation))
          : paragraph.content
        if needsClearBOM {
          updated.hasLeadingBOM = false
        }
        operations.append(.setContent(id: paragraph.id, content: updated))
      }
    }

    var headerContent = LineContent(block: BlockStyle(kind: .alert(kind), quote: 1))
    headerContent.hasLeadingBOM = hadLeadingBOM
    let afterID = firstIndex > 0 ? paragraphs[firstIndex - 1].id : nil
    operations.append(
      .insertParagraphs(
        afterID: afterID,
        items: [ParagraphItem(id: model.document.allocateID(), content: headerContent)]))
    if let beforeSeparator = boundarySeparators.before {
      operations.append(beforeSeparator)
    }
    if let afterSeparator = boundarySeparators.after {
      operations.append(afterSeparator)
    }

    return model.run(operations, origin: .command, caretAfter: nil) != nil
      ? .applied : .rejected(.noChange)
  }

  @discardableResult
  public static func revertToQuote(
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    if isReadOnly { return .rejected(.readOnly) }
    if model.marked != nil { return .rejected(.composing) }

    guard let info = currentAlert(in: model) else {
      return .rejected(.noChange)
    }
    if !info.isStandardGitHubAlert {
      return .rejected(.unsupportedContext)
    }

    let paragraphs = model.document.paragraphs
    let headerParagraph = paragraphs[info.startParagraph]

    if info.startParagraph == info.endParagraph {
      var replacement = LineContent(block: BlockStyle(kind: .paragraph, quote: 1))
      replacement.hasLeadingBOM = headerParagraph.content.hasLeadingBOM
      replacement.originalLineEnding = headerParagraph.content.originalLineEnding
      return model.run(
        [.setContent(id: headerParagraph.id, content: replacement)],
        origin: .command,
        caretAfter: ModelPosition(id: headerParagraph.id, offset: 0)
      ) != nil ? .applied : .rejected(.noChange)
    }

    var operations: [Operation] = [.removeParagraphs(ids: [headerParagraph.id])]
    let firstBody = paragraphs[info.startParagraph + 1]
    if let bomOperation = EditorBlockBoundary.leadingBOMTransferOperation(
      removing: info.startParagraph...info.startParagraph, in: paragraphs)
    {
      operations.append(bomOperation)
    }

    let caretAfter: ModelPosition?
    if model.selection == nil, model.caret.paragraph == info.startParagraph {
      caretAfter = ModelPosition(id: firstBody.id, offset: 0)
    } else {
      caretAfter = nil
    }

    return model.run(operations, origin: .command, caretAfter: caretAfter) != nil
      ? .applied : .rejected(.noChange)
  }

  // MARK: - Private methods

  private static func selectedParagraphRange(in model: EditorModel) -> ClosedRange<Int> {
    let paragraphs = model.document.paragraphs
    guard let selection = model.selection else {
      return model.caret.paragraph...model.caret.paragraph
    }
    let startParagraph = selection.start.paragraph
    let endParagraph =
      selection.end.paragraph > startParagraph
        && selection.end.offset == 0
        && paragraphs[selection.end.paragraph].length > 0
      ? selection.end.paragraph - 1
      : selection.end.paragraph
    return startParagraph...endParagraph
  }

  private static func alertInfo(
    startingAt alertIndex: Int,
    in document: NoteDocument
  ) -> EditorAlertInfo? {
    let paragraphs = document.paragraphs
    let headerContent = paragraphs[alertIndex].content
    guard case .alert(let kind) = headerContent.block.kind else { return nil }

    var endParagraph = alertIndex
    while endParagraph + 1 < paragraphs.count {
      let nextBlock = paragraphs[endParagraph + 1].content.block
      if nextBlock.quote == 0 || nextBlock.kind.isAlert { break }
      endParagraph += 1
    }

    let hasCustomTitle: Bool
    let foldState: CalloutFoldState?
    if let original = headerContent.original,
      let header = document.syntaxAdapter?.parseCalloutHeader(
        Array(stripLeadingQuoteMarkers(original).utf16))
    {
      hasCustomTitle = header.hasTitle
      foldState = header.fold == .none ? nil : header.fold
    } else {
      hasCustomTitle = !headerContent.isEmpty
      foldState = nil
    }

    let isStandardGitHubAlert = !hasCustomTitle && foldState == nil
    return EditorAlertInfo(
      kind: kind,
      startParagraph: alertIndex,
      endParagraph: endParagraph,
      hasCustomTitle: hasCustomTitle,
      foldState: foldState,
      isStandardGitHubAlert: isStandardGitHubAlert
    )
  }

  private static func hasUnsupportedSelection(
    _ targetRange: ClosedRange<Int>,
    in model: EditorModel
  ) -> Bool {
    let document = model.document
    let paragraphs = document.paragraphs
    if touchesUnknownCallout(in: targetRange, in: document) {
      return true
    }
    for index in targetRange {
      let content = paragraphs[index].content
      if content.isAutomaticFormattingDisabled {
        return true
      }
      if model.alertContext(of: index) != nil {
        return true
      }
      if let table = EditorBlockBoundary.tableRange(containing: index, in: paragraphs),
        table.lowerBound < targetRange.lowerBound || table.upperBound > targetRange.upperBound
      {
        return true
      }
      if let fence = EditorBlockBoundary.fenceRange(containing: index, in: paragraphs),
        fence.lowerBound < targetRange.lowerBound || fence.upperBound > targetRange.upperBound
      {
        return true
      }
    }
    return false
  }

  private static func touchesUnknownCallout(
    in range: ClosedRange<Int>,
    in document: NoteDocument
  ) -> Bool {
    let paragraphs = document.paragraphs
    for index in range {
      guard paragraphs[index].content.block.quote > 0 else { continue }
      var quoteStart = index
      while quoteStart > 0, paragraphs[quoteStart - 1].content.block.quote > 0 {
        quoteStart -= 1
      }
      let firstContent = paragraphs[quoteStart].content
      if firstContent.block.kind == .paragraph,
        let header = document.syntaxAdapter?.parseCalloutHeader(firstContent.text),
        header.alertKind == nil
      {
        return true
      }
    }
    return false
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
}
