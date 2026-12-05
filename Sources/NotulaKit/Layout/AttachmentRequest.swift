import CoreGraphics

public struct AttachmentRequest: Hashable, Sendable {
  public var paragraphID: Int
  public var reference: AttachmentReference
  public var maxWidth: CGFloat

  public init(paragraphID: Int, reference: AttachmentReference, maxWidth: CGFloat) {
    self.paragraphID = paragraphID
    self.reference = reference
    self.maxWidth = maxWidth
  }
}
