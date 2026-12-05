import CoreGraphics
import Foundation
import NotulaKit

public enum ObsidianWikiLinkSyntax {
  public static func parse(_ raw: String) -> ObsidianWikiLink? {
    guard !raw.contains("\n"), !raw.contains("\r") else { return nil }

    let isEmbed: Bool
    let body: String
    if raw.hasPrefix("![["), raw.hasSuffix("]]"), raw.count >= 5 {
      isEmbed = true
      body = String(raw.dropFirst(3).dropLast(2))
    } else if raw.hasPrefix("[["), raw.hasSuffix("]]"), raw.count >= 4 {
      isEmbed = false
      body = String(raw.dropFirst(2).dropLast(2))
    } else {
      return nil
    }

    guard !body.isEmpty, !body.contains("[["), !body.contains("]]") else { return nil }

    let pipeParts = body.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
    let linkPart = String(pipeParts[0])
    let alias = pipeParts.count > 1 ? String(pipeParts[1]) : nil

    let hashParts = linkPart.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
    let target = String(hashParts[0])
    let subpath = hashParts.count > 1 ? String(hashParts[1]) : nil

    let hasTarget = !target.trimmingCharacters(in: .whitespaces).isEmpty
    let hasSubpath = subpath.map { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? false
    guard hasTarget || hasSubpath else { return nil }

    let dimensions = isEmbed ? alias.flatMap(parseDimensions) : nil
    return ObsidianWikiLink(
      isEmbed: isEmbed,
      target: target,
      subpath: subpath,
      alias: alias,
      dimensions: dimensions
    )
  }

  public static func scan(in text: String) -> [(range: Range<Int>, link: ObsidianWikiLink)] {
    let units = Array(text.utf16)
    let count = units.count
    var results: [(range: Range<Int>, link: ObsidianWikiLink)] = []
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
      case 0x21:
        if i + 2 < count, units[i + 1] == 0x5B, units[i + 2] == 0x5B,
          let close = findClosingBrackets(units, from: i + 3)
        {
          let end = close + 2
          let raw = String(decoding: units[i..<end], as: UTF16.self)
          if let link = parse(raw) {
            results.append((range: i..<end, link: link))
            i = end
            continue
          }
        }
        i += 1
      case 0x5B:
        if i + 1 < count, units[i + 1] == 0x5B,
          let close = findClosingBrackets(units, from: i + 2)
        {
          let end = close + 2
          let raw = String(decoding: units[i..<end], as: UTF16.self)
          if let link = parse(raw) {
            results.append((range: i..<end, link: link))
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

  public static func print(_ link: ObsidianWikiLink) -> String {
    var result = link.isEmbed ? "![[" : "[["
    result.append(link.target)
    if let subpath = link.subpath {
      result.append("#")
      result.append(subpath)
    }
    if let alias = link.alias {
      result.append("|")
      result.append(alias)
    } else if link.isEmbed, let dimensions = link.dimensions,
      let width = dimensions.width.flatMap(AttachmentSizeHint.dimension)
    {
      if let heightValue = dimensions.height {
        if let height = AttachmentSizeHint.dimension(heightValue) {
          result.append("|\(width)x\(height)")
        }
      } else {
        result.append("|\(width)")
      }
    }
    result.append("]]")
    return result
  }

  private static func parseDimensions(_ text: String) -> AttachmentSizeHint? {
    let trimmed = text.trimmingCharacters(in: .whitespaces)
    guard !trimmed.isEmpty else { return nil }
    if let width = parsePositiveInteger(trimmed) {
      return AttachmentSizeHint(width: CGFloat(width), height: nil)
    }
    let parts = trimmed.lowercased().split(separator: "x", omittingEmptySubsequences: false)
    guard parts.count == 2,
      let width = parsePositiveInteger(String(parts[0])),
      let height = parsePositiveInteger(String(parts[1]))
    else { return nil }
    return AttachmentSizeHint(width: CGFloat(width), height: CGFloat(height))
  }

  private static func parsePositiveInteger(_ text: String) -> Int? {
    guard !text.isEmpty,
      text.unicodeScalars.allSatisfy({ (0x30...0x39).contains($0.value) }),
      let value = Int(text), (1...AttachmentSizeHint.maximumDimension).contains(value)
    else { return nil }
    return value
  }

  private static func findClosingBrackets(_ units: [UInt16], from start: Int) -> Int? {
    let count = units.count
    var j = start
    while j < count {
      let unit = units[j]
      if unit == 0x0A || unit == 0x0D {
        return nil
      }
      if unit == 0x5B, j + 1 < count, units[j + 1] == 0x5B {
        return nil
      }
      if unit == 0x5D, j + 1 < count, units[j + 1] == 0x5D {
        return j
      }
      j += 1
    }
    return nil
  }
}
