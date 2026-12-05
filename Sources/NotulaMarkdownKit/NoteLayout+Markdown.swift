import Foundation
import NotulaKit

extension NoteLayout {
  public static func containsMath(in markdown: String) -> Bool {
    guard markdown.utf8.contains(0x24),
      !ParagraphLayout.scanInlineMathTokens(in: Array(markdown.utf16), excluding: []).isEmpty
    else { return false }
    return containsMath(in: NoteDocument(markdown: markdown).contents)
  }
}
