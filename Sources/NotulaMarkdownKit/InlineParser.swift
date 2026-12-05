import Foundation
import NotulaKit

public enum InlineParser {
  struct BacktickRunIndex {
    private var positionsByLength: [Int: [Int]] = [:]
    private var cursorsByLength: [Int: Int] = [:]
    private var hasIndexed = false

    mutating func find(in source: [UInt16], from start: Int, length: Int) -> Int? {
      if !hasIndexed {
        index(source, from: start)
        hasIndexed = true
      }
      guard let positions = positionsByLength[length] else { return nil }
      var cursor = cursorsByLength[length] ?? 0
      while cursor < positions.count, positions[cursor] < start {
        cursor += 1
      }
      cursorsByLength[length] = cursor
      return cursor < positions.count ? positions[cursor] : nil
    }

    private mutating func index(_ source: [UInt16], from start: Int) {
      var i = start
      let count = source.count
      while i < count {
        if source[i] == 0x60 {
          var run = 0
          while i + run < count, source[i + run] == 0x60 { run += 1 }
          positionsByLength[run, default: []].append(i)
          i += run
        } else {
          i += 1
        }
      }
    }
  }

  private enum PieceKind {
    case literal
    case delimiter
    case bracketOpen
    case bracketClose
  }

  private struct Piece {
    var start: Int
    var end: Int
    var kind: PieceKind
    var style: InlineStyle?
    var inlineDelimiter: InlineDelimiterKind?
  }

  private struct Delimiter {
    var piece: Int
    var unit: UInt16
    var count: Int
    var original: Int
    var canOpen: Bool
    var canClose: Bool
  }

  private struct Bracket {
    var piece: Int
    var sourceIndex: Int
    var delimiterBottom: Int
    var isActive: Bool
    var isImage = false
  }

  private enum Wrap {
    case between(
      open: Int, close: Int, style: InlineStyle, linkReference: LinkReferenceKind? = nil,
      inlineDelimiter: InlineDelimiterKind? = nil, inlineLinkFormat: String? = nil)
  }

  private struct RawFragment {
    var poolRange: Range<Int>
    var source: String
  }

  struct ParagraphLineParse {
    var result: InlineParseResult
    var isEndingInCodeSpan: Bool
    var isStartingInCodeSpan: Bool
    var shouldStripLeadingBreakSpace: Bool
    var shouldStripTrailingBreakSpace: Bool
  }

  private struct OpenedMultilineCode {
    var closeLine: Int
    var closeCol: Int
    var run: Int
    var closeSlice: ArraySlice<UInt16>
    var shouldStripLeadingBreakSpace: Bool
    var shouldStripTrailingBreakSpace: Bool
  }

  private struct ResolvedLink {
    var url: String
    var title: String?
    var end: Int
    var kind: LinkReferenceKind?
    var rawSuffix: String?
  }

  private struct ScannedDestination {
    var url: String
    var title: String?
    var end: Int
    var rawSuffix: String?
  }

  private struct ScannedTitleClose {
    var url: String
    var title: String?
    var end: Int
    var isNonDefault: Bool
  }

