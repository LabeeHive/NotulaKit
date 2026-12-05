import CoreGraphics
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct EditorMathEditorTests {
  @Test func targets_InlineSingleDisplayAndMultiline_IdentifiesAllAndExcludesNonMath() {
    // Arrange
    let source = #"""
      コード `$b$`、エスケープ \$a\$、価格は $10 〜 $20 で式は $x+1$ と $x+1$ です。
      $$y^2$$
      $$
      \alpha + \beta
      $$
      ```
      $in_code$
      ```
      """#
    let model = EditorModel(markdown: source)
    let layout = NoteLayout(width: 480, theme: .standard(dark: false))
    layout.update(model)

    // Act
    let targets = EditorMathEditor.targets(in: model, layout: layout)

    // Assert
    #expect(targets.count == 4)
    #expect(!targets[0].isDisplay)
    #expect(targets[0].latex == "x+1")
    #expect(targets[0].paragraphRange == 0...0)
    #expect(!targets[1].isDisplay)
    #expect(targets[1].latex == "x+1")
    #expect(targets[1].inlineRange != targets[0].inlineRange)
    #expect(targets[2].isDisplay)
    #expect(!targets[2].isMultiline)
    #expect(targets[2].latex == "y^2")
    #expect(targets[2].paragraphRange == 1...1)
    #expect(targets[3].isDisplay)
    #expect(targets[3].isMultiline)
    #expect(targets[3].latex == "\\alpha + \\beta")
    #expect(targets[3].paragraphRange == 2...4)
    #expect(targets[3].inlineRange == nil)
  }

  @Test func replaceLatex_DuplicateInlineFormulas_ReplacesOnlySelectedFormulaWithSingleUndo() throws
  {
    // Arrange
    let source = "前半 $a+b$ 中間 $a+b$ 後半"
    let model = EditorModel(markdown: source)
    let targets = EditorMathEditor.targets(in: model)
    let second = try #require(targets.last)

    // Act
    let outcome = EditorMathEditor.replaceLatex(of: second, with: "c+d", in: model)
    let afterEdit = model.document.exportMarkdown()
    model.undo()
    let afterUndo = model.document.exportMarkdown()

    // Assert
    #expect(outcome == .applied)
    #expect(afterEdit == "前半 $a+b$ 中間 $c+d$ 後半")
    #expect(afterUndo == source)
  }

  @Test func replaceLatex_MultilineDisplayMath_UpdatesBodyPreservingFencesAndAdjacentLines() throws
  {
    // Arrange
    let source = """
      前の段落
      $$
      x = 1
      $$
      後の段落
      """
    let model = EditorModel(markdown: source)
    let target = try #require(EditorMathEditor.targets(in: model).first)

    // Act
    let outcome = EditorMathEditor.replaceLatex(of: target, with: "x = 1\ny = 2", in: model)
    let afterEdit = model.document.exportMarkdown()
    model.undo()
    let afterUndo = model.document.exportMarkdown()

    // Assert
    #expect(outcome == .applied)
    #expect(afterEdit == "前の段落\n$$\nx = 1\ny = 2\n$$\n後の段落")
    #expect(afterUndo == source)
  }

  @Test func replaceLatex_StaleRevisionReadOnlyAndDelimiterBreakingInputs_RejectsSafely() throws {
    // Arrange
    let source = "式 $x+1$ です\n$$\na+b\n$$"
    let model = EditorModel(markdown: source)
    let targets = EditorMathEditor.targets(in: model)
    let inlineTarget = try #require(targets.first)
    let multilineTarget = try #require(targets.last)

    // Act
    let readOnlyOutcome = EditorMathEditor.replaceLatex(
      of: inlineTarget, with: "y", in: model, isReadOnly: true)
    let newlineOutcome = EditorMathEditor.replaceLatex(
      of: inlineTarget, with: "a\nb", in: model)
    let dollarOutcome = EditorMathEditor.replaceLatex(
      of: inlineTarget, with: "a$b", in: model)
    let displayDelimiterOutcome = EditorMathEditor.replaceLatex(
      of: multilineTarget, with: "a\n$$\nb", in: model)
    let noChangeOutcome = EditorMathEditor.replaceLatex(
      of: inlineTarget, with: "x+1", in: model)

    model.setCaret(TextPosition(paragraph: 0, offset: 0))
    model.insert("追加 ")
    let staleOutcome = EditorMathEditor.replaceLatex(
      of: inlineTarget, with: "y", in: model)

    // Assert
    #expect(readOnlyOutcome == .rejected(.readOnly))
    #expect(newlineOutcome == .rejected(.invalidRange))
    #expect(dollarOutcome == .rejected(.invalidRange))
    #expect(displayDelimiterOutcome == .rejected(.invalidRange))
    #expect(noChangeOutcome == .rejected(.noChange))
    #expect(staleOutcome == .rejected(.staleRevision))
  }
}
