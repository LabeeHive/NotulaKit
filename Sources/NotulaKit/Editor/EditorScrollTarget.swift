import CoreGraphics

public enum EditorScrollTarget: Equatable, Sendable {
  case position(TextPosition, topOffset: CGFloat = 0)
  case markdownLine(Int)
  case anchor(EditorViewportAnchor)
}
