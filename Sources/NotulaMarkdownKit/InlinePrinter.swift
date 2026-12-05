import Foundation
import NotulaKit

public enum InlinePrinter {
  private struct OpenSpan {
    let span: InlineSpan
    let contentStart: Int
    let reference: LinkReferenceKind?
    let delimiter: InlineDelimiterKind?
    let linkFormat: String?
    let isTripledBold: Bool
  }

  public enum Escaping: Int, CaseIterable, Sendable {
    case minimal
    case syntax
    case everything
  }

  public enum ItalicMarker: CaseIterable, Sendable {
    case asterisk
    case underscore
  }

  public static func canonicalSpans(_ spans: [InlineSpan], text: [UInt16]) -> [InlineSpan] {
    InlineSpanNormalizer.canonicalSpans(spans, text: text)
  }

  static func splitFormattingAtLinkBoundaries(_ spans: [InlineSpan]) -> [InlineSpan] {
    var linkBoundaries: [Int] = []
    for span in spans {
      if case .link = span.style {
        linkBoundaries.append(span.range.lowerBound)
        linkBoundaries.append(span.range.upperBound)
      }
    }
    guard !linkBoundaries.isEmpty else { return spans }
    linkBoundaries.sort()
    var result: [InlineSpan] = []
    result.reserveCapacity(spans.count)
    for span in spans {
      if span.style.isContainer {
        result.append(span)
        continue
      }
      var cursor = span.range.lowerBound
      for boundary in linkBoundaries {
        if boundary <= cursor { continue }
        if boundary >= span.range.upperBound { break }
        result.append(InlineSpan(cursor..<boundary, span.style))
        cursor = boundary
      }
      result.append(InlineSpan(cursor..<span.range.upperBound, span.style))
    }
    return result
  }

  public static func print(
    text: [UInt16], spans: [InlineSpan], escaping: Escaping, italic: ItalicMarker,
    bare: Bool = false, linkReferences: [LinkReferenceAnnotation] = [],
    inlineDelimiters: [InlineDelimiterAnnotation] = [],
    inlineSources: [InlineSourceAnnotation] = [],
    inlineLinkFormats: [InlineLinkFormatAnnotation] = []
  ) -> [UInt16] {
    print(
      text: text, spans: spans, escaping: escaping, italic: italic, bare: bare,
      linkReferences: linkReferences, references: nil, inlineDelimiters: inlineDelimiters,
      inlineSources: inlineSources, inlineLinkFormats: inlineLinkFormats)
  }

