import Foundation
import NotulaKit

public enum MarkdownCodec {
  private enum ProtectedBlockKind: Equatable {
    case frontmatter
    case htmlType1(tag: String)
    case htmlComment
    case htmlProcessing
    case htmlDeclaration
    case htmlCDATA
    case htmlUntilBlank
    case mathBlock
    case obsidianComment
  }

  private struct ProtectedBlock {
    var kind: ProtectedBlockKind
    var quote: Int
  }

  private struct PendingIndentedCodeBlank {
    var lineIndex: Int
    var units: [UInt16]
    var original: String
    var lineEnding: LineEnding?
    var hasLeadingBOM: Bool
  }

  private struct SetextCandidate {
    var lineIndex: Int
    var rawContent: [UInt16]
    var quote: Int
    var original: String
    var lineEnding: LineEnding?
    var hasLeadingBOM: Bool
    var references: LinkReferenceTable
  }

  private struct ParagraphLineMeta {
    var syntax: LineSyntax
    var depth = 0
    var isListContinuation = false
    var original: String
    var lineEnding: LineEnding?
    var hasLeadingBOM: Bool
    var originalQuote: Int
    var originalParagraphIndent: Int?
    var references: LinkReferenceTable
  }

  struct ExportLineInfo {
    var byteRange: Range<Int>
    var indent: Int
    var isIncrementalEligible: Bool
    var effectiveLineEnding: LineEnding
  }

  struct ExportMapResult {
    var output: String
    var lines: [ExportLineInfo]
    var hasLeadingBOM: Bool
    var hasLinkReferences: Bool
    var hasAttachments: Bool
    var hasFrontmatterCandidateAtStart: Bool
    var hasProtectedBlockRisk: Bool
  }

  private enum PrintedLine {
    case original(String)
    case units([UInt16])

    var containsPipe: Bool {
      switch self {
      case .original(let string): MarkdownCodec.containsASCIIByte(0x7C, in: string)
      case .units(let units): units.contains(0x7C)
      }
    }

    var containsBacktick: Bool {
      switch self {
      case .original(let string): MarkdownCodec.containsASCIIByte(0x60, in: string)
      case .units(let units): units.contains(0x60)
      }
    }

    var hasBracket: Bool {
      switch self {
      case .original(let string): MarkdownCodec.containsASCIIByte(0x5B, in: string)
      case .units(let units): units.contains(0x5B)
      }
    }

    var hasBracketAndColon: Bool {
      switch self {
      case .original(let string):
        MarkdownCodec.containsASCIIByte(0x5B, in: string)
          && MarkdownCodec.containsASCIIByte(0x3A, in: string)
      case .units(let units): units.contains(0x5B) && units.contains(0x3A)
      }
    }

    var hasReferenceDefinitionCandidate: Bool {
      switch self {
      case .original(let string):
        if let result = string.utf8.withContiguousStorageIfAvailable({ buffer -> Bool in
          let count = buffer.count
          var index = 0
          while index < count {
            let byte = buffer[index]
            if byte != 0x20 && byte != 0x09 && byte != 0x3E { break }
            index += 1
          }
          guard index < count, buffer[index] == 0x5B else { return false }
          index += 1
          while index + 1 < count {
            if buffer[index] == 0x5D, buffer[index + 1] == 0x3A { return true }
            index += 1
          }
          return false
        }) {
          return result
        }
        let utf8 = string.utf8
        var index = utf8.startIndex
        let end = utf8.endIndex
        while index < end {
          let byte = utf8[index]
          if byte != 0x20 && byte != 0x09 && byte != 0x3E { break }
          index = utf8.index(after: index)
        }
        guard index < end, utf8[index] == 0x5B else { return false }
        index = utf8.index(after: index)
        while index < end {
          let next = utf8.index(after: index)
          if next < end, utf8[index] == 0x5D, utf8[next] == 0x3A { return true }
          index = next
        }
        return false
      case .units(let units):
        var index = 0
        let count = units.count
        while index < count, units[index] == 0x20 || units[index] == 0x09 || units[index] == 0x3E {
          index += 1
        }
        guard index < count, units[index] == 0x5B else { return false }
        index += 1
        while index + 1 < count {
          if units[index] == 0x5D, units[index + 1] == 0x3A { return true }
          index += 1
        }
        return false
      }
    }

    var utf8ByteCount: Int {
      switch self {
      case .original(let string): string.utf8.count
      case .units(let units): units.count * 2
      }
    }

    func toUnits() -> [UInt16] {
      switch self {
      case .original(let string): Array(string.utf16)
      case .units(let units): units
      }
    }
  }

  private struct ExportedDefinitionTracker {
    private var fence: FenceContext?
    private var fenceListColumn: Int?
    private var openParagraphQuote: Int?
    private var scannedCount = 0
    private var definitionLines: Set<Int> = []

    mutating func isDefinitionLine(
      at index: Int, in printed: [PrintedLine], inserted: [Int: [[UInt16]]]
    ) -> Bool {
      guard index >= 0, index < printed.count else { return false }
      guard printed[index].hasBracketAndColon else { return false }
      while scannedCount <= index {
        if let extraLines = inserted[scannedCount] {
          for extra in extraLines {
            advance(index: nil, units: extra)
          }
        }
        advance(index: scannedCount, units: printed[scannedCount].toUnits())
        scannedCount += 1
      }
      return definitionLines.contains(index)
    }

    private mutating func advance(index: Int?, units: [UInt16]) {
      var syntax = BlockSyntax.parse(
        units, fence: fence, continuingParagraphIn: nil, listFenceColumn: fenceListColumn)
      if let open = fence, syntax.quote < open.quote {
        fence = nil
        fenceListColumn = nil
        syntax = BlockSyntax.parse(units, fence: nil, continuingParagraphIn: nil)
      }
      if fence != nil, syntax.kind != .code {
        let isClosingFence: Bool
        if case .fence = syntax.kind {
          isClosingFence = !syntax.isFenceOpen
        } else {
          isClosingFence = false
        }
        if !isClosingFence {
          fence = nil
          fenceListColumn = nil
        }
      }
      if case .fence(let marker) = syntax.kind {
        openParagraphQuote = nil
        if fence == nil, syntax.isFenceOpen, let unit = marker.utf16.first {
          fence = FenceContext(
            unit: unit, length: marker.utf16.count, quote: syntax.quote,
            indent: syntax.leadingSpaces)
          fenceListColumn = syntax.contentColumn > 0 ? syntax.contentColumn : nil
        } else {
          fence = nil
          fenceListColumn = nil
        }
        return
      }
      if fence != nil {
        openParagraphQuote = nil
        return
      }
      if syntax.kind.isList {
        let hasContent =
          syntax.kind.task != nil || syntax.content.contains { $0 != 0x20 && $0 != 0x09 }
        openParagraphQuote = hasContent ? syntax.quote : nil
        return
      }
      guard syntax.kind == .paragraph else {
        openParagraphQuote = nil
        return
      }
      let hasContent = syntax.content.contains { $0 != 0x20 && $0 != 0x09 }
      if !hasContent || BlockSyntax.startsInterruptingHTMLBlock(syntax.content) {
        openParagraphQuote = nil
        return
      }
      if let openQuote = openParagraphQuote, syntax.quote <= openQuote {
        return
      }
      if units.contains(0x5B), units.contains(0x3A),
        LinkReferenceTable.collect([units]).isDefinitionLine(0)
      {
        openParagraphQuote = nil
        if let index { definitionLines.insert(index) }
      } else {
        openParagraphQuote = syntax.quote
      }
    }
  }

  public static func importMarkdown(
    _ source: String, attachmentAdapters: [any AttachmentSyntaxAdapterProtocol] = []
  ) -> ImportedMarkdown {
    importMarkdown(source, attachmentAdapters: attachmentAdapters, fallbackReferences: .empty)
  }

