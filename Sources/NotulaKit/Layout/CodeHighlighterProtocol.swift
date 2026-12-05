public protocol CodeHighlighterProtocol: AnyObject {
  func highlight(text: String, language: String, theme: NoteTheme) -> [CodeHighlightSpan]
  func highlightBlock(
    lines: [String], language: String?, theme: NoteTheme
  ) -> [[CodeHighlightSpan]]
}

extension CodeHighlighterProtocol {
  public func highlightBlock(
    lines: [String], language: String?, theme: NoteTheme
  ) -> [[CodeHighlightSpan]] {
    let resolvedLanguage = language ?? ""
    return lines.map { line in
      line.isEmpty ? [] : highlight(text: line, language: resolvedLanguage, theme: theme)
    }
  }
}
