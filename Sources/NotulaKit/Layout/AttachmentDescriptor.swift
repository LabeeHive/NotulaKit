import CoreGraphics

public struct AttachmentDescriptor: Hashable, Sendable {
  public var kind: AttachmentMediaKind
  public var state: AttachmentLoadState
  public var intrinsicSize: CGSize?
  public var aspectRatio: CGFloat?
  public var accessibilityLabel: String?
  public var contentVersion: Int

  public init(
    kind: AttachmentMediaKind = .image, state: AttachmentLoadState = .placeholder,
    intrinsicSize: CGSize? = nil, aspectRatio: CGFloat? = nil,
    accessibilityLabel: String? = nil, contentVersion: Int = 0
  ) {
    self.kind = kind
    self.state = state
    self.intrinsicSize = intrinsicSize
    self.aspectRatio = aspectRatio
    self.accessibilityLabel = accessibilityLabel
    self.contentVersion = contentVersion
  }
}