  static func print(
    text: [UInt16], spans: [InlineSpan], escaping: Escaping, italic: ItalicMarker,
    bare: Bool = false, linkReferences: [LinkReferenceAnnotation],
    references: LinkReferenceTable?,
    inlineDelimiters: [InlineDelimiterAnnotation] = [],
    inlineSources: [InlineSourceAnnotation] = [],
    inlineLinkFormats: [InlineLinkFormatAnnotation] = []
  ) -> [UInt16] {
    let referenceByRange: [Range<Int>: LinkReferenceKind] =
      linkReferences.isEmpty
      ? [:]
      : Dictionary(
        linkReferences.map { ($0.range, $0.kind) },
        uniquingKeysWith: { first, _ in first }
      )
    let delimiterBySpan: [InlineSpan: InlineDelimiterKind] =
      inlineDelimiters.isEmpty
      ? [:]
      : Dictionary(
        inlineDelimiters.map { (InlineSpan($0.range, $0.kind.style), $0.kind) },
        uniquingKeysWith: { first, _ in first }
      )
    let linkFormatByRange: [Range<Int>: String] =
      inlineLinkFormats.isEmpty
      ? [:]
      : Dictionary(
        inlineLinkFormats.map { ($0.range, $0.rawSuffix) },
        uniquingKeysWith: { first, _ in first }
      )
    let (effectiveSpans, tripledBold) = splitCrossingEmphasis(
      spans, text: text, italic: italic, delimiterBySpan: delimiterBySpan)
    var boundaries = Set<Int>([0, text.count])
    for span in effectiveSpans {
      boundaries.insert(span.range.lowerBound)
      boundaries.insert(span.range.upperBound)
    }
    let points = boundaries.sorted()
    var output: [UInt16] = []
    var stack: [OpenSpan] = []
    var skipUntil = 0
    for (index, point) in points.enumerated() {
      let active = effectiveSpans.filter {
        $0.range.lowerBound <= point && point < $0.range.upperBound
      }
      let closeFrom = stack.firstIndex { !active.contains($0.span) } ?? stack.count
      if closeFrom < stack.count {
        for open in stack[closeFrom...].reversed() {
          if let reference = open.reference {
            output.append(
              contentsOf: referenceCloser(reference, printedContent: output[open.contentStart...]))
          } else if open.isTripledBold {
            output.append(contentsOf: [0x2A, 0x2A, 0x2A, 0x2A, 0x2A, 0x2A])
          } else {
            output.append(
              contentsOf: closer(
                open.span.style, italic: italic, delimiter: open.delimiter,
                linkFormat: open.linkFormat))
          }
        }
        stack.removeSubrange(closeFrom...)
      }
      let opening = active.filter { candidate in !stack.contains { $0.span == candidate } }.sorted {
        if $0.range.upperBound != $1.range.upperBound {
          return $0.range.upperBound > $1.range.upperBound
        }
        return $0.style < $1.style
      }
      for span in opening {
        if point < skipUntil { continue }
        if span.style == .code {
          let preferredBackticks: Int?
          if case .codeBackticks(let count) = delimiterBySpan[span] {
            preferredBackticks = count
          } else {
            preferredBackticks = nil
          }
          output.append(
            contentsOf: codeSpan(
              Array(text[span.range]), preferredBackticks: preferredBackticks))
          skipUntil = span.range.upperBound
          continue
        }
        let reference = resolvableReference(
          for: span, referenceByRange: referenceByRange, references: references)
        let linkFormat: String?
        if case .link = span.style {
          linkFormat = linkFormatByRange[span.range]
        } else {
          linkFormat = nil
        }
        if reference == nil, linkFormat == nil, bare,
          isBareAutolink(span, text: text, spans: effectiveSpans)
        {
          output.append(contentsOf: text[span.range])
          skipUntil = span.range.upperBound
          continue
        }
        if reference == nil, linkFormat == nil, bare,
          isAngleAutolink(span, text: text, spans: effectiveSpans)
        {
          output.append(0x3C)
          output.append(contentsOf: text[span.range])
          output.append(0x3E)
          skipUntil = span.range.upperBound
          continue
        }
        let isTripledBold = tripledBold.contains(span)
        let delimiter = delimiterBySpan[span]
        if isTripledBold {
          output.append(contentsOf: [0x2A, 0x2A, 0x2A, 0x2A, 0x2A, 0x2A])
        } else {
          output.append(contentsOf: opener(span.style, italic: italic, delimiter: delimiter))
        }
        stack.append(
          OpenSpan(
            span: span, contentStart: output.count, reference: reference, delimiter: delimiter,
            linkFormat: linkFormat, isTripledBold: isTripledBold))
      }
      guard index + 1 < points.count else { continue }
      let next = points[index + 1]
      let from = max(point, skipUntil)
      if from < next {
        appendEscapedSegment(
          from: from, to: next, text: text, escaping: escaping, inlineSources: inlineSources,
          into: &output)
      }
    }
    for open in stack.reversed() {
      if let reference = open.reference {
        output.append(
          contentsOf: referenceCloser(reference, printedContent: output[open.contentStart...]))
      } else if open.isTripledBold {
        output.append(contentsOf: [0x2A, 0x2A, 0x2A, 0x2A, 0x2A, 0x2A])
      } else {
        output.append(
          contentsOf: closer(
            open.span.style, italic: italic, delimiter: open.delimiter,
            linkFormat: open.linkFormat))
      }
    }
    return output
  }

