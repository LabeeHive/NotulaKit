import Foundation

public struct EditorPastedImage: Equatable, Hashable, Sendable {
  public let data: Data
  public let contentType: String
  public let suggestedFilename: String?

  public init(data: Data, contentType: String, suggestedFilename: String? = nil) {
    self.data = data
    self.contentType = contentType
    self.suggestedFilename = suggestedFilename
  }
}
