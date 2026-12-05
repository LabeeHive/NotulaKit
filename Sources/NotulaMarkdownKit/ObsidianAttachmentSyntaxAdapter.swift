import CoreGraphics
import Foundation
import NotulaKit

public struct ObsidianAttachmentSyntaxAdapter: AttachmentSyntaxAdapterProtocol {
  public let syntaxID = "obsidian"

  public init() {}

  public func parseBlock(_ units: [UInt16]) -> AttachmentReference? {
    let trimmed = BlockSyntax.trim(units)
    guard trimmed.count >= 6, trimmed[0] == 0x21, trimmed[1] == 0x5B, trimmed[2] == 0x5B,
      trimmed[trimmed.count - 2] == 0x5D, trimmed[trimmed.count - 1] == 0x5D
    else { return nil }
    let body = String(decoding: trimmed[3..<(trimmed.count - 2)], as: UTF16.self)
    guard !body.isEmpty, !body.contains("\n") else { return nil }
    let parts = body.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
    let target = String(parts[0]).trimmingCharacters(in: .whitespaces)
    guard !target.isEmpty else { return nil }
    let optionText = parts.count > 1 ? String(parts[1]) : nil
    let sizeHint = optionText.flatMap(parseSizeHint)
    let alt = sizeHint == nil ? (optionText ?? "") : ""
    return AttachmentReference(
      source: target, alt: alt, title: nil, sizeHint: sizeHint, syntaxID: syntaxID,
      rawOptions: optionText)
  }

  public func printBlock(_ reference: AttachmentReference) -> [UInt16]? {
    if let rawOptions = reference.rawOptions, !rawOptions.isEmpty {
      return Array("![[\(reference.source)|\(rawOptions)]]".utf16)
    }
    if let size = reference.sizeHint, let width = size.width.flatMap(AttachmentSizeHint.dimension) {
      if let heightValue = size.height {
        if let height = AttachmentSizeHint.dimension(heightValue) {
          return Array("![[\(reference.source)|\(width)x\(height)]]".utf16)
        }
      } else {
        return Array("![[\(reference.source)|\(width)]]".utf16)
      }
    }
    if !reference.alt.isEmpty {
      return Array("![[\(reference.source)|\(reference.alt)]]".utf16)
    }
    return Array("![[\(reference.source)]]".utf16)
  }

  private func parseSizeHint(_ text: String) -> AttachmentSizeHint? {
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

  private func parsePositiveInteger(_ text: String) -> Int? {
    guard !text.isEmpty,
      text.unicodeScalars.allSatisfy({ (0x30...0x39).contains($0.value) }),
      let value = Int(text), (1...AttachmentSizeHint.maximumDimension).contains(value)
    else { return nil }
    return value
  }
}