  static func importMarkdown(
    _ source: String, attachmentAdapters: [any AttachmentSyntaxAdapterProtocol] = [],
    fallbackReferences: LinkReferenceTable
  ) -> ImportedMarkdown {
    let sourceUnits = Array(source.utf16)
    let split = splitPhysicalLines(sourceUnits)
    let lineEnding = split.firstLineEnding ?? .lf
    var lines: [LineContent] = []
    lines.reserveCapacity(split.lines.count)
    var isContinuingParagraphLine: [Bool] = []
    isContinuingParagraphLine.reserveCapacity(split.lines.count)
    var hardBreakCandidates: [Int: ParagraphLineMeta] = [:]
    var paragraphMeta: [Int: ParagraphLineMeta] = [:]
    var fence: FenceContext?
    var fenceListColumn: Int?
    var protectedBlock: ProtectedBlock?
    var columns: [Int] = []
    var listQuote = 0
    var tableQuote: Int?
    var tableColumns = 0
    var pendingDelimiter: [TableAlignment]?
    var indentedCodeQuote: Int?
    var pendingIndentedCodeBlanks: [PendingIndentedCodeBlank] = []
    var setextCandidate: SetextCandidate?
    let allUnits: [[UInt16]] = split.lines.enumerated().map { index, piece in
      if index == 0, split.hasLeadingBOM {
        return Array(piece.units.dropFirst())
      }
      return piece.units
    }
    let frontmatterEnd = FrontmatterBlock.closingLineIndex(in: allUnits)
    let referenceUnits: [[UInt16]]
    if let frontmatterEnd {
      var masked = allUnits
      for lineIndex in 0...frontmatterEnd { masked[lineIndex] = [] }
      referenceUnits = masked
    } else {
      referenceUnits = allUnits
    }
    let references = LinkReferenceTable.collect(referenceUnits).merging(
      fallback: fallbackReferences)
    for (index, piece) in split.lines.enumerated() {
      let units = allUnits[index]
      let original = String(decoding: units, as: UTF16.self)
      let rowLineEnding = piece.lineEnding
      let hasBOM = index == 0 && split.hasLeadingBOM
      if let frontmatterEnd, index <= frontmatterEnd {
        setextCandidate = nil
        lines.append(
          LineContent(
            rawText: units, rawSpans: [],
            block: BlockStyle(kind: .paragraph, depth: 0, quote: 0),
            original: original, lineEnding: rowLineEnding, hasLeadingBOM: hasBOM,
            originalQuote: 0, originalLeadingSpaces: 0,
            originalContentColumn: 0, originalParagraphIndent: nil,
            literalContext: index < frontmatterEnd ? .continuing : .final))
        isContinuingParagraphLine.append(false)
        continue
      }
      if let active = protectedBlock {
        let stripped = stripQuotes(units, limit: active.quote)
        if stripped.quote < active.quote {
          protectedBlock = nil
        } else if active.kind == .htmlUntilBlank && !hasParagraphContent(stripped.rest) {
          protectedBlock = nil
        } else {
          columns.removeAll()
          tableQuote = nil
          tableColumns = 0
          pendingDelimiter = nil
          indentedCodeQuote = nil
          pendingIndentedCodeBlanks.removeAll()
          setextCandidate = nil
          listQuote = stripped.quote
          let isClosingLine = closesProtectedBlock(active.kind, content: stripped.rest)
          lines.append(
            LineContent(
              rawText: stripped.rest, rawSpans: [],
              block: BlockStyle(kind: .paragraph, depth: 0, quote: stripped.quote),
              original: original, lineEnding: rowLineEnding, hasLeadingBOM: hasBOM,
              originalQuote: stripped.quote, originalLeadingSpaces: 0,
              originalContentColumn: 0, originalParagraphIndent: nil,
              literalContext: isClosingLine ? .final : .continuing))
          isContinuingParagraphLine.append(false)
          if isClosingLine {
            protectedBlock = nil
          }
          continue
        }
      }
      if fence == nil, pendingDelimiter == nil, let candidate = setextCandidate,
        let underline = BlockSyntax.setextHeadingUnderline(units),
        underline.quote == candidate.quote
      {
        columns.removeAll()
        tableQuote = nil
        tableColumns = 0
        indentedCodeQuote = nil
        pendingIndentedCodeBlanks.removeAll()
        listQuote = underline.quote
        let trimmed = BlockSyntax.trim(candidate.rawContent)
        let parsed = InlineParser.parse(trimmed, references: candidate.references)
        let mergedOriginal =
          candidate.original + (candidate.lineEnding ?? lineEnding).string + original
        lines[candidate.lineIndex] = LineContent(
          rawText: parsed.text, rawSpans: parsed.spans, linkReferences: parsed.linkReferences,
          inlineDelimiters: parsed.inlineDelimiters, inlineSources: parsed.inlineSources,
          inlineLinkFormats: parsed.inlineLinkFormats,
          block: BlockStyle(
            kind: .heading(level: underline.level), depth: 0, quote: candidate.quote),
          original: mergedOriginal, lineEnding: rowLineEnding,
          hasLeadingBOM: candidate.hasLeadingBOM, originalQuote: candidate.quote,
          originalLeadingSpaces: 0, originalContentColumn: 0, originalParagraphIndent: nil)
        isContinuingParagraphLine[candidate.lineIndex] = false
        hardBreakCandidates.removeValue(forKey: candidate.lineIndex)
        paragraphMeta.removeValue(forKey: candidate.lineIndex)
        setextCandidate = nil
        continue
      }
      let paragraph = continuingParagraph(after: lines.last, columns: columns)
      var syntax = BlockSyntax.parse(
        units, fence: fence, continuingParagraphIn: paragraph, listFenceColumn: fenceListColumn,
        listColumns: columns, listQuote: listQuote)
      if let open = fence, syntax.quote < open.quote {
        fence = nil
        fenceListColumn = nil
        syntax = BlockSyntax.parse(
          units, fence: nil, continuingParagraphIn: paragraph, listColumns: columns,
          listQuote: listQuote)
      }
      if fence != nil, syntax.kind != .code {
        let isClosingFence: Bool
        if case .fence = syntax.kind {
          isClosingFence = !syntax.isFenceOpen
        } else {
          isClosingFence = false
        }
        if !isClosingFence {
          fence = nil
          fenceListColumn = nil
        }
      }
      if fence == nil, syntax.kind == .paragraph {
        let content = BlockSyntax.trim(syntax.content)
        if let alignments = pendingDelimiter {
          pendingDelimiter = nil
          indentedCodeQuote = nil
          pendingIndentedCodeBlanks.removeAll()
          setextCandidate = nil
          lines.append(
            LineContent(
              tableCells: [],
              block: BlockStyle(kind: .tableDelimiter(alignments: alignments), quote: syntax.quote),
              original: original, lineEnding: rowLineEnding, hasLeadingBOM: hasBOM))
          isContinuingParagraphLine.append(false)
          continue
        }
        if let quote = tableQuote, quote == syntax.quote, !content.isEmpty,
          !BlockSyntax.startsInterruptingHTMLBlock(syntax.content)
        {
          indentedCodeQuote = nil
          pendingIndentedCodeBlanks.removeAll()
          setextCandidate = nil
          let rawCells = TableSyntax.cells(content) ?? [content]
          lines.append(
            LineContent(
              tableCells: TableSyntax.normalizedCells(rawCells, columnCount: tableColumns),
              block: BlockStyle(kind: .tableRow, quote: quote), original: original,
              lineEnding: rowLineEnding, hasLeadingBOM: hasBOM, references: references))
          isContinuingParagraphLine.append(false)
          continue
        }
        tableQuote = nil
        tableColumns = 0
        if syntax.quote == 1, (lines.last?.block.quote ?? 0) == 0 {
          if let kind = AlertKind.parse(syntax.content) {
            columns.removeAll()
            indentedCodeQuote = nil
            pendingIndentedCodeBlanks.removeAll()
            setextCandidate = nil
            listQuote = 1
            lines.append(
              LineContent(
                tableCells: [], block: BlockStyle(kind: .alert(kind), quote: 1), original: original,
                lineEnding: rowLineEnding, hasLeadingBOM: hasBOM))
            isContinuingParagraphLine.append(false)
            continue
          }
          if let header = ObsidianCalloutHeader.parse(syntax.content), let kind = header.alertKind {
            columns.removeAll()
            indentedCodeQuote = nil
            pendingIndentedCodeBlanks.removeAll()
            setextCandidate = nil
            listQuote = 1
            let title = header.title ?? kind.title
            lines.append(
              LineContent(
                rawText: Array(title.utf16), rawSpans: [],
                block: BlockStyle(kind: .alert(kind), quote: 1), original: original,
                lineEnding: rowLineEnding, hasLeadingBOM: hasBOM, originalQuote: 1))
            isContinuingParagraphLine.append(false)
            continue
          }
        }
        if let opened = openingProtectedBlock(
          for: syntax.content, quote: syntax.quote,
          hasClosingMath: { hasClosingMathLine(in: allUnits, after: index, quote: syntax.quote) },
          hasClosingObsidianComment: {
            hasClosingObsidianCommentLine(in: allUnits, after: index, quote: syntax.quote)
          })
        {
          columns.removeAll()
          tableQuote = nil
          tableColumns = 0
          indentedCodeQuote = nil
          pendingIndentedCodeBlanks.removeAll()
          setextCandidate = nil
          listQuote = syntax.quote
          lines.append(
            LineContent(
              rawText: syntax.content, rawSpans: [],
              block: BlockStyle(kind: .paragraph, depth: 0, quote: syntax.quote),
              original: original, lineEnding: rowLineEnding, hasLeadingBOM: hasBOM,
              originalQuote: syntax.quote, originalLeadingSpaces: 0,
              originalContentColumn: 0, originalParagraphIndent: nil,
              literalContext: opened.closesOnSameLine ? .final : .continuing))
          isContinuingParagraphLine.append(false)
          if !opened.closesOnSameLine {
            protectedBlock = ProtectedBlock(kind: opened.kind, quote: syntax.quote)
          }
          continue
        }
        if !attachmentAdapters.isEmpty,
          let reference = attachmentAdapters.lazy.compactMap({ $0.parseBlock(syntax.content) })
            .first
        {
          columns.removeAll()
          indentedCodeQuote = nil
          pendingIndentedCodeBlanks.removeAll()
          setextCandidate = nil
          listQuote = syntax.quote
          lines.append(
            LineContent(
              rawText: [], rawSpans: [],
              block: BlockStyle(kind: .attachment(reference), quote: syntax.quote),
              original: original, lineEnding: rowLineEnding, hasLeadingBOM: hasBOM,
              originalQuote: syntax.quote, originalLeadingSpaces: 0,
              originalContentColumn: 0, originalParagraphIndent: nil))
          isContinuingParagraphLine.append(false)
          continue
        }
        if let cells = TableSyntax.cells(content), index + 1 < allUnits.count {
          let next = BlockSyntax.parse(allUnits[index + 1], fence: nil)
          if next.kind == .paragraph, next.quote == syntax.quote,
            let alignments = TableSyntax.delimiter(BlockSyntax.trim(next.content)),
            alignments.count == cells.count
          {
            pendingDelimiter = alignments
            tableQuote = syntax.quote
            tableColumns = cells.count
            columns.removeAll()
            indentedCodeQuote = nil
            pendingIndentedCodeBlanks.removeAll()
            setextCandidate = nil
            lines.append(
              LineContent(
                tableCells: cells, block: BlockStyle(kind: .tableHeader, quote: syntax.quote),
                original: original, lineEnding: rowLineEnding, hasLeadingBOM: hasBOM,
                references: references))
            isContinuingParagraphLine.append(false)
            continue
          }
        }
      } else {
        tableQuote = nil
        tableColumns = 0
      }
      let rawQuote = syntax.quote
      if fence == nil, syntax.kind == .paragraph, let paragraph, syntax.quote < paragraph.quote,
        hasParagraphContent(syntax.content),
        !BlockSyntax.startsInterruptingHTMLBlock(syntax.content)
      {
        syntax.quote = paragraph.quote
      }
      var depth = 0
      var isListContinuation = false
      let isDefinition = references.isDefinitionLine(index)
      let paragraphIndent = originalParagraphIndent(for: syntax)
      if syntax.quote != listQuote {
        columns.removeAll()
        listQuote = syntax.quote
      }
      switch syntax.kind {
      case .bullet, .ordered:
        while let last = columns.last, syntax.leadingSpaces < last { columns.removeLast() }
        depth = columns.count
        columns.append(syntax.contentColumn)
      case .paragraph:
        if fence == nil, !isDefinition, !columns.isEmpty, hasParagraphContent(syntax.content) {
          let quoteColumn = stripQuotes(units, limit: syntax.quote).column
          let leading = leadingColumns(of: syntax.content, startColumn: quoteColumn)
          if let match = listContinuationMatch(leadingColumns: leading, columns: columns) {
            depth = match.depth
            isListContinuation = true
            if columns.count > match.depth + 1 { columns.removeSubrange((match.depth + 1)...) }
            syntax.leadingSpaces = leading
            syntax.content = stripLeadingColumns(
              syntax.content, count: match.parentColumn, startColumn: quoteColumn)
          } else if let first = syntax.content.first, first != 0x20 && first != 0x09 {
            columns.removeAll()
          }
        } else if let first = syntax.content.first, first != 0x20 && first != 0x09 {
          columns.removeAll()
        }
      case .heading, .rule, .tableHeader, .tableDelimiter, .tableRow, .alert, .attachment:
        columns.removeAll()
      case .fence:
        break
      case .code:
        if fence == nil {
          if syntax.leadingSpaces == 4 {
            columns.removeAll()
          } else {
            while let last = columns.last, last > syntax.leadingSpaces - 4 { columns.removeLast() }
          }
        }
      }
      if case .fence(let marker) = syntax.kind {
        if fence == nil, syntax.isFenceOpen, let unit = marker.utf16.first {
          fence = FenceContext(
            unit: unit, length: marker.utf16.count, quote: syntax.quote,
            indent: syntax.leadingSpaces)
          fenceListColumn = syntax.contentColumn > 0 ? syntax.contentColumn : nil
        } else {
          fence = nil
          fenceListColumn = nil
        }
      }
      if fence == nil && syntax.kind == .code {
        if indentedCodeQuote == syntax.quote {
          for blank in pendingIndentedCodeBlanks {
            let stripped = stripQuotes(blank.units, limit: syntax.quote)
            let codeText = BlockSyntax.fencedCodeContent(
              stripped.rest, indent: syntax.leadingSpaces, startColumn: stripped.column)
            lines[blank.lineIndex] = LineContent(
              rawText: codeText, rawSpans: [],
              block: BlockStyle(kind: .code, depth: 0, quote: syntax.quote),
              original: blank.original, lineEnding: blank.lineEnding,
              hasLeadingBOM: blank.hasLeadingBOM, originalQuote: syntax.quote,
              originalLeadingSpaces: syntax.leadingSpaces, originalContentColumn: 0,
              originalParagraphIndent: nil)
          }
        }
        pendingIndentedCodeBlanks.removeAll()
        indentedCodeQuote = syntax.quote
      } else if fence == nil, syntax.kind == .paragraph, !hasParagraphContent(syntax.content) {
        if indentedCodeQuote == syntax.quote {
          pendingIndentedCodeBlanks.append(
            PendingIndentedCodeBlank(
              lineIndex: lines.count, units: units, original: original,
              lineEnding: rowLineEnding, hasLeadingBOM: hasBOM))
        } else {
          indentedCodeQuote = nil
          pendingIndentedCodeBlanks.removeAll()
        }
      } else {
        indentedCodeQuote = nil
        pendingIndentedCodeBlanks.removeAll()
      }
      let lineReferences = isDefinition ? LinkReferenceTable.empty : references
      let appendedIndex = lines.count
      if isListContinuation {
        let parsed = InlineParser.parse(syntax.content, references: lineReferences)
        lines.append(
          LineContent(
            rawText: parsed.text, rawSpans: parsed.spans, linkReferences: parsed.linkReferences,
            inlineDelimiters: parsed.inlineDelimiters, inlineSources: parsed.inlineSources,
            inlineLinkFormats: parsed.inlineLinkFormats,
            block: BlockStyle(
              kind: .paragraph, depth: depth, quote: syntax.quote, isListContinuation: true),
            original: original, lineEnding: rowLineEnding, hasLeadingBOM: hasBOM,
            originalQuote: rawQuote, originalLeadingSpaces: syntax.leadingSpaces,
            originalContentColumn: 0, originalParagraphIndent: paragraphIndent))
      } else {
        lines.append(
          LineContent(
            syntax: syntax, depth: depth, original: original, lineEnding: rowLineEnding,
            hasLeadingBOM: hasBOM, originalQuote: rawQuote,
            originalParagraphIndent: paragraphIndent, references: lineReferences))
      }
      let isNormalParagraph =
        fence == nil && syntax.kind == .paragraph && hasParagraphContent(syntax.content)
        && !isDefinition
      isContinuingParagraphLine.append(isNormalParagraph)
      if isNormalParagraph {
        let meta = ParagraphLineMeta(
          syntax: syntax, depth: depth, isListContinuation: isListContinuation,
          original: original, lineEnding: rowLineEnding,
          hasLeadingBOM: hasBOM, originalQuote: rawQuote,
          originalParagraphIndent: paragraphIndent, references: lineReferences)
        paragraphMeta[appendedIndex] = meta
        if extractHardBreak(from: syntax.content).kind != .none {
          hardBreakCandidates[appendedIndex] = meta
        }
        setextCandidate = SetextCandidate(
          lineIndex: appendedIndex, rawContent: syntax.content, quote: syntax.quote,
          original: original, lineEnding: rowLineEnding, hasLeadingBOM: hasBOM,
          references: lineReferences)
      } else {
        setextCandidate = nil
      }
    }
    resolveMultilineCodeSpans(
      in: &lines, isContinuingParagraphLine: isContinuingParagraphLine,
      paragraphMeta: paragraphMeta, hardBreakCandidates: &hardBreakCandidates,
      references: references)
    for (lineIndex, candidate) in hardBreakCandidates {
      let nextIndex = lineIndex + 1
      guard nextIndex < lines.count,
        lines[lineIndex].block.kind == .paragraph,
        isContinuingParagraphLine[nextIndex],
        lines[nextIndex].block.kind == .paragraph,
        lines[nextIndex].block.quote == lines[lineIndex].block.quote
      else { continue }
      let extracted = extractHardBreak(from: candidate.syntax.content)
      guard extracted.kind != .none else { continue }
      let parsed = InlineParser.parse(extracted.content, references: candidate.references)
      let block = BlockStyle(
        kind: .paragraph, depth: candidate.depth, quote: candidate.syntax.quote,
        hardBreak: extracted.kind, isListContinuation: candidate.isListContinuation)
      lines[lineIndex] = LineContent(
        rawText: parsed.text, rawSpans: parsed.spans, linkReferences: parsed.linkReferences,
        inlineDelimiters: parsed.inlineDelimiters, inlineSources: parsed.inlineSources,
        inlineLinkFormats: parsed.inlineLinkFormats,
        block: block,
        original: candidate.original, lineEnding: candidate.lineEnding,
        hasLeadingBOM: candidate.hasLeadingBOM, originalQuote: candidate.originalQuote,
        originalLeadingSpaces: candidate.syntax.leadingSpaces,
        originalContentColumn: candidate.syntax.contentColumn,
        originalParagraphIndent: candidate.originalParagraphIndent)
    }
    if lines.isEmpty { lines = [LineContent()] }
    return ImportedMarkdown(lines: lines, lineEnding: lineEnding)
  }

  public static func exportMarkdown(
    _ lines: [LineContent], lineEnding: LineEnding = .lf,
    attachmentAdapters: [any AttachmentSyntaxAdapterProtocol] = []
  ) -> String {
    exportMarkdownCore(
      lines, lineEnding: lineEnding, attachmentAdapters: attachmentAdapters,
      shouldBuildLineMap: false
    ).output
  }

  public static func exportFragment(_ lines: [LineContent]) -> String {
    exportMarkdown(lines)
  }

  static func exportMarkdownWithLineMap(
    _ lines: [LineContent], lineEnding: LineEnding = .lf,
    attachmentAdapters: [any AttachmentSyntaxAdapterProtocol] = []
  ) -> ExportMapResult {
    exportMarkdownCore(
      lines, lineEnding: lineEnding, attachmentAdapters: attachmentAdapters,
      shouldBuildLineMap: true)
  }

  static func openingFenceListColumn(_ line: LineContent) -> Int {
    line.original != nil ? line.originalContentColumn : 0
  }

  static func leavesFenceContainer(_ line: LineContent, quote: Int, listColumn: Int) -> Bool {
    if line.block.quote < quote { return true }
    guard listColumn > 0, let original = line.original else { return false }
    return BlockSyntax.closesListFence(Array(original.utf16), quote: quote, listColumn: listColumn)
  }

  static func stripQuotes(
    _ line: [UInt16], limit: Int
  ) -> (quote: Int, column: Int, rest: [UInt16]) {
    var i = 0
    var quote = 0
    var column = 0
    var leftoverQuoteTab = 0
    while quote < limit {
      var j = i
      var spaces = leftoverQuoteTab
      while j < line.count, line[j] == 0x20, spaces < 3 {
        j += 1
        spaces += 1
      }
      guard j < line.count, line[j] == 0x3E else { break }
      j += 1
      column += spaces + 1
      leftoverQuoteTab = 0
      if j < line.count, line[j] == 0x20 || line[j] == 0x09 {
        if line[j] == 0x09 { leftoverQuoteTab = 3 - column % 4 }
        column += 1
        j += 1
      }
      i = j
      quote += 1
    }
    let rest = [UInt16](repeating: 0x20, count: leftoverQuoteTab) + Array(line[i...])
    return (quote, column, rest)
  }

  static func resolvedSpans(
    for line: LineContent, references: LinkReferenceTable
  ) -> [InlineSpan] {
    guard !line.linkReferences.isEmpty, !references.isEmpty else { return line.spans }
    let refByRange = Dictionary(
      line.linkReferences.map { ($0.range, $0.kind) },
      uniquingKeysWith: { first, _ in first }
    )
    var isChanged = false
    let updated = line.spans.map { span -> InlineSpan in
      guard case .link(let url, let title) = span.style,
        let kind = refByRange[span.range],
        let resolved = references.resolve(for: Array(kind.rawLabel.utf16)[...])
      else { return span }
      if resolved.destination == url && resolved.title == title { return span }
      isChanged = true
      return InlineSpan(span.range, .link(resolved.destination, title: resolved.title))
    }
    guard isChanged else { return line.spans }
    return LineContent.canonical(updated, text: line.text, block: line.block)
  }

