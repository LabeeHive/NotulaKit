import Foundation

package enum HTMLEntityDecoder {
  private static let namedEntities: [String: String] = [
    "amp": "&",
    "lt": "<",
    "gt": ">",
    "quot": "\"",
    "apos": "'",
    "nbsp": "\u{00A0}",
    "ndash": "\u{2013}",
    "mdash": "\u{2014}",
    "hellip": "\u{2026}",
    "lsquo": "\u{2018}",
    "rsquo": "\u{2019}",
    "ldquo": "\u{201C}",
    "rdquo": "\u{201D}",
    "laquo": "\u{00AB}",
    "raquo": "\u{00BB}",
    "bull": "\u{2022}",
    "middot": "\u{00B7}",
    "copy": "\u{00A9}",
    "reg": "\u{00AE}",
    "trade": "\u{2122}",
    "sect": "\u{00A7}",
    "para": "\u{00B6}",
    "deg": "\u{00B0}",
    "plusmn": "\u{00B1}",
    "times": "\u{00D7}",
    "divide": "\u{00F7}",
    "euro": "\u{20AC}",
    "pound": "\u{00A3}",
    "yen": "\u{00A5}",
    "cent": "\u{00A2}",
    "larr": "\u{2190}",
    "rarr": "\u{2192}",
    "uarr": "\u{2191}",
    "darr": "\u{2193}",
    "harr": "\u{2194}",
    "ensp": "\u{2002}",
    "emsp": "\u{2003}",
    "thinsp": "\u{2009}",
    "zwj": "\u{200D}",
    "zwnj": "\u{200C}",
    "shy": "\u{00AD}",
    "frac12": "\u{00BD}",
    "frac14": "\u{00BC}",
    "frac34": "\u{00BE}",
    "ne": "\u{2260}",
    "le": "\u{2264}",
    "ge": "\u{2265}",
    "approx": "\u{2248}",
    "infin": "\u{221E}",
  ]

  package static func decode(_ text: String) -> String {
    guard text.utf8.contains(0x26) else { return text }
    var output = ""
    output.reserveCapacity(text.utf8.count)
    var index = text.startIndex
    while index < text.endIndex {
      if text[index] == "&", let decoded = decodeEntity(in: text, from: index) {
        output.append(decoded.value)
        index = decoded.nextIndex
        continue
      }
      output.append(text[index])
      index = text.index(after: index)
    }
    return output
  }

  private static func decodeEntity(
    in text: String,
    from ampIndex: String.Index
  ) -> (value: String, nextIndex: String.Index)? {
    let bodyStart = text.index(after: ampIndex)
    guard bodyStart < text.endIndex else { return nil }
    var cursor = bodyStart
    var length = 0
    while cursor < text.endIndex, length < 32 {
      if text[cursor] == ";" {
        let body = text[bodyStart..<cursor]
        guard !body.isEmpty, let value = resolveEntityBody(body) else { return nil }
        return (value, text.index(after: cursor))
      }
      if text[cursor] == "&" || text[cursor] == "<" || text[cursor].isWhitespace {
        return nil
      }
      cursor = text.index(after: cursor)
      length += 1
    }
    return nil
  }

  private static func resolveEntityBody(_ body: Substring) -> String? {
    if body.first == "#" {
      let digits = body.dropFirst()
      guard !digits.isEmpty else { return nil }
      let codePoint: UInt32?
      if digits.first == "x" || digits.first == "X" {
        let hex = digits.dropFirst()
        codePoint = parseCodePoint(hex, radix: 16)
      } else {
        codePoint = parseCodePoint(digits, radix: 10)
      }
      guard let codePoint else { return nil }
      if codePoint == 0 || (0xD800...0xDFFF).contains(codePoint) || codePoint > 0x10FFFF {
        return "\u{FFFD}"
      }
      guard let scalar = Unicode.Scalar(codePoint) else { return "\u{FFFD}" }
      return String(scalar)
    }
    let key = String(body)
    if let exact = namedEntities[key] {
      return exact
    }
    return namedEntities[key.lowercased()]
  }

  private static func parseCodePoint(_ digits: Substring, radix: UInt32) -> UInt32? {
    guard !digits.isEmpty else { return nil }
    var value: UInt32 = 0
    for scalar in digits.unicodeScalars {
      let digit: UInt32
      switch scalar.value {
      case 0x30...0x39:
        digit = scalar.value - 0x30
      case 0x41...0x46 where radix == 16:
        digit = scalar.value - 0x41 + 10
      case 0x61...0x66 where radix == 16:
        digit = scalar.value - 0x61 + 10
      default:
        return nil
      }
      if value <= 0x10FFFF {
        value = value * radix + digit
      }
    }
    return value
  }
}
