import Foundation

public struct FindMatch: Equatable, Hashable, Sendable {
  public var start: TextPosition
  public var end: TextPosition

  public var isMultiParagraph: Bool {
    start.paragraph != end.paragraph
  }

  public init(start: TextPosition, end: TextPosition) {
    self.start = start
    self.end = end
  }
}

extension EditorModel {
  public func matches(of query: String) -> [FindMatch] {
    matches(of: query, options: .default)
  }

  public func matches(of query: String, options: FindOptions) -> [FindMatch] {
    guard !query.isEmpty else { return [] }
    if options.isRegularExpression {
      return regexMatches(of: query, options: options)
    }
    let normalizedQuery = normalizeFindQueryLineEndings(query)
    if normalizedQuery.contains("\n") {
      let units = joinedDocumentUTF16()
      guard !units.isEmpty else { return [] }
      var result: [FindMatch] = []
      appendCFMatches(
        in: units,
        paragraph: nil,
        query: normalizedQuery as CFString,
        options: options,
        into: &result
      )
      return result
    }
    let queryUnits = Array(normalizedQuery.utf16)
    let isSimpleQuery = queryUnits.allSatisfy(isSimpleFindUnit)
    let foldedQuery =
      isSimpleQuery
      ? queryUnits.map { foldSimpleFindUnit($0, isCaseSensitive: options.isCaseSensitive) } : []
    var cfQuery: CFString?
    var result: [FindMatch] = []
    for (index, paragraph) in document.paragraphs.enumerated() {
      let units = paragraph.content.text
      if units.isEmpty { continue }
      if isSimpleQuery {
        let savedCount = result.count
        if appendSimpleMatches(
          in: units,
          paragraph: index,
          foldedQuery: foldedQuery,
          options: options,
          into: &result
        ) {
          continue
        }
        result.removeSubrange(savedCount...)
      }
      let queryRef = cfQuery ?? (normalizedQuery as CFString)
      cfQuery = queryRef
      appendCFMatches(
        in: units, paragraph: index, query: queryRef, options: options, into: &result)
    }
    return result
  }

  @discardableResult
  public func findNext(_ query: String, backwards: Bool = false) -> FindMatch? {
    findNext(query, options: .default, backwards: backwards)
  }

  @discardableResult
  public func findNext(
    _ query: String, options: FindOptions, backwards: Bool = false
  ) -> FindMatch? {
    commitMarked()
    let all = matches(of: query, options: options)
    guard !all.isEmpty else { return nil }
    let range = selection ?? (caret, caret)
    let match: FindMatch
    if backwards {
      match = all.last { $0.start < range.start } ?? all[all.count - 1]
    } else {
      match =
        all.first { range.end <= $0.start && !($0.start == range.start && $0.end == range.end) }
        ?? all.first { $0.start >= range.end } ?? all[0]
    }
    select(anchor: match.start, head: match.end)
    return match
  }

  public var selectedLinkURL: String? {
    let range = selection ?? (caret, caret)
    let content = document.paragraphs[range.start.paragraph].content
    for span in content.spans {
      guard case .link(let url, _) = span.style else { continue }
      if span.range.contains(range.start.offset)
        || (range.start.offset > 0 && span.range.contains(range.start.offset - 1))
      {
        return url
      }
    }
    return nil
  }

  public func setLink(_ url: String?) {
    commitMarked()
    guard let range = selection else { return }
    var operations: [Operation] = []
    for index in range.start.paragraph...range.end.paragraph {
      let paragraph = document.paragraphs[index]
      var content = paragraph.content
      let lower = index == range.start.paragraph ? range.start.offset : 0
      let upper = index == range.end.paragraph ? range.end.offset : content.length
      guard lower < upper else { continue }
      content = content.removing(in: lower..<upper) {
        if case .link = $0 { true } else { false }
      }
      if let url, !url.isEmpty {
        content = content.toggling(.link(url), in: lower..<upper)
      }
      if content != paragraph.content
        || content.linkReferences != paragraph.content.linkReferences
        || content.inlineLinkFormats != paragraph.content.inlineLinkFormats
      {
        operations.append(.setContent(id: paragraph.id, content: content))
      }
    }
    run(operations, origin: .command, caretAfter: nil)
  }

  public func displayNumbers() -> [Int: Int] {
    var context = ListContext()
    for (index, paragraph) in document.paragraphs.enumerated() {
      context.append(paragraph.content, at: index)
    }
    return context.numbers
  }

  package func joinedDocumentUTF16() -> [UInt16] {
    let paragraphs = document.paragraphs
    guard !paragraphs.isEmpty else { return [] }
    let totalLength = document.textLength
    var units: [UInt16] = []
    units.reserveCapacity(max(0, totalLength))
    for (index, paragraph) in paragraphs.enumerated() {
      if index > 0 {
        units.append(0x0A)
      }
      units.append(contentsOf: paragraph.content.text)
    }
    return units
  }

