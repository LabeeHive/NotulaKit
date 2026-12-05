public enum InlineDelimiterKind: Hashable, Sendable {
  case boldUnderscore
  case italicUnderscore
  case strikeSingleTilde
  case codeBackticks(count: Int)

  public var style: InlineStyle {
    switch self {
    case .boldUnderscore: .bold
    case .italicUnderscore: .italic
    case .strikeSingleTilde: .strike
    case .codeBackticks: .code
    }
  }
}
