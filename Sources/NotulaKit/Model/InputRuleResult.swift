public struct InputRuleResult: Equatable {
  public var content: LineContent
  public var caretOffset: Int

  package init(content: LineContent, caretOffset: Int) {
    self.content = content
    self.caretOffset = caretOffset
  }
}
