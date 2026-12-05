import NotulaKit

public struct GFMMarkdownCodec: DocumentCodecProtocol {
  public static let formatIdentifier = "gfm-markdown"

  public let attachmentAdapters: [any AttachmentSyntaxAdapterProtocol]

  public init(attachmentAdapters: [any AttachmentSyntaxAdapterProtocol] = []) {
    self.attachmentAdapters = attachmentAdapters
  }

  public func decode(_ input: String) -> DecodedDocument<DefaultDocumentMetadata> {
    let imported = MarkdownCodec.importMarkdown(input, attachmentAdapters: attachmentAdapters)
    return DecodedDocument(
      lines: imported.lines, metadata: DefaultDocumentMetadata(lineEnding: imported.lineEnding))
  }

  public func encode(_ lines: [LineContent], metadata: DefaultDocumentMetadata) -> String {
    MarkdownCodec.exportMarkdown(
      lines, lineEnding: metadata.lineEnding, attachmentAdapters: attachmentAdapters)
  }

  public func encodeFragment(_ lines: [LineContent]) -> String {
    MarkdownCodec.exportMarkdown(lines, attachmentAdapters: attachmentAdapters)
  }
}

extension GFMMarkdownCodec: DocumentSyntaxAdapterProtocol {
  package func definitionLineState(for line: LineContent) -> LinkDefinitionLineState {
    MarkdownDocumentSyntaxAdapter().definitionLineState(for: line)
  }

  package func resolveSpans(
    in paragraphs: [Paragraph],
    for targets: [Paragraph]
  ) -> [(id: Int, spans: [InlineSpan])] {
    MarkdownDocumentSyntaxAdapter().resolveSpans(in: paragraphs, for: targets)
  }

  package func normalizeTableRow(_ content: LineContent, columnCount: Int) -> LineContent {
    MarkdownDocumentSyntaxAdapter().normalizeTableRow(content, columnCount: columnCount)
  }

  package func demoteTableLine(_ content: LineContent) -> LineContent {
    MarkdownDocumentSyntaxAdapter().demoteTableLine(content)
  }

  package func stripUnresolvedLinkReferences(in lines: [LineContent]) -> [LineContent] {
    MarkdownDocumentSyntaxAdapter().stripUnresolvedLinkReferences(in: lines)
  }

  package func parseAttachmentLine(
    _ source: String,
    adapters: [any AttachmentSyntaxAdapterProtocol]
  ) -> LineContent? {
    MarkdownDocumentSyntaxAdapter().parseAttachmentLine(source, adapters: adapters)
  }

  package func applyBlockOrInlineInputRule(to content: LineContent, caret: Int) -> InputRuleResult?
  {
    MarkdownDocumentSyntaxAdapter().applyBlockOrInlineInputRule(to: content, caret: caret)
  }

  package func applyPendingInputRule(to content: LineContent, at caret: Int) -> InputRuleResult? {
    MarkdownDocumentSyntaxAdapter().applyPendingInputRule(to: content, at: caret)
  }

  package func applyFenceInputRule(to content: LineContent) -> (marker: String, info: String)? {
    MarkdownDocumentSyntaxAdapter().applyFenceInputRule(to: content)
  }

  package func makeTableHeaderRow(
    fromPipeText text: [UInt16],
    quote: Int
  ) -> (content: LineContent, columnCount: Int)? {
    MarkdownDocumentSyntaxAdapter().makeTableHeaderRow(fromPipeText: text, quote: quote)
  }

  package func insertRichSource(
    _ document: NoteDocument,
    at position: ModelPosition,
    _ source: String
  ) -> (operations: [NotulaKit.Operation], caret: ModelPosition) {
    MarkdownDocumentSyntaxAdapter().insertRichSource(document, at: position, source)
  }

  package func parseCalloutHeader(
    _ units: [UInt16]
  ) -> (alertKind: AlertKind?, fold: CalloutFoldState, hasTitle: Bool)? {
    MarkdownDocumentSyntaxAdapter().parseCalloutHeader(units)
  }

  package func parseFootnoteDefinitionHeader(_ line: String) -> (identifier: String, body: String)?
  {
    MarkdownDocumentSyntaxAdapter().parseFootnoteDefinitionHeader(line)
  }

  package func scanFootnoteReferences(
    in text: String
  ) -> [(range: Range<Int>, reference: FootnoteReference)] {
    MarkdownDocumentSyntaxAdapter().scanFootnoteReferences(in: text)
  }
}
