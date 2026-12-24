import Foundation

public struct EditorDropPayload: Equatable, Sendable {
  public let items: [EditorDropItem]
  public let anchor: EditorInsertionAnchor

  public init(items: [EditorDropItem], anchor: EditorInsertionAnchor) {
    self.items = items
    self.anchor = anchor
  }
}
