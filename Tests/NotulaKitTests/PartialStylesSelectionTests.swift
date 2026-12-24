import CoreGraphics
import Foundation
import Testing

@testable import NotulaKit

struct PartialStylesSelectionTests {
  private static let documentID = UUID(
    uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x04, 0x54))
  private static let allToggleStyles: [InlineStyle] = [.bold, .italic, .strike, .highlight, .code]

  @Test(arguments: allToggleStyles)
  func partialStyles_SingleStyleOnHalfOfSelection_ReportsPartialAndNotActive(style: InlineStyle) {
    // Arrange
    let model = EditorModel(markdown: "あいうえお")
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 0, offset: 2)
    )
    model.toggle(style)

    // Act
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 0, offset: 5)
    )
    let forwardActive = model.activeStyles
    let forwardPartial = model.partialStyles

    model.select(
      anchor: TextPosition(paragraph: 0, offset: 5),
      head: TextPosition(paragraph: 0, offset: 0)
    )
    let backwardActive = model.activeStyles
    let backwardPartial = model.partialStyles

    // Assert
    #expect(!forwardActive.contains(style))
    #expect(forwardPartial == [style])
    #expect(!backwardActive.contains(style))
    #expect(backwardPartial == [style])
  }

  @Test(arguments: allToggleStyles)
  func partialStyles_SingleStyleOnEntireSelection_ReportsActiveAndNotPartial(style: InlineStyle) {
    // Arrange
    let model = EditorModel(markdown: "あいうえお")
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 0, offset: 5)
    )

    // Act
    model.toggle(style)
    let active = model.activeStyles
    let partial = model.partialStyles

    // Assert
    #expect(active == [style])
    #expect(partial.isEmpty)
  }

  @Test func partialStyles_MixedBoldItalicAndStrike_SeparatesActiveFromPartial() {
    // Arrange
    let model = EditorModel(markdown: "*__alpha__ ~~beta~~ gamma*")
    let layout = NoteLayout(width: 320, theme: .standard(dark: false))
    layout.update(model)
    let length = model.document.paragraphs[0].length

    // Act
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 0, offset: length)
    )
    let snapshot = model.selectionSnapshot(
      documentID: Self.documentID,
      layout: layout,
      isFocused: true,
      isReadOnly: false
    )

    // Assert
    #expect(model.activeStyles == [.italic])
    #expect(model.partialStyles == [.bold, .strike])
    #expect(snapshot.activeStyles == [.italic])
    #expect(snapshot.partialStyles == [.bold, .strike])
    #expect(snapshot.selectionRect != nil)
  }

  @Test func partialStyles_MultiParagraphMixedStyles_ReportsPartialAndIgnoresEmptyParagraph() {
    // Arrange
    let model = EditorModel(markdown: "**日本語**\n\n==漢字==")

    // Act
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 2, offset: 2)
    )
    let active = model.activeStyles
    let partial = model.partialStyles

    // Assert
    #expect(active.isEmpty)
    #expect(partial == [.bold, .highlight])
  }

  @Test func partialStyles_LinkAndBoldMixed_IsConsistentWithActiveStyles() {
    // Arrange
    let model = EditorModel(markdown: "[**link**](https://example.com) plain")
    let length = model.document.paragraphs[0].length

    // Act
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 0, offset: length)
    )
    let active = model.activeStyles
    let partial = model.partialStyles
    let linkURL = model.selectedLinkURL

    // Assert
    #expect(active.isEmpty)
    #expect(partial == [.bold])
    #expect(linkURL == "https://example.com")
  }

  @Test func partialStyles_CodeAndBoldMixed_ReportsBothAsPartial() {
    // Arrange
    let model = EditorModel(markdown: "`code` **bold**")
    let length = model.document.paragraphs[0].length

    // Act
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 0, offset: length)
    )
    let active = model.activeStyles
    let partial = model.partialStyles

    // Assert
    #expect(active.isEmpty)
    #expect(partial == [.code, .bold])
  }

  @Test func partialStyles_CollapsedCaret_ReturnsEmptyAndNilSelectionRect() {
    // Arrange
    let model = EditorModel(markdown: "**bold** plain")
    let layout = NoteLayout(width: 320, theme: .standard(dark: false))
    layout.update(model)

    // Act
    model.setCaret(TextPosition(paragraph: 0, offset: 2))
    let snapshot = model.selectionSnapshot(
      documentID: Self.documentID,
      layout: layout,
      isFocused: true,
      isReadOnly: false
    )

    // Assert
    #expect(model.activeStyles == [.bold])
    #expect(model.partialStyles.isEmpty)
    #expect(snapshot.partialStyles.isEmpty)
    #expect(snapshot.selectionRect == nil)
    #expect(snapshot.selectionViewRect == nil)
  }

  @Test func partialStyles_DuringIMEComposition_ReturnsEmptyAndNilSelectionRect() {
    // Arrange
    let model = EditorModel(markdown: "**bold** plain")
    let layout = NoteLayout(width: 320, theme: .standard(dark: false))
    layout.update(model)
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 0, offset: 10)
    )

    // Act
    model.setMarked("にほん", selected: 0..<3)
    layout.update(model)
    let snapshot = model.selectionSnapshot(
      documentID: Self.documentID,
      layout: layout,
      isFocused: true,
      isReadOnly: false
    )

    // Assert
    #expect(model.partialStyles.isEmpty)
    #expect(snapshot.isComposing)
    #expect(snapshot.partialStyles.isEmpty)
    #expect(snapshot.selectionRect == nil)
    #expect(snapshot.selectionViewRect == nil)
  }

  @Test func partialStyles_AfterClearingSelection_ResetsPartialStylesAndSelectionRect() {
    // Arrange
    let model = EditorModel(markdown: "**bold** plain")
    let layout = NoteLayout(width: 320, theme: .standard(dark: false))
    layout.update(model)
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 0, offset: 10)
    )
    let selectedSnapshot = model.selectionSnapshot(
      documentID: Self.documentID,
      layout: layout,
      isFocused: true,
      isReadOnly: false
    )

    // Act
    model.setCaret(TextPosition(paragraph: 0, offset: 0))
    let clearedSnapshot = model.selectionSnapshot(
      documentID: Self.documentID,
      layout: layout,
      isFocused: true,
      isReadOnly: false
    )

    // Assert
    #expect(selectedSnapshot.partialStyles == [.bold])
    #expect(selectedSnapshot.selectionRect != nil)
    #expect(clearedSnapshot.partialStyles.isEmpty)
    #expect(clearedSnapshot.selectionRect == nil)
    #expect(clearedSnapshot.selectionViewRect == nil)
  }
}
