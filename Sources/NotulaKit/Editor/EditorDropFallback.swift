import Foundation

public enum EditorDropFallback {
  public static func insertionPayload(for items: [EditorDropItem]) -> EditorInsertionPayload? {
    var payloads: [EditorInsertionPayload] = []
    var didEndWithNewline = false
    for item in items {
      guard let converted = fallbackItem(for: item) else { continue }
      if !payloads.isEmpty, !didEndWithNewline {
        payloads.append(.text("\n"))
      }
      payloads.append(converted)
      if case .text(let string) = converted {
        didEndWithNewline = endsWithNewline(string)
      } else {
        didEndWithNewline = false
      }
    }
    guard let first = payloads.first else { return nil }
    if payloads.count == 1 {
      return first
    }
    return .items(payloads)
  }

  private static func endsWithNewline(_ text: String) -> Bool {
    guard let last = text.unicodeScalars.last else { return false }
    return last == "\n" || last == "\r"
  }

  private static func fallbackItem(for item: EditorDropItem) -> EditorInsertionPayload? {
    switch item {
    case .image, .fileURL:
      return nil
    case .url(let url):
      guard !url.isFileURL, url.scheme != nil else { return nil }
      let absolute = url.absoluteString
      guard !absolute.isEmpty else { return nil }
      return .link(title: absolute, url: absolute)
    case .text(let string):
      guard !string.isEmpty else { return nil }
      return .text(string)
    }
  }
}
