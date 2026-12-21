import Foundation

public enum StructureRules {
  static func needsFollowingParagraph(_ paragraph: Paragraph, in document: NoteDocument) -> Bool {
    switch paragraph.content.block.kind {
    case .rule, .attachment:
      return true
    case .fence:
      let paragraphs = document.paragraphs
      var first = paragraph.position
      while first > 0, paragraphs[first - 1].content.block.kind.isVerbatim { first -= 1 }
      var opener: LineContent?
      for index in first...paragraph.position {
        let line = paragraphs[index].content
        if let start = opener, leavesContainer(line, openedBy: start) { opener = nil }
        if index == paragraph.position { return opener != nil }
        if case .fence = line.block.kind { opener = opener == nil ? line : nil }
      }
      return false
    default:
      return false
    }
  }

  public static func fixups(_ document: NoteDocument) -> [Operation] {
    var operations: [Operation] = []
    var opener: LineContent?
    var indentedCodeQuote: Int?
    var tableQuote: Int?
    var tableColumns = 0
    var isExpectingDelimiter = false
    var activeListDepth: Int?
    var listQuote = 0
    let paragraphs = document.paragraphs
    for (index, paragraph) in paragraphs.enumerated() {
      var content = paragraph.content
      var spill: LineContent?
      let block = content.block
      if let start = opener, leavesContainer(content, openedBy: start) { opener = nil }
      switch block.kind {
      case .fence(let marker):
        indentedCodeQuote = nil
        if opener != nil {
          opener = nil
          if !content.isEmpty {
            spill = LineContent(text: content.text, block: BlockStyle(quote: block.quote))
            content = LineContent(block: block)
          }
        } else {
          let next = index + 1 < paragraphs.count ? paragraphs[index + 1].content.block.kind : nil
          switch next {
          case .none, .code, .fence:
            opener = content
          default:
            content = LineContent(
              text: Array(marker.utf16) + content.text, block: BlockStyle(quote: block.quote))
          }
        }
      case .code:
        if opener == nil {
          if isBlankCode(content.text) {
            let isInteriorBlank =
              indentedCodeQuote == block.quote
              && hasFollowingNonBlankIndentedCode(in: paragraphs, after: index, quote: block.quote)
            if !isInteriorBlank {
              content = LineContent(text: content.text, block: BlockStyle(quote: block.quote))
              indentedCodeQuote = nil
            }
          } else {
            indentedCodeQuote = block.quote
          }
        } else {
          indentedCodeQuote = nil
        }
      case .rule:
        indentedCodeQuote = nil
        if opener != nil {
          content = LineContent(block: BlockStyle(kind: .code, quote: block.quote))
        } else if !content.isEmpty {
          spill = LineContent(
            text: content.text, spans: content.spans, block: BlockStyle(quote: block.quote))
          content = LineContent(block: block)
        }
      case .alert:
        indentedCodeQuote = nil
        if opener != nil {
          content = LineContent(block: BlockStyle(kind: .code, quote: block.quote))
        } else if !content.isEmpty, content.original == nil {
          spill = LineContent(
            text: content.text, spans: content.spans, block: BlockStyle(quote: block.quote))
          content = LineContent(block: block)
        }
      case .attachment:
        indentedCodeQuote = nil
        if opener != nil {
          content = LineContent(block: BlockStyle(kind: .code, quote: block.quote))
        } else if !content.isEmpty {
          spill = LineContent(
            text: content.text, spans: content.spans, block: BlockStyle(quote: block.quote))
          content = LineContent(block: block)
        }
      default:
        indentedCodeQuote = nil
        if opener != nil {
          content = LineContent(
            text: content.text, block: BlockStyle(kind: .code, quote: block.quote))
        }
      }
      if opener == nil {
        let next = index + 1 < paragraphs.count ? paragraphs[index + 1].content.block : nil
        switch content.block.kind {
        case .tableHeader:
          if case .tableDelimiter = next?.kind, next?.quote == block.quote {
            tableQuote = block.quote
            tableColumns = TableCellLayout.cellRanges(content.text).count
            isExpectingDelimiter = true
          } else {
            content = document.demoteTableLine(content)
            tableQuote = nil
            tableColumns = 0
          }
        case .tableDelimiter(let alignments):
          if isExpectingDelimiter, tableQuote == block.quote {
            isExpectingDelimiter = false
            var targetBlock = block
            if alignments.count != tableColumns {
              var fixed = Array(alignments.prefix(tableColumns))
              while fixed.count < tableColumns { fixed.append(.none) }
              targetBlock = BlockStyle(
                kind: .tableDelimiter(alignments: fixed), quote: block.quote)
              content = LineContent(text: content.text, block: targetBlock)
            }
            if !content.isEmpty {
              spill = LineContent(text: content.text, block: BlockStyle(quote: block.quote))
              content = LineContent(block: targetBlock)
            }
          } else {
            content = document.demoteTableLine(content)
            tableQuote = nil
            tableColumns = 0
          }
        case .tableRow:
          if tableQuote != block.quote || isExpectingDelimiter {
            content = document.demoteTableLine(content)
            tableQuote = nil
            tableColumns = 0
          } else {
            content = document.normalizeTableRow(content, columnCount: tableColumns)
          }
        default:
          tableQuote = nil
          tableColumns = 0
          isExpectingDelimiter = false
        }
        let currentBlock = content.block
        if currentBlock.quote != listQuote {
          activeListDepth = nil
          listQuote = currentBlock.quote
        }
        switch currentBlock.kind {
        case .bullet, .ordered:
          activeListDepth = currentBlock.depth
        case .paragraph:
          if currentBlock.isListContinuation {
            let hasContent = !isBlankCode(content.text)
            if hasContent, let maxDepth = activeListDepth, currentBlock.depth <= maxDepth {
              activeListDepth = currentBlock.depth
            } else {
              content = content.withBlock(
                BlockStyle(
                  kind: .paragraph, depth: 0, quote: currentBlock.quote,
                  hardBreak: currentBlock.hardBreak, isListContinuation: false))
              if hasContent {
                activeListDepth = nil
              }
            }
          } else if !isBlankCode(content.text), content.isBreakingListContext {
            activeListDepth = nil
          }
        case .heading, .rule, .tableHeader, .tableDelimiter, .tableRow, .alert, .attachment, .code:
          activeListDepth = nil
        case .fence:
          break
        }
      }
      if content != paragraph.content {
        operations.append(.setContent(id: paragraph.id, content: content))
      }
      if let spill {
        operations.append(
          .insertParagraphs(
            afterID: paragraph.id, items: [ParagraphItem(id: document.allocateID(), content: spill)]
          ))
      }
    }
    return operations
  }

