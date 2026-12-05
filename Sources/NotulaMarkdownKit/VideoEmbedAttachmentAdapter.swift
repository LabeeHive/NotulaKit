import Foundation
import NotulaKit

public struct VideoEmbedAttachmentAdapter: AttachmentSyntaxAdapterProtocol {
  public let syntaxID = "embed"

  public init() {}

  public func parseBlock(_ units: [UInt16]) -> AttachmentReference? {
    let trimmed = BlockSyntax.trim(units)
    guard !trimmed.isEmpty else { return nil }

    let text = String(decoding: trimmed, as: UTF16.self)
    if !text.contains(where: \.isWhitespace), isSupportedVideoEmbed(text) {
      return AttachmentReference(
        source: text, alt: "", title: nil, sizeHint: nil, syntaxID: syntaxID, rawOptions: nil)
    }

    if let parsed = GFMAttachmentSyntaxAdapter().parseBlock(trimmed),
      isSupportedVideoEmbed(parsed.source)
    {
      return AttachmentReference(
        source: parsed.source, alt: parsed.alt, title: parsed.title, sizeHint: nil,
        syntaxID: syntaxID, rawOptions: nil)
    }

    return nil
  }

  public func printBlock(_ reference: AttachmentReference) -> [UInt16]? {
    if reference.alt.isEmpty && reference.title == nil {
      return Array(reference.source.utf16)
    }
    return GFMAttachmentSyntaxAdapter().printBlock(reference)
  }

  private func isSupportedVideoEmbed(_ urlString: String) -> Bool {
    switch EmbedProvider.detect(urlString: urlString) {
    case .youtube, .vimeo:
      return true
    case .videoFile, .audioFile, .pdf, .image, .generic:
      return false
    }
  }
}