  static func isBareAutolink(_ span: InlineSpan, text: [UInt16], spans: [InlineSpan]) -> Bool {
    guard case .link(let url, let title) = span.style, (title ?? "").isEmpty else { return false }
    let shown = String(decoding: text[span.range], as: UTF16.self)
    let label = Array(text[span.range])
    let matchesBareEmail =
      label.firstIndex(of: 0x40).map { separator in
        guard
          let email = InlineParser.scanEmailAutolink(label, at: separator, available: separator),
          email.url == url, url == "mailto:" + shown
        else { return false }
        return email.start == 0 && email.end == label.count
      } ?? false
    let matches =
      ((shown.hasPrefix("https://") || shown.hasPrefix("http://") || shown.hasPrefix("ftp://"))
        && url == shown)
      || (shown.hasPrefix("www.") && url == "http://" + shown)
      || matchesBareEmail
    guard matches else { return false }
    return !spans.contains { $0 != span && $0.range.overlaps(span.range) }
  }

  static func isAngleAutolink(_ span: InlineSpan, text: [UInt16], spans: [InlineSpan]) -> Bool {
    guard case .link(let url, let title) = span.style, (title ?? "").isEmpty,
      InlineParser.angleAutolinkDestination(text[span.range]) == url
    else { return false }
    return !spans.contains { $0 != span && $0.range.overlaps(span.range) }
  }

  static func destination(_ url: String) -> String {
    var depth = 0
    var isBalanced = true
    for character in url {
      if character == "(" { depth += 1 }
      if character == ")" {
        depth -= 1
        if depth < 0 { isBalanced = false }
      }
    }
    let plain =
      isBalanced && depth == 0 && !url.isEmpty
      && !url.contains(where: { $0.isWhitespace || $0 == "<" || $0 == ">" || $0 == "\\" })
    let units = Array(url.utf16)
    if plain {
      guard units.contains(0x26) else { return url }
      var output: [UInt16] = []
      output.reserveCapacity(units.count)
      for i in units.indices {
        let unit = units[i]
        if unit == 0x26, CharacterEntityTable.decode(units, from: i) != nil {
          output.append(0x5C)
        }
        output.append(unit)
      }
      return String(decoding: output, as: UTF16.self)
    }
    var output: [UInt16] = [0x3C]
    output.reserveCapacity(units.count + 2)
    for i in units.indices {
      let unit = units[i]
      if unit == 0x3C || unit == 0x3E || unit == 0x5C
        || (unit == 0x26 && CharacterEntityTable.decode(units, from: i) != nil)
      {
        output.append(0x5C)
      }
      output.append(unit)
    }
    output.append(0x3E)
    return String(decoding: output, as: UTF16.self)
  }

  static func title(_ text: String) -> String {
    let units = Array(text.utf16)
    var output: [UInt16] = [0x22]
    output.reserveCapacity(units.count + 2)
    for i in units.indices {
      let unit = units[i]
      if unit == 0x22 || unit == 0x5C
        || (unit == 0x26 && CharacterEntityTable.decode(units, from: i) != nil)
      {
        output.append(0x5C)
      }
      output.append(unit)
    }
    output.append(0x22)
    return String(decoding: output, as: UTF16.self)
  }