  static func demoted(_ content: LineContent) -> LineContent {
    let printed: [UInt16]
    switch content.block.kind {
    case .tableDelimiter(let alignments):
      printed = formatTableDelimiter(alignments)
    default:
      printed = formatTableRow(content)
    }
    return LineContent(text: printed, block: BlockStyle(quote: content.block.quote))
  }

  static func leavesContainer(_ line: LineContent, openedBy opener: LineContent) -> Bool {
    let quote = opener.block.quote
    if line.block.quote < quote { return true }
    let listColumn = opener.original != nil ? opener.preservation.contentColumn : 0
    guard listColumn > 0, let original = line.original else { return false }
    return closesListFence(Array(original.utf16), quote: quote, listColumn: listColumn)
  }

  private static func formatTableDelimiter(_ alignments: [TableAlignment]) -> [UInt16] {
    var output = "|"
    for alignment in alignments {
      switch alignment {
      case .none: output += " --- |"
      case .left: output += " :-- |"
      case .center: output += " :-: |"
      case .right: output += " --: |"
      }
    }
    return Array(output.utf16)
  }

  private static func formatTableRow(_ content: LineContent) -> [UInt16] {
    var output: [UInt16] = [0x7C]
    for range in TableCellLayout.cellRanges(content.text) {
      output.append(0x20)
      output.append(contentsOf: content.text[range])
      output.append(contentsOf: [0x20, 0x7C])
    }
    return output
  }

  private static func closesListFence(
    _ line: [UInt16], quote fenceQuote: Int, listColumn: Int
  ) -> Bool {
    let stripped = stripQuotes(line, limit: fenceQuote)
    guard stripped.quote == fenceQuote else { return true }
    let leading = leadingIndentColumns(stripped.rest, startColumn: stripped.column)
    return !leading.isBlank && leading.columns < listColumn
  }

  private static func stripQuotes(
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

  private static func leadingIndentColumns(
    _ units: [UInt16], startColumn: Int
  ) -> (columns: Int, isBlank: Bool) {
    var column = startColumn
    for unit in units {
      if unit == 0x20 {
        column += 1
      } else if unit == 0x09 {
        column += 4 - column % 4
      } else {
        return (column - startColumn, false)
      }
    }
    return (column - startColumn, true)
  }

  private static func isBlankCode(_ text: [UInt16]) -> Bool {
    text.allSatisfy { $0 == 0x20 || $0 == 0x09 }
  }

  private static func hasFollowingNonBlankIndentedCode(
    in paragraphs: [Paragraph], after index: Int, quote: Int
  ) -> Bool {
    guard index + 1 < paragraphs.count else { return false }
    for next in (index + 1)..<paragraphs.count {
      let candidate = paragraphs[next].content
      guard candidate.block.kind == .code, candidate.block.quote == quote else { return false }
      if !isBlankCode(candidate.text) { return true }
    }
    return false
  }
}
