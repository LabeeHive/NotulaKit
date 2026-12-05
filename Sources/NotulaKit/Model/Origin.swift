public enum Origin: Equatable, Sendable {
  case input
  case ime
  case paste
  case cut
  case command
  case inputRule
  case undo
  case redo
  case external
}
