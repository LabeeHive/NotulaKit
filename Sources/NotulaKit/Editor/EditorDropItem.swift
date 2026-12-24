import Foundation

public enum EditorDropItem: Equatable, Hashable, Sendable {
  case image(data: Data, contentType: String, suggestedFilename: String?)
  case fileURL(URL)
  case url(URL)
  case text(String)
}
