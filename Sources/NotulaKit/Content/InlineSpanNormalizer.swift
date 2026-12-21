import Foundation

package enum InlineSpanNormalizer {
  package static func canonicalSpans(_ spans: [InlineSpan], text: [UInt16]) -> [InlineSpan] {
    var byStyle: [InlineStyle: [Range<Int>]] = [:]
    for span in spans where !span.range.isEmpty {
      var lower = max(0, span.range.lowerBound)
      var upper = min(text.count, span.range.upperBound)
      if lower > 0, lower < text.count, UTF16.isTrailSurrogate(text[lower]) { lower -= 1 }
      if upper > 0, upper < text.count, UTF16.isTrailSurrogate(text[upper]) { upper += 1 }
      if lower < upper { byStyle[span.style, default: []].append(lower..<upper) }
    }
    var merged: [InlineSpan] = []
    for (style, ranges) in byStyle {
      let sorted = ranges.sorted { $0.lowerBound < $1.lowerBound }
      var current = sorted[0]
      for range in sorted.dropFirst() {
        if range.lowerBound <= current.upperBound {
          current = current.lowerBound..<max(current.upperBound, range.upperBound)
        } else {
          merged.append(InlineSpan(current, style))
          current = range
        }
      }
      merged.append(InlineSpan(current, style))
    }
    merged = resolveContainers(merged)
    merged = merged.compactMap { trimmed($0, text: text) }
    return merged.sorted {
      if $0.range.lowerBound != $1.range.lowerBound {
        return $0.range.lowerBound < $1.range.lowerBound
      }
      if $0.range.upperBound != $1.range.upperBound {
        return $0.range.upperBound > $1.range.upperBound
      }
      return $0.style < $1.style
    }
  }

  static func trimmed(_ span: InlineSpan, text: [UInt16]) -> InlineSpan? {
    guard span.style.shouldAvoidEdgeWhitespace else { return span }
    var lower = span.range.lowerBound
    var upper = span.range.upperBound
    while lower < upper, isWhitespace(text[lower]) { lower += 1 }
    while upper > lower, isWhitespace(text[upper - 1]) { upper -= 1 }
    return lower < upper ? InlineSpan(lower..<upper, span.style) : nil
  }

  static func trimLinkRange(_ linkRange: Range<Int>, against codeRanges: [Range<Int>])
    -> Range<Int>?
  {
    var current = linkRange
    for code in codeRanges {
      guard current.overlaps(code) else { continue }
      if current.lowerBound <= code.lowerBound && code.upperBound <= current.upperBound {
        continue
      }
      if current.lowerBound < code.lowerBound {
        current = current.lowerBound..<code.lowerBound
      } else if code.upperBound < current.upperBound {
        current = code.upperBound..<current.upperBound
      } else {
        return nil
      }
    }
    return current.isEmpty ? nil : current
  }

  private static func resolveContainers(_ spans: [InlineSpan]) -> [InlineSpan] {
    let codes = spans.filter { $0.style == .code }.map(\.range)
    var links = spans.filter {
      guard case .link = $0.style else { return false }
      return true
    }
    .sorted { $0.range.lowerBound < $1.range.lowerBound }
    var keptLinks: [InlineSpan] = []
    for link in links {
      guard let trimmedRange = trimLinkRange(link.range, against: codes) else {
        continue
      }
      if let previous = keptLinks.last, previous.range.overlaps(trimmedRange) { continue }
      keptLinks.append(InlineSpan(trimmedRange, link.style))
    }
    links = keptLinks
    let linkRanges = links.map(\.range)
    var result: [InlineSpan] = codes.map { InlineSpan($0, .code) } + links
    for span in spans {
      switch span.style {
      case .code, .link: continue
      default: break
      }
      var fragments = [span.range]
      for code in codes {
        var nextFragments: [Range<Int>] = []
        for fragment in fragments {
          guard fragment.overlaps(code) else {
            nextFragments.append(fragment)
            continue
          }
          if fragment.lowerBound <= code.lowerBound && code.upperBound <= fragment.upperBound {
            nextFragments.append(fragment)
          } else if code.lowerBound <= fragment.lowerBound && fragment.upperBound <= code.upperBound
          {
            continue
          } else if fragment.lowerBound < code.lowerBound {
            nextFragments.append(fragment.lowerBound..<code.lowerBound)
          } else {
            nextFragments.append(code.upperBound..<fragment.upperBound)
          }
        }
        fragments = nextFragments
      }
      for linkRange in linkRanges {
        var nextFragments: [Range<Int>] = []
        for fragment in fragments {
          guard fragment.overlaps(linkRange) else {
            nextFragments.append(fragment)
            continue
          }
          if fragment.lowerBound <= linkRange.lowerBound
            && linkRange.upperBound <= fragment.upperBound
          {
            nextFragments.append(fragment)
          } else if linkRange.lowerBound <= fragment.lowerBound
            && fragment.upperBound <= linkRange.upperBound
          {
            nextFragments.append(fragment)
          } else if fragment.lowerBound < linkRange.lowerBound {
            nextFragments.append(fragment.lowerBound..<linkRange.lowerBound)
            nextFragments.append(linkRange.lowerBound..<fragment.upperBound)
          } else {
            nextFragments.append(fragment.lowerBound..<linkRange.upperBound)
            nextFragments.append(linkRange.upperBound..<fragment.upperBound)
          }
        }
        fragments = nextFragments
      }
      for fragment in fragments where !fragment.isEmpty {
        result.append(InlineSpan(fragment, span.style))
      }
    }
    return result
  }

  private static func isWhitespace(_ unit: UInt16) -> Bool {
    if unit == 0x20 || unit == 0x09 || unit == 0x0A || unit == 0x0D || unit == 0x0C
      || unit == 0x0B || unit == 0xA0 || unit == 0x3000
    {
      return true
    }
    guard let scalar = Unicode.Scalar(unit) else { return false }
    return scalar.properties.generalCategory == .spaceSeparator
  }
}