  private static func exportMarkdownCore(
    _ lines: [LineContent], lineEnding: LineEnding,
    attachmentAdapters: [any AttachmentSyntaxAdapterProtocol],
    shouldBuildLineMap: Bool
  ) -> ExportMapResult {
    var printed: [PrintedLine] = []
    printed.reserveCapacity(lines.count)
    var inserted: [Int: [[UInt16]]] = [:]
    let plan = fencePlan(lines)
    var columns: [Int] = []
    var listQuote = 0
    var fenceOpen: String?
    var fenceQuote = 0
    var fenceIndent = 0
    var fenceListColumn = 0
    var protectedBlock: ProtectedBlock?
    var indentedCodeQuote: Int?
    var tableQuote: Int?
    var headerColumns = 0
    var hasEditedLine = false
    var bracketLines: [(index: Int, indent: Int, isOriginal: Bool)] = []
    var continuationIndents = [Int](repeating: 0, count: lines.count)
    var paragraphRunEligible = [Bool](repeating: false, count: lines.count)
    var lineEligible = shouldBuildLineMap ? [Bool](repeating: false, count: lines.count) : []
    var lineIndents = shouldBuildLineMap ? [Int](repeating: 0, count: lines.count) : []
    var hasAttachments = false
    var hasProtectedBlockRisk = false
    var hasFrontmatterCandidateAtStart = false
    if shouldBuildLineMap, let first = lines.first, first.block.quote == 0 {
      if first.block.kind == .rule {
        hasFrontmatterCandidateAtStart = true
      } else if first.block.kind == .paragraph {
        let firstUnits = first.original.map { Array($0.utf16) } ?? first.text
        hasFrontmatterCandidateAtStart = FrontmatterBlock.isOpeningDelimiter(firstUnits)
      }
    }
    var exportedDefinitions = ExportedDefinitionTracker()
    var cachedRawReferences: LinkReferenceTable?
    func rawReferences() -> LinkReferenceTable {
      if let cached = cachedRawReferences { return cached }
      let rawUnits = lines.map { line in
        line.original.map { Array($0.utf16) } ?? line.text
      }
      let table = LinkReferenceTable.collect(rawUnits)
      cachedRawReferences = table
      return table
    }
    func isRawDefinitionPair(at index: Int) -> Bool {
      let table = rawReferences()
      return table.isDefinitionLine(index) || table.isDefinitionLine(index + 1)
    }
    var isPreviousSetextCandidate = false
    var previousSetextQuote = 0
    for (index, line) in lines.enumerated() {
      if shouldBuildLineMap, line.block.kind.isAttachment {
        hasAttachments = true
      }
      let wasAfterProtectedBlock = protectedBlock != nil
      if let active = protectedBlock {
        if line.block.quote < active.quote {
          protectedBlock = nil
        } else if active.kind == .htmlUntilBlank && line.block.kind == .paragraph
          && !hasParagraphContent(protectedBlockBodyUnits(for: line, quote: active.quote))
        {
          protectedBlock = nil
        } else if line.block.kind != .paragraph || !line.spans.isEmpty
          || (active.kind == .htmlUntilBlank && line.block.quote > active.quote)
        {
          if active.kind == .htmlUntilBlank {
            inserted[index, default: []].append(
              BlockSyntax.prefix(for: BlockStyle(quote: active.quote), indent: 0, isEmpty: true))
          }
          protectedBlock = nil
        } else {
          let bodyUnits: [UInt16]
          if let original = line.original {
            printed.append(.original(original))
            bodyUnits = stripQuotes(Array(original.utf16), limit: active.quote).rest
          } else {
            hasEditedLine = true
            let prefix = BlockSyntax.prefix(
              for: line.block, indent: 0, isEmpty: line.text.isEmpty)
            let emitted = prefix + line.text
            printed.append(.units(emitted))
            bodyUnits = stripQuotes(emitted, limit: active.quote).rest
          }
          if closesProtectedBlock(active.kind, content: bodyUnits) {
            protectedBlock = nil
          }
          columns.removeAll()
          indentedCodeQuote = nil
          listQuote = line.block.quote
          isPreviousSetextCandidate = false
          continue
        }
      }
      if index == 0 {
        if line.block.kind == .paragraph, line.block.quote == 0, line.spans.isEmpty,
          hasFrontmatterBlock(in: lines)
        {
          protectedBlock = ProtectedBlock(kind: .frontmatter, quote: 0)
          if let original = line.original {
            printed.append(.original(original))
          } else {
            hasEditedLine = true
            printed.append(.units(line.text))
          }
          columns.removeAll()
          listQuote = 0
          isPreviousSetextCandidate = false
          continue
        }
        if line.block.kind == .rule, line.block.quote == 0,
          ruleAtStartWouldOpenFrontmatter(in: lines)
        {
          hasEditedLine = true
          printed.append(.units(Array("***".utf16)))
          columns.removeAll()
          listQuote = 0
          isPreviousSetextCandidate = false
          continue
        }
      }
      let paragraph =
        index > 0 ? continuingParagraph(after: lines[index - 1], columns: columns) : nil
      let listIndent = listIndent(for: line.block, columns: columns, listQuote: listQuote)
      if let marker = fenceOpen {
        if leavesFenceContainer(line, quote: fenceQuote, listColumn: fenceListColumn) {
          fenceOpen = nil
          fenceListColumn = 0
        } else if !line.block.kind.isVerbatim {
          if line.block.quote >= fenceQuote {
            inserted[index, default: []].append(
              quotePrefix(fenceQuote) + [UInt16](repeating: 0x20, count: fenceIndent)
                + Array(marker.utf16))
          }
          fenceOpen = nil
          fenceListColumn = 0
        }
      }
      if index > 0, lines[index - 1].block.kind.isVerbatim, lines[index - 1].block.quote > 0,
        line.block.kind.isAlert
      {
        inserted[index, default: []].append([])
      } else if index > 0,
        lines[index - 1].block.kind.isTable || line.block.kind.isAlert,
        let blank = separatorBefore(index, in: lines)
      {
        inserted[index, default: []].append(blank)
      } else if fenceOpen == nil, let paragraph, line.block.kind == .code,
        line.block.quote <= paragraph.quote
      {
        let blank = BlockSyntax.prefix(
          for: BlockStyle(quote: line.block.quote), indent: 0, isEmpty: true)
        inserted[index, default: []].append(blank)
      } else if let paragraph, line.block.kind.isList,
        needsListSeparator(
          before: line, indent: listIndent, paragraph: paragraph,
          usesOriginal: canPreserveOriginalList(line, columns: columns, listQuote: listQuote))
      {
        let blank = BlockSyntax.prefix(
          for: BlockStyle(quote: line.block.quote), indent: 0, isEmpty: true)
        inserted[index, default: []].append(blank)
      } else if let paragraph, line.block.kind == .paragraph,
        line.block.quote < paragraph.quote, wouldLazyContinueQuote(line)
      {
        let blank = BlockSyntax.prefix(
          for: BlockStyle(quote: line.block.quote), indent: 0, isEmpty: true)
        inserted[index, default: []].append(blank)
      }
      var effective = line
      var verbatimIndent = 0
      switch line.block.kind {
      case .fence(let marker):
        indentedCodeQuote = nil
        if let required = fenceOpen, let unit = required.utf16.first {
          let isMatchingClose = marker.first == required.first && marker.count >= required.count
          let context = FenceContext(
            unit: unit, length: required.utf16.count, quote: fenceQuote, indent: fenceIndent)
          let listColumn = fenceListColumn > 0 ? fenceListColumn : nil
          if !isMatchingClose || line.block.quote != fenceQuote || !line.isEmpty
            || !originalFenceCloses(line, in: context, listColumn: listColumn)
          {
            verbatimIndent = fenceIndent
            effective = LineContent(
              block: BlockStyle(kind: .fence(marker: required), quote: fenceQuote))
          }
          fenceOpen = nil
          fenceListColumn = 0
        } else {
          let planned = plan[index] ?? marker
          if planned != marker {
            effective = LineContent(
              text: line.text,
              block: BlockStyle(kind: .fence(marker: planned), quote: line.block.quote))
          }
          fenceOpen = planned
          fenceQuote = line.block.quote
          fenceIndent = openingFenceIndent(effective)
          fenceListColumn = openingFenceListColumn(effective)
          verbatimIndent = fenceIndent
        }
      case .code:
        if let open = fenceOpen, let unit = open.utf16.first {
          indentedCodeQuote = nil
          verbatimIndent = fenceIndent
          let context = FenceContext(
            unit: unit, length: open.utf16.count, quote: fenceQuote, indent: fenceIndent)
          let listColumn = fenceListColumn > 0 ? fenceListColumn : nil
          if line.block.quote != fenceQuote
            || !originalCodeMatches(line, in: context, listColumn: listColumn)
          {
            effective = LineContent(
              text: line.text, block: BlockStyle(kind: .code, quote: fenceQuote))
          }
        } else {
          if line.originalLeadingSpaces >= 4 {
            while let last = columns.last, last > line.originalLeadingSpaces - 4 {
              columns.removeLast()
            }
          }
          let parentColumn = line.block.quote == listQuote ? columns.last ?? 0 : 0
          verbatimIndent = BlockSyntax.indentedCodeWidth(parentColumn: parentColumn)
          let isInteriorBlank =
            !hasParagraphContent(line.text) && indentedCodeQuote == line.block.quote
            && hasFollowingNonBlankIndentedCode(in: lines, after: index, quote: line.block.quote)
          if hasParagraphContent(line.text) {
            indentedCodeQuote = line.block.quote
          } else if !isInteriorBlank {
            indentedCodeQuote = nil
          }
          if line.original != nil,
            !originalIndentedCodeMatches(
              line, isInteriorBlank: isInteriorBlank, columns: columns, listQuote: listQuote)
          {
            effective = LineContent(
              text: line.text, block: BlockStyle(kind: .code, quote: line.block.quote))
          }
        }
      case .tableHeader:
        indentedCodeQuote = nil
        tableQuote = line.block.quote
        headerColumns = TableSyntax.cellRanges(line.text).count
      case .tableDelimiter(let alignments):
        indentedCodeQuote = nil
        if tableQuote == line.block.quote, alignments.count != headerColumns {
          var fixed = Array(alignments.prefix(headerColumns))
          while fixed.count < headerColumns { fixed.append(.none) }
          effective = LineContent(
            block: BlockStyle(kind: .tableDelimiter(alignments: fixed), quote: line.block.quote))
        } else if tableQuote != line.block.quote {
          tableQuote = nil
          headerColumns = 0
        }
      case .tableRow:
        indentedCodeQuote = nil
        if tableQuote == line.block.quote, headerColumns > 0 {
          effective = TableSyntax.normalizedRow(line, columnCount: headerColumns)
        } else {
          tableQuote = nil
          headerColumns = 0
        }
      default:
        indentedCodeQuote = nil
        tableQuote = nil
        headerColumns = 0
      }
      if line.block.quote != listQuote {
        columns.removeAll()
        listQuote = line.block.quote
      }
      switch line.block.kind {
      case .heading, .rule, .tableHeader, .tableDelimiter, .tableRow, .alert, .attachment:
        columns.removeAll()
      case .code where fenceOpen == nil && verbatimIndent == 4:
        columns.removeAll()
      case .paragraph where line.block.isListContinuation:
        break
      case .paragraph where line.isBreakingListContext:
        columns.removeAll()
      default:
        break
      }
      if let original = effective.original, line.block.kind == .paragraph, line.block.quote == 1,
        index == 0 || lines[index - 1].block.quote == 0 || inserted[index]?.last?.isEmpty == true,
        original.utf8.contains(0x5B)
      {
        let units = Array(original.utf16)
        if isAlertHeader(BlockSyntax.parse(units, fence: nil).content) {
          effective = LineContent(
            text: line.text, spans: line.spans, block: line.block,
            linkReferences: line.linkReferences, inlineDelimiters: line.inlineDelimiters,
            inlineSources: line.inlineSources, inlineLinkFormats: line.inlineLinkFormats)
        }
      }
      if effective.original != nil, effective.block.kind.isList,
        !canPreserveOriginalList(effective, columns: columns, listQuote: listQuote)
      {
        effective = LineContent(
          text: line.text, spans: line.spans, block: line.block,
          linkReferences: line.linkReferences, inlineDelimiters: line.inlineDelimiters,
          inlineSources: line.inlineSources, inlineLinkFormats: line.inlineLinkFormats)
      }
      if let original = effective.original, effective.block.kind == .paragraph {
        let context = inserted[index] == nil ? paragraph : nil
        if effective.block.isListContinuation {
          let isValidContinuation: Bool
          let canKeepOver4 =
            effective.originalLeadingSpaces < 4
            || (columns.last(where: { $0 <= effective.originalLeadingSpaces }) ?? 0) >= 4
            || (context != nil && context?.quote == effective.block.quote)
          if fenceOpen == nil, protectedBlock == nil, effective.block.quote == listQuote,
            effective.block.depth < columns.count, hasParagraphContent(effective.text),
            canKeepOver4,
            let match = listContinuationMatch(
              leadingColumns: effective.originalLeadingSpaces, columns: columns),
            match.depth == effective.block.depth
          {
            isValidContinuation = true
          } else {
            isValidContinuation = false
          }
          if !isValidContinuation {
            effective = LineContent(
              text: line.text, spans: line.spans, block: line.block,
              linkReferences: line.linkReferences, inlineDelimiters: line.inlineDelimiters,
              inlineSources: line.inlineSources, inlineLinkFormats: line.inlineLinkFormats)
          }
        } else if fenceOpen == nil, protectedBlock == nil, !columns.isEmpty,
          effective.block.quote == listQuote, hasParagraphContent(effective.text),
          effective.originalParagraphIndent != nil
        {
          let stripped = stripQuotes(Array(original.utf16), limit: effective.block.quote)
          let leading = leadingColumns(of: stripped.rest, startColumn: stripped.column)
          let parentColumn = columns.last(where: { $0 <= leading }) ?? 0
          let wouldBeCode =
            leading >= BlockSyntax.indentedCodeWidth(parentColumn: parentColumn)
            && (context == nil || context?.quote != effective.block.quote)
          if !wouldBeCode, listContinuationMatch(leadingColumns: leading, columns: columns) != nil,
            !(original.utf8.contains(0x5B) && original.utf8.contains(0x3A)
              && rawReferences().isDefinitionLine(index))
          {
            effective = LineContent(
              text: line.text, spans: line.spans, block: line.block,
              linkReferences: line.linkReferences, inlineDelimiters: line.inlineDelimiters,
              inlineSources: line.inlineSources, inlineLinkFormats: line.inlineLinkFormats)
          }
        }
        if effective.original != nil {
          if effective.originalQuote < effective.block.quote {
            let canLazyContinue =
              context != nil && context?.quote == effective.block.quote
              && effective.originalParagraphIndent != nil
            if !canLazyContinue {
              effective = LineContent(
                text: line.text, spans: line.spans, block: line.block,
                linkReferences: line.linkReferences, inlineDelimiters: line.inlineDelimiters,
                inlineSources: line.inlineSources, inlineLinkFormats: line.inlineLinkFormats)
            }
          } else if mayStartListMarker(original) || mayStartIndentedCode(original) {
            let parsed = BlockSyntax.parse(
              Array(original.utf16), fence: nil, continuingParagraphIn: context,
              listColumns: columns, listQuote: listQuote)
            if parsed.kind.isList || parsed.kind == .rule
              || (parsed.kind == .code && !effective.block.isListContinuation)
            {
              effective = LineContent(
                text: line.text, spans: line.spans, block: line.block,
                linkReferences: line.linkReferences, inlineDelimiters: line.inlineDelimiters,
                inlineSources: line.inlineSources, inlineLinkFormats: line.inlineLinkFormats)
            }
          }
        }
      }
      if let original = effective.original, case .heading = effective.block.kind,
        isMultilineSetextOriginal(original)
      {
        let wouldLazyContinue =
          inserted[index] == nil
          && paragraph.map { effective.block.quote < $0.quote } == true
        let wouldBeTableRow =
          inserted[index] == nil && index > 0 && lines[index - 1].block.kind.isTable
          && lines[index - 1].block.quote == effective.block.quote
        if wouldLazyContinue || wouldBeTableRow {
          effective = LineContent(
            text: line.text, spans: line.spans, block: line.block,
            linkReferences: line.linkReferences, inlineDelimiters: line.inlineDelimiters,
            inlineSources: line.inlineSources, inlineLinkFormats: line.inlineLinkFormats)
        }
      }
      if fenceOpen == nil, protectedBlock == nil, line.block.kind == .rule,
        isPreviousSetextCandidate, previousSetextQuote == line.block.quote,
        inserted[index] == nil
      {
        let isSetextUnderline: Bool
        if let original = effective.original {
          isSetextUnderline =
            BlockSyntax.setextHeadingUnderline(Array(original.utf16))?.quote == line.block.quote
        } else {
          isSetextUnderline = true
        }
        if isSetextUnderline,
          !exportedDefinitions.isDefinitionLine(at: index - 1, in: printed, inserted: inserted)
        {
          hasEditedLine = true
          let prefix = BlockSyntax.prefix(for: line.block, indent: 0, isEmpty: true)
          printed.append(.units(prefix + Array("***".utf16)))
          isPreviousSetextCandidate = false
          continue
        }
      }
      if let original = effective.original {
        var hasOpenedProtectedBlock = false
        if fenceOpen == nil, protectedBlock == nil, effective.block.kind == .paragraph,
          effective.spans.isEmpty
        {
          let hasProtectedPrefix = mayOpenProtectedBlock(original)
          if shouldBuildLineMap, hasProtectedPrefix, mayStartMathOrObsidianComment(original) {
            hasProtectedBlockRisk = true
          }
          if hasProtectedPrefix {
            let content = stripQuotes(Array(original.utf16), limit: effective.block.quote).rest
            if let opened = openingProtectedBlock(
              for: content, quote: effective.block.quote,
              hasClosingMath: {
                hasClosingMathLine(in: lines, after: index, quote: effective.block.quote)
              },
              hasClosingObsidianComment: {
                hasClosingObsidianCommentLine(
                  in: lines, after: index, quote: effective.block.quote)
              })
            {
              let canKeepOpen =
                !(effective.block.hardBreak != .none && continuesParagraphAfter(index, in: lines))
                && (opened.closesOnSameLine || opened.kind == .htmlUntilBlank
                  || hasOnlyPlainProtectedLinesUntilClose(
                    opened.kind, in: lines, after: index, quote: effective.block.quote))
              if canKeepOpen {
                hasOpenedProtectedBlock = true
                if !opened.closesOnSameLine {
                  protectedBlock = ProtectedBlock(kind: opened.kind, quote: effective.block.quote)
                }
              } else {
                effective = LineContent(
                  text: line.text, spans: line.spans, block: line.block,
                  linkReferences: line.linkReferences, inlineDelimiters: line.inlineDelimiters,
                  inlineSources: line.inlineSources, inlineLinkFormats: line.inlineLinkFormats)
              }
            } else if effective.originalParagraphIndent == nil, hasParagraphContent(effective.text)
            {
              let parsed = InlineParser.parse(content)
              if parsed.text != effective.text
                || InlinePrinter.canonicalSpans(parsed.spans, text: parsed.text) != effective.spans
              {
                effective = LineContent(
                  text: line.text, spans: line.spans, block: line.block,
                  linkReferences: line.linkReferences, inlineDelimiters: line.inlineDelimiters,
                  inlineSources: line.inlineSources, inlineLinkFormats: line.inlineLinkFormats)
              }
            }
          } else if effective.originalParagraphIndent == nil, hasParagraphContent(effective.text) {
            let content = stripQuotes(Array(original.utf16), limit: effective.block.quote).rest
            let parsed = InlineParser.parse(content)
            if parsed.text != effective.text
              || InlinePrinter.canonicalSpans(parsed.spans, text: parsed.text) != effective.spans
            {
              effective = LineContent(
                text: line.text, spans: line.spans, block: line.block,
                linkReferences: line.linkReferences, inlineDelimiters: line.inlineDelimiters,
                inlineSources: line.inlineSources, inlineLinkFormats: line.inlineLinkFormats)
            }
          }
        }
        if fenceOpen == nil, protectedBlock == nil, !hasOpenedProtectedBlock,
          effective.block.kind == .paragraph, let preserved = effective.original
        {
          if effective.block.hardBreak != .none {
            if !continuesParagraphAfter(index, in: lines) {
              effective = LineContent(
                text: line.text, spans: line.spans, block: line.block,
                linkReferences: line.linkReferences, inlineDelimiters: line.inlineDelimiters,
                inlineSources: line.inlineSources, inlineLinkFormats: line.inlineLinkFormats)
            }
          } else if preserved.utf8.last == 0x5C, continuesParagraphAfter(index, in: lines) {
            let stripped = stripQuotes(Array(preserved.utf16), limit: effective.block.quote).rest
            if trailingBackslashCount(in: stripped) % 2 == 1,
              !isRawDefinitionPair(at: index),
              !isInsideOriginalMultilineCodeSpan(at: index, in: lines)
            {
              effective = LineContent(
                text: line.text, spans: line.spans, block: line.block,
                linkReferences: line.linkReferences, inlineDelimiters: line.inlineDelimiters,
                inlineSources: line.inlineSources, inlineLinkFormats: line.inlineLinkFormats)
            }
          }
        }
        if let preserved = effective.original {
          var preservedIndent = listIndent
          if fenceOpen == nil, protectedBlock == nil, effective.block.kind == .paragraph,
            effective.block.isListContinuation, effective.block.depth < columns.count
          {
            preservedIndent = columns[effective.block.depth]
            continuationIndents[index] = preservedIndent
            if columns.count > effective.block.depth + 1 {
              columns.removeSubrange((effective.block.depth + 1)...)
            }
          }
          if fenceOpen == nil, protectedBlock == nil, !hasOpenedProtectedBlock,
            effective.block.kind == .paragraph, isPreviousSetextCandidate,
            previousSetextQuote == effective.block.quote, inserted[index] == nil,
            mayBeSetextUnderline(preserved),
            let escaped = escapeSetextUnderlineIfNeeded(
              Array(preserved.utf16), quote: effective.block.quote,
              isPreviousLinkRefDef: {
                exportedDefinitions.isDefinitionLine(
                  at: index - 1, in: printed, inserted: inserted)
              })
          {
            hasEditedLine = true
            printed.append(.units(escaped))
            paragraphRunEligible[index] = hasParagraphContent(effective.text)
            trackColumns(line: line, columns: &columns)
            isPreviousSetextCandidate = hasParagraphContent(effective.text)
            previousSetextQuote = effective.block.quote
            continue
          }
          if fenceOpen == nil, protectedBlock == nil, !effective.block.kind.isVerbatim,
            effective.block.kind != .rule,
            !(effective.block.kind.isTable && !effective.block.kind.isTableCells),
            !effective.block.kind.isAlert, containsASCIIByte(0x5B, in: preserved)
          {
            bracketLines.append((index, preservedIndent, true))
          }
          let printedItem = PrintedLine.original(preserved)
          printed.append(printedItem)
          if shouldBuildLineMap {
            lineIndents[index] = preservedIndent
            if fenceOpen == nil, protectedBlock == nil, !wasAfterProtectedBlock,
              !hasOpenedProtectedBlock, inserted[index] == nil,
              !(index > 0 && lines[index - 1].block.kind.isTable),
              !effective.block.isListContinuation, effective.block.hardBreak == .none,
              effective.literalContext == .none,
              effective.originalQuote == effective.block.quote,
              !printedItem.containsPipe, !printedItem.containsBacktick,
              !effective.spans.contains(where: { $0.style == .code })
            {
              switch effective.block.kind {
              case .paragraph:
                if effective.originalParagraphIndent == 0, hasParagraphContent(effective.text),
                  let firstByte = firstNonQuoteByte(preserved, quoteLimit: effective.block.quote),
                  firstByte != 0x20, firstByte != 0x09
                {
                  lineEligible[index] = true
                }
              case .heading:
                if !isMultilineSetextOriginal(preserved) {
                  lineEligible[index] = true
                }
              case .bullet, .ordered:
                let width = BlockSyntax.markerWidth(effective.block.kind)
                if effective.originalLeadingSpaces == preservedIndent,
                  effective.originalContentColumn == preservedIndent + width,
                  effective.block.kind.task != nil
                    || (effective.originalParagraphIndent != nil
                      && hasParagraphContent(effective.text))
                {
                  lineEligible[index] = true
                }
              default:
                break
              }
            }
          }
          paragraphRunEligible[index] =
            fenceOpen == nil && protectedBlock == nil && !hasOpenedProtectedBlock
            && effective.block.kind == .paragraph
            && (hasParagraphContent(effective.text) || effective.block.hardBreak == .backslash
              || effective.originalParagraphIndent != nil)
          if fenceOpen == nil, protectedBlock == nil, effective.block.kind == .paragraph,
            !effective.block.isListContinuation, !columns.isEmpty,
            let first = firstNonQuoteByte(preserved, quoteLimit: effective.block.quote),
            first != 0x20 && first != 0x09
          {
            columns.removeAll()
          }
          trackColumns(line: line, columns: &columns)
          isPreviousSetextCandidate =
            fenceOpen == nil && protectedBlock == nil && !hasOpenedProtectedBlock
            && effective.block.kind == .paragraph && hasParagraphContent(effective.text)
          previousSetextQuote = effective.block.quote
          continue
        }
      }
      hasEditedLine = true
      let continuationIndent: Int?
      if fenceOpen == nil, protectedBlock == nil, effective.block.kind == .paragraph,
        effective.block.isListContinuation, hasParagraphContent(effective.text),
        effective.block.quote == listQuote, effective.block.depth < columns.count
      {
        continuationIndent = columns[effective.block.depth]
      } else {
        continuationIndent = nil
      }
      if shouldBuildLineMap, fenceOpen == nil, protectedBlock == nil,
        effective.block.kind == .paragraph, mayStartMathOrObsidianComment(effective.text)
      {
        hasProtectedBlockRisk = true
      }
      if fenceOpen == nil, protectedBlock == nil, continuationIndent == nil,
        effective.block.kind == .paragraph, effective.spans.isEmpty,
        let opened = openingProtectedBlock(
          for: effective.text, quote: effective.block.quote,
          hasClosingMath: {
            hasClosingMathLine(in: lines, after: index, quote: effective.block.quote)
          },
          hasClosingObsidianComment: {
            hasClosingObsidianCommentLine(in: lines, after: index, quote: effective.block.quote)
          })
      {
        let canKeepOpen =
          !(effective.block.hardBreak != .none && continuesParagraphAfter(index, in: lines))
          && (opened.closesOnSameLine || opened.kind == .htmlUntilBlank
            || hasOnlyPlainProtectedLinesUntilClose(
              opened.kind, in: lines, after: index, quote: effective.block.quote))
        if canKeepOpen {
          let prefix = BlockSyntax.prefix(
            for: effective.block, indent: 0, isEmpty: effective.text.isEmpty)
          printed.append(.units(prefix + effective.text))
          if !opened.closesOnSameLine {
            protectedBlock = ProtectedBlock(kind: opened.kind, quote: effective.block.quote)
          }
          columns.removeAll()
          listQuote = effective.block.quote
          isPreviousSetextCandidate = false
          continue
        }
        if shouldBuildLineMap {
          hasProtectedBlockRisk = true
        }
        let openerUnit: UInt16
        switch opened.kind {
        case .mathBlock: openerUnit = 0x24
        case .obsidianComment: openerUnit = 0x25
        default: openerUnit = 0x3C
        }
        if let openerOffset = effective.text.firstIndex(of: openerUnit) {
          let prefix = BlockSyntax.prefix(
            for: effective.block, indent: 0, isEmpty: effective.text.isEmpty)
          var escaped = MarkdownLine.printBody(effective) ?? effective.text
          if let escapedOffset = escaped.firstIndex(of: openerUnit), escapedOffset == openerOffset {
            escaped.insert(0x5C, at: escapedOffset)
          }
          let hasContinuingParagraph = continuesParagraphAfter(index, in: lines)
          let output = applyHardBreakSuffix(
            prefix + escaped, for: effective, continuesParagraph: hasContinuingParagraph)
          if output.contains(0x5B) || !effective.linkReferences.isEmpty {
            bracketLines.append((index, 0, false))
          }
          printed.append(.units(output))
          paragraphRunEligible[index] =
            hasParagraphContent(effective.text) || effective.block.hardBreak == .backslash
          columns.removeAll()
          listQuote = effective.block.quote
          isPreviousSetextCandidate = hasParagraphContent(effective.text)
          previousSetextQuote = effective.block.quote
          continue
        }
      }
      let depth = line.block.depth
      var indent = 0
      var markerPadding = 0
      if line.block.kind.isList {
        indent = listIndent
        if columns.count > depth { columns.removeSubrange(depth...) }
        while columns.count < depth { columns.append(columns.last ?? 0) }
        let width = BlockSyntax.markerWidth(line.block.kind)
        let extra = line.originalContentColumn - line.originalLeadingSpaces - width
        if (1...3).contains(extra), !line.isEmpty {
          markerPadding = extra
        }
        columns.append(indent + width + markerPadding)
      } else if let parentCol = continuationIndent {
        indent = parentCol
        continuationIndents[index] = parentCol
        if columns.count > depth + 1 { columns.removeSubrange((depth + 1)...) }
      } else if effective.block.kind == .paragraph, effective.block.isListContinuation {
        effective = LineContent(
          text: effective.text, spans: effective.spans,
          block: BlockStyle(
            kind: .paragraph, depth: 0, quote: effective.block.quote,
            hardBreak: effective.block.hardBreak, isListContinuation: false),
          linkReferences: effective.linkReferences, inlineDelimiters: effective.inlineDelimiters,
          inlineSources: effective.inlineSources, inlineLinkFormats: effective.inlineLinkFormats)
        if hasParagraphContent(effective.text) {
          columns.removeAll()
        }
      }
      var output: [UInt16]
      if fenceOpen == nil, effective.block.kind == .code, effective.text.isEmpty {
        output = BlockSyntax.prefix(
          for: BlockStyle(quote: effective.block.quote), indent: 0, isEmpty: true)
      } else if fenceOpen == nil, protectedBlock == nil, effective.block.kind == .paragraph,
        !effective.block.isListContinuation, effective.spans.isEmpty,
        inserted[index] != nil || paragraph == nil || paragraph?.quote != effective.block.quote,
        let definitionCandidate = LinkReferenceTable.plainDefinitionCandidate(for: effective)
      {
        output =
          BlockSyntax.prefix(
            for: effective.block, indent: indent, isEmpty: effective.text.isEmpty)
          + definitionCandidate
      } else if let parentCol = continuationIndent {
        let isContinuing =
          inserted[index] == nil && paragraph != nil && paragraph?.quote == effective.block.quote
        output = MarkdownLine.print(
          effective, indent: 0, verbatimIndent: 0, attachmentAdapters: attachmentAdapters)
        output = applyListContinuationIndent(
          output, indent: parentCol, quote: effective.block.quote, isContinuing: isContinuing,
          hasClosingMath: {
            hasClosingMathLine(in: lines, after: index, quote: effective.block.quote)
          },
          hasClosingObsidianComment: {
            hasClosingObsidianCommentLine(in: lines, after: index, quote: effective.block.quote)
          })
      } else {
        output = MarkdownLine.print(
          effective, indent: indent, verbatimIndent: verbatimIndent,
          attachmentAdapters: attachmentAdapters)
        if markerPadding > 0 {
          let markerEnd =
            effective.block.quote * 2 + indent + BlockSyntax.markerWidth(effective.block.kind)
          if markerEnd <= output.count {
            output.insert(contentsOf: repeatElement(0x20, count: markerPadding), at: markerEnd)
          }
        }
        if fenceOpen == nil, protectedBlock == nil, effective.block.kind == .paragraph,
          !effective.block.isListContinuation, hasParagraphContent(effective.text),
          !columns.isEmpty, effective.block.quote == listQuote
        {
          let stripped = stripQuotes(output, limit: effective.block.quote)
          let leading = leadingColumns(of: stripped.rest, startColumn: stripped.column)
          if listContinuationMatch(leadingColumns: leading, columns: columns) != nil {
            let prefixLength = output.count - stripped.rest.count
            if let first = stripped.rest.first, first == 0x20 || first == 0x09 {
              let entity = first == 0x20 ? "&#32;" : "&#9;"
              output =
                Array(output[..<prefixLength]) + Array(entity.utf16)
                + Array(stripped.rest.dropFirst())
              columns.removeAll()
            }
          }
        }
      }
      if fenceOpen == nil, protectedBlock == nil, effective.block.kind == .paragraph,
        !effective.spans.isEmpty
      {
        let stripped = stripQuotes(output, limit: effective.block.quote)
        if openingProtectedBlock(
          for: stripped.rest, quote: effective.block.quote,
          hasClosingMath: {
            hasClosingMathLine(in: lines, after: index, quote: effective.block.quote)
          },
          hasClosingObsidianComment: {
            hasClosingObsidianCommentLine(in: lines, after: index, quote: effective.block.quote)
          }) != nil
        {
          let prefixLength = output.count - stripped.rest.count
          var first = prefixLength
          while first < output.count, output[first] == 0x20 { first += 1 }
          if first < output.count {
            output.insert(0x5C, at: first)
          }
        }
      }
      if fenceOpen == nil, protectedBlock == nil, effective.block.kind == .paragraph,
        isPreviousSetextCandidate, previousSetextQuote == effective.block.quote,
        inserted[index] == nil,
        let escaped = escapeSetextUnderlineIfNeeded(
          output, quote: effective.block.quote,
          isPreviousLinkRefDef: {
            exportedDefinitions.isDefinitionLine(at: index - 1, in: printed, inserted: inserted)
          })
      {
        output = escaped
      }
      if fenceOpen == nil, protectedBlock == nil, effective.block.kind == .paragraph {
        let hasContinuingParagraph = continuesParagraphAfter(index, in: lines)
        output = applyHardBreakSuffix(
          output, for: effective, continuesParagraph: hasContinuingParagraph)
        output = escapeAlertHeaderIfNeeded(output, block: effective.block)
      }
      if fenceOpen == nil, protectedBlock == nil, !effective.block.kind.isVerbatim,
        effective.block.kind != .rule,
        !(effective.block.kind.isTable && !effective.block.kind.isTableCells),
        !effective.block.kind.isAlert, output.contains(0x5B) || !effective.linkReferences.isEmpty
      {
        bracketLines.append((index, indent, false))
      }
      let printedItem = PrintedLine.units(output)
      printed.append(printedItem)
      if shouldBuildLineMap {
        lineIndents[index] = indent
        if fenceOpen == nil, protectedBlock == nil, !wasAfterProtectedBlock,
          inserted[index] == nil,
          !(index > 0 && lines[index - 1].block.kind.isTable),
          !effective.block.isListContinuation, effective.block.hardBreak == .none,
          effective.literalContext == .none, markerPadding == 0,
          !printedItem.containsPipe, !printedItem.containsBacktick,
          !effective.spans.contains(where: { $0.style == .code })
        {
          switch effective.block.kind {
          case .paragraph:
            if hasParagraphContent(effective.text),
              let firstText = effective.text.first, firstText != 0x20, firstText != 0x09
            {
              let stripped = stripQuotes(output, limit: effective.block.quote).rest
              if let firstPrinted = stripped.first, firstPrinted != 0x20, firstPrinted != 0x09 {
                lineEligible[index] = true
              }
            }
          case .heading:
            lineEligible[index] = true
          case .bullet, .ordered:
            if effective.block.kind.task != nil || hasParagraphContent(effective.text) {
              lineEligible[index] = true
            }
          default:
            break
          }
        }
      }
      if fenceOpen == nil, protectedBlock == nil, effective.block.kind == .paragraph,
        !effective.block.isListContinuation, !columns.isEmpty
      {
        let stripped = stripQuotes(output, limit: effective.block.quote).rest
        if let first = stripped.first, first != 0x20 && first != 0x09 {
          columns.removeAll()
        }
      }
      paragraphRunEligible[index] =
        fenceOpen == nil && protectedBlock == nil && effective.block.kind == .paragraph
        && (hasParagraphContent(effective.text) || effective.block.hardBreak == .backslash)
      isPreviousSetextCandidate =
        fenceOpen == nil && protectedBlock == nil && effective.block.kind == .paragraph
        && hasParagraphContent(effective.text)
      previousSetextQuote = effective.block.quote
    }
    for index in lines.indices.dropLast()
    where paragraphRunEligible[index] && paragraphRunEligible[index + 1]
      && inserted[index + 1] == nil
      && lines[index].block.quote == lines[index + 1].block.quote
      && printed[index].containsPipe && printed[index + 1].containsPipe
    {
      let firstUnits = printed[index].toUnits()
      let secondUnits = printed[index + 1].toUnits()
      let header = BlockSyntax.parse(firstUnits, fence: nil)
      let delimiter = BlockSyntax.parse(secondUnits, fence: nil)
      guard let cells = TableSyntax.cells(BlockSyntax.trim(header.content)),
        let alignments = TableSyntax.delimiter(BlockSyntax.trim(delimiter.content)),
        cells.count == alignments.count
      else { continue }
      var escaped: [UInt16] = []
      escaped.reserveCapacity(secondUnits.count + 4)
      for unit in secondUnits {
        if unit == 0x7C { escaped.append(0x5C) }
        escaped.append(unit)
      }
      printed[index + 1] = .units(escaped)
    }
    var exportedReferences = LinkReferenceTable.empty
    if hasEditedLine, !bracketLines.isEmpty {
      var printedUnits: [[UInt16]]?
      if printed.contains(where: \.hasReferenceDefinitionCandidate) {
        let units = printed.map { $0.toUnits() }
        printedUnits = units
        exportedReferences = LinkReferenceTable.collect(units)
      }
      let shouldCheckAll = !exportedReferences.isEmpty
      let hasPreservedReferenceLink =
        !shouldCheckAll
        && bracketLines.contains { candidate in
          candidate.isOriginal && mayHaveReferenceLink(lines[candidate.index])
        }
      if shouldCheckAll || hasPreservedReferenceLink {
        for (index, indent, isOriginal) in bracketLines {
          let line = lines[index]
          if !shouldCheckAll, isOriginal, !mayHaveReferenceLink(line) { continue }
          if exportedReferences.isDefinitionLine(index) { continue }
          let lineUnits = printedUnits?[index] ?? printed[index].toUnits()
          let lineReferences = exportedReferences
          let expectedSpans = resolvedSpans(for: line, references: lineReferences)
          let needsReferenceReprint =
            !isOriginal && hasResolvableLinkReference(in: line, references: lineReferences)
          if line.block.kind.isTableCells {
            let syntax = BlockSyntax.parse(lineUnits, fence: nil)
            let body = BlockSyntax.trim(syntax.content)
            let rawCells = TableSyntax.cells(body) ?? [body]
            let columnCount = TableSyntax.cellRanges(line.text).count
            let targetLine =
              (!isOriginal && rawCells.count != columnCount)
              ? TableSyntax.normalizedRow(line, columnCount: rawCells.count) : line
            let targetExpectedSpans = resolvedSpans(for: targetLine, references: lineReferences)
            let targetColumnCount = TableSyntax.cellRanges(targetLine.text).count
            let parsedCells = TableSyntax.normalizedCells(rawCells, columnCount: targetColumnCount)
            let reparsed = TableSyntax.rowContent(parsedCells, references: lineReferences)
            let reparsedSpans = LineContent.canonical(
              reparsed.spans, text: reparsed.text, block: targetLine.block)
            if needsReferenceReprint || reparsed.text != targetLine.text
              || reparsedSpans != targetExpectedSpans
            {
              let rewritten = LineContent(
                text: targetLine.text, spans: targetExpectedSpans, block: targetLine.block,
                linkReferences: targetLine.linkReferences,
                inlineDelimiters: targetLine.inlineDelimiters,
                inlineSources: targetLine.inlineSources,
                inlineLinkFormats: targetLine.inlineLinkFormats)
              printed[index] = .units(
                MarkdownLine.print(
                  rewritten, indent: 0, verbatimIndent: 0, references: lineReferences))
            }
            continue
          }
          let listColumns = line.block.kind.isList ? [indent] : []
          let contentUnits: [UInt16]
          if isOriginal, case .heading = line.block.kind,
            let firstLine = firstPhysicalLineIfMultiline(lineUnits)
          {
            contentUnits = BlockSyntax.trim(stripQuotes(firstLine, limit: line.block.quote).rest)
          } else if line.block.kind == .paragraph, line.block.isListContinuation,
            continuationIndents[index] > 0
          {
            let stripped = stripQuotes(lineUnits, limit: line.block.quote)
            contentUnits = stripLeadingColumns(
              stripped.rest, count: continuationIndents[index], startColumn: stripped.column)
          } else {
            let syntax = BlockSyntax.parse(
              lineUnits, fence: nil, continuingParagraphIn: nil,
              listColumns: listColumns, listQuote: line.block.quote)
            contentUnits = syntax.content
          }
          let parsedContent: [UInt16]
          if line.block.kind == .paragraph, line.block.hardBreak != .none {
            parsedContent = extractHardBreak(from: contentUnits).content
          } else {
            parsedContent = contentUnits
          }
          let parsed = InlineParser.parse(parsedContent, references: lineReferences)
          if needsReferenceReprint || parsed.text != line.text
            || InlinePrinter.canonicalSpans(parsed.spans, text: parsed.text) != expectedSpans
          {
            let rewritten = LineContent(
              text: line.text, spans: expectedSpans, block: line.block,
              linkReferences: line.linkReferences, inlineDelimiters: line.inlineDelimiters,
              inlineSources: line.inlineSources, inlineLinkFormats: line.inlineLinkFormats)
            let hasContinuingParagraph = continuesParagraphAfter(index, in: lines)
            let contIndent = continuationIndents[index]
            if isOriginal || needsReferenceReprint {
              var standard = MarkdownLine.print(
                rewritten, indent: contIndent > 0 ? 0 : indent, verbatimIndent: 0,
                references: lineReferences)
              if contIndent > 0 {
                standard = insertIndent(
                  contIndent, afterQuote: rewritten.block.quote, in: standard)
              }
              if rewritten.block.kind == .paragraph {
                standard = escapeAlertHeaderIfNeeded(standard, block: rewritten.block)
              }
              let reparsedContent: [UInt16]
              if contIndent > 0 {
                let stripped = stripQuotes(standard, limit: rewritten.block.quote)
                reparsedContent = stripLeadingColumns(
                  stripped.rest, count: contIndent, startColumn: stripped.column)
              } else {
                reparsedContent =
                  BlockSyntax.parse(
                    standard, fence: nil, continuingParagraphIn: nil,
                    listColumns: listColumns, listQuote: line.block.quote
                  ).content
              }
              let reparsed = InlineParser.parse(reparsedContent, references: lineReferences)
              let becameDefinition =
                rewritten.block.kind == .paragraph
                && LinkReferenceTable.collect([standard]).isDefinitionLine(0)
              if !becameDefinition, reparsed.text == line.text,
                InlinePrinter.canonicalSpans(reparsed.spans, text: reparsed.text) == expectedSpans
              {
                printed[index] = .units(
                  applyHardBreakSuffix(
                    standard, for: rewritten, continuesParagraph: hasContinuingParagraph))
                continue
              }
            }
            let body =
              MarkdownLine.printBody(rewritten, references: lineReferences) { candidate in
                let reparsed = InlineParser.parse(candidate, references: lineReferences)
                return reparsed.text == rewritten.text
                  && InlinePrinter.canonicalSpans(reparsed.spans, text: reparsed.text)
                    == rewritten.spans
              }
              ?? InlinePrinter.print(
                text: rewritten.text, spans: rewritten.spans, escaping: .everything,
                italic: .asterisk)
            let prefix = BlockSyntax.prefix(
              for: rewritten.block, indent: contIndent > 0 ? 0 : indent,
              isEmpty: rewritten.text.isEmpty)
            let indentedPrefix =
              contIndent > 0 ? prefix + [UInt16](repeating: 0x20, count: contIndent) : prefix
            printed[index] = .units(
              applyHardBreakSuffix(
                indentedPrefix + body, for: rewritten, continuesParagraph: hasContinuingParagraph))
          }
        }
      }
    }
    verifyMultilineCodeSpans(
      lines: lines, printed: &printed, inserted: inserted,
      paragraphRunEligible: paragraphRunEligible, continuationIndents: continuationIndents,
      lineEligible: &lineEligible)
    let hasLeadingBOM = lines.first?.hasLeadingBOM == true
    for index in printed.indices {
      if case .units(let units) = printed[index] {
        printed[index] = .original(String(decoding: units, as: UTF16.self))
      }
    }
    var renderedInserted: [Int: [String]] = [:]
    if !inserted.isEmpty {
      renderedInserted.reserveCapacity(inserted.count)
      for (key, extras) in inserted {
        renderedInserted[key] = extras.map { String(decoding: $0, as: UTF16.self) }
      }
    }
    var totalBytes = hasLeadingBOM ? 3 : 0
    for index in printed.indices {
      let separator = index > 0 ? (lines[index - 1].originalLineEnding ?? lineEnding) : lineEnding
      let separatorBytes = separator == .crlf ? 2 : 1
      if index > 0 { totalBytes += separatorBytes }
      if let extras = renderedInserted[index] {
        for extra in extras {
          totalBytes += extra.utf8.count + separatorBytes
        }
      }
      totalBytes += printed[index].utf8ByteCount
    }
    if shouldBuildLineMap {
      for insertedIndex in inserted.keys {
        if insertedIndex < lineEligible.count {
          lineEligible[insertedIndex] = false
        }
        if insertedIndex > 0, insertedIndex - 1 < lineEligible.count {
          lineEligible[insertedIndex - 1] = false
        }
      }
      var lineInfos: [ExportLineInfo] = []
      lineInfos.reserveCapacity(printed.count)
      let output = String(unsafeUninitializedCapacity: totalBytes) { destination in
        guard let base = destination.baseAddress else { return 0 }
        var offset = 0
        if hasLeadingBOM {
          base[0] = 0xEF
          base[1] = 0xBB
          base[2] = 0xBF
          offset = 3
        }
        for index in printed.indices {
          let separator =
            index > 0 ? (lines[index - 1].originalLineEnding ?? lineEnding) : lineEnding
          if index > 0 {
            offset += writeLineEnding(separator, to: base + offset)
          }
          if let extras = renderedInserted[index] {
            for extra in extras {
              offset += writeStringUTF8(extra, to: base + offset)
              offset += writeLineEnding(separator, to: base + offset)
            }
          }
          let start = offset
          if case .original(let string) = printed[index] {
            offset += writeStringUTF8(string, to: base + offset)
          }
          let end = offset
          lineInfos.append(
            ExportLineInfo(
              byteRange: start..<end, indent: lineIndents[index],
              isIncrementalEligible: lineEligible[index],
              effectiveLineEnding: lines[index].originalLineEnding ?? lineEnding))
        }
        return offset
      }
      let hasLinkReferences =
        !exportedReferences.isEmpty
        || printed.contains(where: \.hasReferenceDefinitionCandidate)
        || lines.contains(where: mayHaveReferenceLink)
      return ExportMapResult(
        output: output, lines: lineInfos, hasLeadingBOM: hasLeadingBOM,
        hasLinkReferences: hasLinkReferences, hasAttachments: hasAttachments,
        hasFrontmatterCandidateAtStart: hasFrontmatterCandidateAtStart,
        hasProtectedBlockRisk: hasProtectedBlockRisk)
    }
    let output = String(unsafeUninitializedCapacity: totalBytes) { destination in
      guard let base = destination.baseAddress else { return 0 }
      var offset = 0
      if hasLeadingBOM {
        base[0] = 0xEF
        base[1] = 0xBB
        base[2] = 0xBF
        offset = 3
      }
      for index in printed.indices {
        let separator =
          index > 0 ? (lines[index - 1].originalLineEnding ?? lineEnding) : lineEnding
        if index > 0 {
          offset += writeLineEnding(separator, to: base + offset)
        }
        if let extras = renderedInserted[index] {
          for extra in extras {
            offset += writeStringUTF8(extra, to: base + offset)
            offset += writeLineEnding(separator, to: base + offset)
          }
        }
        if case .original(let string) = printed[index] {
          offset += writeStringUTF8(string, to: base + offset)
        }
      }
      return offset
    }
    return ExportMapResult(
      output: output, lines: [], hasLeadingBOM: hasLeadingBOM,
      hasLinkReferences: false, hasAttachments: false,
      hasFrontmatterCandidateAtStart: false, hasProtectedBlockRisk: false)
  }

