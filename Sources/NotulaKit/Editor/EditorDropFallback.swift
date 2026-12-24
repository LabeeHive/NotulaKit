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
        didEndWithNewline = string.hasSuffix("\n")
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

  private static func fallbackItem(for item: EditorDropItem) -> EditorInsertionPayload? {
    switch item {
    case .image, .fileURL:
      return nil
    case .url(let url):
      guard !url.isFileURL else { return nil }
      let absolute = url.absoluteString
      guard !absolute.isEmpty else { return nil }
      return .link(title: absolute, url: absolute)
    case .text(let string):
      guard !string.isEmpty else { return nil }
      return .text(string)
    }
  }
}