  private static let httpsPrefix: [UInt16] = [0x68, 0x74, 0x74, 0x70, 0x73, 0x3A, 0x2F, 0x2F]
  private static let httpPrefix: [UInt16] = [0x68, 0x74, 0x74, 0x70, 0x3A, 0x2F, 0x2F]
  private static let ftpPrefix: [UInt16] = [0x66, 0x74, 0x70, 0x3A, 0x2F, 0x2F]
  private static let wwwPrefix: [UInt16] = [0x77, 0x77, 0x77, 0x2E]
  private static let mailtoPrefix: [UInt16] = [0x6D, 0x61, 0x69, 0x6C, 0x74, 0x6F, 0x3A]
  private static let xmppPrefix: [UInt16] = [0x78, 0x6D, 0x70, 0x70, 0x3A]
  private static let cdataPrefix: [UInt16] = [0x3C, 0x21, 0x5B, 0x43, 0x44, 0x41, 0x54, 0x41, 0x5B]
  private static let emailLocalAllowed = CharacterSet(
    charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~!$'+*")

  public static func parse(_ source: [UInt16]) -> InlineParseResult {
    parse(source, references: .empty)
  }

  static func parse(_ source: [UInt16], references: LinkReferenceTable) -> InlineParseResult {
    parseLine(source, references: references).result
  }

  static func hasUnclosedBacktick(
    _ source: [UInt16], references: LinkReferenceTable = .empty
  ) -> Bool {
    parseLine(source, references: references).hasUnclosedBacktick
  }

  static func isValidReferenceLabel(_ slice: ArraySlice<UInt16>) -> Bool {
    guard !slice.isEmpty, slice.count <= 999 else { return false }
    var i = slice.startIndex
    while i < slice.endIndex {
      let unit = slice[i]
      if unit == 0x5C, i + 1 < slice.endIndex {
        i += 2
        continue
      }
      if unit == 0x5B || unit == 0x5D { return false }
      i += 1
    }
    return true
  }

  static func parseParagraph(
    _ lines: [[UInt16]], references: LinkReferenceTable = .empty
  ) -> [ParagraphLineParse] {
    var results: [ParagraphLineParse] = []
    results.reserveCapacity(lines.count)
    var lineIndex = 0
    while lineIndex < lines.count {
      let following = lineIndex + 1 < lines.count ? lines[(lineIndex + 1)...] : []
      let parsed = parseLine(
        lines[lineIndex], references: references, followingLines: following, lineIndex: lineIndex)
      if let opened = parsed.openedCode {
        results.append(
          ParagraphLineParse(
            result: parsed.result, isEndingInCodeSpan: true, isStartingInCodeSpan: false,
            shouldStripLeadingBreakSpace: opened.shouldStripLeadingBreakSpace,
            shouldStripTrailingBreakSpace: false))
        var active = opened
        var currentLine = lineIndex + 1
        while true {
          while currentLine < active.closeLine {
            let middle = lines[currentLine]
            let spans: [InlineSpan] = middle.isEmpty ? [] : [InlineSpan(0..<middle.count, .code)]
            results.append(
              ParagraphLineParse(
                result: InlineParseResult(text: middle, spans: spans),
                isEndingInCodeSpan: true, isStartingInCodeSpan: true,
                shouldStripLeadingBreakSpace: false, shouldStripTrailingBreakSpace: false))
            currentLine += 1
          }
          let closeFollowing =
            active.closeLine + 1 < lines.count ? lines[(active.closeLine + 1)...] : []
          let closeParsed = parseLine(
            lines[active.closeLine], from: active.closeCol + active.run,
            leadingCode: active.closeSlice, references: references,
            followingLines: closeFollowing, lineIndex: active.closeLine)
          if let nextOpened = closeParsed.openedCode {
            results.append(
              ParagraphLineParse(
                result: closeParsed.result, isEndingInCodeSpan: true, isStartingInCodeSpan: true,
                shouldStripLeadingBreakSpace: nextOpened.shouldStripLeadingBreakSpace,
                shouldStripTrailingBreakSpace: active.shouldStripTrailingBreakSpace))
            currentLine = active.closeLine + 1
            active = nextOpened
          } else {
            results.append(
              ParagraphLineParse(
                result: closeParsed.result, isEndingInCodeSpan: false, isStartingInCodeSpan: true,
                shouldStripLeadingBreakSpace: false,
                shouldStripTrailingBreakSpace: active.shouldStripTrailingBreakSpace))
            lineIndex = active.closeLine + 1
            break
          }
        }
      } else {
        results.append(
          ParagraphLineParse(
            result: parsed.result, isEndingInCodeSpan: false, isStartingInCodeSpan: false,
            shouldStripLeadingBreakSpace: false, shouldStripTrailingBreakSpace: false))
        lineIndex += 1
      }
    }
    return results
  }

  static func angleAutolinkDestination(_ label: ArraySlice<UInt16>) -> String? {
    guard let colon = label.firstIndex(of: 0x3A) else { return angleEmailDestination(label) }
    let scheme = label[..<colon]
    guard (2...32).contains(scheme.count), let first = scheme.first,
      CharacterClass.isAlphanumeric(first), !CharacterClass.isDigit(first),
      scheme.dropFirst().allSatisfy({
        CharacterClass.isAlphanumeric($0) || $0 == 0x2B || $0 == 0x2D || $0 == 0x2E
      }),
      !label.contains(where: isAutolinkBoundary)
    else { return nil }
    return String(decoding: label, as: UTF16.self)
  }

  static func scanEmailAutolink(_ source: [UInt16], at: Int, available: Int) -> (
    start: Int, end: Int, url: String
  )? {
    func isLocal(_ unit: UInt16) -> Bool {
      CharacterClass.isAlphanumeric(unit) || unit == 0x2E || unit == 0x2D || unit == 0x5F
        || unit == 0x2B
    }
    var start = at
    while start > 0, at - start < available, isLocal(source[start - 1]) { start -= 1 }
    guard start < at else { return nil }
    var end = at + 1
    while end < source.count,
      CharacterClass.isAlphanumeric(source[end]) || source[end] == 0x2D || source[end] == 0x5F
        || source[end] == 0x2E
    {
      end += 1
    }
    while end > at + 1, source[end - 1] == 0x2E { end -= 1 }
    guard end > at + 1 else { return nil }
    let domain = source[(at + 1)..<end]
    guard domain.contains(0x2E), let last = domain.last, last != 0x2D, last != 0x5F else {
      return nil
    }

    let mailtoStart = start - mailtoPrefix.count
    if mailtoStart >= 0, at - mailtoStart <= available,
      hasPrefix(source, at: mailtoStart, prefix: mailtoPrefix)
    {
      return (mailtoStart, end, String(decoding: source[mailtoStart..<end], as: UTF16.self))
    }
    let xmppStart = start - xmppPrefix.count
    if xmppStart >= 0, at - xmppStart <= available,
      hasPrefix(source, at: xmppStart, prefix: xmppPrefix)
    {
      if end < source.count, source[end] == 0x2F {
        var resourceEnd = end + 1
        while resourceEnd < source.count,
          CharacterClass.isAlphanumeric(source[resourceEnd])
            || source[resourceEnd] == 0x40 || source[resourceEnd] == 0x2E
        {
          resourceEnd += 1
        }
        if resourceEnd > end + 1 { end = resourceEnd }
      }
      return (xmppStart, end, String(decoding: source[xmppStart..<end], as: UTF16.self))
    }
    return (start, end, "mailto:" + String(decoding: source[start..<end], as: UTF16.self))
  }

  static func scanExtendedAutolink(_ source: [UInt16], from start: Int) -> ([UInt16], String)? {
    guard let (end, url) = scanExtendedAutolinkRange(source, from: start) else { return nil }
    return (Array(source[start..<end]), url)
  }

  private static func parseLine(
    _ source: [UInt16],
    from startIndex: Int = 0,
    leadingCode: ArraySlice<UInt16>? = nil,
    references: LinkReferenceTable,
    followingLines: ArraySlice<[UInt16]> = [],
    lineIndex: Int = 0
  ) -> (result: InlineParseResult, openedCode: OpenedMultilineCode?, hasUnclosedBacktick: Bool) {
    let n = source.count
    if startIndex == 0, leadingCode == nil {
      guard n > 0, hasPotentialInlineSyntax(source) else {
        return (InlineParseResult(text: source, spans: []), nil, false)
      }
    }

    var pool: [UInt16] = []
    pool.reserveCapacity(n)
    var pieces: [Piece] = []
    pieces.reserveCapacity(8)
    var delimiters: [Delimiter] = []
    var brackets: [Bracket] = []
    var wraps: [Wrap] = []
    var rawFragments: [RawFragment] = []
    var literalStart = 0
    if let code = leadingCode, !code.isEmpty {
      pool.append(contentsOf: code)
      pieces.append(Piece(start: 0, end: pool.count, kind: .literal, style: .code))
      literalStart = pool.count
    }
    var hasHTMLCommentClose = true
    var hasHTMLProcessingClose = true
    var hasHTMLCDATAClose = true
    var hasHTMLDeclarationClose = true
    var hasObsidianCommentClose = true
    var hasWikiLinkClose = true
    var hasDoubleMathClose = true
    var hasSingleMathClose = true
    var backtickIndex = BacktickRunIndex()
    var multilineBacktickIndex: [Int: (lineIndex: Int, column: Int)]?
    var openedCode: OpenedMultilineCode?
    var hasUnclosedBacktick = false

    func flush() {
      if literalStart < pool.count {
        pieces.append(Piece(start: literalStart, end: pool.count, kind: .literal))
        literalStart = pool.count
      }
    }

    var i = startIndex
    while i < n {
      let unit = source[i]
      switch unit {
      case 0x5C:
        if i + 1 < n, CharacterClass.isASCIIPunctuation(source[i + 1]) {
          let poolStart = pool.count
          pool.append(source[i + 1])
          rawFragments.append(
            RawFragment(
              poolRange: poolStart..<pool.count,
              source: String(decoding: source[i..<(i + 2)], as: UTF16.self)))
          i += 2
        } else {
          pool.append(unit)
          i += 1
        }
      case 0x26:
        if let (decoded, end) = CharacterEntityTable.decode(source, from: i),
          decoded != [0x0A], decoded != [0x0D]
        {
          let poolStart = pool.count
          pool.append(contentsOf: decoded)
          rawFragments.append(
            RawFragment(
              poolRange: poolStart..<pool.count,
              source: String(decoding: source[i..<end], as: UTF16.self)))
          i = end
        } else {
          pool.append(unit)
          i += 1
        }
      case 0x60:
        var run = 0
        while i + run < n, source[i + run] == 0x60 { run += 1 }
        if let close = backtickIndex.find(in: source, from: i + run, length: run) {
          let contentStart = i + run
          let contentCount = close - contentStart
          if contentCount == 0 {
            flush()
            pool.append(contentsOf: source[i..<(close + run)])
          } else {
            flush()
            let poolStart = pool.count
            var hasNonSpace = false
            var k = contentStart
            while k < close {
              let raw = source[k]
              let mapped: UInt16 = raw == 0x0A ? 0x20 : raw
              if mapped != 0x20 { hasNonSpace = true }
              pool.append(mapped)
              k += 1
            }
            var pieceStart = poolStart
            var pieceEnd = pool.count
            if contentCount >= 2, pool[pieceStart] == 0x20, pool[pieceEnd - 1] == 0x20, hasNonSpace
            {
              pieceStart += 1
              pieceEnd -= 1
            }
            pieces.append(
              Piece(
                start: pieceStart, end: pieceEnd, kind: .literal, style: .code,
                inlineDelimiter: run >= 2 ? .codeBackticks(count: run) : nil))
            literalStart = pool.count
          }
          i = close + run
        } else if !followingLines.isEmpty,
          let match = findMultilineBacktickRun(
            followingLines, length: run, index: &multilineBacktickIndex)
        {
          var openSlice = source[(i + run)...]
          var closeSlice = followingLines[match.lineIndex][..<match.column]
          let beginsWithSpace = openSlice.isEmpty || openSlice.first == 0x20
          let endsWithSpace = closeSlice.isEmpty || closeSlice.last == 0x20
          var hasNonSpace =
            openSlice.contains { $0 != 0x20 } || closeSlice.contains { $0 != 0x20 }
          if !hasNonSpace {
            for middleIndex in (lineIndex + 1)..<match.lineIndex {
              if followingLines[middleIndex].contains(where: { $0 != 0x20 }) {
                hasNonSpace = true
                break
              }
            }
          }
          let shouldStrip = beginsWithSpace && endsWithSpace && hasNonSpace
          var shouldStripLeadingBreakSpace = false
          var shouldStripTrailingBreakSpace = false
          if shouldStrip {
            if openSlice.isEmpty {
              shouldStripLeadingBreakSpace = true
            } else {
              openSlice = openSlice.dropFirst()
            }
            if closeSlice.isEmpty {
              shouldStripTrailingBreakSpace = true
            } else {
              closeSlice = closeSlice.dropLast()
            }
          }
          flush()
          if !openSlice.isEmpty {
            let pieceStart = pool.count
            pool.append(contentsOf: openSlice)
            pieces.append(Piece(start: pieceStart, end: pool.count, kind: .literal, style: .code))
            literalStart = pool.count
          }
          openedCode = OpenedMultilineCode(
            closeLine: match.lineIndex, closeCol: match.column, run: run,
            closeSlice: closeSlice,
            shouldStripLeadingBreakSpace: shouldStripLeadingBreakSpace,
            shouldStripTrailingBreakSpace: shouldStripTrailingBreakSpace)
          i = n
        } else {
          hasUnclosedBacktick = true
          pool.append(contentsOf: source[i..<(i + run)])
          i += run
        }
      case 0x3C:
        if let (labelRange, url, end) = scanAutolink(source, from: i) {
          flush()
          let pieceStart = pool.count
          pool.append(contentsOf: source[labelRange])
          pieces.append(
            Piece(start: pieceStart, end: pool.count, kind: .literal, style: .link(url)))
          literalStart = pool.count
          for k in brackets.indices { brackets[k].isActive = false }
          i = end
        } else if let end = scanRawHTML(
          source, from: i,
          hasCommentClose: &hasHTMLCommentClose,
          hasProcessingClose: &hasHTMLProcessingClose,
          hasCDATAClose: &hasHTMLCDATAClose,
          hasDeclarationClose: &hasHTMLDeclarationClose)
        {
          flush()
          let pieceStart = pool.count
          pool.append(contentsOf: source[i..<end])
          pieces.append(Piece(start: pieceStart, end: pool.count, kind: .literal))
          literalStart = pool.count
          i = end
        } else {
          pool.append(unit)
          i += 1
        }
      case 0x25:
        if hasObsidianCommentClose, i + 1 < n, source[i + 1] == 0x25 {
          if let end = scanObsidianComment(source, from: i) {
            flush()
            let pieceStart = pool.count
            pool.append(contentsOf: source[i..<end])
            pieces.append(Piece(start: pieceStart, end: pool.count, kind: .literal))
            literalStart = pool.count
            i = end
          } else {
            hasObsidianCommentClose = false
            pool.append(unit)
            i += 1
          }
        } else {
          pool.append(unit)
          i += 1
        }
      case 0x24:
        if i + 1 < n, source[i + 1] == 0x24 {
          var run = 0
          while i + run < n, source[i + run] == 0x24 { run += 1 }
          if run == 2, hasDoubleMathClose, let end = scanDoubleMath(source, from: i) {
            flush()
            let pieceStart = pool.count
            pool.append(contentsOf: source[i..<end])
            pieces.append(Piece(start: pieceStart, end: pool.count, kind: .literal))
            literalStart = pool.count
            i = end
          } else {
            if run == 2 { hasDoubleMathClose = false }
            pool.append(contentsOf: source[i..<(i + run)])
            i += run
          }
        } else if hasSingleMathClose, let end = scanSingleMath(source, from: i) {
          flush()
          let pieceStart = pool.count
          pool.append(contentsOf: source[i..<end])
          pieces.append(Piece(start: pieceStart, end: pool.count, kind: .literal))
          literalStart = pool.count
          i = end
        } else {
          if i + 1 < n, !CharacterClass.isWhitespace(source[i + 1]) {
            hasSingleMathClose = false
          }
          pool.append(unit)
          i += 1
        }
      case 0x2A, 0x3D, 0x5F, 0x7E:
        var run = 0
        while i + run < n, source[i + run] == unit { run += 1 }
        if (unit == 0x7E && run > 2) || (unit == 0x3D && run != 2) {
          pool.append(contentsOf: source[i..<(i + run)])
          i += run
          continue
        }
        let before: UInt16? = i > 0 ? source[i - 1] : nil
        let after: UInt16? = i + run < n ? source[i + run] : nil
        let (canOpen, canClose) = flanking(unit: unit, before: before, after: after)
        if !canOpen && !canClose {
          pool.append(contentsOf: source[i..<(i + run)])
          i += run
          continue
        }
        flush()
        let pieceStart = pool.count
        pool.append(contentsOf: source[i..<(i + run)])
        pieces.append(Piece(start: pieceStart, end: pool.count, kind: .delimiter))
        literalStart = pool.count
        delimiters.append(
          Delimiter(
            piece: pieces.count - 1, unit: unit, count: run, original: run, canOpen: canOpen,
            canClose: canClose))
        i += run
      case 0x21:
        if hasWikiLinkClose, i + 2 < n, source[i + 1] == 0x5B, source[i + 2] == 0x5B,
          let end = scanObsidianWikiLink(
            source, from: i, isEmbed: true, references: references,
            hasWikiLinkClose: &hasWikiLinkClose)
        {
          flush()
          let pieceStart = pool.count
          pool.append(contentsOf: source[i..<end])
          pieces.append(Piece(start: pieceStart, end: pool.count, kind: .literal))
          literalStart = pool.count
          i = end
        } else if i + 1 < n, source[i + 1] == 0x5B {
          flush()
          let pieceStart = pool.count
          pool.append(0x21)
          pool.append(0x5B)
          pieces.append(Piece(start: pieceStart, end: pool.count, kind: .bracketOpen))
          literalStart = pool.count
          brackets.append(
            Bracket(
              piece: pieces.count - 1, sourceIndex: i + 2, delimiterBottom: delimiters.count,
              isActive: true, isImage: true))
          i += 2
        } else {
          pool.append(unit)
          i += 1
        }
      case 0x5B:
        if hasWikiLinkClose, i + 1 < n, source[i + 1] == 0x5B,
          let end = scanObsidianWikiLink(
            source, from: i, isEmbed: false, references: references,
            hasWikiLinkClose: &hasWikiLinkClose)
        {
          flush()
          let pieceStart = pool.count
          pool.append(contentsOf: source[i..<end])
          pieces.append(Piece(start: pieceStart, end: pool.count, kind: .literal))
          literalStart = pool.count
          i = end
        } else {
          flush()
          let pieceStart = pool.count
          pool.append(unit)
          pieces.append(Piece(start: pieceStart, end: pool.count, kind: .bracketOpen))
          literalStart = pool.count
          brackets.append(
            Bracket(
              piece: pieces.count - 1, sourceIndex: i + 1, delimiterBottom: delimiters.count,
              isActive: true))
          i += 1
        }
      case 0x5D:
        guard let opener = brackets.last else {
          pool.append(unit)
          i += 1
          continue
        }
        if opener.isImage {
          brackets.removeLast()
          if let destination = scanDestination(source, from: i + 1) {
            pool.append(contentsOf: source[i..<destination.end])
            i = destination.end
          } else if !references.isEmpty,
            let resolved = resolveReference(
              source, opener: opener, closeIndex: i, references: references),
            resolved.end > i + 1
          {
            pool.append(contentsOf: source[i..<resolved.end])
            i = resolved.end
          } else {
            pool.append(unit)
            i += 1
          }
          continue
        }
        if !opener.isActive {
          brackets.removeLast()
          pool.append(unit)
          i += 1
          continue
        }
        let resolvedLink: ResolvedLink?
        if let destination = scanDestination(source, from: i + 1) {
          resolvedLink = ResolvedLink(
            url: destination.url, title: destination.title, end: destination.end, kind: nil,
            rawSuffix: destination.rawSuffix)
        } else if !references.isEmpty {
          resolvedLink = resolveReference(
            source, opener: opener, closeIndex: i, references: references)
        } else {
          resolvedLink = nil
        }
        if let resolved = resolvedLink {
          flush()
          pieces.append(Piece(start: 0, end: 0, kind: .bracketClose))
          let closePiece = pieces.count - 1
          pieces[opener.piece].end = pieces[opener.piece].start
          if opener.delimiterBottom < delimiters.count {
            processEmphasis(&delimiters, &pieces, &wraps, bottom: opener.delimiterBottom)
            delimiters.removeSubrange(min(opener.delimiterBottom, delimiters.count)...)
          }
          wraps.append(
            .between(
              open: opener.piece, close: closePiece,
              style: .link(resolved.url, title: resolved.title),
              linkReference: resolved.kind, inlineLinkFormat: resolved.rawSuffix))
          brackets.removeLast()
          for k in brackets.indices { brackets[k].isActive = false }
          i = resolved.end
        } else {
          brackets.removeLast()
          pool.append(unit)
          i += 1
        }
      case 0x68, 0x77, 0x66:
        let previous: UInt16? = i > 0 ? source[i - 1] : nil
        if isExtendedAutolinkBoundary(previous),
          !brackets.contains(where: \.isActive),
          let (end, url) = scanExtendedAutolinkRange(source, from: i)
        {
          flush()
          let pieceStart = pool.count
          pool.append(contentsOf: source[i..<end])
          pieces.append(
            Piece(start: pieceStart, end: pool.count, kind: .literal, style: .link(url)))
          literalStart = pool.count
          i = end
        } else {
          pool.append(unit)
          i += 1
        }
      case 0x40:
        if !brackets.contains(where: \.isActive),
          let email = scanEmailAutolink(source, at: i, available: pool.count - literalStart)
        {
          pool.removeLast(i - email.start)
          if !rawFragments.isEmpty {
            rawFragments.removeAll { $0.poolRange.upperBound > pool.count }
          }
          flush()
          let pieceStart = pool.count
          pool.append(contentsOf: source[email.start..<email.end])
          pieces.append(
            Piece(start: pieceStart, end: pool.count, kind: .literal, style: .link(email.url)))
          literalStart = pool.count
          i = email.end
        } else {
          pool.append(unit)
          i += 1
        }
      default:
        pool.append(unit)
        i += 1
      }
    }
    flush()
    if !delimiters.isEmpty {
      processEmphasis(&delimiters, &pieces, &wraps, bottom: 0)
    }
    return (
      assemble(pieces, wraps, pool: pool, rawFragments: rawFragments), openedCode,
      hasUnclosedBacktick
    )
  }

  private static func hasPotentialInlineSyntax(_ source: [UInt16]) -> Bool {
    source.withUnsafeBufferPointer { buffer in
      let count = buffer.count
      var i = 0
      while i < count {
        let unit = buffer[i]
        if unit < 0x80 {
          switch unit {
          case 0x26, 0x2A, 0x3C, 0x40, 0x5B, 0x5C, 0x5F, 0x60, 0x7E:
            return true
          case 0x3A:
            if i + 1 < count, buffer[i + 1] == 0x2F { return true }
          case 0x3D:
            if i + 1 < count, buffer[i + 1] == 0x3D { return true }
          case 0x77:
            if i + 1 < count, buffer[i + 1] == 0x77 { return true }
          default:
            break
          }
        }
        i += 1
      }
      return false
    }
  }

  private static func isExtendedAutolinkBoundary(_ unit: UInt16?) -> Bool {
    guard let unit else { return true }
    if unit == 0x20 || unit == 0x09 || unit == 0x2A || unit == 0x5F || unit == 0x7E || unit == 0x28
    {
      return true
    }
    return CharacterClass.isWhitespace(unit)
  }

  private static func hasPrefix(_ source: [UInt16], at start: Int, prefix: [UInt16]) -> Bool {
    let prefixCount = prefix.count
    guard start + prefixCount <= source.count else { return false }
    var k = 0
    while k < prefixCount {
      if source[start + k] != prefix[k] { return false }
      k += 1
    }
    return true
  }

  private static func isTrailingAutolinkPunctuation(_ unit: UInt16) -> Bool {
    switch unit {
    case 0x3F, 0x21, 0x2E, 0x2C, 0x3A, 0x2A, 0x5F, 0x7E:
      return true
    default:
      return false
    }
  }

  private static func scanExtendedAutolinkRange(
    _ source: [UInt16], from start: Int
  ) -> (Int, String)? {
    guard start < source.count else { return nil }
    let prefixLength: Int
    let scheme: String
    let minSegments: Int
    switch source[start] {
    case 0x68:
      if hasPrefix(source, at: start, prefix: httpsPrefix) {
        prefixLength = httpsPrefix.count
        scheme = ""
        minSegments = 2
      } else if hasPrefix(source, at: start, prefix: httpPrefix) {
        prefixLength = httpPrefix.count
        scheme = ""
        minSegments = 2
      } else {
        return nil
      }
    case 0x66:
      guard hasPrefix(source, at: start, prefix: ftpPrefix) else { return nil }
      prefixLength = ftpPrefix.count
      scheme = ""
      minSegments = 2
    case 0x77:
      guard hasPrefix(source, at: start, prefix: wwwPrefix) else { return nil }
      prefixLength = wwwPrefix.count
      scheme = "http://"
      minSegments = 1
    default:
      return nil
    }
    var end = start + prefixLength
    let domainStart = end
    while end < source.count {
      let unit = source[end]
      if CharacterClass.isWhitespace(unit) || unit == 0x3C { break }
      end += 1
    }
    var domainEnd = domainStart
    while domainEnd < end,
      CharacterClass.isAlphanumeric(source[domainEnd]) || source[domainEnd] == 0x2E
        || source[domainEnd] == 0x2D || source[domainEnd] == 0x5F
    {
      domainEnd += 1
    }
    var segmentCount = 0
    var hasPreviousUnderscore = false
    var hasCurrentUnderscore = false
    var cursor = domainStart
    while cursor < domainEnd {
      while cursor < domainEnd, source[cursor] == 0x2E { cursor += 1 }
      guard cursor < domainEnd else { break }
      var hasUnderscore = false
      while cursor < domainEnd, source[cursor] != 0x2E {
        if source[cursor] == 0x5F { hasUnderscore = true }
        cursor += 1
      }
      hasPreviousUnderscore = hasCurrentUnderscore
      hasCurrentUnderscore = hasUnderscore
      segmentCount += 1
    }
    guard segmentCount >= minSegments else { return nil }
    if hasPreviousUnderscore || hasCurrentUnderscore { return nil }
    var opens = 0
    var closes = 0
    var scan = start
    while scan < end {
      let unit = source[scan]
      if unit == 0x28 { opens += 1 }
      if unit == 0x29 { closes += 1 }
      scan += 1
    }
    while end > domainStart {
      let last = source[end - 1]
      if isTrailingAutolinkPunctuation(last) {
        end -= 1
        continue
      }
      if last == 0x29, closes > opens {
        closes -= 1
        end -= 1
        continue
      }
      if last == 0x3B {
        var suffix = end - 1
        while suffix > domainStart, CharacterClass.isAlphanumeric(source[suffix - 1]) {
          suffix -= 1
        }
        if suffix < end - 1, suffix > domainStart, source[suffix - 1] == 0x26 {
          end = suffix - 1
        }
      }
      break
    }
    guard end > domainStart else { return nil }
    let decoded = String(decoding: source[start..<end], as: UTF16.self)
    return (end, scheme.isEmpty ? decoded : scheme + decoded)
  }

  private static func flanking(unit: UInt16, before: UInt16?, after: UInt16?) -> (Bool, Bool) {
    let afterSpace = CharacterClass.isWhitespace(after)
    let beforeSpace = CharacterClass.isWhitespace(before)
    let afterPunct = CharacterClass.isPunctuation(after)
    let beforePunct = CharacterClass.isPunctuation(before)
    let left =
      !afterSpace
      && (!afterPunct || beforeSpace || beforePunct || CharacterClass.isCJK(before))
    let right =
      !beforeSpace
      && (!beforePunct || afterSpace || afterPunct || CharacterClass.isCJK(after))
    if unit == 0x5F {
      return (left && (!right || beforePunct), right && (!left || afterPunct))
    }
    return (left, right)
  }

  private static func processEmphasis(
    _ delimiters: inout [Delimiter], _ pieces: inout [Piece], _ wraps: inout [Wrap], bottom: Int
  ) {
    var openersFloor: [Int: Int] = [:]
    var closerIndex = bottom
    while closerIndex < delimiters.count {
      let closer = delimiters[closerIndex]
      if !closer.canClose {
        closerIndex += 1
        continue
      }
      let floorKey =
        Int(closer.unit) << 32 | (closer.canOpen ? 1 << 31 : 0)
        | (closer.unit == 0x7E ? closer.original : closer.original % 3)
      let floor = openersFloor[floorKey] ?? -1
      var openerIndex = closerIndex - 1
      var found: Int?
      while openerIndex >= bottom, delimiters[openerIndex].piece > floor {
        let opener = delimiters[openerIndex]
        if opener.unit == closer.unit && opener.canOpen {
          let oddMatch =
            (opener.canClose || closer.canOpen) && (opener.original + closer.original) % 3 == 0
            && !(opener.original % 3 == 0 && closer.original % 3 == 0)
          let tildeMismatch = closer.unit == 0x7E && opener.count != closer.count
          if !oddMatch && !tildeMismatch {
            found = openerIndex
            break
          }
        }
        openerIndex -= 1
      }
      guard let openerAt = found else {
        openersFloor[floorKey] = closerIndex > 0 ? delimiters[closerIndex - 1].piece : -1
        if !closer.canOpen { delimiters[closerIndex].canClose = false }
        closerIndex += 1
        continue
      }
      let use: Int
      let style: InlineStyle
      let inlineDelimiter: InlineDelimiterKind?
      if closer.unit == 0x7E {
        use = closer.count
        style = .strike
        inlineDelimiter = use == 1 ? .strikeSingleTilde : nil
      } else if closer.unit == 0x3D {
        use = 2
        style = .highlight
        inlineDelimiter = nil
      } else if delimiters[openerAt].count >= 2 && closer.count >= 2 {
        use = 2
        style = .bold
        inlineDelimiter = closer.unit == 0x5F ? .boldUnderscore : nil
      } else {
        use = 1
        style = .italic
        inlineDelimiter = closer.unit == 0x5F ? .italicUnderscore : nil
      }
      let openPiece = delimiters[openerAt].piece
      let closePiece = closer.piece
      wraps.append(
        .between(
          open: openPiece, close: closePiece, style: style, inlineDelimiter: inlineDelimiter))
      pieces[openPiece].end -= use
      pieces[closePiece].start += use
      delimiters[openerAt].count -= use
      delimiters[closerIndex].count -= use
      delimiters.removeSubrange((openerAt + 1)..<closerIndex)
      closerIndex = openerAt + 1
      if delimiters[openerAt].count == 0 {
        delimiters.remove(at: openerAt)
        closerIndex -= 1
      }
      if delimiters[closerIndex].count == 0 {
        delimiters.remove(at: closerIndex)
      }
    }
  }

  private static func assemble(
    _ pieces: [Piece], _ wraps: [Wrap], pool: [UInt16], rawFragments: [RawFragment]
  ) -> InlineParseResult {
    if wraps.isEmpty {
      var hasStyle = false
      var isContiguous = true
      var expectedStart = 0
      for piece in pieces {
        if piece.style != nil, piece.start < piece.end { hasStyle = true }
        if piece.start != expectedStart { isContiguous = false }
        expectedStart = piece.end
      }
      if !hasStyle && isContiguous && expectedStart == pool.count {
        let inlineSources = rawFragments.map {
          InlineSourceAnnotation($0.poolRange, source: $0.source)
        }
        return InlineParseResult(text: pool, spans: [], inlineSources: inlineSources)
      }
    }
    var starts: [Int] = []
    starts.reserveCapacity(pieces.count + 1)
    var text: [UInt16] = []
    text.reserveCapacity(pool.count)
    var spans: [InlineSpan] = []
    spans.reserveCapacity(wraps.count)
    var inlineDelimiters: [InlineDelimiterAnnotation] = []
    var inlineSources: [InlineSourceAnnotation] = []
    var fragmentCursor = 0
    for piece in pieces {
      starts.append(text.count)
      let length = piece.end - piece.start
      if length > 0 {
        let textBase = text.count
        if let style = piece.style {
          let range = textBase..<(textBase + length)
          spans.append(InlineSpan(range, style))
          if let delimiter = piece.inlineDelimiter {
            inlineDelimiters.append(InlineDelimiterAnnotation(range, delimiter))
          }
        }
        if !rawFragments.isEmpty, piece.style != .code {
          while fragmentCursor < rawFragments.count,
            rawFragments[fragmentCursor].poolRange.upperBound <= piece.start
          {
            fragmentCursor += 1
          }
          var scan = fragmentCursor
          while scan < rawFragments.count,
            rawFragments[scan].poolRange.lowerBound < piece.end
          {
            let fragment = rawFragments[scan]
            if fragment.poolRange.lowerBound >= piece.start,
              fragment.poolRange.upperBound <= piece.end
            {
              let mappedLower = textBase + (fragment.poolRange.lowerBound - piece.start)
              let mappedUpper = textBase + (fragment.poolRange.upperBound - piece.start)
              inlineSources.append(
                InlineSourceAnnotation(mappedLower..<mappedUpper, source: fragment.source))
            }
            scan += 1
          }
          fragmentCursor = scan
        }
        text.append(contentsOf: pool[piece.start..<piece.end])
      }
    }
    starts.append(text.count)
    var linkReferences: [LinkReferenceAnnotation] = []
    var inlineLinkFormats: [InlineLinkFormatAnnotation] = []
    for wrap in wraps {
      switch wrap {
      case .between(
        let open, let close, let style, let linkReference, let inlineDelimiter,
        let inlineLinkFormat):
        let lower = starts[open + 1]
        let upper = starts[close]
        if lower < upper {
          let range = lower..<upper
          spans.append(InlineSpan(range, style))
          if let linkReference {
            linkReferences.append(LinkReferenceAnnotation(range, linkReference))
          }
          if let inlineDelimiter {
            inlineDelimiters.append(InlineDelimiterAnnotation(range, inlineDelimiter))
          }
          if let inlineLinkFormat {
            inlineLinkFormats.append(
              InlineLinkFormatAnnotation(range, rawSuffix: inlineLinkFormat))
          }
        }
      }
    }
    return InlineParseResult(
      text: text, spans: spans, linkReferences: linkReferences, inlineDelimiters: inlineDelimiters,
      inlineSources: inlineSources, inlineLinkFormats: inlineLinkFormats)
  }

  private static func findMultilineBacktickRun(
    _ followingLines: ArraySlice<[UInt16]>, length: Int,
    index cachedIndex: inout [Int: (lineIndex: Int, column: Int)]?
  ) -> (lineIndex: Int, column: Int)? {
    if cachedIndex == nil {
      var firstMatchByLength: [Int: (lineIndex: Int, column: Int)] = [:]
      for lineIndex in followingLines.indices {
        let line = followingLines[lineIndex]
        var i = 0
        while i < line.count {
          if line[i] == 0x60 {
            var run = 0
            while i + run < line.count, line[i + run] == 0x60 { run += 1 }
            if firstMatchByLength[run] == nil {
              firstMatchByLength[run] = (lineIndex, i)
            }
            i += run
          } else {
            i += 1
          }
        }
      }
      cachedIndex = firstMatchByLength
    }
    return cachedIndex?[length]
  }

  private static func scanAutolink(_ source: [UInt16], from start: Int) -> (
    label: Range<Int>, url: String, end: Int
  )? {
    let rest = source[(start + 1)...]
    guard
      let end = rest.firstIndex(where: isAutolinkBoundary), source[end] == 0x3E
    else { return nil }
    let label = rest[..<end]
    guard let url = angleAutolinkDestination(label) else { return nil }
    return ((start + 1)..<end, url, end + 1)
  }

  private static func isAutolinkBoundary(_ unit: UInt16) -> Bool {
    unit == 0x3E || unit == 0x3C || unit <= 0x20 || unit == 0x7F
  }

  private static func isEmailLocalPunctuation(_ unit: UInt16) -> Bool {
    switch unit {
    case 0x21, 0x23, 0x24, 0x25, 0x26, 0x27, 0x2A, 0x2B, 0x2D, 0x2E, 0x2F, 0x3D, 0x3F, 0x5E, 0x5F,
      0x60, 0x7B, 0x7C, 0x7D, 0x7E:
      return true
    default:
      return false
    }
  }

  private static func angleEmailDestination(_ label: ArraySlice<UInt16>) -> String? {
    guard let separator = label.firstIndex(of: 0x40), separator != label.startIndex else {
      return nil
    }
    let local = label[..<separator]
    guard local.allSatisfy({ CharacterClass.isAlphanumeric($0) || isEmailLocalPunctuation($0) })
    else {
      return nil
    }
    let domain = label[(separator + 1)...]
    guard !domain.isEmpty else { return nil }
    let sections = domain.split(separator: 0x2E, omittingEmptySubsequences: false)
    guard
      sections.allSatisfy({ section in
        section.count <= 63
          && section.first.map(CharacterClass.isAlphanumeric) == true
          && section.last.map(CharacterClass.isAlphanumeric) == true
          && section.allSatisfy { CharacterClass.isAlphanumeric($0) || $0 == 0x2D }
      })
    else { return nil }
    let address = String(decoding: local, as: UTF16.self)
    guard let encoded = address.addingPercentEncoding(withAllowedCharacters: emailLocalAllowed)
    else {
      return nil
    }
    return "mailto:" + encoded + "@" + String(decoding: domain, as: UTF16.self)
  }

  private static func scanDestination(
    _ source: [UInt16], from start: Int
  ) -> ScannedDestination? {
    guard start < source.count, source[start] == 0x28 else { return nil }
    var i = skipDestinationPadding(source, from: start + 1)
    let hasLeadingPadding = i > start + 1
    if i < source.count, source[i] == 0x3C {
      i += 1
      let urlStart = i
      var escaped: [UInt16]?
      while i < source.count {
        let unit = source[i]
        if unit == 0x3E { break }
        if unit == 0x3C || unit == 0x0A { return nil }
        if unit == 0x5C, i + 1 < source.count, CharacterClass.isASCIIPunctuation(source[i + 1]) {
          if escaped == nil { escaped = Array(source[urlStart..<i]) }
          escaped?.append(source[i + 1])
          i += 2
          continue
        }
        if unit == 0x26, let (entity, end) = CharacterEntityTable.decode(source, from: i),
          entity != [0x0A], entity != [0x0D]
        {
          if escaped == nil { escaped = Array(source[urlStart..<i]) }
          escaped?.append(contentsOf: entity)
          i = end
          continue
        }
        escaped?.append(unit)
        i += 1
      }
      guard i < source.count, source[i] == 0x3E else { return nil }
      let decoded =
        if let escaped {
          String(decoding: escaped, as: UTF16.self)
        } else {
          String(decoding: source[urlStart..<i], as: UTF16.self)
        }
      guard let result = scanOptionalTitleAndClose(source, from: i + 1, url: decoded) else {
        return nil
      }
      return ScannedDestination(
        url: result.url, title: result.title, end: result.end,
        rawSuffix: String(decoding: source[start..<result.end], as: UTF16.self)
      )
    }
    var depth = 0
    let urlStart = i
    var escaped: [UInt16]?
    while i < source.count {
      let unit = source[i]
      if unit == 0x5C, i + 1 < source.count, CharacterClass.isASCIIPunctuation(source[i + 1]) {
        if escaped == nil { escaped = Array(source[urlStart..<i]) }
        escaped?.append(source[i + 1])
        i += 2
        continue
      }
      if unit == 0x26, let (entity, end) = CharacterEntityTable.decode(source, from: i),
        entity != [0x0A], entity != [0x0D]
      {
        if escaped == nil { escaped = Array(source[urlStart..<i]) }
        escaped?.append(contentsOf: entity)
        i = end
        continue
      }
      if unit == 0x20 || unit == 0x09 {
        guard depth == 0 else { return nil }
        let decoded =
          if let escaped {
            String(decoding: escaped, as: UTF16.self)
          } else {
            String(decoding: source[urlStart..<i], as: UTF16.self)
          }
        guard let result = scanOptionalTitleAndClose(source, from: i, url: decoded) else {
          return nil
        }
        let isNonDefault = hasLeadingPadding || escaped != nil || result.isNonDefault
        let rawSuffix =
          isNonDefault ? String(decoding: source[start..<result.end], as: UTF16.self) : nil
        return ScannedDestination(
          url: result.url, title: result.title, end: result.end, rawSuffix: rawSuffix)
      }
      if unit <= 0x20 { return nil }
      if unit == 0x28 { depth += 1 }
      if unit == 0x29 {
        if depth == 0 {
          let decoded =
            if let escaped {
              String(decoding: escaped, as: UTF16.self)
            } else {
              String(decoding: source[urlStart..<i], as: UTF16.self)
            }
          let end = i + 1
          let isNonDefault = hasLeadingPadding || escaped != nil
          let rawSuffix =
            isNonDefault ? String(decoding: source[start..<end], as: UTF16.self) : nil
          return ScannedDestination(url: decoded, title: nil, end: end, rawSuffix: rawSuffix)
        }
        depth -= 1
      }
      escaped?.append(unit)
      i += 1
    }
    return nil
  }

  private static func scanOptionalTitleAndClose(
    _ source: [UInt16], from start: Int, url: String
  ) -> ScannedTitleClose? {
    let next = skipDestinationPadding(source, from: start)
    guard next < source.count else { return nil }
    if source[next] == 0x29 {
      return ScannedTitleClose(url: url, title: nil, end: next + 1, isNonDefault: next > start)
    }
    guard next > start, let (title, afterTitle) = LinkReferenceTable.scanTitle(source, from: next)
    else { return nil }
    let close = skipDestinationPadding(source, from: afterTitle)
    guard close < source.count, source[close] == 0x29 else { return nil }
    let hasNonDefaultPadding = next - start != 1 || source[start] != 0x20 || close > afterTitle
    let hasNonDefaultQuote = source[next] != 0x22
    let hasNonDefaultTitleContent =
      title == nil || source[(next + 1)..<(afterTitle - 1)].contains { $0 == 0x26 || $0 == 0x5C }
    return ScannedTitleClose(
      url: url, title: title, end: close + 1,
      isNonDefault: hasNonDefaultPadding || hasNonDefaultQuote || hasNonDefaultTitleContent
    )
  }

  private static func skipDestinationPadding(_ source: [UInt16], from start: Int) -> Int {
    var index = start
    while index < source.count, source[index] == 0x20 || source[index] == 0x09 {
      index += 1
    }
    return index
  }

  private static func resolveReference(
    _ source: [UInt16], opener: Bracket, closeIndex: Int, references: LinkReferenceTable
  ) -> ResolvedLink? {
    if closeIndex + 1 < source.count, source[closeIndex + 1] == 0x5B,
      let (labelRange, end) = scanBracketLabel(source, from: closeIndex + 1)
    {
      if labelRange.isEmpty {
        let candidate = source[opener.sourceIndex..<closeIndex]
        guard isValidReferenceLabel(candidate),
          let resolved = references.resolve(for: candidate)
        else { return nil }
        let rawLabel = String(decoding: candidate, as: UTF16.self)
        return ResolvedLink(
          url: resolved.destination, title: resolved.title, end: end,
          kind: .collapsed(rawLabel: rawLabel))
      }
      guard let resolved = references.resolve(for: source[labelRange]) else { return nil }
      let rawLabel = String(decoding: source[labelRange], as: UTF16.self)
      return ResolvedLink(
        url: resolved.destination, title: resolved.title, end: end,
        kind: .full(rawLabel: rawLabel))
    }
    let candidate = source[opener.sourceIndex..<closeIndex]
    guard isValidReferenceLabel(candidate), let resolved = references.resolve(for: candidate)
    else { return nil }
    let rawLabel = String(decoding: candidate, as: UTF16.self)
    return ResolvedLink(
      url: resolved.destination, title: resolved.title, end: closeIndex + 1,
      kind: .shortcut(rawLabel: rawLabel))
  }

  private static func scanBracketLabel(
    _ source: [UInt16], from start: Int
  ) -> (label: Range<Int>, end: Int)? {
    guard start < source.count, source[start] == 0x5B else { return nil }
    var i = start + 1
    var length = 0
    while i < source.count {
      let unit = source[i]
      if unit == 0x5C, i + 1 < source.count {
        i += 2
        length += 2
        if length > 999 { return nil }
        continue
      }
      if unit == 0x5B { return nil }
      if unit == 0x5D { return ((start + 1)..<i, i + 1) }
      i += 1
      length += 1
      if length > 999 { return nil }
    }
    return nil
  }

  private static func scanRawHTML(
    _ source: [UInt16], from start: Int,
    hasCommentClose: inout Bool,
    hasProcessingClose: inout Bool,
    hasCDATAClose: inout Bool,
    hasDeclarationClose: inout Bool
  ) -> Int? {
    let n = source.count
    guard start + 1 < n else { return nil }
    let next = source[start + 1]
    if isASCIILetter(next) {
      var i = start + 2
      while i < n, isHTMLTagNameChar(source[i]) { i += 1 }
      while i < n {
        let wsStart = i
        while i < n, isHTMLSpace(source[i]) { i += 1 }
        if i < n, source[i] == 0x3E { return i + 1 }
        if i + 1 < n, source[i] == 0x2F, source[i + 1] == 0x3E { return i + 2 }
        guard i > wsStart, i < n, isHTMLAttributeNameStart(source[i]) else { return nil }
        i += 1
        while i < n, isHTMLAttributeNameChar(source[i]) { i += 1 }
        let afterName = i
        while i < n, isHTMLSpace(source[i]) { i += 1 }
        if i < n, source[i] == 0x3D {
          i += 1
          while i < n, isHTMLSpace(source[i]) { i += 1 }
          guard i < n else { return nil }
          if source[i] == 0x22 || source[i] == 0x27 {
            let quote = source[i]
            i += 1
            while i < n, source[i] != quote { i += 1 }
            guard i < n else { return nil }
            i += 1
          } else if isUnquotedHTMLAttributeValueChar(source[i]) {
            while i < n, isUnquotedHTMLAttributeValueChar(source[i]) { i += 1 }
          } else {
            return nil
          }
        } else {
          i = afterName
        }
      }
      return nil
    }
    if next == 0x2F {
      var i = start + 2
      guard i < n, isASCIILetter(source[i]) else { return nil }
      i += 1
      while i < n, isHTMLTagNameChar(source[i]) { i += 1 }
      while i < n, isHTMLSpace(source[i]) { i += 1 }
      guard i < n, source[i] == 0x3E else { return nil }
      return i + 1
    }
    if next == 0x21 {
      if start + 3 < n, source[start + 2] == 0x2D, source[start + 3] == 0x2D {
        if start + 4 < n, source[start + 4] == 0x3E { return start + 5 }
        if start + 5 < n, source[start + 4] == 0x2D, source[start + 5] == 0x3E { return start + 6 }
        guard hasCommentClose else { return nil }
        var j = start + 4
        while j + 2 < n {
          if source[j] == 0x2D, source[j + 1] == 0x2D, source[j + 2] == 0x3E { return j + 3 }
          j += 1
        }
        hasCommentClose = false
        return nil
      }
      if hasPrefix(source, at: start, prefix: cdataPrefix) {
        guard hasCDATAClose else { return nil }
        var j = start + cdataPrefix.count
        while j + 2 < n {
          if source[j] == 0x5D, source[j + 1] == 0x5D, source[j + 2] == 0x3E { return j + 3 }
          j += 1
        }
        hasCDATAClose = false
        return nil
      }
      if start + 2 < n, isASCIIUppercase(source[start + 2]) {
        guard hasDeclarationClose else { return nil }
        var i = start + 3
        while i < n, source[i] != 0x3E { i += 1 }
        if i < n { return i + 1 }
        hasDeclarationClose = false
        return nil
      }
      return nil
    }
    if next == 0x3F {
      guard hasProcessingClose else { return nil }
      var j = start + 2
      while j + 1 < n {
        if source[j] == 0x3F, source[j + 1] == 0x3E { return j + 2 }
        j += 1
      }
      hasProcessingClose = false
      return nil
    }
    return nil
  }

  private static func scanObsidianComment(_ source: [UInt16], from start: Int) -> Int? {
    var j = start + 2
    while j + 1 < source.count {
      if source[j] == 0x25, source[j + 1] == 0x25 { return j + 2 }
      j += 1
    }
    return nil
  }

  private static func scanObsidianWikiLink(
    _ source: [UInt16], from start: Int, isEmbed: Bool, references: LinkReferenceTable,
    hasWikiLinkClose: inout Bool
  ) -> Int? {
    let n = source.count
    let contentStart = start + (isEmbed ? 3 : 2)
    guard contentStart < n else { return nil }
    var j = contentStart
    var hasNonWhitespace = false
    while j < n {
      let unit = source[j]
      if unit == 0x0A || unit == 0x0D { return nil }
      if unit == 0x5B, j + 1 < n, source[j + 1] == 0x5B { return nil }
      if unit == 0x5D, j + 1 < n, source[j + 1] == 0x5D {
        guard j > contentStart, hasNonWhitespace else { return nil }
        let end = j + 2
        if end < n, source[end] == 0x28 || source[end] == 0x5B { return nil }
        let body = source[contentStart..<j]
        if !references.isEmpty, isValidReferenceLabel(body), references.resolve(for: body) != nil {
          return nil
        }
        return end
      }
      if unit != 0x20 && unit != 0x09 { hasNonWhitespace = true }
      j += 1
    }
    hasWikiLinkClose = false
    return nil
  }

  private static func scanDoubleMath(_ source: [UInt16], from start: Int) -> Int? {
    let n = source.count
    var j = start + 2
    while j + 1 < n {
      if source[j] == 0x24, source[j + 1] == 0x24, j > start + 2, !isEscaped(source, at: j) {
        return j + 2
      }
      j += 1
    }
    return nil
  }

  private static func scanSingleMath(_ source: [UInt16], from start: Int) -> Int? {
    let n = source.count
    guard start + 2 < n, !CharacterClass.isWhitespace(source[start + 1]) else { return nil }
    var j = start + 2
    while j < n {
      if source[j] == 0x24, !isEscaped(source, at: j),
        !CharacterClass.isWhitespace(source[j - 1]),
        !(j + 1 < n && CharacterClass.isDigit(source[j + 1]))
      {
        return j + 1
      }
      j += 1
    }
    return nil
  }

  private static func isEscaped(_ source: [UInt16], at index: Int) -> Bool {
    var backslashes = 0
    var cursor = index - 1
    while cursor >= 0, source[cursor] == 0x5C {
      backslashes += 1
      cursor -= 1
    }
    return backslashes % 2 == 1
  }

  private static func isASCIILetter(_ unit: UInt16) -> Bool {
    (0x41...0x5A).contains(unit) || (0x61...0x7A).contains(unit)
  }

  private static func isASCIIUppercase(_ unit: UInt16) -> Bool {
    (0x41...0x5A).contains(unit)
  }

  private static func isHTMLTagNameChar(_ unit: UInt16) -> Bool {
    isASCIILetter(unit) || CharacterClass.isDigit(unit) || unit == 0x2D
  }

  private static func isHTMLAttributeNameStart(_ unit: UInt16) -> Bool {
    isASCIILetter(unit) || unit == 0x5F || unit == 0x3A
  }

  private static func isHTMLAttributeNameChar(_ unit: UInt16) -> Bool {
    isHTMLAttributeNameStart(unit) || CharacterClass.isDigit(unit) || unit == 0x2E || unit == 0x2D
  }

  private static func isHTMLSpace(_ unit: UInt16) -> Bool {
    unit == 0x20 || unit == 0x09 || unit == 0x0A
  }

  private static func isUnquotedHTMLAttributeValueChar(_ unit: UInt16) -> Bool {
    !isHTMLSpace(unit) && unit != 0x22 && unit != 0x27 && unit != 0x3D && unit != 0x3C
      && unit != 0x3E && unit != 0x60
  }
}
