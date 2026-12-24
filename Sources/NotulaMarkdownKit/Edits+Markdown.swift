import Foundation
import NotulaKit

extension Edits {
  public static func insertMarkdown(_ document: NoteDocument, at: ModelPosition, _ markdown: String)
    -> (operations: [NotulaKit.Operation], caret: ModelPosition)
  {
    insertMarkdown(document, at: at, markdown, fragment: nil)
  }

  package static func insertMarkdown(
    _ document: NoteDocument, at: ModelPosition, _ markdown: String,
    fragment clipboard: ClipboardFragment?
  ) -> (operations: [NotulaKit.Operation], caret: ModelPosition) {
    guard !markdown.isEmpty, let paragraph = document.paragraph(withID: at.id) else {
      return ([], at)
    }
    let current = paragraph.content
    if current.isAutomaticFormattingDisabled || current.block.kind == .code {
      return insertPlain(document, at: at, markdown, styles: nil)
    }
    let fallbackReferences =
      markdown.utf8.contains(0x5B)
      ? LinkReferenceTable.collect(paragraphs: document.paragraphs) : .empty
    var fragment = MarkdownCodec.importMarkdown(
      markdown, fallbackReferences: fallbackReferences
    ).lines
    if let clipboard {
      fragment = clipboard.restoringSpans(in: fragment, markdown: markdown)
    }
    if current.block.kind.isTableCells {
      return insertTableCellLines(document, at: at, fragment, rawFallback: markdown)
    }
    return insertLines(document, at: at, fragment)
  }
}