  private static func isAlertHeader(_ units: [UInt16]) -> Bool {
    AlertKind.parse(units) != nil || ObsidianCalloutHeader.parse(units)?.alertKind != nil
  }

  private static func escapeAlertHeaderIfNeeded(
    _ units: [UInt16], block: BlockStyle
  ) -> [UInt16] {
    guard block.kind == .paragraph, block.quote == 1, units.contains(0x5B) else { return units }
    let stripped = stripQuotes(units, limit: 1)
    guard isAlertHeader(stripped.rest),
      let bracketOffset = stripped.rest.firstIndex(of: 0x5B)
    else {
      return units
    }
    let prefixLength = units.count - stripped.rest.count
    var escaped = units
    escaped.insert(0x5C, at: prefixLength + bracketOffset)
    return escaped
  }

  private static func quotePrefix(_ quote: Int) -> [UInt16] {
    BlockSyntax.prefix(for: BlockStyle(quote: quote), indent: 0, isEmpty: false)
  }

  private static func separatorBefore(_ index: Int, in lines: [LineContent]) -> [UInt16]? {
    let line = lines[index]
    let previous = lines[index - 1]
    let quote = line.block.quote
    let blankInQuote = BlockSyntax.prefix(for: BlockStyle(quote: quote), indent: 0, isEmpty: true)
    if previous.block.kind.isTable, previous.block.quote == quote {
      if line.block.kind == .tableHeader || line.block.kind.isAttachment { return blankInQuote }
      if line.block.kind == .paragraph {
        let rawContent =
          line.original.map { stripQuotes(Array($0.utf16), limit: quote).rest } ?? line.text
        let hasContent =
          line.original != nil ? hasParagraphContent(rawContent) : hasPrintedContent(line)
        let interruptsHTML =
          line.spans.isEmpty && BlockSyntax.startsInterruptingHTMLBlock(rawContent)
        if hasContent, !interruptsHTML {
          return blankInQuote
        }
      }
    }
    if line.block.kind.isAlert, quote == 1, previous.block.quote > 0 { return [] }
    return nil
  }