  private static func splitCrossingEmphasis(
    _ spans: [InlineSpan], text: [UInt16], italic: ItalicMarker,
    delimiterBySpan: [InlineSpan: InlineDelimiterKind]
  ) -> (spans: [InlineSpan], tripledBold: Set<InlineSpan>) {
    guard italic == .asterisk else { return (spans, []) }
    let asteriskItalics = spans.filter {
      $0.style == .italic && delimiterBySpan[$0] != .italicUnderscore
    }
    guard !asteriskItalics.isEmpty else { return (spans, []) }
    var result: [InlineSpan] = []
    result.reserveCapacity(spans.count)
    var tripledBold: Set<InlineSpan> = []
    for span in spans {
      guard span.style == .bold, delimiterBySpan[span] != .boldUnderscore else {
        result.append(span)
        continue
      }
      var splitPoints: [Int] = []
      for italicSpan in asteriskItalics {
        let lower = span.range.lowerBound
        let upper = span.range.upperBound
        let italicLower = italicSpan.range.lowerBound
        let italicUpper = italicSpan.range.upperBound
        if lower < italicLower, italicLower < upper, upper < italicUpper,
          canBothOpenAndCloseAsterisk(text, at: italicLower)
        {
          splitPoints.append(italicLower)
        } else if italicLower < lower, lower < italicUpper, italicUpper < upper,
          canBothOpenAndCloseAsterisk(text, at: italicUpper)
        {
          splitPoints.append(italicUpper)
        }
      }
      guard !splitPoints.isEmpty else {
        result.append(span)
        continue
      }
      splitPoints.sort()
      var cursor = span.range.lowerBound
      var isFirst = true
      for point in splitPoints {
        if point <= cursor || point >= span.range.upperBound { continue }
        let piece = InlineSpan(cursor..<point, .bold)
        result.append(piece)
        if !isFirst { tripledBold.insert(piece) }
        isFirst = false
        cursor = point
      }
      let tail = InlineSpan(cursor..<span.range.upperBound, .bold)
      result.append(tail)
      if !isFirst { tripledBold.insert(tail) }
    }
    return (result, tripledBold)
  }

  private static func canBothOpenAndCloseAsterisk(_ text: [UInt16], at index: Int) -> Bool {
    guard index > 0, index < text.count else { return false }
    let before = text[index - 1]
    let after = text[index]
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
    return left && right
  }

  private static func opener(
    _ style: InlineStyle, italic: ItalicMarker, delimiter: InlineDelimiterKind?
  ) -> [UInt16] {
    switch style {
    case .bold:
      delimiter == .boldUnderscore ? [0x5F, 0x5F] : [0x2A, 0x2A]
    case .italic:
      if delimiter == .italicUnderscore {
        [0x5F]
      } else {
        italic == .asterisk ? [0x2A] : [0x5F]
      }
    case .strike:
      delimiter == .strikeSingleTilde ? [0x7E] : [0x7E, 0x7E]
    case .highlight:
      [0x3D, 0x3D]
    case .link:
      [0x5B]
    case .code:
      []
    }
  }

  private static func closer(
    _ style: InlineStyle, italic: ItalicMarker, delimiter: InlineDelimiterKind?,
    linkFormat: String? = nil
  ) -> [UInt16] {
    switch style {
    case .bold:
      return delimiter == .boldUnderscore ? [0x5F, 0x5F] : [0x2A, 0x2A]
    case .italic:
      if delimiter == .italicUnderscore {
        return [0x5F]
      }
      return italic == .asterisk ? [0x2A] : [0x5F]
    case .strike:
      return delimiter == .strikeSingleTilde ? [0x7E] : [0x7E, 0x7E]
    case .highlight:
      return [0x3D, 0x3D]
    case .link(let url, let title):
      if let linkFormat {
        return Array("]\(linkFormat)".utf16)
      }
      if let title, !title.isEmpty {
        return Array("](\(destination(url)) \(Self.title(title)))".utf16)
      }
      return Array("](\(destination(url)))".utf16)
    case .code:
      return []
    }
  }

  private static func resolvableReference(
    for span: InlineSpan, referenceByRange: [Range<Int>: LinkReferenceKind],
    references: LinkReferenceTable?
  ) -> LinkReferenceKind? {
    guard case .link(let url, let title) = span.style,
      let kind = referenceByRange[span.range]
    else { return nil }
    if let references {
      let rawLabelUnits = Array(kind.rawLabel.utf16)
      guard let resolved = references.resolve(for: rawLabelUnits[...]),
        resolved.destination == url && resolved.title == title
      else { return nil }
    }
    return kind
  }

