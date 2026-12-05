import CoreGraphics

public protocol AttachmentProviderProtocol: AnyObject {
  func cachedDescriptor(
    for reference: AttachmentReference, maxWidth: CGFloat
  ) -> AttachmentDescriptor

  func updateVisibleAttachments(
    visible: [AttachmentRequest], prefetch: [AttachmentRequest]
  )

  func drawAttachment(
    _ reference: AttachmentReference, descriptor: AttachmentDescriptor,
    in context: CGContext, rect: CGRect, theme: NoteTheme
  ) -> Bool
}
