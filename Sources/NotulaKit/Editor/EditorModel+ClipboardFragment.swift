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
    let hasReplacedSelection = deleteSelection()
    moveOffAlertTitle()
    let lines =
      currentParagraph.content.block.kind.isTableCells
      ? Self.sanitizedLinesForTableCell(rawLines) : rawLines
    let result = Edits.insertLines(document, at: modelPosition(caret), lines)
    let pasted = run(result.operations, origin: .paste, caretAfter: result.caret)
    if hasReplacedSelection, pasted != nil { history.mergeLastTwo() }
    return pasted != nil || hasReplacedSelection
  }

  private static func sanitizedLinesForTableCell(_ lines: [LineContent]) -> [LineContent] {
    let sanitized = lines.map { line -> LineContent in
      guard line.text.contains(TableCellLayout.separator) else { return line }
      let text = line.text.map { $0 == TableCellLayout.separator ? UInt16(0x20) : $0 }
      return LineContent(
        text: text, spans: line.spans, block: line.block, linkReferences: line.linkReferences)
    }
    guard sanitized.count > 1 else { return sanitized }
    var combined = LineContent(
      text: sanitized[0].text, spans: sanitized[0].spans, block: .paragraph,
      linkReferences: sanitized[0].linkReferences)
    for line in sanitized.dropFirst() {
      combined.append(LineContent(" "))
      combined.append(
        LineContent(
          text: line.text, spans: line.spans, block: .paragraph,
          linkReferences: line.linkReferences))
    }
    return [combined]
  }
}