  private static func referenceCloser(
    _ kind: LinkReferenceKind, printedContent: ArraySlice<UInt16>
  ) -> [UInt16] {
    switch kind {
    case .full(let rawLabel):
      return Array("][\(rawLabel)]".utf16)
    case .collapsed(let rawLabel):
      if canUseImplicitLabel(printedContent, rawLabel: rawLabel) {
        return [0x5D, 0x5B, 0x5D]
      }
      return Array("][\(rawLabel)]".utf16)
    case .shortcut(let rawLabel):
      if canUseImplicitLabel(printedContent, rawLabel: rawLabel) {
        return [0x5D]
      }
      return Array("][\(rawLabel)]".utf16)
    }
  }

  private static func canUseImplicitLabel(
    _ printedContent: ArraySlice<UInt16>, rawLabel: String
  ) -> Bool {
    guard InlineParser.isValidReferenceLabel(printedContent),
      let printedKey = LinkReferenceTable.normalizeLabel(printedContent),
      let originalKey = LinkReferenceTable.normalizeLabel(Array(rawLabel.utf16)[...])
    else { return false }
    return printedKey == originalKey
  }

  private static func codeSpan(
    _ content: [UInt16], preferredBackticks: Int? = nil
  ) -> [UInt16] {
    var longest = 0
    var run = 0
    for unit in content {
      if unit == 0x60 {
        run += 1
        longest = max(longest, run)
      } else {
        run = 0
      }
    }
    let fenceCount = max(longest + 1, preferredBackticks ?? 1)
    let fence = [UInt16](repeating: 0x60, count: fenceCount)
    let allSpaces = content.allSatisfy { $0 == 0x20 }
    let pad =
      content.first == 0x60 || content.last == 0x60
      || (!allSpaces && content.first == 0x20 && content.last == 0x20)
    var output = fence
    if pad { output.append(0x20) }
    output.append(contentsOf: content)
    if pad { output.append(0x20) }
    output.append(contentsOf: fence)
    return output
  }

  private static func appendEscapedSegment(
    from: Int, to: Int, text: [UInt16], escaping: Escaping,
    inlineSources: [InlineSourceAnnotation], into output: inout [UInt16]
  ) {
    if inlineSources.isEmpty {
      output.append(contentsOf: escaped(Array(text[from..<to]), escaping: escaping))
      return
    }
    var cursor = from
    for annotation in inlineSources {
      if annotation.range.upperBound <= from { continue }
      if annotation.range.lowerBound >= to { break }
      guard annotation.range.lowerBound >= cursor, annotation.range.upperBound <= to else {
        continue
      }
      if cursor < annotation.range.lowerBound {
        output.append(
          contentsOf: escaped(Array(text[cursor..<annotation.range.lowerBound]), escaping: escaping)
        )
      }
      output.append(contentsOf: annotation.source.utf16)
      cursor = annotation.range.upperBound
    }
    if cursor < to {
      output.append(contentsOf: escaped(Array(text[cursor..<to]), escaping: escaping))
    }
  }

  private static func escaped(_ units: [UInt16], escaping: Escaping) -> [UInt16] {
    var output: [UInt16] = []
    output.reserveCapacity(units.count)
    for unit in units {
      let needsEscape: Bool
      switch escaping {
      case .minimal:
        needsEscape = false
      case .syntax:
        needsEscape = [0x5C, 0x2A, 0x5F, 0x7E, 0x3D, 0x60, 0x5B, 0x5D, 0x3C].contains(unit)
      case .everything:
        needsEscape = CharacterClass.isASCIIPunctuation(unit) && unit != 0x7C
      }
      if needsEscape { output.append(0x5C) }
      output.append(unit)
    }
    return output
  }
}
