import CoreGraphics
import CoreText

public enum NoteThemeFontWeight: Int, Hashable, Sendable, CaseIterable {
  case ultraLight
  case thin
  case light
  case regular
  case medium
  case semibold
  case bold
  case heavy
  case black

  // MARK: - Properties

  public var isBold: Bool {
    switch self {
    case .semibold, .bold, .heavy, .black:
      true
    case .ultraLight, .thin, .light, .regular, .medium:
      false
    }
  }

  var ctFontWeight: CGFloat {
    switch self {
    case .ultraLight: -0.8
    case .thin: -0.6
    case .light: -0.4
    case .regular: 0.0
    case .medium: 0.23
    case .semibold: 0.3
    case .bold: 0.4
    case .heavy: 0.56
    case .black: 0.62
    }
  }
}
