public enum Operation: Equatable, Sendable {
  case replaceText(id: Int, from: Int, to: Int, insert: [UInt16], styles: Set<InlineStyle>?)
  case split(id: Int, at: Int, newID: Int, parts: SplitParts?)
  case join(id: Int, nextID: Int, restoring: LineContent?)
  case insertParagraphs(afterID: Int?, items: [ParagraphItem])
  case removeParagraphs(ids: [Int])
  case setContent(id: Int, content: LineContent)
}
