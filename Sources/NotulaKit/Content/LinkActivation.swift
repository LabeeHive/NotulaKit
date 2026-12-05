import Foundation

public struct LinkActivation: Equatable, Sendable {
  public let url: URL
  public let rawURL: String
  public let displayText: String
  public let paragraphIndex: Int
  public let range: Range<Int>

  public init(
    url: URL,
    rawURL: String,
    displayText: String,
    paragraphIndex: Int,
    range: Range<Int>
  ) {
    self.url = url
    self.rawURL = rawURL
    self.displayText = displayText
    self.paragraphIndex = paragraphIndex
    self.range = range
  }
}
