public enum EditorExportStrategy: Equatable, Sendable {
  case immediate
  case debounced(Duration)

  public static let defaultDebounce: Duration = .milliseconds(150)
}
