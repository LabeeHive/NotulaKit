import Foundation
import Testing

@testable import NotulaKit

struct EditorBlockCapabilitiesTests {
  @Test func capabilities_FirstMiddleLastParagraphs_MatchesExecutionOutcomes() {
    // Arrange
    let markdown = "First\nSecond\nThird"

    // Act
    let first = verifyParity(markdown: markdown) { model in
      model.setCaret(TextPosition(paragraph: 0, offset: 1))
    }
    let middle = verifyParity(markdown: markdown) { model in
      model.setCaret(TextPosition(paragraph: 1, offset: 2))
    }
    let last = verifyParity(markdown: markdown) { model in
      model.setCaret(TextPosition(paragraph: 2, offset: 0))
    }

    // Assert
    #expect(
      first
        == EditorBlockCapabilities(
          targetRange: 0...0,
          canMoveUp: false,
          canMoveDown: true,
          canDuplicate: true,
          canDelete: true,
          isReadOnly: false
        ))
    #expect(
      middle
        == EditorBlockCapabilities(
          targetRange: 1...1,
          canMoveUp: true,
          canMoveDown: true,
          canDuplicate: true,
          canDelete: true,
          isReadOnly: false
        ))
    #expect(
      last
        == EditorBlockCapabilities(
          targetRange: 2...2,
          canMoveUp: true,
          canMoveDown: false,
          canDuplicate: true,
          canDelete: true,
          isReadOnly: false
        ))
  }

  @Test func capabilities_SingleEmptyAndNonEmptyDocument_MatchesExecutionOutcomes() {
    // Arrange
    let emptyMarkdown = ""
    let headingMarkdown = "# Title"

    // Act
    let emptyCaps = verifyParity(markdown: emptyMarkdown) { model in
      model.setCaret(TextPosition(paragraph: 0, offset: 0))
    }
    let headingCaps = verifyParity(markdown: headingMarkdown) { model in
      model.setCaret(TextPosition(paragraph: 0, offset: 2))
    }

    // Assert
    #expect(
      emptyCaps
        == EditorBlockCapabilities(
          targetRange: 0...0,
          canMoveUp: false,
          canMoveDown: false,
          canDuplicate: true,
          canDelete: false,
          isReadOnly: false
        ))
    #expect(
      headingCaps
        == EditorBlockCapabilities(
          targetRange: 0...0,
          canMoveUp: false,
          canMoveDown: false,
          canDuplicate: true,
          canDelete: true,
          isReadOnly: false
        ))
  }

  @Test func capabilities_MultiDepthListAndInvalidSelection_MatchesExecutionOutcomes() {
    // Arrange
    let markdown = """
      - Parent 1
        - Child A
        - Child B
      - Parent 2
      """

    // Act
    let parent1 = verifyParity(markdown: markdown) { model in
      model.setCaret(TextPosition(paragraph: 0, offset: 1))
    }
    let childA = verifyParity(markdown: markdown) { model in
      model.setCaret(TextPosition(paragraph: 1, offset: 1))
    }
    let childB = verifyParity(markdown: markdown) { model in
      model.setCaret(TextPosition(paragraph: 2, offset: 1))
    }
    let crossDepth = verifyParity(markdown: markdown) { model in
      model.select(
        anchor: TextPosition(paragraph: 1, offset: 0),
        head: TextPosition(paragraph: 3, offset: 2)
      )
    }

    // Assert
    #expect(
      parent1
        == EditorBlockCapabilities(
          targetRange: 0...2,
          canMoveUp: false,
          canMoveDown: true,
          canDuplicate: true,
          canDelete: true,
          isReadOnly: false
        ))
    #expect(
      childA
        == EditorBlockCapabilities(
          targetRange: 1...1,
          canMoveUp: false,
          canMoveDown: true,
          canDuplicate: true,
          canDelete: true,
          isReadOnly: false
        ))
    #expect(
      childB
        == EditorBlockCapabilities(
          targetRange: 2...2,
          canMoveUp: true,
          canMoveDown: false,
          canDuplicate: true,
          canDelete: true,
          isReadOnly: false
        ))
    #expect(
      crossDepth
        == EditorBlockCapabilities(
          targetRange: nil,
          canMoveUp: false,
          canMoveDown: false,
          canDuplicate: false,
          canDelete: false,
          isReadOnly: false
        ))
  }

  @Test func capabilities_CodeBlocksTablesAndAlerts_MatchesExecutionOutcomes() {
    // Arrange
    let markdown = """
      > [!NOTE]
      > Alert body

      | A | B |
      | - | - |
      | 1 | 2 |

      ```swift
      let x = 1
      ```
      """

    // Act
    let alertCaps = verifyParity(markdown: markdown) { model in
      model.setCaret(TextPosition(paragraph: 1, offset: 2))
    }
    let tableCaps = verifyParity(markdown: markdown) { model in
      model.setCaret(TextPosition(paragraph: 4, offset: 0))
    }
    let partialTableCaps = verifyParity(markdown: markdown) { model in
      model.select(
        anchor: TextPosition(paragraph: 3, offset: 0),
        head: TextPosition(paragraph: 4, offset: 0)
      )
    }
    let fenceCaps = verifyParity(markdown: markdown) { model in
      model.setCaret(TextPosition(paragraph: 8, offset: 2))
    }

    // Assert
    #expect(
      alertCaps
        == EditorBlockCapabilities(
          targetRange: 0...1,
          canMoveUp: false,
          canMoveDown: true,
          canDuplicate: true,
          canDelete: true,
          isReadOnly: false
        ))
    #expect(
      tableCaps
        == EditorBlockCapabilities(
          targetRange: 3...5,
          canMoveUp: true,
          canMoveDown: true,
          canDuplicate: true,
          canDelete: true,
          isReadOnly: false
        ))
    #expect(
      partialTableCaps
        == EditorBlockCapabilities(
          targetRange: nil,
          canMoveUp: false,
          canMoveDown: false,
          canDuplicate: false,
          canDelete: false,
          isReadOnly: false
        ))
    #expect(
      fenceCaps
        == EditorBlockCapabilities(
          targetRange: 7...9,
          canMoveUp: true,
          canMoveDown: false,
          canDuplicate: true,
          canDelete: true,
          isReadOnly: false
        ))
  }

  @Test func capabilities_ReadOnlyAndComposing_DisablesAllActionsWithParity() {
    // Arrange
    let markdown = "First\nSecond\nThird"

    // Act
    let readOnlyCaps = verifyParity(markdown: markdown, isReadOnly: true) { model in
      model.setCaret(TextPosition(paragraph: 1, offset: 0))
    }
    let composingCaps = verifyParity(markdown: markdown) { model in
      model.setCaret(TextPosition(paragraph: 1, offset: 0))
      model.setMarked("へんかん", selected: 0..<4)
    }

    // Assert
    #expect(
      readOnlyCaps
        == EditorBlockCapabilities(
          targetRange: 1...1,
          canMoveUp: false,
          canMoveDown: false,
          canDuplicate: false,
          canDelete: false,
          isReadOnly: true
        ))
    #expect(
      composingCaps
        == EditorBlockCapabilities(
          targetRange: 1...1,
          canMoveUp: false,
          canMoveDown: false,
          canDuplicate: false,
          canDelete: false,
          isReadOnly: false
        ))
  }

  private func verifyParity(
    markdown: String,
    isReadOnly: Bool = false,
    setup: (EditorModel) -> Void
  ) -> EditorBlockCapabilities {
    let baseModel = EditorModel(markdown: markdown)
    setup(baseModel)
    let caps = EditorBlockOperations.capabilities(in: baseModel, isReadOnly: isReadOnly)

    #expect(
      caps.canMoveUp == EditorBlockOperations.canMoveUp(in: baseModel, isReadOnly: isReadOnly))
    #expect(
      caps.canMoveDown == EditorBlockOperations.canMoveDown(in: baseModel, isReadOnly: isReadOnly))
    #expect(
      caps.canDuplicate
        == EditorBlockOperations.canDuplicate(in: baseModel, isReadOnly: isReadOnly))
    #expect(
      caps.canDelete == EditorBlockOperations.canDelete(in: baseModel, isReadOnly: isReadOnly))

    let upModel = EditorModel(markdown: markdown)
    setup(upModel)
    let upOutcome = EditorBlockOperations.moveUp(in: upModel, isReadOnly: isReadOnly)
    #expect(caps.canMoveUp == upOutcome.isApplied)

    let downModel = EditorModel(markdown: markdown)
    setup(downModel)
    let downOutcome = EditorBlockOperations.moveDown(in: downModel, isReadOnly: isReadOnly)
    #expect(caps.canMoveDown == downOutcome.isApplied)

    let dupModel = EditorModel(markdown: markdown)
    setup(dupModel)
    let dupOutcome = EditorBlockOperations.duplicate(in: dupModel, isReadOnly: isReadOnly)
    #expect(caps.canDuplicate == dupOutcome.isApplied)

    let delModel = EditorModel(markdown: markdown)
    setup(delModel)
    let delOutcome = EditorBlockOperations.delete(in: delModel, isReadOnly: isReadOnly)
    #expect(caps.canDelete == delOutcome.isApplied)

    return caps
  }
}