  private static func continuingParagraph(
    after previous: LineContent?, columns: [Int]
  ) -> BlockSyntax.ParagraphContinuation? {
    guard let previous else { return nil }
    let quote = previous.block.quote
    if previous.original != nil {
      guard let rawIndent = previous.originalParagraphIndent else { return nil }
      if previous.block.kind.isList {
        guard let column = columns.last else { return nil }
        return .init(quote: quote, indent: column)
      }
      let indent = columns.last(where: { $0 <= rawIndent }) ?? 0
      return .init(quote: quote, indent: indent)
    }
    let indent: Int
    if previous.block.kind.isList {
      guard let column = columns.last,
        previous.block.kind.task != nil || hasPrintedContent(previous)
      else { return nil }
      indent = column
    } else {
      guard previous.block.kind == .paragraph else { return nil }
      let rawContent = previous.text
      guard hasPrintedContent(previous), !BlockSyntax.startsInterruptingHTMLBlock(rawContent)
      else { return nil }
      if previous.block.isListContinuation, previous.block.depth < columns.count {
        indent = columns[previous.block.depth]
      } else {
        let leadingSpaces = rawContent.prefix { $0 == 0x20 }.count
        indent = columns.last(where: { $0 <= leadingSpaces }) ?? 0
      }
    }
    return .init(quote: quote, indent: indent)
  }

