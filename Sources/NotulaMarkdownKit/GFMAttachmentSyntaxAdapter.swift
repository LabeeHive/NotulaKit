import Foundation
import NotulaKit

public struct GFMAttachmentSyntaxAdapter: AttachmentSyntaxAdapterProtocol {
  public let syntaxID = "gfm"

  public init() {}

  public func parseBlock(_ units: [UInt16]) -> AttachmentReference? {
    let trimmed = BlockSyntax.trim(units)
    guard trimmed.count >= 5, trimmed[0] == 0x21, trimmed[1] == 0x5B else { return nil }
    var index = 2
    var depth = 0
    var altEnd: Int?
    while index < trimmed.count {
      let unit = trimmed[index]
      if unit == 0x5C, index + 1 < trimmed.count {
        index += 2
        continue
      }
      if unit == 0x5B {
        depth += 1
      } else if unit == 0x5D {
        if depth == 0 {
          altEnd = index
          break
        }
        depth -= 1
      }
      index += 1
    }
    guard let altEnd, altEnd + 1 < trimmed.count, trimmed[altEnd + 1] == 0x28,
      trimmed.last == 0x29
    else { return nil }
    let inner = BlockSyntax.trim(Array(trimmed[(altEnd + 2)..<(trimmed.count - 1)]))
    guard !inner.isEmpty else { return nil }
    guard let (destination, title) = parseDestinationAndTitle(inner) else { return nil }
    let alt = unescape(Array(trimmed[2..<altEnd]))
    return AttachmentReference(source: destination, alt: alt, title: title, syntaxID: syntaxID)
  }

  public func printBlock(_ reference: AttachmentReference) -> [UInt16]? {
    let alt = escapeAlt(reference.alt)
    let dest = formatDestination(reference.source)
    if let title = reference.title {
      let escapedTitle = title.replacingOccurrences(of: "\\", with: "\\\\")
        .replacingOccurrences(of: "\"", with: "\\\"")
      return Array("![\(alt)](\(dest) \"\(escapedTitle)\")".utf16)
    }
    return Array("![\(alt)](\(dest))".utf16)
  }

  private func parseDestinationAndTitle(_ inner: [UInt16]) -> (String, String?)? {
    let destination: String
    var index = 0
    if inner[0] == 0x3C {
      index = 1
      var raw: [UInt16] = []
      while index < inner.count, inner[index] != 0x3E {
        if inner[index] == 0x5C, index + 1 < inner.count,
          CharacterClass.isASCIIPunctuation(inner[index + 1])
        {
          raw.append(inner[index + 1])
          index += 2
        } else if inner[index] == 0x3C {
          return nil
        } else {
          raw.append(inner[index])
          index += 1
        }
      }
      guard index < inner.count, inner[index] == 0x3E else { return nil }
      destination = String(decoding: raw, as: UTF16.self)
      index += 1
    } else {
      var raw: [UInt16] = []
      var parens = 0
      while index < inner.count {
        let unit = inner[index]
        if unit == 0x20 || unit == 0x09 { break }
        if unit == 0x5C, index + 1 < inner.count,
          CharacterClass.isASCIIPunctuation(inner[index + 1])
        {
          raw.append(inner[index + 1])
          index += 2
        } else if unit == 0x28 {
          parens += 1
          raw.append(unit)
          index += 1
        } else if unit == 0x29 {
          if parens == 0 { return nil }
          parens -= 1
          raw.append(unit)
          index += 1
        } else {
          raw.append(unit)
          index += 1
        }
      }
      guard parens == 0, !raw.isEmpty else { return nil }
      destination = String(decoding: raw, as: UTF16.self)
    }
    while index < inner.count, inner[index] == 0x20 || inner[index] == 0x09 { index += 1 }
    if index == inner.count { return (destination, nil) }
    let quote = inner[index]
    guard quote == 0x22 || quote == 0x27 else { return nil }
    index += 1
    var rawTitle: [UInt16] = []
    while index < inner.count, inner[index] != quote {
      if inner[index] == 0x5C, index + 1 < inner.count {
        rawTitle.append(inner[index + 1])
        index += 2
      } else {
        rawTitle.append(inner[index])
        index += 1
      }
    }
    guard index == inner.count - 1, inner[index] == quote else { return nil }
    return (destination, String(decoding: rawTitle, as: UTF16.self))
  }

  private func unescape(_ units: [UInt16]) -> String {
    var output: [UInt16] = []
    output.reserveCapacity(units.count)
    var index = 0
    while index < units.count {
      if units[index] == 0x5C, index + 1 < units.count,
        CharacterClass.isASCIIPunctuation(units[index + 1])
      {
        output.append(units[index + 1])
        index += 2
      } else {
        output.append(units[index])
        index += 1
      }
    }
    return String(decoding: output, as: UTF16.self)
  }

  private func escapeAlt(_ alt: String) -> String {
    alt.replacingOccurrences(of: "\\", with: "\\\\")
      .replacingOccurrences(of: "[", with: "\\[")
      .replacingOccurrences(of: "]", with: "\\]")
  }

  private func formatDestination(_ source: String) -> String {
    let needsAngles =
      source.isEmpty
      || source.contains {
        $0.isWhitespace || $0 == "(" || $0 == ")" || $0 == "<" || $0 == ">" || $0 == "\\"
      }
    if needsAngles {
      let escaped = source.replacingOccurrences(of: "\\", with: "\\\\")
        .replacingOccurrences(of: "<", with: "\\<")
        .replacingOccurrences(of: ">", with: "\\>")
      return "<\(escaped)>"
    }
    return source
  }
}
