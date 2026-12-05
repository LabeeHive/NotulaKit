public enum EditorInsertionPayload: Equatable, Sendable {
  case text(String)
  case markdown(String)
  case link(title: String, url: String)
  case attachment(source: String)
  case items([EditorInsertionPayload])
  case declined(fallbackPlainText: String?)
  case cancelled
}
