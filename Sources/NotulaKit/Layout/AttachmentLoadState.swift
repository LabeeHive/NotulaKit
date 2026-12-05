public enum AttachmentLoadState: Hashable, Sendable {
  case placeholder
  case ready
  case failed(String?)
}
