import Foundation

public final class Paragraph {
  public let id: Int
  public internal(set) var content: LineContent
  public internal(set) var version = 0
  var position = 0
  var heightStamp = HeightStamp.none
  var height: CGFloat = 0

  public var length: Int { content.length }

  init(id: Int, content: LineContent) {
    self.id = id
    self.content = content
  }
}
