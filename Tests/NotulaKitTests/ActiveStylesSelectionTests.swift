import Foundation
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct ActiveStylesSelectionTests {
  private static let documentID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xA1))

  private static let allToggleStyles: [InlineStyle] = [.bold, .italic, .strike, .highlight, .code]

  @Test(arguments: allToggleStyles)
  func activeStyles_TwoParagraphFullSelection_MatchesInBothDirections(style: InlineStyle) {
    // Arrange
    let model = EditorModel(markdown: "日本語\n漢字")
    let layout = NoteLayout(width: 320, theme: .standard(dark: false))
    layout.update(model)
    let start = TextPosition(paragraph: 0, offset: 0)
    let end = TextPosition(paragraph: 1, offset: 2)

    // Act
    model.select(anchor: start, head: end)
    model.toggle(style)
    let forwardStyles = model.activeStyles
    let forwardSnapshot = model.selectionSnapshot(
      documentID: Self.documentID, layout: layout, isFocused: true, isReadOnly: false)

    model.select(anchor: end, head: start)
    let backwardStyles = model.activeStyles
    let backwardSnapshot = model.selectionSnapshot(
      documentID: Self.documentID, layout: layout, isFocused: true, isReadOnly: false)

    model.toggle(style)
    let afterOffStyles = model.activeStyles
    let afterOffMarkdown = model.document.exportMarkdown()

    model.undo()
    let afterUndoStyles = model.activeStyles
    model.redo()
    let afterRedoStyles = model.activeStyles

    // Assert
    #expect(forwardStyles == [style])
    #expect(forwardSnapshot.activeStyles == [style])
    #expect(backwardStyles == [style])
    #expect(backwardSnapshot.activeStyles == [style])
    #expect(afterOffStyles.isEmpty)
    #expect(afterOffMarkdown == "日本語\n漢字")
    #expect(afterUndoStyles == [style])
    #expect(afterRedoStyles.isEmpty)
  }

  @Test(arguments: allToggleStyles)
  func activeStyles_SingleParagraphFullAndPartial_MatchesInBothDirections(style: InlineStyle) {
    // Arrange
    let model = EditorModel(markdown: "あいうえお")
    let start = TextPosition(paragraph: 0, offset: 1)
    let end = TextPosition(paragraph: 0, offset: 4)

    // Act
    model.select(anchor: end, head: start)
    let beforeApply = model.activeStyles
    model.toggle(style)
    let backwardFull = model.activeStyles
    model.select(anchor: start, head: end)
    let forwardFull = model.activeStyles
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 0), head: TextPosition(paragraph: 0, offset: 4))
    let forwardPartial = model.activeStyles
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 4), head: TextPosition(paragraph: 0, offset: 0))
    let backwardPartial = model.activeStyles

    // Assert
    #expect(beforeApply.isEmpty)
    #expect(backwardFull == [style])
    #expect(forwardFull == [style])
    #expect(!forwardPartial.contains(style))
    #expect(!backwardPartial.contains(style))
  }

  @Test func activeStyles_MultiParagraphPartiallyApplied_ReturnsEmptyInBothDirections() {
    // Arrange
    let model = EditorModel(markdown: "**日本語**\n漢字")
    let start = TextPosition(paragraph: 0, offset: 0)
    let end = TextPosition(paragraph: 1, offset: 2)

    // Act
    model.select(anchor: start, head: end)
    let forwardStyles = model.activeStyles
    model.select(anchor: end, head: start)
    let backwardStyles = model.activeStyles

    // Assert
    #expect(!forwardStyles.contains(.bold))
    #expect(!backwardStyles.contains(.bold))
  }

  @Test(arguments: [true, false])
  func activeStyles_WithMiddleEmptyParagraph_IgnoresEmptyParagraph(isForward: Bool) {
    // Arrange
    let model = EditorModel(markdown: "`日本語`\n\n`漢字`")
    let start = TextPosition(paragraph: 0, offset: 0)
    let end = TextPosition(paragraph: 2, offset: 2)

    // Act
    model.select(anchor: isForward ? start : end, head: isForward ? end : start)

    // Assert
    #expect(model.activeStyles == [.code])
  }

  @Test(arguments: [true, false])
  func activeStyles_EndingAtNextParagraphStart_IgnoresUnselectedNextParagraph(isForward: Bool) {
    // Arrange
    let model = EditorModel(markdown: "==日本語==\n漢字")
    let start = TextPosition(paragraph: 0, offset: 0)
    let end = TextPosition(paragraph: 1, offset: 0)

    // Act
    model.select(anchor: isForward ? start : end, head: isForward ? end : start)

    // Assert
    #expect(model.activeStyles == [.highlight])
  }

  @Test func activeStyles_OnlyEmptyParagraphsSelected_ReturnsEmpty() {
    // Arrange
    let model = EditorModel(markdown: "\n")
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 0), head: TextPosition(paragraph: 1, offset: 0))

    // Act & Assert
    #expect(model.activeStyles.isEmpty)
  }
}
