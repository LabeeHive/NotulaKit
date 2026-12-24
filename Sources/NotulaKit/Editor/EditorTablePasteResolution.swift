import Foundation

public enum EditorTablePasteResolution: Equatable, Sendable {
  case insertFragment(Data)
  case pasteTableRows([[String]], at: TextPosition?, hasHeaderRow: Bool)
  case insertDecodedLines([LineContent])
  case insertText(String)
  case none
}