  private static func listIndent(for style: BlockStyle, columns: [Int], listQuote: Int) -> Int {
    let depth = style.depth
    guard style.kind.isList, depth > 0 else { return 0 }
    if style.quote == listQuote, depth <= columns.count { return columns[depth - 1] }
    let base = style.quote == listQuote ? (columns.last ?? 0) : 0
    return min(depth * 2, base + 3)
  }

  private static func listDepth(forLeadingSpaces leadingSpaces: Int, columns: [Int]) -> Int {
    var count = columns.count
    while count > 0, leadingSpaces < columns[count - 1] {
      count -= 1
    }
    return count
  }

  private static func canPreserveOriginalList(
    _ line: LineContent, columns: [Int], listQuote: Int
  ) -> Bool {
    guard line.original != nil, line.block.kind.isList else { return false }
    let activeColumns = line.block.quote == listQuote ? columns : []
    let parentColumn = activeColumns.last(where: { $0 <= line.originalLeadingSpaces }) ?? 0
    guard line.originalLeadingSpaces - parentColumn <= 3 else { return false }
    return listDepth(forLeadingSpaces: line.originalLeadingSpaces, columns: activeColumns)
      == line.block.depth
  }

  private static func needsListSeparator(
    before line: LineContent, indent: Int, paragraph: BlockSyntax.ParagraphContinuation,
    usesOriginal: Bool
  ) -> Bool {
    if usesOriginal {
      return paragraph.contains(quote: line.originalQuote, indent: line.originalLeadingSpaces)
        && !BlockSyntax.listCanInterruptParagraph(
          line.block.kind, hasContent: line.originalParagraphIndent != nil)
    }
    return paragraph.contains(quote: line.block.quote, indent: indent)
      && !BlockSyntax.listCanInterruptParagraph(
        line.block.kind,
        hasContent: line.block.kind.task != nil || hasPrintedContent(line))
  }

  private static func hasPrintedContent(_ line: LineContent) -> Bool {
    if line.block.kind.isList {
      return !line.text.isEmpty || !line.spans.isEmpty
    }
    return !line.spans.isEmpty || hasParagraphContent(line.text)
  }

  private static func hasParagraphContent(_ units: [UInt16]) -> Bool {
    units.contains { $0 != 0x20 && $0 != 0x09 }
  }

  private static func wouldLazyContinueQuote(_ line: LineContent) -> Bool {
    if line.original != nil { return line.originalParagraphIndent != nil }
    return hasPrintedContent(line) && !BlockSyntax.startsInterruptingHTMLBlock(line.text)
  }

  private static func originalParagraphIndent(for syntax: LineSyntax) -> Int? {
    if syntax.kind.isList {
      return syntax.kind.task != nil || hasParagraphContent(syntax.content)
        ? syntax.contentColumn : nil
    }
    guard syntax.kind == .paragraph, hasParagraphContent(syntax.content),
      !BlockSyntax.startsInterruptingHTMLBlock(syntax.content)
    else { return nil }
    return syntax.content.prefix { $0 == 0x20 }.count
  }

  private static func mayStartListMarker(_ original: String) -> Bool {
    for byte in original.utf8 {
      if byte == 0x20 || byte == 0x09 || byte == 0x3E { continue }
      return byte == 0x2D || byte == 0x2A || byte == 0x2B || (0x30...0x39).contains(byte)
    }
    return false
  }

  private static func mayStartIndentedCode(_ original: String) -> Bool {
    var column = 0
    for byte in original.utf8 {
      if byte == 0x3E {
        column = 0
      } else if byte == 0x20 {
        column += 1
        if column >= 4 { return true }
      } else {
        return byte == 0x09
      }
    }
    return false
  }

  private static func trackColumns(line: LineContent, columns: inout [Int]) {
    guard line.block.kind.isList else { return }
    let depth = line.block.depth
    if columns.count > depth { columns.removeSubrange(depth...) }
    while columns.count < depth { columns.append(columns.last ?? 0) }
    columns.append(line.originalContentColumn)
  }

  private static func openingFenceIndent(_ line: LineContent) -> Int {
    line.original != nil ? line.originalLeadingSpaces : 0
  }

  private static func originalFenceCloses(
    _ line: LineContent, in context: FenceContext, listColumn: Int?
  ) -> Bool {
    guard let original = line.original else { return true }
    let syntax = BlockSyntax.parse(
      Array(original.utf16), fence: context, continuingParagraphIn: nil,
      listFenceColumn: listColumn)
    if case .fence = syntax.kind {
      return !syntax.isFenceOpen && syntax.quote == context.quote && syntax.content.isEmpty
    }
    return false
  }

  private static func originalCodeMatches(
    _ line: LineContent, in context: FenceContext, listColumn: Int?
  ) -> Bool {
    guard let original = line.original else { return true }
    let syntax = BlockSyntax.parse(
      Array(original.utf16), fence: context, continuingParagraphIn: nil,
      listFenceColumn: listColumn)
    return syntax.kind == .code && syntax.quote == context.quote && syntax.content == line.text
  }

  private static func originalIndentedCodeMatches(
    _ line: LineContent, isInteriorBlank: Bool, columns: [Int], listQuote: Int
  ) -> Bool {
    guard let original = line.original else { return true }
    let units = Array(original.utf16)
    if isInteriorBlank {
      let stripped = stripQuotes(units, limit: Int.max)
      return stripped.quote == line.block.quote && !hasParagraphContent(stripped.rest)
        && BlockSyntax.fencedCodeContent(
          stripped.rest,
          indent: BlockSyntax.indentedCodeWidth(parentColumn: columns.last ?? 0),
          startColumn: stripped.column) == line.text
    }
    let syntax = BlockSyntax.parse(
      units, fence: nil, continuingParagraphIn: nil,
      listColumns: columns, listQuote: listQuote)
    return syntax.kind == .code && syntax.quote == line.block.quote && syntax.content == line.text
  }

  private static func hasFollowingNonBlankIndentedCode(
    in lines: [LineContent], after index: Int, quote: Int
  ) -> Bool {
    guard index + 1 < lines.count else { return false }
    for next in (index + 1)..<lines.count {
      let candidate = lines[next]
      guard candidate.block.kind == .code, candidate.block.quote == quote else { return false }
      if hasParagraphContent(candidate.text) { return true }
    }
    return false
  }

  private static func splitPhysicalLines(_ units: [UInt16]) -> (
    lines: [(units: [UInt16], lineEnding: LineEnding?)], firstLineEnding: LineEnding?,
    hasLeadingBOM: Bool
  ) {
    let hasLeadingBOM = units.first == 0xFEFF
    var lines: [(units: [UInt16], lineEnding: LineEnding?)] = []
    var firstLineEnding: LineEnding?
    var start = 0
    var index = 0
    while index < units.count {
      let unit = units[index]
      if unit == 0x0A {
        if firstLineEnding == nil { firstLineEnding = .lf }
        lines.append((Array(units[start..<index]), .lf))
        index += 1
        start = index
      } else if unit == 0x0D {
        let isCRLF = index + 1 < units.count && units[index + 1] == 0x0A
        let ending: LineEnding = isCRLF ? .crlf : .cr
        if firstLineEnding == nil { firstLineEnding = ending }
        lines.append((Array(units[start..<index]), ending))
        index += isCRLF ? 2 : 1
        start = index
      } else {
        index += 1
      }
    }
    lines.append((Array(units[start...]), nil))
    return (lines, firstLineEnding, hasLeadingBOM)
  }

  private static func fencePlan(_ lines: [LineContent]) -> [Int: String] {
    var result: [Int: String] = [:]
    var openIndex: Int?
    var originalMarker = "```"
    var unit: Character = "`"
    var length = 3
    var neededAtIndent = 0
    var neededAtZero = 0
    var quote = 0
    var indent = 0
    var listColumn = 0
    func finish() {
      guard let open = openIndex else { return }
      let promotedLength = max(length, neededAtIndent + 1)
      let candidate = String(repeating: unit, count: promotedLength)
      if candidate != originalMarker {
        result[open] = String(repeating: unit, count: max(promotedLength, neededAtZero + 1))
      } else {
        result[open] = originalMarker
      }
      openIndex = nil
      listColumn = 0
    }
    for index in lines.indices {
      if openIndex != nil,
        leavesFenceContainer(lines[index], quote: quote, listColumn: listColumn)
      {
        finish()
      }
      switch lines[index].block.kind {
      case .fence(let current):
        if openIndex != nil {
          finish()
        } else {
          openIndex = index
          originalMarker = current
          unit = current.first ?? "`"
          if unit == "`", lines[index].text.contains(0x60) { unit = "~" }
          length = current.count
          neededAtIndent = 0
          neededAtZero = 0
          quote = lines[index].block.quote
          indent = openingFenceIndent(lines[index])
          listColumn = openingFenceListColumn(lines[index])
        }
      case .code:
        guard openIndex != nil else { continue }
        let body = [UInt16](repeating: 0x20, count: max(0, indent - listColumn)) + lines[index].text
        if let run = BlockSyntax.fenceRun(body),
          let runScalar = Unicode.Scalar(run.unit), Character(runScalar) == unit,
          run.hasOnlyTrailingWhitespace
        {
          neededAtIndent = max(neededAtIndent, run.length)
        }
        if let run = BlockSyntax.fenceRun(lines[index].text),
          let runScalar = Unicode.Scalar(run.unit), Character(runScalar) == unit,
          run.hasOnlyTrailingWhitespace
        {
          neededAtZero = max(neededAtZero, run.length)
        }
      default:
        if openIndex != nil { finish() }
      }
    }
    finish()
    return result
  }

  private static func openingProtectedBlock(
    for content: [UInt16], quote: Int,
    hasClosingMath: () -> Bool,
    hasClosingObsidianComment: () -> Bool
  ) -> (kind: ProtectedBlockKind, closesOnSameLine: Bool)? {
    var start = 0
    while start < content.count, start < 3, content[start] == 0x20 { start += 1 }
    guard start < content.count else { return nil }
    let first = content[start]
    if first == 0x24, isMathFenceLine(content) {
      return hasClosingMath() ? (.mathBlock, false) : nil
    }
    if first == 0x25, start + 1 < content.count, content[start + 1] == 0x25 {
      if containsDoublePercent(content, from: start + 2) { return nil }
      return hasClosingObsidianComment() ? (.obsidianComment, false) : nil
    }
    guard first == 0x3C else { return nil }
    let line = String(decoding: content[start...], as: UTF16.self)
    let lower = line.lowercased()
    for tag in ["script", "pre", "style", "textarea"] where lower.hasPrefix("<\(tag)") {
      let rest = lower.dropFirst(tag.count + 1)
      if rest.isEmpty || rest.first == " " || rest.first == "\t" || rest.first == ">" {
        return (.htmlType1(tag: tag), lower.contains("</\(tag)>"))
      }
    }
    if line.hasPrefix("<!--") {
      let closes =
        line.contains("-->") || line.hasPrefix("<!-->") || line.hasPrefix("<!--->")
      return (.htmlComment, closes)
    }
    if line.hasPrefix("<?") {
      return (.htmlProcessing, line.contains("?>"))
    }
    if line.hasPrefix("<![CDATA[") {
      return (.htmlCDATA, line.contains("]]>"))
    }
    if line.hasPrefix("<!"), let next = line.dropFirst(2).first, next.isASCII, next.isUppercase {
      return (.htmlDeclaration, line.contains(">"))
    }
    var name = lower.dropFirst()
    if name.hasPrefix("/") { name = name.dropFirst() }
    let tag = String(name.prefix { $0.isASCII && ($0.isLetter || $0.isNumber) })
    guard BlockSyntax.htmlBlockTags.contains(tag) else { return nil }
    let rest = name.dropFirst(tag.count)
    guard
      rest.isEmpty || rest.first == " " || rest.first == "\t" || rest.hasPrefix(">")
        || rest.hasPrefix("/>")
    else { return nil }
    return (.htmlUntilBlank, false)
  }

