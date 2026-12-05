import CoreGraphics
import Foundation

public struct EditorSelectionSnapshot: Equatable, Sendable {
  public var documentID: UUID
  public var revision: Int
  public var caret: TextPosition
  public var selectionStart: TextPosition?
  public var selectionEnd: TextPosition?
  public var linearSelection: Range<Int>
  public var activeStyles: Set<InlineStyle>
  public var partialStyles: Set<InlineStyle>
  public var selectedLinkURL: String?
  public var caretRect: CGRect
  public var selectionRect: CGRect?
  public var caretViewRect: CGRect
  public var selectionViewRect: CGRect?
  public var isFocused: Bool
  public var isComposing: Bool
  public var isReadOnly: Bool
  public var canUndo: Bool
  public var canRedo: Bool

  public var hasSelection: Bool {
    selectionStart != nil && selectionEnd != nil && selectionStart != selectionEnd
  }

  public var canToggleStyle: Bool {
    !isReadOnly && !isComposing
  }

  public var canEditLink: Bool {
    !isReadOnly && !isComposing && (hasSelection || selectedLinkURL != nil)
  }

  public init(
    documentID: UUID,
    revision: Int,
    caret: TextPosition,
    selectionStart: TextPosition?,
    selectionEnd: TextPosition?,
    linearSelection: Range<Int>,
    activeStyles: Set<InlineStyle>,
    partialStyles: Set<InlineStyle> = [],
    selectedLinkURL: String?,
    caretRect: CGRect,
    selectionRect: CGRect?,
    caretViewRect: CGRect = .zero,
    selectionViewRect: CGRect? = nil,
    isFocused: Bool,
    isComposing: Bool,
    isReadOnly: Bool,
    canUndo: Bool,
    canRedo: Bool
  ) {
    self.documentID = documentID
    self.revision = revision
    self.caret = caret
    self.selectionStart = selectionStart
    self.selectionEnd = selectionEnd
    self.linearSelection = linearSelection
    self.activeStyles = activeStyles
    self.partialStyles = partialStyles
    self.selectedLinkURL = selectedLinkURL
    self.caretRect = caretRect
    self.selectionRect = selectionRect
    self.caretViewRect = caretViewRect
    self.selectionViewRect = selectionViewRect
    self.isFocused = isFocused
    self.isComposing = isComposing
    self.isReadOnly = isReadOnly
    self.canUndo = canUndo
    self.canRedo = canRedo
  }
}
