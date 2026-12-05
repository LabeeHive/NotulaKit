import Foundation

package protocol DocumentSyntaxAdapterProtocol: Sendable {
  func definitionLineState(for line: LineContent) -> LinkDefinitionLineState
  func resolveSpans(
    in paragraphs: [Paragraph],
    for targets: [Paragraph]
  ) -> [(id: Int, spans: [InlineSpan])]
  func normalizeTableRow(_ content: LineContent, columnCount: Int) -> LineContent
  func demoteTableLine(_ content: LineContent) -> LineContent
  func stripUnresolvedLinkReferences(in lines: [LineContent]) -> [LineContent]
  func parseAttachmentLine(
    _ source: String,
    adapters: [any AttachmentSyntaxAdapterProtocol]
  ) -> LineContent?
  func applyBlockOrInlineInputRule(to content: LineContent, caret: Int) -> InputRuleResult?
  func applyPendingInputRule(to content: LineContent, at caret: Int) -> InputRuleResult?
  func applyFenceInputRule(to content: LineContent) -> (marker: String, info: String)?
  func makeTableHeaderRow(
    fromPipeText text: [UInt16],
    quote: Int
  ) -> (content: LineContent, columnCount: Int)?
  func insertRichSource(
    _ document: NoteDocument,
    at position: ModelPosition,
    _ source: String
  ) -> (operations: [Operation], caret: ModelPosition)
  func parseCalloutHeader(
    _ units: [UInt16]
  ) -> (alertKind: AlertKind?, fold: CalloutFoldState, hasTitle: Bool)?
  func parseFootnoteDefinitionHeader(_ line: String) -> (identifier: String, body: String)?
  func scanFootnoteReferences(
    in text: String
  ) -> [(range: Range<Int>, reference: FootnoteReference)]
}
