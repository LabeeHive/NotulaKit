import Foundation

public enum AttachmentMediaKind: Hashable, Sendable {
  case image
  case pdf(pageCount: Int?)
  case video(duration: TimeInterval?)
  case audio(duration: TimeInterval?)
  case file(fileName: String, byteCount: Int64?, uti: String?)
  case custom(String)
}
