import Foundation

public struct PlainTextCodec: DocumentCodecProtocol {
  public static let formatIdentifier = "plain-text"

  public init() {}

  public func decode(_ input: String) -> DecodedDocument<DefaultDocumentMetadata> {
    let units = Array(input.utf16)
    var lines: [LineContent] = []
    var firstLineEnding: LineEnding?
    var start = 0
    var index = 0
    while index < units.count {
      let unit = units[index]
      if unit == 0x0A {
        if firstLineEnding == nil { firstLineEnding = .lf }
        lines.append(makeLine(Array(units[start..<index]), lineEnding: .lf))
        index += 1
        start = index
      } else if unit == 0x0D {
        let isCRLF = index + 1 < units.count && units[index + 1] == 0x0A
        let ending: LineEnding = isCRLF ? .crlf : .cr
        if firstLineEnding == nil { firstLineEnding = ending }
        lines.append(makeLine(Array(units[start..<index]), lineEnding: ending))
        index += isCRLF ? 2 : 1
        start = index
      } else {
        index += 1
      }
    }
    lines.append(makeLine(Array(units[start...]), lineEnding: nil))
    return DecodedDocument(
      lines: lines, metadata: DefaultDocumentMetadata(lineEnding: firstLineEnding ?? .lf))
  }

  public func encode(_ lines: [LineContent], metadata: DefaultDocumentMetadata) -> String {
    var output = ""
    for (index, line) in lines.enumerated() {
      if index > 0 {
        let separator = lines[index - 1].originalLineEnding ?? metadata.lineEnding
        output.append(separator.string)
      }
      output.append(line.string)
    }
    return output
  }

  private func makeLine(_ units: [UInt16], lineEnding: LineEnding?) -> LineContent {
    var content = LineContent(text: units)
    content.originalLineEnding = lineEnding
    return content
  }
}
