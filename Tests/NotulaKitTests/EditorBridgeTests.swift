import CoreGraphics
import Foundation
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct EditorBridgeTests {
  private static let firstDocID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x01))
  private static let secondDocID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x02))

  @Test func toggleStyleCommand_JapaneseAndEmojiSelection_TogglesAndUndoes() {
    // Arrange
    let model = EditorModel(markdown: "こんにちは😀世界")
    let layout = NoteLayout(width: 320, theme: .standard(dark: false))
    layout.update(model)
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 5),
      head: TextPosition(paragraph: 0, offset: 9)
    )

    // Act
    let boldOutcome = model.toggleStyleCommand(.bold, isReadOnly: false)
    let snapshotAfterBold = model.selectionSnapshot(
      documentID: Self.firstDocID, layout: layout, isFocused: true, isReadOnly: false
    )
    let undoOutcome = model.undoCommand(isReadOnly: false)
    let redoOutcome = model.redoCommand(isReadOnly: false)

    // Assert
    #expect(boldOutcome == .applied)
    #expect(snapshotAfterBold.activeStyles.contains(.bold))
    #expect(snapshotAfterBold.hasSelection)
    #expect(snapshotAfterBold.canUndo)
    #expect(undoOutcome == .applied)
    #expect(redoOutcome == .applied)
    #expect(model.document.exportMarkdown() == "こんにちは**😀世界**")
  }

  @Test func setLinkCommand_SetUpdateRemoveAndUndo_RoundTripsLink() {
    // Arrange
    let model = EditorModel(markdown: "参考資料を読む")
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 0, offset: 4)
    )

    // Act
    let setOutcome = model.setLinkCommand("https://example.com/a", isReadOnly: false)
    let urlAfterSet = model.selectedLinkURL
    model.setCaret(TextPosition(paragraph: 0, offset: 2))
    let updateOutcome = model.setLinkCommand("https://example.com/b", isReadOnly: false)
    let urlAfterUpdate = model.selectedLinkURL
    let removeOutcome = model.setLinkCommand(nil, isReadOnly: false)
    let urlAfterRemove = model.selectedLinkURL
    let undoOutcome = model.undoCommand(isReadOnly: false)

    // Assert
    #expect(setOutcome == .applied)
    #expect(urlAfterSet == "https://example.com/a")
    #expect(updateOutcome == .applied)
    #expect(urlAfterUpdate == "https://example.com/b")
    #expect(removeOutcome == .applied)
    #expect(urlAfterRemove == nil)
    #expect(undoOutcome == .applied)
    #expect(model.selectedLinkURL == "https://example.com/b")
  }

  @Test func commands_WhenReadOnlyOrComposingOrEmptyLink_ReturnRejectionReasons() {
    // Arrange
    let model = EditorModel(markdown: "Hello")
    let layout = NoteLayout(width: 320, theme: .standard(dark: false))
    layout.update(model)

    // Act
    let readOnlyOutcome = model.toggleStyleCommand(.bold, isReadOnly: true)
    let readOnlySnapshot = model.selectionSnapshot(
      documentID: Self.firstDocID, layout: layout, isFocused: true, isReadOnly: true
    )
    let emptyLinkOutcome = model.setLinkCommand("https://example.com", isReadOnly: false)
    model.setMarked("にほん", selected: 0..<3)
    let composingOutcome = model.toggleStyleCommand(.italic, isReadOnly: false)
    let composingSnapshot = model.selectionSnapshot(
      documentID: Self.firstDocID, layout: layout, isFocused: true, isReadOnly: false
    )

    // Assert
    #expect(readOnlyOutcome == .rejected(.readOnly))
    #expect(!readOnlySnapshot.canToggleStyle)
    #expect(!readOnlySnapshot.canEditLink)
    #expect(emptyLinkOutcome == .rejected(.emptySelection))
    #expect(composingOutcome == .rejected(.composing))
    #expect(composingSnapshot.isComposing)
    #expect(!composingSnapshot.canToggleStyle)
  }

  @Test func viewportAnchor_SetextBOMAndMixedLineEndings_RoundTripsMarkdownLines() throws {
    // Arrange
    let source =
      "\u{FEFF}Title\r\n===\r\n\nParagraph 1\rParagraph 2\n> Quote\n| A | B |\n| - | - |\n| 1 | 2 |"
    let model = EditorModel(markdown: source)
    let layout = NoteLayout(width: 320, theme: .standard(dark: false))
    layout.update(model)
    layout.prepare(visible: CGRect(x: 0, y: 0, width: 320, height: 600))

    // Act
    let headingLine = model.markdownLine(forParagraph: 0)
    let paragraphOneLine = model.markdownLine(forParagraph: 2)
    let resolvedParagraph = model.paragraphIndex(forMarkdownLine: paragraphOneLine)
    let anchor = model.viewportAnchor(
      documentID: Self.firstDocID, layout: layout,
      visibleRect: CGRect(x: 0, y: 40, width: 320, height: 200)
    )
    let validResolve = model.resolveScrollTarget(
      .anchor(anchor), documentID: Self.firstDocID, layout: layout
    )
    let wrongDocResolve = model.resolveScrollTarget(
      .anchor(anchor), documentID: Self.secondDocID, layout: layout
    )
    let outOfRangeResolve = model.resolveScrollTarget(
      .markdownLine(999), documentID: Self.firstDocID, layout: layout
    )

    // Assert
    #expect(headingLine == 0)
    #expect(paragraphOneLine == 3)
    #expect(resolvedParagraph == 2)
    #expect(model.paragraphIndex(forMarkdownLine: 1) == 0)
    let resolved = try validResolve.get()
    #expect(resolved.position.paragraph == anchor.topParagraph)
    if case .failure(let rejection) = wrongDocResolve {
      #expect(rejection == .inactiveDocument)
    } else {
      Issue.record("Expected inactiveDocument rejection")
    }
    if case .failure(let rejection) = outOfRangeResolve {
      #expect(rejection == .invalidRange)
    } else {
      Issue.record("Expected invalidRange rejection")
    }
  }
}