  package func makeRegularExpression(
    for pattern: String, options: FindOptions
  ) -> NSRegularExpression? {
    var regexOptions: NSRegularExpression.Options = [.anchorsMatchLines]
    if !options.isCaseSensitive {
      regexOptions.insert(.caseInsensitive)
    }
    do {
      return try NSRegularExpression(pattern: pattern, options: regexOptions)
    } catch {
      return nil
    }
  }

  package func regularExpressionCheckingResult(
    for match: FindMatch,
    regex: NSRegularExpression,
    in joinedText: String
  ) -> NSTextCheckingResult? {
    let start = document.lineStart(of: match.start.paragraph) + match.start.offset
    let end = document.lineStart(of: match.end.paragraph) + match.end.offset
    let totalLength = (joinedText as NSString).length
    guard start >= 0, start <= end, end <= totalLength else { return nil }
    let range = NSRange(location: start, length: end - start)
    guard
      let result = regex.firstMatch(
        in: joinedText,
        options: [.anchored, .withTransparentBounds],
        range: range
      ),
      result.range == range
    else {
      return nil
    }
    return result
  }

  private func normalizeFindQueryLineEndings(_ query: String) -> String {
    guard query.contains("\r") else { return query }
    return query.replacingOccurrences(of: "\r\n", with: "\n")
      .replacingOccurrences(of: "\r", with: "\n")
  }

  private func regexMatches(of pattern: String, options: FindOptions) -> [FindMatch] {
    guard let regex = makeRegularExpression(for: pattern, options: options) else { return [] }
    let units = joinedDocumentUTF16()
    let length = units.count
    guard length > 0 else { return [] }
    let text = String(decoding: units, as: UTF16.self)
    var result: [FindMatch] = []
    if !options.isWholeWord {
      let fullRange = NSRange(location: 0, length: length)
      for match in regex.matches(in: text, options: [], range: fullRange) {
        let range = match.range
        guard range.length > 0 else { continue }
        result.append(
          FindMatch(
            start: documentPosition(forLinearOffset: range.location),
            end: documentPosition(forLinearOffset: range.location + range.length)))
      }
      return result
    }
    var searchLocation = 0
    while searchLocation < length {
      let searchRange = NSRange(location: searchLocation, length: length - searchLocation)
      guard
        let match = regex.firstMatch(
          in: text, options: [.withTransparentBounds], range: searchRange)
      else {
        break
      }
      let range = match.range
      if range.length == 0 {
        searchLocation = nextScalarIndex(after: range.location, in: units)
        continue
      }
      let start = range.location
      let end = range.location + range.length
      if isWholeWordBoundary(start: start, end: end, in: units) {
        result.append(
          FindMatch(
            start: documentPosition(forLinearOffset: start),
            end: documentPosition(forLinearOffset: end)))
        searchLocation = end
      } else {
        searchLocation = nextScalarIndex(after: start, in: units)
      }
    }
    return result
  }

  private func documentPosition(forLinearOffset offset: Int) -> TextPosition {
    let clamped = min(max(offset, 0), document.textLength)
    let paragraph = document.paragraphIndex(atTextOffset: clamped)
    let local = min(
      clamped - document.lineStart(of: paragraph), document.paragraphs[paragraph].length)
    return TextPosition(paragraph: paragraph, offset: local)
  }

  private func appendSimpleMatches(
    in units: [UInt16],
    paragraph: Int,
    foldedQuery: [UInt16],
    options: FindOptions,
    into result: inout [FindMatch]
  ) -> Bool {
    let queryCount = foldedQuery.count
    let isCaseSensitive = options.isCaseSensitive
    let isWholeWord = options.isWholeWord
    return units.withUnsafeBufferPointer { buffer in
      let count = buffer.count
      if queryCount == 1 {
        let target = foldedQuery[0]
        let isNonASCII = target >= 0x80
        var i = 0
        while i < count {
          let unit = buffer[i]
          guard isSimpleFindUnit(unit) else { return false }
          let isHit =
            isNonASCII
            ? (unit == target)
            : (foldSimpleFindUnit(unit, isCaseSensitive: isCaseSensitive) == target)
          if isHit, !isWholeWord || isWholeWordBoundary(start: i, end: i + 1, in: units) {
            result.append(
              FindMatch(
                start: TextPosition(paragraph: paragraph, offset: i),
                end: TextPosition(paragraph: paragraph, offset: i + 1)))
          }
          i += 1
        }
        return true
      }
      let first = foldedQuery[0]
      var i = 0
      while i < count {
        let unit = buffer[i]
        guard isSimpleFindUnit(unit) else { return false }
        if i + queryCount <= count
          && foldSimpleFindUnit(unit, isCaseSensitive: isCaseSensitive) == first
        {
          var isMatched = true
          var j = 1
          while j < queryCount {
            let nextUnit = buffer[i + j]
            guard isSimpleFindUnit(nextUnit) else { return false }
            if foldSimpleFindUnit(nextUnit, isCaseSensitive: isCaseSensitive) != foldedQuery[j] {
              isMatched = false
              break
            }
            j += 1
          }
          if isMatched,
            !isWholeWord || isWholeWordBoundary(start: i, end: i + queryCount, in: units)
          {
            result.append(
              FindMatch(
                start: TextPosition(paragraph: paragraph, offset: i),
                end: TextPosition(paragraph: paragraph, offset: i + queryCount)))
            i += queryCount
            continue
          }
        }
        i += 1
      }
      return true
    }
  }

