public struct MathParseResult: Equatable, Sendable {
  public let node: MathNode
  public let errors: [MathSyntaxError]

  public init(node: MathNode, errors: [MathSyntaxError]) {
    self.node = node
    self.errors = errors
  }
}
