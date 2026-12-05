import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct StructureScanTests {
  @Test func insert_IntoPlainParagraph_SkipsStructureScan() {
    // Arrange
    let model = EditorModel(markdown: "# 見出し\n本文\n- 項目")
    model.setCaret(TextPosition(paragraph: 1, offset: 2))
    let before = model.structureScanCount

    // Act
    model.insert("あ")

    // Assert
    #expect(model.structureScanCount == before)
    #expect(model.document.exportMarkdown() == "# 見出し\n本文あ\n- 項目")
  }

  @Test func newline_SplittingParagraph_RunsStructureScan() {
    // Arrange
    let model = EditorModel(markdown: "本文")
    model.setCaret(TextPosition(paragraph: 0, offset: 1))
    let before = model.structureScanCount

    // Act
    model.newline()

    // Assert
    #expect(model.structureScanCount > before)
  }

  @Test func insert_IntoClosingFence_SpillsTextOutOfTheFence() {
    // Arrange
    let model = EditorModel(markdown: "```\ncode\n```")
    model.setCaret(TextPosition(paragraph: 2, offset: 0))

    // Act
    model.insert("x")

    // Assert
    #expect(StructureRules.fixups(model.document).isEmpty)
    #expect(model.document.exportMarkdown() == "```\ncode\n```\nx")
  }
}
