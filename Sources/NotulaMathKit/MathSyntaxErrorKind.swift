public enum MathSyntaxErrorKind: Equatable, Hashable, Sendable {
  case missingArgument(command: String)
  case unclosedBrace
  case unexpectedClosingBrace
  case unmatchedDelimiter(String)
  case unknownCommand(name: String)
  case unclosedEnvironment(name: String)
  case mismatchedEnvironment(expected: String, actual: String)
  case unexpectedEndEnvironment(name: String)
  case missingScriptArgument(operator: String)
}