  private static func closesProtectedBlock(_ kind: ProtectedBlockKind, content: [UInt16]) -> Bool {
    switch kind {
    case .frontmatter:
      return FrontmatterBlock.isClosingDelimiter(content)
    case .htmlType1(let tag):
      return String(decoding: content, as: UTF16.self).lowercased().contains("</\(tag)>")
    case .htmlComment:
      return String(decoding: content, as: UTF16.self).contains("-->")
    case .htmlProcessing:
      return String(decoding: content, as: UTF16.self).contains("?>")
    case .htmlDeclaration:
      return content.contains(0x3E)
    case .htmlCDATA:
      return String(decoding: content, as: UTF16.self).contains("]]>")
    case .htmlUntilBlank:
      return false
    case .mathBlock:
      return isMathFenceLine(content)
    case .obsidianComment:
      return containsDoublePercent(content, from: 0)
    }
  }

  private static func isMathFenceLine(_ content: [UInt16]) -> Bool {
    var start = 0
    while start < content.count, start < 3, content[start] == 0x20 { start += 1 }
    guard start + 1 < content.count, content[start] == 0x24, content[start + 1] == 0x24 else {
      return false
    }
    var i = start + 2
    while i < content.count {
      if content[i] != 0x20 && content[i] != 0x09 { return false }
      i += 1
    }
    return true
  }

  private static func containsDoublePercent(_ content: [UInt16], from start: Int) -> Bool {
    var i = start
    while i + 1 < content.count {
      if content[i] == 0x25, content[i + 1] == 0x25 { return true }
      i += 1
    }
    return false
  }

  private static func hasClosingMathLine(
    in allUnits: [[UInt16]], after index: Int, quote: Int
  ) -> Bool {
    guard index + 1 < allUnits.count else { return false }
    for next in (index + 1)..<allUnits.count {
      let stripped = stripQuotes(allUnits[next], limit: quote)
      if stripped.quote < quote { return false }
      if isMathFenceLine(stripped.rest) { return true }
    }
    return false
  }

  private static func hasClosingObsidianCommentLine(
    in allUnits: [[UInt16]], after index: Int, quote: Int
  ) -> Bool {
    guard index + 1 < allUnits.count else { return false }
    for next in (index + 1)..<allUnits.count {
      let stripped = stripQuotes(allUnits[next], limit: quote)
      if stripped.quote < quote { return false }
      if containsDoublePercent(stripped.rest, from: 0) { return true }
    }
    return false
  }

  private static func protectedBlockBodyUnits(
    for line: LineContent, quote: Int
  ) -> [UInt16] {
    if let original = line.original {
      return stripQuotes(Array(original.utf16), limit: quote).rest
    }
    if line.block.quote <= quote {
      return line.text
    }
    let extraQuote = BlockStyle(quote: line.block.quote - quote)
    return BlockSyntax.prefix(for: extraQuote, indent: 0, isEmpty: line.text.isEmpty) + line.text
  }

  private static func hasClosingMathLine(
    in lines: [LineContent], after index: Int, quote: Int
  ) -> Bool {
    guard index + 1 < lines.count else { return false }
    for next in (index + 1)..<lines.count {
      let candidate = lines[next]
      if candidate.block.quote < quote { return false }
      guard candidate.block.kind == .paragraph, candidate.spans.isEmpty else { continue }
      let content = protectedBlockBodyUnits(for: candidate, quote: quote)
      if isMathFenceLine(content) { return true }
    }
    return false
  }

  private static func hasClosingObsidianCommentLine(
    in lines: [LineContent], after index: Int, quote: Int
  ) -> Bool {
    guard index + 1 < lines.count else { return false }
    for next in (index + 1)..<lines.count {
      let candidate = lines[next]
      if candidate.block.quote < quote { return false }
      let content =
        candidate.block.kind == .paragraph
        ? protectedBlockBodyUnits(for: candidate, quote: quote)
        : candidate.text
      if containsDoublePercent(content, from: 0) { return true }
    }
    return false
  }

  private static func hasFrontmatterBlock(in lines: [LineContent]) -> Bool {
    guard lines.count >= 3 else { return false }
    let firstUnits = lines[0].original.map { Array($0.utf16) } ?? lines[0].text
    guard FrontmatterBlock.isOpeningDelimiter(firstUnits) else { return false }
    var hasTopLevelKey = false
    for index in 1..<lines.count {
      let candidate = lines[index]
      guard candidate.block.kind == .paragraph, candidate.block.quote == 0, candidate.spans.isEmpty
      else {
        return false
      }
      let units = candidate.original.map { Array($0.utf16) } ?? candidate.text
      if FrontmatterBlock.isClosingDelimiter(units) {
        return hasTopLevelKey
      }
      if FrontmatterBlock.isTopLevelKeyLine(units) {
        hasTopLevelKey = true
      }
    }
    return false
  }

  private static func ruleAtStartWouldOpenFrontmatter(in lines: [LineContent]) -> Bool {
    guard lines.count >= 3 else { return false }
    if let original = lines[0].original, !FrontmatterBlock.isOpeningDelimiter(Array(original.utf16))
    {
      return false
    }
    var hasTopLevelKey = false
    for index in 1..<lines.count {
      let candidate = lines[index]
      let units: [UInt16]
      if let original = candidate.original {
        units = Array(original.utf16)
      } else if candidate.block.kind == .rule, candidate.block.quote == 0 {
        units = Array("---".utf16)
      } else {
        units = candidate.text
      }
      if FrontmatterBlock.isClosingDelimiter(units) {
        return hasTopLevelKey
      }
      if candidate.block.quote == 0, FrontmatterBlock.isTopLevelKeyLine(units) {
        hasTopLevelKey = true
      }
    }
    return false
  }

  private static func isMultilineSetextOriginal(_ original: String) -> Bool {
    original.utf8.contains(0x0A) || original.utf8.contains(0x0D)
  }

  private static func firstPhysicalLineIfMultiline(_ units: [UInt16]) -> [UInt16]? {
    guard let newlineIndex = units.firstIndex(where: { $0 == 0x0A || $0 == 0x0D }) else {
      return nil
    }
    return Array(units[..<newlineIndex])
  }

  private static func escapeSetextUnderlineIfNeeded(
    _ units: [UInt16], quote: Int, isPreviousLinkRefDef: () -> Bool
  ) -> [UInt16]? {
    guard let underline = BlockSyntax.setextHeadingUnderline(units), underline.quote == quote,
      !isPreviousLinkRefDef()
    else { return nil }
    let stripped = stripQuotes(units, limit: quote)
    let prefixLength = units.count - stripped.rest.count
    var pos = prefixLength
    while pos < units.count, units[pos] == 0x20 || units[pos] == 0x09 { pos += 1 }
    guard pos < units.count else { return nil }
    var escaped = units
    escaped.insert(0x5C, at: pos)
    return escaped
  }

  private static func hasOnlyPlainProtectedLinesUntilClose(
    _ kind: ProtectedBlockKind, in lines: [LineContent], after index: Int, quote: Int
  ) -> Bool {
    guard index + 1 < lines.count else { return true }
    for next in (index + 1)..<lines.count {
      let candidate = lines[next]
      if candidate.block.quote < quote { return true }
      if candidate.block.kind != .paragraph || !candidate.spans.isEmpty
        || candidate.block.quote != quote
      {
        return false
      }
      let content = protectedBlockBodyUnits(for: candidate, quote: quote)
      if closesProtectedBlock(kind, content: content) { return true }
    }
    return true
  }

  private static func extractHardBreak(from units: [UInt16]) -> (
    content: [UInt16], kind: HardBreakKind
  ) {
    guard let last = units.last else { return (units, .none) }
    if last == 0x20 {
      var end = units.count
      while end > 0, units[end - 1] == 0x20 { end -= 1 }
      if units.count - end >= 2 {
        return (Array(units[..<end]), .spaces)
      }
      return (units, .none)
    }
    if last == 0x5C, trailingBackslashCount(in: units) % 2 == 1 {
      return (Array(units.dropLast()), .backslash)
    }
    return (units, .none)
  }

  private static func trailingBackslashCount(in units: [UInt16]) -> Int {
    var count = 0
    var index = units.count
    while index > 0, units[index - 1] == 0x5C {
      count += 1
      index -= 1
    }
    return count
  }

  private static func continuesParagraphAfter(_ index: Int, in lines: [LineContent]) -> Bool {
    guard index + 1 < lines.count else { return false }
    let current = lines[index]
    let next = lines[index + 1]
    guard current.block.kind == .paragraph,
      next.block.kind == .paragraph,
      next.block.quote == current.block.quote,
      hasParagraphContent(next.text) || next.block.hardBreak == .backslash
    else { return false }
    if next.spans.isEmpty {
      let nextContent: [UInt16]?
      if let original = next.original {
        nextContent =
          mayOpenProtectedBlock(original)
          ? stripQuotes(Array(original.utf16), limit: next.block.quote).rest : nil
      } else {
        nextContent = next.text
      }
      if let nextContent,
        let opened = openingProtectedBlock(
          for: nextContent, quote: next.block.quote,
          hasClosingMath: {
            hasClosingMathLine(in: lines, after: index + 1, quote: next.block.quote)
          },
          hasClosingObsidianComment: {
            hasClosingObsidianCommentLine(in: lines, after: index + 1, quote: next.block.quote)
          }),
        opened.closesOnSameLine || opened.kind == .htmlUntilBlank
          || hasOnlyPlainProtectedLinesUntilClose(
            opened.kind, in: lines, after: index + 1, quote: next.block.quote)
      {
        return false
      }
    }
    return true
  }

  private static func applyHardBreakSuffix(
    _ units: [UInt16], for line: LineContent, continuesParagraph: Bool
  ) -> [UInt16] {
    guard line.block.kind == .paragraph, continuesParagraph else { return units }
    var output = units
    switch line.block.hardBreak {
    case .none:
      if trailingBackslashCount(in: output) % 2 == 1 {
        output.append(0x5C)
      }
    case .spaces:
      if hasParagraphContent(line.text) {
        output.append(0x20)
        output.append(0x20)
      }
    case .backslash:
      if trailingBackslashCount(in: output) % 2 == 1 {
        output.append(0x5C)
      }
      output.append(0x5C)
    }
    return output
  }

  private static func resolveMultilineCodeSpans(
    in lines: inout [LineContent],
    isContinuingParagraphLine: [Bool],
    paragraphMeta: [Int: ParagraphLineMeta],
    hardBreakCandidates: inout [Int: ParagraphLineMeta],
    references: LinkReferenceTable
  ) {
    var index = 0
    while index < lines.count {
      guard isContinuingParagraphLine[index], lines[index].block.kind == .paragraph else {
        index += 1
        continue
      }
      let quote = lines[index].block.quote
      var end = index + 1
      while end < lines.count, isContinuingParagraphLine[end],
        lines[end].block.kind == .paragraph, lines[end].block.quote == quote
      {
        end += 1
      }
      if end - index >= 2 {
        var backtickLines = 0
        for lineIndex in index..<end {
          if paragraphMeta[lineIndex]?.syntax.content.contains(0x60) == true {
            backtickLines += 1
            if backtickLines >= 2 { break }
          }
        }
        let metas = backtickLines >= 2 ? (index..<end).compactMap { paragraphMeta[$0] } : []
        if backtickLines >= 2, metas.count == end - index {
          var rawContents = metas.map(\.syntax.content)
          var parsed = InlineParser.parseParagraph(rawContents, references: references)
          if parsed.contains(where: { $0.isEndingInCodeSpan || $0.isStartingInCodeSpan }) {
            var appliedHardBreaks: [Int: HardBreakKind] = [:]
            for offset in parsed.indices {
              if offset + 1 < parsed.count, parsed[offset].isStartingInCodeSpan,
                !parsed[offset].isEndingInCodeSpan
              {
                let extracted = extractHardBreak(from: rawContents[offset])
                if extracted.kind != .none {
                  rawContents[offset] = extracted.content
                  appliedHardBreaks[offset] = extracted.kind
                }
              }
            }
            if !appliedHardBreaks.isEmpty {
              parsed = InlineParser.parseParagraph(rawContents, references: references)
            }
            for offset in parsed.indices {
              let lineIndex = index + offset
              guard parsed[offset].isEndingInCodeSpan || parsed[offset].isStartingInCodeSpan else {
                continue
              }
              hardBreakCandidates.removeValue(forKey: lineIndex)
              let meta = metas[offset]
              let hardBreak = appliedHardBreaks[offset] ?? .none
              let block = BlockStyle(
                kind: .paragraph, depth: meta.depth, quote: meta.syntax.quote, hardBreak: hardBreak,
                isListContinuation: meta.isListContinuation)
              lines[lineIndex] = LineContent(
                rawText: parsed[offset].result.text, rawSpans: parsed[offset].result.spans,
                linkReferences: parsed[offset].result.linkReferences,
                inlineDelimiters: parsed[offset].result.inlineDelimiters,
                inlineSources: parsed[offset].result.inlineSources,
                inlineLinkFormats: parsed[offset].result.inlineLinkFormats,
                block: block, original: meta.original, lineEnding: meta.lineEnding,
                hasLeadingBOM: meta.hasLeadingBOM, originalQuote: meta.originalQuote,
                originalLeadingSpaces: meta.syntax.leadingSpaces,
                originalContentColumn: meta.syntax.contentColumn,
                originalParagraphIndent: meta.originalParagraphIndent)
            }
          }
        }
      }
      index = end
    }
  }

  private static func isInsideOriginalMultilineCodeSpan(
    at index: Int, in lines: [LineContent]
  ) -> Bool {
    let quote = lines[index].block.quote
    var start = index
    while start > 0 {
      let prev = lines[start - 1]
      guard prev.block.kind == .paragraph, prev.block.quote == quote,
        prev.original != nil,
        hasParagraphContent(prev.text) || prev.originalParagraphIndent != nil
      else { break }
      start -= 1
    }
    var end = index + 1
    while end < lines.count {
      let next = lines[end]
      guard next.block.kind == .paragraph, next.block.quote == quote,
        next.original != nil,
        hasParagraphContent(next.text) || next.originalParagraphIndent != nil
      else { break }
      end += 1
    }
    guard end - start >= 2 else { return false }
    let contents = (start..<end).map { k in
      stripQuotes(Array((lines[k].original ?? "").utf16), limit: quote).rest
    }
    guard contents.filter({ $0.contains(0x60) }).count >= 2 else { return false }
    let parsed = InlineParser.parseParagraph(contents)
    return parsed[index - start].isEndingInCodeSpan
  }

