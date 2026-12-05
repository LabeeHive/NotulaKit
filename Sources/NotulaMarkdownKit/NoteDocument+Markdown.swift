import Foundation
import NotulaKit

extension NoteDocument {
  public convenience init(markdown: String) {
    let imported = MarkdownCodec.importMarkdown(markdown)
    self.init(
      contents: imported.lines,
      lineEnding: imported.lineEnding,
      syntaxAdapter: MarkdownDocumentSyntaxAdapter())
  }

  public func exportMarkdown() -> String {
    MarkdownCodec.exportMarkdown(contents, lineEnding: lineEnding)
  }
}
