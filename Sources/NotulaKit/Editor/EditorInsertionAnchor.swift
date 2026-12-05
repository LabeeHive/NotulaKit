import Foundation

public struct EditorInsertionAnchor: Equatable, Hashable, Sendable {
  public var documentID: UUID
  public var paragraphID: Int
  public var offset: Int
  public var selectionEndParagraphID: Int?
  public var selectionEndOffset: Int?
  public var revision: Int
  public var isInCodeContext: Bool
  public var isComposingAtCapture: Bool

  public var hasSelection: Bool {
    selectionEndParagraphID != nil && selectionEndOffset != nil
  }

  public init(
    documentID: UUID,
    paragraphID: Int,
    offset: Int,
    selectionEndParagraphID: Int? = nil,
    selectionEndOffset: Int? = nil,
    revision: Int,
    isInCodeContext: Bool = false,
    isComposingAtCapture: Bool = false
  ) {
    self.documentID = documentID
    self.paragraphID = paragraphID
    self.offset = offset
    self.selectionEndParagraphID = selectionEndParagraphID
    self.selectionEndOffset = selectionEndOffset
    self.revision = revision
    self.isInCodeContext = isInCodeContext
    self.isComposingAtCapture = isComposingAtCapture
  }
}
