import Foundation
import NotulaKit

extension EditorModel {
  public convenience init(markdown: String, history: History) {
    self.init(document: NoteDocument(markdown: markdown), history: history)
  }

  @discardableResult
  public func applyExternal(markdown: String) -> Bool {
    applyExternal(source: markdown, codec: GFMMarkdownCodec())
  }

  @discardableResult
  public func applyExternalCancelingMarked(markdown: String) -> Bool {
    applyExternalCancelingMarked(source: markdown, codec: GFMMarkdownCodec())
  }

  public func insertMarkdown(_ markdown: String) {
    insertMarkdown(markdown, fragment: nil)
  }

  package func insertMarkdown(_ markdown: String, fragment: ClipboardFragment?) {
    guard !markdown.isEmpty else { return }
    commitMarked()
    let hasReplacedSelection = deleteSelection()
    let result = Edits.insertMarkdown(
      document, at: modelPosition(caret), markdown, fragment: fragment)
    let pasted = run(result.operations, origin: .paste, caretAfter: result.caret)
    if hasReplacedSelection, pasted != nil { history.mergeLastTwo() }
  }

  public func selectedMarkdown() -> String? {
    selectedContent(using: GFMMarkdownCodec())
  }

  package func selectedClipboardFragment() -> ClipboardFragment? {
    guard let lines = selectedLines() else { return nil }
    return ClipboardFragment(lines: lines, markdown: GFMMarkdownCodec().encodeFragment(lines))
  }

  public func cut() -> String? {
    cut(using: GFMMarkdownCodec())
  }
}
