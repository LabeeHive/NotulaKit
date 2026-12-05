import Foundation

enum GFMSpec {
  static let examples: [SpecExample] = {
    let url = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("spec/gfm-spec.txt")
    let text: String
    do {
      text = try String(contentsOf: url, encoding: .utf8)
    } catch {
      preconditionFailure("Cannot read GFM spec at \(url.path): \(error)")
    }
    let fence = String(repeating: "`", count: 32)
    var result: [SpecExample] = []
    var section = ""
    var markdown: [String] = []
    var html: [String] = []
    var state = 0
    for line in text.components(separatedBy: "\n") {
      switch state {
      case 0:
        if line.hasPrefix("## ") || line.hasPrefix("# ") {
          section = line.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        } else if line.hasPrefix(fence + " example") {
          state = 1
          markdown = []
          html = []
        }
      case 1:
        if line == "." { state = 2 } else { markdown.append(line) }
      default:
        if line == fence {
          state = 0
          let source = markdown.joined(separator: "\n").replacingOccurrences(of: "→", with: "\t")
          result.append(
            SpecExample(
              number: result.count + 1, section: section, markdown: source,
              html: html.joined(separator: "\n")))
        } else {
          html.append(line)
        }
      }
    }
    return result
  }()

  static func count(_ needle: String, in haystack: String) -> Int {
    haystack.components(separatedBy: needle).count - 1
  }
}
