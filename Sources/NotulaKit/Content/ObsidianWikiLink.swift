import Foundation

public struct ObsidianWikiLink: Hashable, Sendable {
  public var isEmbed: Bool
  public var target: String
  public var subpath: String?
  public var alias: String?
  public var dimensions: AttachmentSizeHint?

  public var isBlockReference: Bool {
    guard let subpath else { return false }
    return subpath.hasPrefix("^") && subpath.count > 1
  }

  public var blockID: String? {
    guard isBlockReference, let subpath else { return nil }
    return String(subpath.dropFirst())
  }

  public var pageNumber: Int? {
    guard let subpath, subpath.hasPrefix("page=") else { return nil }
    let value = subpath.dropFirst("page=".count)
    guard !value.isEmpty, value.unicodeScalars.allSatisfy({ (0x30...0x39).contains($0.value) }),
      let page = Int(value), page > 0
    else { return nil }
    return page
  }

  public init(
    isEmbed: Bool = false,
    target: String,
    subpath: String? = nil,
    alias: String? = nil,
    dimensions: AttachmentSizeHint? = nil
  ) {
    self.isEmbed = isEmbed
    self.target = target
    self.subpath = subpath
    self.alias = alias
    self.dimensions = dimensions
  }
}
