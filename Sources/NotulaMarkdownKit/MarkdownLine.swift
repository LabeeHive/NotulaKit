import Foundation
import NotulaKit

public enum MarkdownLine {
  public static func printBody(_ content: LineContent) -> [UInt16]? {
    printBody(content, references: .empty) { _ in true }
  }

  public static func printBody(_ content: LineContent, accept: ([UInt16]) -> Bool) -> [UInt16]? {
    printBody(content, references: .empty, accept: accept)
  }

  static func printBody(_ content: LineContent, references: LinkReferenceTable) -> [UInt16]? {
    printBody(content, references: references) { _ in true }
  }

  static func printBody(
    _ content: LineContent, references: LinkReferenceTable, accept: ([UInt16]) -> Bool
  ) -> [UInt16]? {
    if content.block.kind.isTableCells {
      for range in TableSyntax.cellRanges(content.text) {
        let cell = TableSyntax.cellContent(from: content, range: range)
        if TableSyntax.printCell(cell, references: references) == nil { return nil }
      }
      return content.text
    }
    if content.spans.isEmpty && content.inlineSources.isEmpty
      && !content.text.contains(where: CharacterClass.isASCIIPunctuation)
    {
      let candidate = escapeTrailingSpacesIfNeeded(content.text, block: content.block)
      if accept(candidate) { return candidate }
    }
    let hasLinks = content.spans.contains { if case .link = $0.style { true } else { false } }
    let splitSpans =
      hasLinks ? InlinePrinter.splitFormattingAtLinkBoundaries(content.spans) : content.spans
    let spanPasses: [[InlineSpan]] =
      splitSpans != content.spans ? [content.spans, splitSpans] : [content.spans]
    let referencePasses: [[LinkReferenceAnnotation]] =
      (!content.linkReferences.isEmpty && !references.isEmpty)
      ? [content.linkReferences, []]
      : [[]]
    let delimiterPasses: [[InlineDelimiterAnnotation]] =
      !content.inlineDelimiters.isEmpty
      ? [content.inlineDelimiters, []]
      : [[]]
    let sourcePasses: [[InlineSourceAnnotation]] =
      !content.inlineSources.isEmpty
      ? [content.inlineSources, []]
      : [[]]
    let linkFormatPasses: [[InlineLinkFormatAnnotation]] =
      !content.inlineLinkFormats.isEmpty
      ? [content.inlineLinkFormats, []]
      : [[]]
    for activeLinkReferences in referencePasses {
      for activeSpans in spanPasses {
        for activeLinkFormats in linkFormatPasses {
          for activeDelimiters in delimiterPasses {
            for activeSources in sourcePasses {
              for bare in hasLinks ? [true, false] : [false] {
                for escaping in InlinePrinter.Escaping.allCases {
                  for italic in InlinePrinter.ItalicMarker.allCases {
                    let printed = escapeTrailingSpacesIfNeeded(
                      InlinePrinter.print(
                        text: content.text, spans: activeSpans, escaping: escaping, italic: italic,
                        bare: bare, linkReferences: activeLinkReferences, references: references,
                        inlineDelimiters: activeDelimiters, inlineSources: activeSources,
                        inlineLinkFormats: activeLinkFormats),
                      block: content.block)
                    let parsed = InlineParser.parse(printed, references: references)
                    if parsed.text == content.text
                      && InlinePrinter.canonicalSpans(parsed.spans, text: parsed.text)
                        == content.spans,
                      accept(printed)
                    {
                      return printed
                    }
                    if content.spans.isEmpty
                      || !content.spans.contains(where: { $0.style == .italic })
                    {
                      break
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
    return nil
  }

  public static func print(_ content: LineContent, indent: Int) -> [UInt16] {
    print(content, indent: indent, verbatimIndent: 0)
  }

  static func print(
    _ content: LineContent, indent: Int, verbatimIndent: Int,
    attachmentAdapters: [any AttachmentSyntaxAdapterProtocol] = [],
    references: LinkReferenceTable = .empty
  ) -> [UInt16] {
    let block = content.block
    switch block.kind {
    case .rule:
      return BlockSyntax.prefix(for: block, indent: indent, isEmpty: true) + Array("---".utf16)
    case .fence(let marker):
      let separator: [UInt16] = content.text.first == marker.utf16.first ? [0x20] : []
      return BlockSyntax.prefix(for: block, indent: indent, isEmpty: false)
        + [UInt16](repeating: 0x20, count: verbatimIndent) + Array(marker.utf16) + separator
        + content.text
    case .code:
      return BlockSyntax.prefix(for: block, indent: indent, isEmpty: false)
        + [UInt16](repeating: 0x20, count: verbatimIndent) + content.text
    case .tableHeader, .tableRow:
      return BlockSyntax.prefix(for: block, indent: indent, isEmpty: false)
        + TableSyntax.printRow(content, references: references)
    case .tableDelimiter(let alignments):
      return BlockSyntax.prefix(for: block, indent: indent, isEmpty: false)
        + TableSyntax.printDelimiter(alignments)
    case .alert(let kind):
      return BlockSyntax.prefix(for: block, indent: indent, isEmpty: false)
        + Array(kind.marker.utf16)
    case .attachment(let reference):
      let body = printAttachment(reference, adapters: attachmentAdapters)
      return BlockSyntax.prefix(for: block, indent: indent, isEmpty: false) + body
    default:
      break
    }
    var source = content
    var printedBody = printBody(content, references: references)
    if printedBody == nil {
      source = content.exportable(references: references)
      printedBody = printBody(source, references: references)
    }
    let body =
      printedBody
      ?? escapeTrailingSpacesIfNeeded(
        InlinePrinter.print(
          text: source.text, spans: [], escaping: .everything, italic: .asterisk),
        block: block)
    let prefix = BlockSyntax.prefix(for: block, indent: indent, isEmpty: content.text.isEmpty)
    for candidate in leadingVariants(body, kind: block.kind) {
      let line = prefix + candidate
      if matches(line, source, indent: indent, references: references) { return line }
    }
    if block.kind == .paragraph, block.quote == 1, isAlertHeader(body),
      let bracket = body.firstIndex(of: 0x5B)
    {
      var escaped = body
      escaped.insert(0x5C, at: bracket)
      return prefix + escaped
    }
    return prefix + body
  }

  private static func isAlertHeader(_ units: [UInt16]) -> Bool {
    AlertKind.parse(units) != nil || ObsidianCalloutHeader.parse(units)?.alertKind != nil
  }

  private static func matches(
    _ line: [UInt16], _ content: LineContent, indent: Int, references: LinkReferenceTable
  ) -> Bool {
    let listColumns = indent > 0 && content.block.kind.isList ? [indent] : []
    let syntax = BlockSyntax.parse(
      line, fence: nil, continuingParagraphIn: nil,
      listColumns: listColumns, listQuote: content.block.quote)
    guard syntax.quote == content.block.quote, syntax.kind == content.block.kind else {
      return false
    }
    if syntax.kind == .paragraph, syntax.quote == 1, isAlertHeader(syntax.content) {
      return false
    }
    let parsed = InlineParser.parse(syntax.content, references: references)
    return parsed.text == content.text
      && InlinePrinter.canonicalSpans(parsed.spans, text: parsed.text) == content.spans
  }

  private static func printAttachment(
    _ reference: AttachmentReference, adapters: [any AttachmentSyntaxAdapterProtocol]
  ) -> [UInt16] {
    if let adapter = adapters.first(where: { $0.syntaxID == reference.syntaxID }),
      let printed = adapter.printBlock(reference)
    {
      return printed
    }
    let builtins: [any AttachmentSyntaxAdapterProtocol] = [
      GFMAttachmentSyntaxAdapter(), ObsidianAttachmentSyntaxAdapter(),
      VideoEmbedAttachmentAdapter(),
    ]
    if let adapter = builtins.first(where: { $0.syntaxID == reference.syntaxID }),
      let printed = adapter.printBlock(reference)
    {
      return printed
    }
    return GFMAttachmentSyntaxAdapter().printBlock(reference)
      ?? Array("![\(reference.alt)](\(reference.source))".utf16)
  }

  private static func leadingVariants(_ body: [UInt16], kind: BlockKind) -> [[UInt16]] {
    var variants: [[UInt16]] = [body]
    var first = 0
    while first < body.count, body[first] == 0x20 { first += 1 }
    if first < body.count, CharacterClass.isASCIIPunctuation(body[first]), body[first] != 0x5C {
      var escaped = body
      escaped.insert(0x5C, at: first)
      variants.append(escaped)
    }
    var digits = first
    while digits < body.count, CharacterClass.isDigit(body[digits]) { digits += 1 }
    if digits > first, digits < body.count, body[digits] == 0x2E || body[digits] == 0x29 {
      var escaped = body
      escaped.insert(0x5C, at: digits)
      variants.append(escaped)
    }
    let leadingEscaped: [UInt16]?
    if let leading = body.first, leading == 0x20 || leading == 0x09 {
      switch kind {
      case .paragraph, .bullet, .ordered, .heading:
        let entity = leading == 0x20 ? "&#32;" : "&#9;"
        leadingEscaped = Array(entity.utf16) + Array(body.dropFirst())
      default:
        leadingEscaped = nil
      }
    } else {
      leadingEscaped = nil
    }
    if case .heading = kind {
      let bases = leadingEscaped.map { [body, $0] } ?? [body]
      for base in bases {
        var trimmedEnd = base.count
        while trimmedEnd > 0, base[trimmedEnd - 1] == 0x20 || base[trimmedEnd - 1] == 0x09 {
          trimmedEnd -= 1
        }
        var hashStart = trimmedEnd
        while hashStart > 0, base[hashStart - 1] == 0x23 {
          hashStart -= 1
        }
        if hashStart < trimmedEnd {
          var escaped = base
          escaped.insert(0x5C, at: hashStart)
          variants.append(escaped)
        }
        if trimmedEnd < base.count {
          let trailing = base[base.count - 1]
          let entity = trailing == 0x20 ? "&#32;" : "&#9;"
          variants.append(Array(base.dropLast()) + Array(entity.utf16))
        }
      }
    }
    if let leadingEscaped {
      variants.append(leadingEscaped)
    }
    return variants
  }

  private static func escapeTrailingSpacesIfNeeded(
    _ units: [UInt16], block: BlockStyle
  ) -> [UInt16] {
    guard block.kind == .paragraph, block.hardBreak == .none,
      units.count >= 2, units[units.count - 1] == 0x20, units[units.count - 2] == 0x20,
      units.contains(where: { $0 != 0x20 && $0 != 0x09 })
    else {
      return units
    }
    return Array(units.dropLast()) + Array("&#32;".utf16)
  }
}
