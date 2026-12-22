import Foundation
import NotulaKit

struct MarkdownDocumentSyntaxAdapter: DocumentSyntaxAdapterProtocol {
  package func definitionLineState(for line: LineContent) -> LinkDefinitionLineState {
    switch LinkReferenceTable.definitionLineState(for: line) {
    case .resets:
      return .resets
    case .list(let quote):
      return .list(quote: quote)
    case .paragraph(let quote):
      return .paragraph(quote: quote)
    case .definitionCandidate:
      return .definitionCandidate
    }
  }

  package func resolveSpans(
    in paragraphs: [Paragraph],
    for targets: [Paragraph]
  ) -> [(id: Int, spans: [InlineSpan])] {
    let references = LinkReferenceTable.collect(paragraphs: paragraphs)
    guard !references.isEmpty else { return [] }
    var results: [(id: Int, spans: [InlineSpan])] = []
    for paragraph in targets {
      let updated = MarkdownCodec.resolvedSpans(for: paragraph.content, references: references)
      if updated != paragraph.content.spans {
        results.append((id: paragraph.id, spans: updated))
      }
    }
    return results
  }

  package func normalizeTableRow(_ content: LineContent, columnCount: Int) -> LineContent {
    TableSyntax.normalizedRow(content, columnCount: columnCount)
  }

  package func demoteTableLine(_ content: LineContent) -> LineContent {
    let printed: [UInt16]
    switch content.block.kind {
    case .tableDelimiter(let alignments):
      printed = TableSyntax.printDelimiter(alignments)
    default:
      printed = TableSyntax.printRow(content)
    }
    var demoted = LineContent(text: printed, block: BlockStyle(quote: content.block.quote))
    demoted.hasLeadingBOM = content.hasLeadingBOM
    demoted.originalLineEnding = content.originalLineEnding
    return demoted
  }

  package func stripUnresolvedLinkReferences(in lines: [LineContent]) -> [LineContent] {
    guard lines.contains(where: { !$0.linkReferences.isEmpty }) else { return lines }
    let references = LinkReferenceTable.collect(contents: lines)
    return lines.map { $0.strippingUnresolvedLinkReferences(in: references) }
  }

  package func parseAttachmentLine(
    _ source: String,
    adapters: [any AttachmentSyntaxAdapterProtocol]
  ) -> LineContent? {
    guard !adapters.isEmpty, !source.isEmpty, !source.contains(where: { $0.isNewline }) else {
      return nil
    }
    let lines = MarkdownCodec.importMarkdown(source, attachmentAdapters: adapters).lines
    guard lines.count == 1, let line = lines.first, case .attachment = line.block.kind else {
      return nil
    }
    return line
  }

  package func applyBlockOrInlineInputRule(to content: LineContent, caret: Int) -> InputRuleResult?
  {
    InputRules.blockPrefix(content, caret: caret) ?? InputRules.inline(content, typedAt: caret)
  }

  package func applyPendingInputRule(to content: LineContent, at caret: Int) -> InputRuleResult? {
    InputRules.pending(content, at: caret)
  }

  package func applyFenceInputRule(to content: LineContent) -> (marker: String, info: String)? {
    InputRules.fence(content)
  }

  package func makeTableHeaderRow(
    fromPipeText text: [UInt16],
    quote: Int
  ) -> (content: LineContent, columnCount: Int)? {
    guard let cells = TableSyntax.cells(text) else { return nil }
    let content = LineContent(
      tableCells: cells, block: BlockStyle(kind: .tableHeader, quote: quote), original: nil)
    return (content: content, columnCount: cells.count)
  }

  package func insertRichSource(
    _ document: NoteDocument,
    at position: ModelPosition,
    _ source: String
  ) -> (operations: [NotulaKit.Operation], caret: ModelPosition) {
    Edits.insertMarkdown(document, at: position, source)
  }

  package func parseCalloutHeader(
    _ units: [UInt16]
  ) -> (alertKind: AlertKind?, fold: CalloutFoldState, hasTitle: Bool)? {
    guard let header = ObsidianCalloutHeader.parse(units) else { return nil }
    return (alertKind: header.alertKind, fold: header.fold, hasTitle: header.title != nil)
  }

  package func parseFootnoteDefinitionHeader(_ line: String) -> (identifier: String, body: String)?
  {
    FootnoteSyntax.parseDefinitionHeader(line)
  }

  package func scanFootnoteReferences(
    in text: String
  ) -> [(range: Range<Int>, reference: FootnoteReference)] {
    FootnoteSyntax.scanReferences(in: text)
  }
}
