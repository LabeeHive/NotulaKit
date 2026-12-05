public enum LinkReferenceKind: Hashable, Sendable {
  case full(rawLabel: String)
  case collapsed(rawLabel: String)
  case shortcut(rawLabel: String)

  public var rawLabel: String {
    switch self {
    case .full(let rawLabel), .collapsed(let rawLabel), .shortcut(let rawLabel):
      rawLabel
    }
  }
}
