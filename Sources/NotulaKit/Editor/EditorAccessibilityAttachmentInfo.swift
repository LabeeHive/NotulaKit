public struct EditorAccessibilityAttachmentInfo: Equatable, Sendable {
  public let alt: String
  public let title: String?
  public let source: String
  public let label: String

  public init(alt: String, title: String?, source: String, label: String? = nil) {
    self.alt = alt
    self.title = title
    self.source = source
    if let label {
      self.label = label
    } else {
      let trimmedAlt = alt.trimmingCharacters(in: .whitespacesAndNewlines)
      let trimmedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      if !trimmedAlt.isEmpty {
        self.label = trimmedAlt
      } else if !trimmedTitle.isEmpty {
        self.label = trimmedTitle
      } else {
        self.label = source
      }
    }
  }
}
