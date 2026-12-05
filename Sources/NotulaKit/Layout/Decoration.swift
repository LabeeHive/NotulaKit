import CoreGraphics
import CoreText

public enum Decoration {
  case none
  case marker(CTLine, x: CGFloat)
  case checkbox(CGRect, checked: Bool)
  case fence(CTLine)
  case rule
  case alertTitle(CTLine)
}
