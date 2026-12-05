import Foundation
import NotulaKit

public enum FootnoteSyntax {
  public static func parseDefinitionHeader(_ line: String) -> (identifier: String, body: String)? {
    let units = Array(line.utf16)
    let count = units.count
    var i = 0
    while i < count, i < 3, units[i] == 0x20 {
      i += 1
    }
    guard i + 2 < count, units[i] == 0x5B, units[i + 1] == 0x5E else { return nil }
    let identifierStart = i + 2
    var closeIndex = identifierStart
    while closeIndex < count, units[closeIndex] != 0x5D {
      closeIndex += 1
    }
    guard closeIndex + 1 < count, units[closeIndex] == 0x5D, units[closeIndex + 1] == 0x3A else {
      return nil
    }
    let identifier = String(decoding: units[identifierStart..<closeIndex], as: UTF16.self)
    guard FootnoteReference.isValidIdentifier(identifier) else { return nil }

    var bodyStart = closeIndex + 2
    while bodyStart < count, units[bodyStart] == 0x20 || units[bodyStart] == 0x09 {
      bodyStart += 1
    }
    let body = String(decoding: units[bodyStart..<count], as: UTF16.self)
    return (identifier: identifier, body: body)
  }

  public static func scanReferences(in text: String) -> [(
    range: Range<Int>, reference: FootnoteReference
  )] {
    let units = Array(text.utf16)
    let count = units.count
    var results: [(range: Range<Int>, reference: FootnoteReference)] = []
    var backtickIndex = InlineParser.BacktickRunIndex()
    var i = 0

    while i < count {
      let unit = units[i]
      switch unit {
      case 0x5C:
        if i + 1 < count, CharacterClass.isASCIIPunctuation(units[i + 1]) {
          i += 2
        } else {
          i += 1
        }
      case 0x60:
        var run = 0
        while i + run < count, units[i + run] == 0x60 { run += 1 }
        if let close = backtickIndex.find(in: units, from: i + run, length: run) {
          i = close + run
        } else {
          i += run
        }
      case 0x5B:
        if i + 2 < count, units[i + 1] == 0x5E,
          let close = findClosingBracket(units, from: i + 2)
        {
          let end = close + 1
          let identifier = String(decoding: units[(i + 2)..<close], as: UTF16.self)
          if FootnoteReference.isValidIdentifier(identifier),
            !isExcludedFollowingContext(units, start: i, end: end)
          {
            results.append((range: i..<end, reference: FootnoteReference(identifier: identifier)))
            i = end
            continue
          }
        }
        i += 1
      default:
        i += 1
      }
    }

    return results
  }

  public static func collectDefinitions(in lines: [String]) -> [String: [String]] {
    var definitions: [String: [String]] = [:]
    var fence: FenceContext?
    var currentIdentifier: String?
    var pendingBlankLines: [String] = []

    for line in lines {
      let units = Array(line.utf16)
      var syntax = BlockSyntax.parse(units, fence: fence)
      if let open = fence, syntax.quote < open.quote {
        fence = nil
        syntax = BlockSyntax.parse(units, fence: nil)
      }
      if case .fence(let marker) = syntax.kind {
        currentIdentifier = nil
        pendingBlankLines.removeAll(keepingCapacity: true)
        if fence == nil, syntax.isFenceOpen, let unit = marker.utf16.first {
          fence = FenceContext(
            unit: unit, length: marker.utf16.count, quote: syntax.quote,
            indent: syntax.leadingSpaces)
        } else {
          fence = nil
        }
        continue
      }
      if fence != nil {
        continue
      }

      if let header = parseDefinitionHeader(line) {
        pendingBlankLines.removeAll(keepingCapacity: true)
        if definitions[header.identifier] == nil {
          definitions[header.identifier] = header.body.isEmpty ? [] : [header.body]
          currentIdentifier = header.identifier
        } else {
          currentIdentifier = nil
        }
        continue
      }

      if let activeIdentifier = currentIdentifier {
        if let stripped = stripContinuationIndent(line) {
          if !pendingBlankLines.isEmpty {
            definitions[activeIdentifier, default: []].append(contentsOf: pendingBlankLines)
            pendingBlankLines.removeAll(keepingCapacity: true)
          }
          definitions[activeIdentifier, default: []].append(stripped)
          continue
        }
        if isBlankLine(units) {
          pendingBlankLines.append("")
          continue
        }
        currentIdentifier = nil
        pendingBlankLines.removeAll(keepingCapacity: true)
      }
    }

    return definitions
  }

  public static func printReference(_ reference: FootnoteReference) -> String {
    "[^\(reference.identifier)]"
  }

  public static func printDefinition(identifier: String, body: String) -> String {
    "[^\(identifier)]: \(body)"
  }

  private static func findClosingBracket(_ units: [UInt16], from start: Int) -> Int? {
    let count = units.count
    var j = start
    while j < count {
      let unit = units[j]
      if unit == 0x5D {
        return j
      }
      if unit == 0x5B || unit == 0x5E || unit == 0x0A || unit == 0x0D || unit == 0x20
        || unit == 0x09
      {
        return nil
      }
      j += 1
    }
    return nil
  }

  private static func isExcludedFollowingContext(_ units: [UInt16], start: Int, end: Int) -> Bool {
    guard end < units.count else { return false }
    let next = units[end]
    if next == 0x28 {
      return true
    }
    if next == 0x5B {
      if end + 2 < units.count, units[end + 1] == 0x5E,
        let close = findClosingBracket(units, from: end + 2)
      {
        let nextIdentifier = String(decoding: units[(end + 2)..<close], as: UTF16.self)
        if FootnoteReference.isValidIdentifier(nextIdentifier) {
          return false
        }
      }
      return true
    }
    if next == 0x3A {
      return isAtDefinitionHeaderPosition(units, index: start)
    }
    return false
  }

  private static func isAtDefinitionHeaderPosition(_ units: [UInt16], index: Int) -> Bool {
    var cursor = index
    var spaces = 0
    while cursor > 0 {
      let previous = units[cursor - 1]
      if previous == 0x0A || previous == 0x0D {
        return spaces <= 3
      }
      if previous == 0x20 {
        spaces += 1
        if spaces > 3 { return false }
        cursor -= 1
      } else {
        return false
      }
    }
    return spaces <= 3
  }

  private static func stripContinuationIndent(_ line: String) -> String? {
    if line.hasPrefix("    ") {
      return String(line.dropFirst(4))
    }
    if line.hasPrefix("\t") {
      return String(line.dropFirst(1))
    }
    return nil
  }

  private static func isBlankLine(_ units: [UInt16]) -> Bool {
    units.allSatisfy { $0 == 0x20 || $0 == 0x09 }
  }
}