  private static func verifyMultilineCodeSpans(
    lines: [LineContent],
    printed: inout [PrintedLine],
    inserted: [Int: [[UInt16]]],
    paragraphRunEligible: [Bool],
    continuationIndents: [Int],
    lineEligible: inout [Bool]
  ) {
    var cachedReferences: LinkReferenceTable?
    func referencesForPrinted() -> LinkReferenceTable {
      if let cached = cachedReferences { return cached }
      let table =
        printed.contains(where: \.hasReferenceDefinitionCandidate)
        ? LinkReferenceTable.collect(printed.map { $0.toUnits() })
        : .empty
      cachedReferences = table
      return table
    }
    var index = 0
    while index < lines.count {
      guard paragraphRunEligible[index] else {
        index += 1
        continue
      }
      let quote = lines[index].block.quote
      var end = index + 1
      while end < lines.count, paragraphRunEligible[end], lines[end].block.quote == quote,
        inserted[end] == nil
      {
        end += 1
      }
      if end - index >= 2 {
        let hasBacktickOrCode = (index..<end).contains { k in
          printed[k].containsBacktick || lines[k].spans.contains { $0.style == .code }
        }
        if hasBacktickOrCode {
          if !lineEligible.isEmpty {
            for k in index..<end {
              lineEligible[k] = false
            }
          }
          let hasBracket = (index..<end).contains { k in
            printed[k].hasBracket
          }
          let table = hasBracket ? referencesForPrinted() : LinkReferenceTable.empty
          var subStart = index
          while subStart < end {
            while subStart < end, table.isDefinitionLine(subStart) { subStart += 1 }
            var subEnd = subStart
            while subEnd < end, !table.isDefinitionLine(subEnd) { subEnd += 1 }
            if subEnd - subStart >= 2 {
              verifyParagraphRunCodeSpans(
                range: subStart..<subEnd, quote: quote, lines: lines, printed: &printed,
                references: table, continuationIndents: continuationIndents)
            }
            subStart = subEnd
          }
        }
      }
      index = end
    }
  }

  private static func verifyParagraphRunCodeSpans(
    range: Range<Int>,
    quote: Int,
    lines: [LineContent],
    printed: inout [PrintedLine],
    references: LinkReferenceTable,
    continuationIndents: [Int]
  ) {
    let rawContents = range.map { k -> [UInt16] in
      let stripped = stripQuotes(printed[k].toUnits(), limit: quote)
      let contIndent = continuationIndents[k]
      if contIndent > 0 {
        return stripLeadingColumns(stripped.rest, count: contIndent, startColumn: stripped.column)
      }
      return stripped.rest
    }
    var effectiveContents = rawContents
    var parsed = InlineParser.parseParagraph(effectiveContents, references: references)
    var hardBreaks = [HardBreakKind](repeating: .none, count: parsed.count)
    var needsReparse = false
    for offset in parsed.indices
    where offset + 1 < parsed.count && !parsed[offset].isEndingInCodeSpan {
      let extracted = extractHardBreak(from: effectiveContents[offset])
      if extracted.kind != .none {
        effectiveContents[offset] = extracted.content
        hardBreaks[offset] = extracted.kind
        needsReparse = true
      }
    }
    if needsReparse {
      parsed = InlineParser.parseParagraph(effectiveContents, references: references)
    }
    let hasMultilineCodeSpan = parsed.contains {
      $0.isStartingInCodeSpan || $0.isEndingInCodeSpan
    }
    var mismatched = [Bool](repeating: false, count: parsed.count)
    var hasMismatch = false
    var hasMismatchedOriginal = false
    for offset in parsed.indices {
      let line = lines[range.lowerBound + offset]
      let canonical = InlinePrinter.canonicalSpans(
        parsed[offset].result.spans, text: parsed[offset].result.text)
      if parsed[offset].result.text != line.text || canonical != line.spans
        || hardBreaks[offset] != line.block.hardBreak
      {
        mismatched[offset] = true
        hasMismatch = true
        if line.original != nil { hasMismatchedOriginal = true }
      }
    }
    guard hasMismatch, hasMultilineCodeSpan || hasMismatchedOriginal else { return }
    for offset in parsed.indices {
      let k = range.lowerBound + offset
      let isAffectedOriginal = mismatched[offset] && lines[k].original != nil
      if isAffectedOriginal || parsed[offset].isStartingInCodeSpan
        || parsed[offset].isEndingInCodeSpan
        || (hasMultilineCodeSpan
          && InlineParser.hasUnclosedBacktick(effectiveContents[offset], references: references))
      {
        let line = lines[k]
        let hasContinuing = continuesParagraphAfter(k, in: lines)
        let contIndent = continuationIndents[k]
        var rewritten = printParagraphLineWithoutUnclosedBacktick(
          line, continuesParagraph: hasContinuing, references: references)
        if contIndent > 0 {
          rewritten = insertIndent(contIndent, afterQuote: line.block.quote, in: rewritten)
        }
        printed[k] = .units(rewritten)
      }
    }
  }

  private static func containsASCIIByte(_ byte: UInt8, in string: String) -> Bool {
    if let found = string.utf8.withContiguousStorageIfAvailable({ buffer -> Bool in
      guard let base = buffer.baseAddress, !buffer.isEmpty else { return false }
      return memchr(base, Int32(byte), buffer.count) != nil
    }) {
      return found
    }
    return string.utf8.contains(byte)
  }

  private static func writeLineEnding(
    _ lineEnding: LineEnding, to destination: UnsafeMutablePointer<UInt8>
  ) -> Int {
    switch lineEnding {
    case .lf:
      destination.initialize(to: 0x0A)
      return 1
    case .crlf:
      destination.initialize(to: 0x0D)
      (destination + 1).initialize(to: 0x0A)
      return 2
    case .cr:
      destination.initialize(to: 0x0D)
      return 1
    }
  }

  private static func writeStringUTF8(
    _ string: String, to destination: UnsafeMutablePointer<UInt8>
  ) -> Int {
    if let count = string.utf8.withContiguousStorageIfAvailable({ buffer -> Int in
      guard let base = buffer.baseAddress, !buffer.isEmpty else { return 0 }
      destination.initialize(from: base, count: buffer.count)
      return buffer.count
    }) {
      return count
    }
    var offset = 0
    for byte in string.utf8 {
      (destination + offset).initialize(to: byte)
      offset += 1
    }
    return offset
  }

  private static func mayHaveReferenceLink(_ line: LineContent) -> Bool {
    if !line.linkReferences.isEmpty { return true }
    guard
      line.spans.contains(where: {
        if case .link = $0.style { true } else { false }
      })
    else {
      return false
    }
    guard let original = line.original else { return false }
    return hasNonInlineClosingBracket(original, hasTaskMarker: line.block.kind.task != nil)
  }

  private static func hasNonInlineClosingBracket(
    _ original: String, hasTaskMarker: Bool
  ) -> Bool {
    if let result = original.utf8.withContiguousStorageIfAvailable({ buffer -> Bool in
      let count = buffer.count
      var shouldSkipTaskBracket = hasTaskMarker
      for index in 0..<count where buffer[index] == 0x5D {
        if shouldSkipTaskBracket {
          shouldSkipTaskBracket = false
        } else if index + 1 == count || buffer[index + 1] != 0x28 {
          return true
        }
      }
      return false
    }) {
      return result
    }
    let utf8 = original.utf8
    var index = utf8.startIndex
    let end = utf8.endIndex
    var shouldSkipTaskBracket = hasTaskMarker
    while index < end {
      if utf8[index] == 0x5D {
        if shouldSkipTaskBracket {
          shouldSkipTaskBracket = false
        } else {
          let next = utf8.index(after: index)
          if next == end || utf8[next] != 0x28 {
            return true
          }
        }
      }
      index = utf8.index(after: index)
    }
    return false
  }

  private static func mayOpenProtectedBlock(_ original: String) -> Bool {
    for byte in original.utf8 {
      if byte == 0x20 || byte == 0x09 || byte == 0x3E { continue }
      return byte == 0x24 || byte == 0x25 || byte == 0x3C
    }
    return false
  }

  private static func mayStartMathOrObsidianComment(_ original: String) -> Bool {
    for byte in original.utf8 {
      if byte == 0x20 || byte == 0x09 || byte == 0x3E { continue }
      return byte == 0x24 || byte == 0x25
    }
    return false
  }

  private static func mayStartMathOrObsidianComment(_ units: [UInt16]) -> Bool {
    for unit in units {
      if unit == 0x20 || unit == 0x09 || unit == 0x3E { continue }
      return unit == 0x24 || unit == 0x25
    }
    return false
  }

  private static func mayBeSetextUnderline(_ original: String) -> Bool {
    for byte in original.utf8 {
      if byte == 0x20 || byte == 0x09 || byte == 0x3E { continue }
      return byte == 0x3D || byte == 0x2D
    }
    return false
  }

  private static func firstNonQuoteByte(_ original: String, quoteLimit: Int) -> UInt8? {
    if quoteLimit == 0 { return original.utf8.first }
    let utf8 = original.utf8
    var index = utf8.startIndex
    let end = utf8.endIndex
    var quote = 0
    var column = 0
    var leftoverQuoteTab = 0
    while quote < quoteLimit {
      var cursor = index
      var spaces = leftoverQuoteTab
      while cursor < end, utf8[cursor] == 0x20, spaces < 3 {
        cursor = utf8.index(after: cursor)
        spaces += 1
      }
      guard cursor < end, utf8[cursor] == 0x3E else { break }
      cursor = utf8.index(after: cursor)
      column += spaces + 1
      leftoverQuoteTab = 0
      if cursor < end, utf8[cursor] == 0x20 || utf8[cursor] == 0x09 {
        if utf8[cursor] == 0x09 { leftoverQuoteTab = 3 - column % 4 }
        column += 1
        cursor = utf8.index(after: cursor)
      }
      index = cursor
      quote += 1
    }
    if leftoverQuoteTab > 0 { return 0x20 }
    return index < end ? utf8[index] : nil
  }

  private static func hasResolvableLinkReference(
    in line: LineContent, references: LinkReferenceTable
  ) -> Bool {
    guard !line.linkReferences.isEmpty, !references.isEmpty else { return false }
    for annotation in line.linkReferences {
      guard let span = line.spans.first(where: { $0.range == annotation.range }),
        case .link = span.style,
        references.resolve(for: Array(annotation.kind.rawLabel.utf16)[...]) != nil
      else { continue }
      return true
    }
    return false
  }

  private static func printParagraphLineWithoutUnclosedBacktick(
    _ line: LineContent, continuesParagraph: Bool, references: LinkReferenceTable
  ) -> [UInt16] {
    let rewritten = LineContent(
      text: line.text, spans: line.spans, block: line.block, linkReferences: line.linkReferences,
      inlineDelimiters: line.inlineDelimiters, inlineSources: line.inlineSources,
      inlineLinkFormats: line.inlineLinkFormats)
    if rewritten.text.isEmpty && rewritten.spans.isEmpty {
      return BlockSyntax.prefix(for: rewritten.block, indent: 0, isEmpty: true)
    }
    let standard = MarkdownLine.print(
      rewritten, indent: 0, verbatimIndent: 0, references: references)
    let strippedStandard = stripQuotes(standard, limit: rewritten.block.quote).rest
    if !InlineParser.hasUnclosedBacktick(strippedStandard, references: references) {
      return applyHardBreakSuffix(
        standard, for: rewritten, continuesParagraph: continuesParagraph)
    }
    let body =
      MarkdownLine.printBody(rewritten, references: references) { candidate in
        guard !InlineParser.hasUnclosedBacktick(candidate, references: references) else {
          return false
        }
        let reparsed = InlineParser.parse(candidate, references: references)
        return reparsed.text == rewritten.text
          && InlinePrinter.canonicalSpans(reparsed.spans, text: reparsed.text) == rewritten.spans
      }
      ?? InlinePrinter.print(
        text: rewritten.text, spans: rewritten.spans, escaping: .everything, italic: .asterisk)
    let prefix = BlockSyntax.prefix(
      for: rewritten.block, indent: 0, isEmpty: rewritten.text.isEmpty)
    var candidateBody = body
    if let leading = candidateBody.first, leading == 0x20 || leading == 0x09 {
      let parsedLead = BlockSyntax.parse(prefix + candidateBody, fence: nil)
      if parsedLead.kind != .paragraph || parsedLead.quote != rewritten.block.quote {
        let entity = leading == 0x20 ? "&#32;" : "&#9;"
        candidateBody = Array(entity.utf16) + Array(candidateBody.dropFirst())
      }
    }
    return applyHardBreakSuffix(
      prefix + candidateBody, for: rewritten, continuesParagraph: continuesParagraph)
  }

  private static func leadingColumns(of body: [UInt16], startColumn: Int) -> Int {
    var column = startColumn
    for unit in body {
      if unit == 0x20 {
        column += 1
      } else if unit == 0x09 {
        column += 4 - column % 4
      } else {
        break
      }
    }
    return column - startColumn
  }

  private static func stripLeadingColumns(
    _ body: [UInt16], count: Int, startColumn: Int
  ) -> [UInt16] {
    var remaining = count
    var index = 0
    while remaining > 0, index < body.count {
      let unit = body[index]
      guard unit == 0x20 || unit == 0x09 else { break }
      let column = startColumn + count - remaining
      remaining -= unit == 0x20 ? 1 : 4 - column % 4
      index += 1
    }
    let leftover = [UInt16](repeating: 0x20, count: max(0, -remaining))
    return leftover + Array(body.dropFirst(index))
  }

  private static func listContinuationMatch(
    leadingColumns: Int, columns: [Int]
  ) -> (depth: Int, parentColumn: Int)? {
    guard let matchedIndex = columns.lastIndex(where: { $0 <= leadingColumns }) else {
      return nil
    }
    let parentColumn = columns[matchedIndex]
    guard leadingColumns - parentColumn < 4 else { return nil }
    return (matchedIndex, parentColumn)
  }

  private static func insertIndent(
    _ spaces: Int, afterQuote quote: Int, in units: [UInt16]
  ) -> [UInt16] {
    let stripped = stripQuotes(units, limit: quote)
    let prefixLength = units.count - stripped.rest.count
    return Array(units[..<prefixLength]) + [UInt16](repeating: 0x20, count: spaces) + stripped.rest
  }

  private static func applyListContinuationIndent(
    _ units: [UInt16], indent: Int, quote: Int, isContinuing: Bool,
    hasClosingMath: () -> Bool,
    hasClosingObsidianComment: () -> Bool
  ) -> [UInt16] {
    let stripped = stripQuotes(units, limit: quote)
    let prefixLength = units.count - stripped.rest.count
    var body = stripped.rest
    let bodyLeading = leadingColumns(of: body, startColumn: stripped.column + indent)
    if bodyLeading >= 4 || (!isContinuing && indent + bodyLeading >= 4),
      let first = body.first, first == 0x20 || first == 0x09
    {
      let entity = first == 0x20 ? "&#32;" : "&#9;"
      body = Array(entity.utf16) + Array(body.dropFirst())
    }
    var padded = [UInt16](repeating: 0x20, count: indent) + body
    if openingProtectedBlock(
      for: padded, quote: quote,
      hasClosingMath: hasClosingMath,
      hasClosingObsidianComment: hasClosingObsidianComment) != nil,
      let firstNonSpace = body.firstIndex(where: { $0 != 0x20 && $0 != 0x09 })
    {
      body.insert(0x5C, at: firstNonSpace)
      padded = [UInt16](repeating: 0x20, count: indent) + body
    }
    return Array(units[..<prefixLength]) + padded
  }
}
