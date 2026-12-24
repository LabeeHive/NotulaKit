import Foundation

// regula:disable-next-line extension-file -- Clipboard fragment methods are separated from EditorModel.swift for modularity.
extension EditorModel {
  public func selectedFragmentLines() -> [LineContent]? {
    selectedLines()
  }

  public func selectedFragmentData() -> Data? {
    guard let lines = selectedFragmentLines() else { return nil }
    return RichTextFragment(lines: lines).encodedData()
  }

  public func selectedHTMLString() -> String? {
    selectedContent(using: HTMLCodec())
  }

  public func cutFragmentData() -> Data? {
    guard let data = selectedFragmentData() else { return nil }
    deleteSelectionForCut()
    return data
  }

  @discardableResult
  public func insertFragmentData(_ data: Data) -> Bool {
    guard let fragment = RichTextFragment(data: data), !fragment.lines.isEmpty else { return false }
    return insertDecodedLines(fragment.toLineContents())
  }

  @discardableResult
  public func pasteHTML(_ html: String, isReadOnly: Bool = false) -> Bool {
    guard !isReadOnly else { return false }
    return insertDecodedLines(HTMLDecoder().decode(html))
  }

  @discardableResult
  package func insertDecodedLines(_ rawLines: [LineContent]) -> Bool {
    guard !rawLines.isEmpty else { return false }
    commitMarked()
    let targetIndex = selection?.start.paragraph ?? caret.paragraph
    if case .tableDelimiter = document.paragraphs[targetIndex].content.block.kind {
      return false
    }
    let savedOnEdit = onEdit
    onEdit = nil
    let revisionBefore = revision
    let hasReplacedSelection = deleteSelection()
    let hasCreatedAlertBody = moveOffAlertTitle()
    let lines =
      currentParagraph.content.block.kind.isTableCells
      ? Self.sanitizedLinesForTableCell(rawLines) : rawLines
    let result = Edits.insertLines(document, at: modelPosition(caret), lines)
    let pasted = run(result.operations, origin: .paste, caretAfter: result.caret)
    if hasCreatedAlertBody, pasted != nil { history.mergeLastTwo() }
    if hasReplacedSelection, pasted != nil || hasCreatedAlertBody { history.mergeLastTwo() }
    onEdit = savedOnEdit
    if revision != revisionBefore { onEdit?() }
    return pasted != nil || hasReplacedSelection
  }

  private static func sanitizedLinesForTableCell(_ lines: [LineContent]) -> [LineContent] {
    let sanitized = lines.map { line -> LineContent in
      let text = line.text.map { unit -> UInt16 in
        (unit == TableCellLayout.separator || unit == 0x0A || unit == 0x0D) ? 0x20 : unit
      }
      return LineContent(
        text: text,
        spans: line.spans,
        block: .paragraph,
        linkReferences: line.linkReferences,
        inlineDelimiters: line.inlineDelimiters,
        inlineSources: line.inlineSources,
        inlineLinkFormats: line.inlineLinkFormats)
    }
    guard sanitized.count > 1 else { return sanitized }
    var combined = sanitized[0]
    for line in sanitized.dropFirst() {
      combined.append(LineContent(" "))
      combined.append(line)
    }
    return [combined]
  }
}
