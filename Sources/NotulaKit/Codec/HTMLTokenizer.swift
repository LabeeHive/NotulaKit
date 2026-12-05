import Foundation

package enum HTMLTokenizer {
  private struct ParsedStartTag {
    let name: String
    let attributes: [String: String]
    let isSelfClosing: Bool
    let nextIndex: Int
  }

  private static let voidElements: Set<String> = [
    "area", "base", "br", "col", "embed", "hr", "img", "input",
    "link", "meta", "param", "source", "track", "wbr",
  ]

  private static let rawTextElements: Set<String> = [
    "script", "style",
  ]

  package static func tokenize(_ html: String) -> [HTMLToken] {
    let bytes = Array(html.utf8)
    var tokens: [HTMLToken] = []
    var index = 0
    var textStart = 0

    func flushText(upTo end: Int) {
      guard end > textStart else { return }
      let raw = String(decoding: bytes[textStart..<end], as: UTF8.self)
      let decoded = HTMLEntityDecoder.decode(raw)
      if !decoded.isEmpty {
        tokens.append(.text(decoded))
      }
    }

    while index < bytes.count {
      guard bytes[index] == 0x3C else {
        index += 1
        continue
      }
      let nextIndex = index + 1
      guard nextIndex < bytes.count else {
        index += 1
        continue
      }
      let nextByte = bytes[nextIndex]
      if nextByte == 0x21 {
        flushText(upTo: index)
        if hasPrefix(bytes, at: index, literal: "<!--") {
          index = skipComment(bytes, from: index + 4)
        } else if hasCaseInsensitivePrefix(bytes, at: index, literal: "<![CDATA[") {
          let result = readCDATA(bytes, from: index + 9)
          if !result.text.isEmpty {
            tokens.append(.text(result.text))
          }
          index = result.nextIndex
        } else {
          index = skipDeclaration(bytes, from: index + 2)
        }
        textStart = index
        continue
      }
      if nextByte == 0x3F {
        flushText(upTo: index)
        index = skipProcessingInstruction(bytes, from: index + 2)
        textStart = index
        continue
      }
      if nextByte == 0x2F {
        let nameStart = nextIndex + 1
        if nameStart < bytes.count, isASCIILetter(bytes[nameStart]) {
          flushText(upTo: index)
          let parsed = parseEndTag(bytes, from: nameStart)
          tokens.append(.endTag(name: parsed.name))
          index = parsed.nextIndex
          textStart = index
          continue
        }
        index += 1
        continue
      }
      if isASCIILetter(nextByte) {
        flushText(upTo: index)
        let parsed = parseStartTag(bytes, from: nextIndex)
        let isVoid = voidElements.contains(parsed.name)
        let isSelfClosing = parsed.isSelfClosing || isVoid
        tokens.append(
          .startTag(
            name: parsed.name,
            attributes: parsed.attributes,
            isSelfClosing: isSelfClosing))
        index = parsed.nextIndex
        if !isSelfClosing, rawTextElements.contains(parsed.name) {
          index = skipRawTextElement(bytes, from: index, tagName: parsed.name)
          tokens.append(.endTag(name: parsed.name))
        }
        textStart = index
        continue
      }
      index += 1
    }

    flushText(upTo: bytes.count)
    return tokens
  }

  private static func parseStartTag(
    _ bytes: [UInt8],
    from start: Int
  ) -> ParsedStartTag {
    var cursor = start
    while cursor < bytes.count, isTagNameByte(bytes[cursor]) {
      cursor += 1
    }
    let name = String(decoding: bytes[start..<cursor], as: UTF8.self).lowercased()
    var attributes: [String: String] = [:]
    var isSelfClosing = false

    while cursor < bytes.count {
      while cursor < bytes.count, isASCIIWhitespace(bytes[cursor]) {
        cursor += 1
      }
      guard cursor < bytes.count else { break }
      let byte = bytes[cursor]
      if byte == 0x3E {
        cursor += 1
        break
      }
      if byte == 0x2F {
        if cursor + 1 < bytes.count, bytes[cursor + 1] == 0x3E {
          isSelfClosing = true
          cursor += 2
          break
        }
        cursor += 1
        continue
      }
      let attrNameStart = cursor
      while cursor < bytes.count, isAttributeNameByte(bytes[cursor]) {
        cursor += 1
      }
      if cursor == attrNameStart {
        cursor += 1
        continue
      }
      let attrName = String(decoding: bytes[attrNameStart..<cursor], as: UTF8.self).lowercased()
      while cursor < bytes.count, isASCIIWhitespace(bytes[cursor]) {
        cursor += 1
      }
      var attrValue = ""
      if cursor < bytes.count, bytes[cursor] == 0x3D {
        cursor += 1
        while cursor < bytes.count, isASCIIWhitespace(bytes[cursor]) {
          cursor += 1
        }
        if cursor < bytes.count, bytes[cursor] == 0x22 || bytes[cursor] == 0x27 {
          let quote = bytes[cursor]
          cursor += 1
          let valueStart = cursor
          while cursor < bytes.count, bytes[cursor] != quote {
            cursor += 1
          }
          let rawValue = String(decoding: bytes[valueStart..<cursor], as: UTF8.self)
          attrValue = HTMLEntityDecoder.decode(rawValue)
          if cursor < bytes.count, bytes[cursor] == quote {
            cursor += 1
          }
        } else {
          let valueStart = cursor
          while cursor < bytes.count,
            !isASCIIWhitespace(bytes[cursor]),
            bytes[cursor] != 0x3E
          {
            if bytes[cursor] == 0x2F, cursor + 1 < bytes.count, bytes[cursor + 1] == 0x3E {
              break
            }
            cursor += 1
          }
          let rawValue = String(decoding: bytes[valueStart..<cursor], as: UTF8.self)
          attrValue = HTMLEntityDecoder.decode(rawValue)
        }
      }
      if attributes[attrName] == nil {
        attributes[attrName] = attrValue
      }
    }
    return ParsedStartTag(
      name: name,
      attributes: attributes,
      isSelfClosing: isSelfClosing,
      nextIndex: cursor)
  }

  private static func parseEndTag(
    _ bytes: [UInt8],
    from start: Int
  ) -> (name: String, nextIndex: Int) {
    var cursor = start
    while cursor < bytes.count, isTagNameByte(bytes[cursor]) {
      cursor += 1
    }
    let name = String(decoding: bytes[start..<cursor], as: UTF8.self).lowercased()
    while cursor < bytes.count, bytes[cursor] != 0x3E {
      cursor += 1
    }
    if cursor < bytes.count, bytes[cursor] == 0x3E {
      cursor += 1
    }
    return (name, cursor)
  }

  private static func skipComment(_ bytes: [UInt8], from start: Int) -> Int {
    var cursor = start
    while cursor + 2 < bytes.count {
      if bytes[cursor] == 0x2D, bytes[cursor + 1] == 0x2D, bytes[cursor + 2] == 0x3E {
        return cursor + 3
      }
      cursor += 1
    }
    return bytes.count
  }

  private static func readCDATA(
    _ bytes: [UInt8],
    from start: Int
  ) -> (text: String, nextIndex: Int) {
    var cursor = start
    while cursor + 2 < bytes.count {
      if bytes[cursor] == 0x5D, bytes[cursor + 1] == 0x5D, bytes[cursor + 2] == 0x3E {
        let text = String(decoding: bytes[start..<cursor], as: UTF8.self)
        return (text, cursor + 3)
      }
      cursor += 1
    }
    let text = String(decoding: bytes[start..<bytes.count], as: UTF8.self)
    return (text, bytes.count)
  }

  private static func skipDeclaration(_ bytes: [UInt8], from start: Int) -> Int {
    var cursor = start
    while cursor < bytes.count {
      if bytes[cursor] == 0x3E {
        return cursor + 1
      }
      cursor += 1
    }
    return bytes.count
  }

  private static func skipProcessingInstruction(_ bytes: [UInt8], from start: Int) -> Int {
    var cursor = start
    while cursor + 1 < bytes.count {
      if bytes[cursor] == 0x3F, bytes[cursor + 1] == 0x3E {
        return cursor + 2
      }
      cursor += 1
    }
    return bytes.count
  }

  private static func skipRawTextElement(
    _ bytes: [UInt8],
    from start: Int,
    tagName: String
  ) -> Int {
    let target = Array("</\(tagName)".utf8)
    var cursor = start
    while cursor + target.count <= bytes.count {
      if bytes[cursor] == 0x3C, bytes[cursor + 1] == 0x2F {
        var isMatch = true
        for offset in 2..<target.count {
          if lowercaseASCII(bytes[cursor + offset]) != target[offset] {
            isMatch = false
            break
          }
        }
        if isMatch {
          let afterName = cursor + target.count
          if afterName == bytes.count
            || isASCIIWhitespace(bytes[afterName])
            || bytes[afterName] == 0x3E
            || bytes[afterName] == 0x2F
          {
            var end = afterName
            while end < bytes.count, bytes[end] != 0x3E {
              end += 1
            }
            return end < bytes.count ? end + 1 : bytes.count
          }
        }
      }
      cursor += 1
    }
    return bytes.count
  }

  private static func hasPrefix(_ bytes: [UInt8], at index: Int, literal: String) -> Bool {
    let target = Array(literal.utf8)
    guard index + target.count <= bytes.count else { return false }
    for offset in 0..<target.count {
      if bytes[index + offset] != target[offset] {
        return false
      }
    }
    return true
  }

  private static func hasCaseInsensitivePrefix(
    _ bytes: [UInt8],
    at index: Int,
    literal: String
  ) -> Bool {
    let target = Array(literal.lowercased().utf8)
    guard index + target.count <= bytes.count else { return false }
    for offset in 0..<target.count {
      if lowercaseASCII(bytes[index + offset]) != target[offset] {
        return false
      }
    }
    return true
  }

  private static func isASCIILetter(_ byte: UInt8) -> Bool {
    (0x41...0x5A).contains(byte) || (0x61...0x7A).contains(byte)
  }

  private static func isASCIIWhitespace(_ byte: UInt8) -> Bool {
    byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D || byte == 0x0C
  }

  private static func isTagNameByte(_ byte: UInt8) -> Bool {
    !isASCIIWhitespace(byte) && byte != 0x3E && byte != 0x2F && byte != 0x3C
  }

  private static func isAttributeNameByte(_ byte: UInt8) -> Bool {
    !isASCIIWhitespace(byte) && byte != 0x3D && byte != 0x3E && byte != 0x2F && byte != 0x3C
  }

  private static func lowercaseASCII(_ byte: UInt8) -> UInt8 {
    (0x41...0x5A).contains(byte) ? byte + 32 : byte
  }
}
