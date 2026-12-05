public enum LineEnding: Equatable, Sendable {
  case lf
  case crlf
  case cr

  package var string: String {
    switch self {
    case .lf: "\n"
    case .crlf: "\r\n"
    case .cr: "\r"
    }
  }
}