  private func appendCFMatches(
    in units: [UInt16],
    paragraph: Int?,
    query: CFString,
    options: FindOptions,
    into result: inout [FindMatch]
  ) {
    units.withUnsafeBufferPointer { buffer in
      guard let base = buffer.baseAddress else { return }
      guard
        let cfText = CFStringCreateWithCharactersNoCopy(
          kCFAllocatorDefault, base, buffer.count, kCFAllocatorNull)
      else { return }
      var compareOptions: CFStringCompareFlags = [.compareNonliteral, .compareWidthInsensitive]
      if !options.isCaseSensitive {
        compareOptions.insert(.compareCaseInsensitive)
      }
      var searchRange = CFRange(location: 0, length: buffer.count)
      var found = CFRange()
      while searchRange.length > 0,
        CFStringFindWithOptions(cfText, query, searchRange, compareOptions, &found)
      {
        let start = found.location
        let end = found.location + found.length
        if !options.isWholeWord || isWholeWordBoundary(start: start, end: end, in: units) {
          if let paragraph {
            result.append(
              FindMatch(
                start: TextPosition(paragraph: paragraph, offset: start),
                end: TextPosition(paragraph: paragraph, offset: end)))
          } else {
            result.append(
              FindMatch(
                start: documentPosition(forLinearOffset: start),
                end: documentPosition(forLinearOffset: end)))
          }
          let next = min(buffer.count, found.location + max(1, found.length))
          searchRange = CFRange(location: next, length: buffer.count - next)
        } else {
          let next = nextScalarIndex(after: found.location, in: units)
          searchRange = CFRange(location: next, length: buffer.count - next)
        }
      }
    }
  }

  private func isWholeWordBoundary(start: Int, end: Int, in units: [UInt16]) -> Bool {
    if start > 0, isWordScalar(scalarBefore(start, in: units)) {
      return false
    }
    if end < units.count, isWordScalar(scalarAt(end, in: units)) {
      return false
    }
    return true
  }

  private func scalarBefore(_ index: Int, in units: [UInt16]) -> Unicode.Scalar? {
    guard index > 0, index <= units.count else { return nil }
    let previous = units[index - 1]
    if UTF16.isTrailSurrogate(previous), index >= 2, UTF16.isLeadSurrogate(units[index - 2]) {
      let lead = UInt32(units[index - 2] - 0xD800)
      let trail = UInt32(previous - 0xDC00)
      return Unicode.Scalar(0x10000 + ((lead << 10) | trail))
    }
    return Unicode.Scalar(previous)
  }

  private func scalarAt(_ index: Int, in units: [UInt16]) -> Unicode.Scalar? {
    guard index >= 0, index < units.count else { return nil }
    let current = units[index]
    if UTF16.isLeadSurrogate(current), index + 1 < units.count,
      UTF16.isTrailSurrogate(units[index + 1])
    {
      let lead = UInt32(current - 0xD800)
      let trail = UInt32(units[index + 1] - 0xDC00)
      return Unicode.Scalar(0x10000 + ((lead << 10) | trail))
    }
    return Unicode.Scalar(current)
  }

  private func nextScalarIndex(after index: Int, in units: [UInt16]) -> Int {
    guard index < units.count else { return units.count }
    if UTF16.isLeadSurrogate(units[index]), index + 1 < units.count,
      UTF16.isTrailSurrogate(units[index + 1])
    {
      return index + 2
    }
    return index + 1
  }

  private func isWordScalar(_ scalar: Unicode.Scalar?) -> Bool {
    guard let scalar else { return false }
    if scalar.value == 0x5F { return true }
    let properties = scalar.properties
    if properties.isAlphabetic { return true }
    switch properties.generalCategory {
    case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
      .decimalNumber, .letterNumber, .otherNumber,
      .nonspacingMark, .spacingMark, .enclosingMark:
      return true
    default:
      return false
    }
  }

  @inline(__always)
  private func isSimpleFindUnit(_ unit: UInt16) -> Bool {
    if unit <= 0x7E { return unit >= 0x20 || unit == 0x09 }
    if unit > 0x3000 {
      if unit <= 0x9FFF {
        if unit >= 0x4E00 { return true }
        return (unit >= 0x3041 && unit <= 0x3096)
          || (unit >= 0x30A1 && unit <= 0x30FC)
          || unit <= 0x301B
      }
      return unit >= 0xFF01 && unit <= 0xFF5E
    }
    return false
  }

  @inline(__always)
  private func foldSimpleFindUnit(_ unit: UInt16, isCaseSensitive: Bool) -> UInt16 {
    if !isCaseSensitive, unit >= 0x41 && unit <= 0x5A { return unit | 0x20 }
    if unit >= 0xFF01 && unit <= 0xFF5E {
      let ascii = unit - 0xFEE0
      if !isCaseSensitive, ascii >= 0x41 && ascii <= 0x5A { return ascii | 0x20 }
      return ascii
    }
    return unit
  }
}
