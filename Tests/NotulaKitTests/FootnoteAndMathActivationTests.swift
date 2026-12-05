import CoreGraphics
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct FootnoteAndMathActivationTests {
  @Test func footnoteActivation_SingleReference_ReturnsExactMetadata() {
    // Arrange
    let source = """
      See note[^ref-1] here

      [^ref-1]: Reference body
      """
    let model = EditorModel(markdown: source)

    // Act
    let before = EditorFootnoteQuery.activation(
      at: TextPosition(paragraph: 0, offset: 7), in: model)
    let atStart = EditorFootnoteQuery.activation(
      at: TextPosition(paragraph: 0, offset: 8), in: model)
    let atEndInside = EditorFootnoteQuery.activation(
      at: TextPosition(paragraph: 0, offset: 15), in: model)
    let after = EditorFootnoteQuery.activation(
      at: TextPosition(paragraph: 0, offset: 16), in: model)
    let negativeParagraph = EditorFootnoteQuery.activation(
      at: TextPosition(paragraph: -1, offset: 0), in: model)
    let outOfBoundsParagraph = EditorFootnoteQuery.activation(
      at: TextPosition(paragraph: 99, offset: 0), in: model)

    // Assert
    let expected = FootnoteActivation(identifier: "ref-1", paragraphIndex: 0, range: 8..<16)
    #expect(before == nil)
    #expect(atStart == expected)
    #expect(atEndInside == expected)
    #expect(after == nil)
    #expect(negativeParagraph == nil)
    #expect(outOfBoundsParagraph == nil)
  }

  @Test func footnoteActivation_JapaneseAndEmojiPrefix_ComputesUTF16Range() {
    // Arrange
    let model = EditorModel(markdown: "😀前文[^注釈1]後文")

    // Act
    let before = EditorFootnoteQuery.activation(
      at: TextPosition(paragraph: 0, offset: 3), in: model)
    let atStart = EditorFootnoteQuery.activation(
      at: TextPosition(paragraph: 0, offset: 4), in: model)
    let atInside = EditorFootnoteQuery.activation(
      at: TextPosition(paragraph: 0, offset: 9), in: model)
    let after = EditorFootnoteQuery.activation(
      at: TextPosition(paragraph: 0, offset: 10), in: model)

    // Assert
    let expected = FootnoteActivation(identifier: "注釈1", paragraphIndex: 0, range: 4..<10)
    #expect(before == nil)
    #expect(atStart == expected)
    #expect(atInside == expected)
    #expect(after == nil)
  }

  @Test func footnoteActivation_MultipleReferencesOnOneLine_ResolvesEachIndependently() {
    // Arrange
    let model = EditorModel(markdown: "First[^a] and second[^b] done")

    // Act
    let first = EditorFootnoteQuery.activation(at: TextPosition(paragraph: 0, offset: 6), in: model)
    let between = EditorFootnoteQuery.activation(
      at: TextPosition(paragraph: 0, offset: 12), in: model)
    let second = EditorFootnoteQuery.activation(
      at: TextPosition(paragraph: 0, offset: 22), in: model)

    // Assert
    #expect(first == FootnoteActivation(identifier: "a", paragraphIndex: 0, range: 5..<9))
    #expect(between == nil)
    #expect(second == FootnoteActivation(identifier: "b", paragraphIndex: 0, range: 20..<24))
  }

  @Test func footnoteActivation_DefinitionCodeAndEscapedContexts_ReturnsNil() {
    // Arrange
    let source = #"""
      \[^escaped] and `[^inline]`

      ```
      [^fenced]
      ```

          [^indented]

      [^def]: Definition body
      """#
    let model = EditorModel(markdown: source)

    // Act
    let escaped = EditorFootnoteQuery.activation(
      at: TextPosition(paragraph: 0, offset: 2), in: model)
    let inlineCode = EditorFootnoteQuery.activation(
      at: TextPosition(paragraph: 0, offset: 18), in: model)
    let fencedCode = EditorFootnoteQuery.activation(
      at: TextPosition(paragraph: 3, offset: 2), in: model)
    let indentedCode = EditorFootnoteQuery.activation(
      at: TextPosition(paragraph: 6, offset: 2), in: model)
    let definitionHeader = EditorFootnoteQuery.activation(
      at: TextPosition(paragraph: 8, offset: 2), in: model)

    // Assert
    #expect(escaped == nil)
    #expect(inlineCode == nil)
    #expect(fencedCode == nil)
    #expect(indentedCode == nil)
    #expect(definitionHeader == nil)
  }

  @Test func footnoteActivation_DuringIMEComposition_ReturnsNil() {
    // Arrange
    let model = EditorModel(markdown: "See[^1] here")
    model.setCaret(TextPosition(paragraph: 0, offset: 4))
    model.setMarked("へんかん", selected: 0..<4)

    // Act
    let activation = EditorFootnoteQuery.activation(
      at: TextPosition(paragraph: 0, offset: 4), in: model)

    // Assert
    #expect(activation == nil)
  }

  @Test func mathTarget_InlineSingleAndDoubleDollar_ResolvesAtPositionAndPoint() throws {
    // Arrange
    let model = EditorModel(markdown: "Prefix $x^2$ and $$a+b$$ suffix")
    let layout = NoteLayout(width: 480, theme: .standard(dark: false))
    layout.update(model)
    let targets = EditorMathEditor.targets(in: model, layout: layout)
    #expect(targets.count == 2)
    let singleTarget = try #require(targets.first)
    let doubleTarget = try #require(targets.last)
    let singleMidpoint = CGPoint(x: singleTarget.rect.midX, y: singleTarget.rect.midY)
    let doubleMidpoint = CGPoint(x: doubleTarget.rect.midX, y: doubleTarget.rect.midY)
    let plainPoint = CGPoint(x: layout.padding + 2, y: singleTarget.rect.midY)

    // Act
    let singleByPosition = EditorMathEditor.target(
      at: TextPosition(paragraph: 0, offset: 9), in: model, layout: layout)
    let doubleByPosition = EditorMathEditor.target(
      at: TextPosition(paragraph: 0, offset: 20), in: model, layout: layout)
    let plainByPosition = EditorMathEditor.target(
      at: TextPosition(paragraph: 0, offset: 2), in: model, layout: layout)
    let singleByPoint = EditorMathEditor.target(at: singleMidpoint, in: model, layout: layout)
    let doubleByPoint = EditorMathEditor.target(at: doubleMidpoint, in: model, layout: layout)
    let plainByPoint = EditorMathEditor.target(at: plainPoint, in: model, layout: layout)

    // Assert
    #expect(!singleTarget.rect.isEmpty)
    #expect(!doubleTarget.rect.isEmpty)
    #expect(singleByPosition == singleTarget)
    #expect(singleByPosition?.latex == "x^2")
    #expect(singleByPosition?.isDisplay == false)
    #expect(singleByPosition?.isMultiline == false)
    #expect(singleByPosition?.inlineRange == 7..<12)
    #expect(doubleByPosition == doubleTarget)
    #expect(doubleByPosition?.latex == "a+b")
    #expect(doubleByPosition?.isDisplay == false)
    #expect(doubleByPosition?.isMultiline == false)
    #expect(doubleByPosition?.inlineRange == 17..<24)
    #expect(plainByPosition == nil)
    #expect(singleByPoint == singleTarget)
    #expect(doubleByPoint == doubleTarget)
    #expect(plainByPoint == nil)
  }

  @Test func mathTarget_SingleLineAndMultilineDisplayMath_ResolvesAtPositionAndPoint() throws {
    // Arrange
    let source = """
      $$a+b$$
      $$
      \\alpha + \\beta
      $$
      """
    let model = EditorModel(markdown: source)
    let layout = NoteLayout(width: 480, theme: .standard(dark: false))
    layout.update(model)
    let targets = EditorMathEditor.targets(in: model, layout: layout)
    #expect(targets.count == 2)
    let singleDisplay = try #require(targets.first)
    let multilineDisplay = try #require(targets.last)
    let singlePoint = CGPoint(x: singleDisplay.rect.midX, y: singleDisplay.rect.midY)
    let multilinePoint = CGPoint(x: multilineDisplay.rect.midX, y: multilineDisplay.rect.midY)

    // Act
    let singleByPosition = EditorMathEditor.target(
      at: TextPosition(paragraph: 0, offset: 3), in: model, layout: layout)
    let multilineByBodyPosition = EditorMathEditor.target(
      at: TextPosition(paragraph: 2, offset: 4), in: model, layout: layout)
    let multilineByFencePosition = EditorMathEditor.target(
      at: TextPosition(paragraph: 1, offset: 0), in: model, layout: layout)
    let singleByPoint = EditorMathEditor.target(at: singlePoint, in: model, layout: layout)
    let multilineByPoint = EditorMathEditor.target(at: multilinePoint, in: model, layout: layout)

    // Assert
    #expect(!singleDisplay.rect.isEmpty)
    #expect(!multilineDisplay.rect.isEmpty)
    #expect(singleByPosition == singleDisplay)
    #expect(singleByPosition?.latex == "a+b")
    #expect(singleByPosition?.isDisplay == true)
    #expect(singleByPosition?.isMultiline == false)
    #expect(multilineByBodyPosition == multilineDisplay)
    #expect(multilineByFencePosition == multilineDisplay)
    #expect(multilineByBodyPosition?.latex == "\\alpha + \\beta")
    #expect(multilineByBodyPosition?.isDisplay == true)
    #expect(multilineByBodyPosition?.isMultiline == true)
    #expect(multilineByBodyPosition?.paragraphRange == 1...3)
    #expect(singleByPoint == singleDisplay)
    #expect(multilineByPoint == multilineDisplay)
  }

  @Test func mathTarget_EscapedDollarInlineCodeAndCodeBlock_ReturnsNil() {
    // Arrange
    let source = #"""
      Escaped \$x^2\$ and inline `$x$`
      `$$a+b$$`
      ```
      $y^2$
      $$
      z
      $$
      ```
      """#
    let model = EditorModel(markdown: source)
    let layout = NoteLayout(width: 480, theme: .standard(dark: false))
    layout.update(model)

    // Act
    let allTargets = EditorMathEditor.targets(in: model, layout: layout)
    let escapedPos = EditorMathEditor.target(
      at: TextPosition(paragraph: 0, offset: 10), in: model, layout: layout)
    let inlineCodePos = EditorMathEditor.target(
      at: TextPosition(paragraph: 0, offset: 25), in: model, layout: layout)
    let displayCodePos = EditorMathEditor.target(
      at: TextPosition(paragraph: 1, offset: 3), in: model, layout: layout)
    let fencedCodePos = EditorMathEditor.target(
      at: TextPosition(paragraph: 3, offset: 2), in: model, layout: layout)
    let lineZeroPoint = EditorMathEditor.target(
      at: CGPoint(x: layout.padding + 40, y: layout.top(of: 0) + 8), in: model, layout: layout)

    // Assert
    #expect(allTargets.isEmpty)
    #expect(escapedPos == nil)
    #expect(inlineCodePos == nil)
    #expect(displayCodePos == nil)
    #expect(fencedCodePos == nil)
    #expect(lineZeroPoint == nil)
  }

  @Test func mathTarget_DuringIMEComposition_ReturnsNilForPositionAndPoint() throws {
    // Arrange
    let source = """
      Inline $x^2$
      $$
      a + b
      $$
      """
    let model = EditorModel(markdown: source)
    let layout = NoteLayout(width: 480, theme: .standard(dark: false))
    layout.update(model)
    let targets = EditorMathEditor.targets(in: model, layout: layout)
    #expect(targets.count == 2)
    let inlineTarget = try #require(targets.first)
    let displayTarget = try #require(targets.last)
    let inlinePoint = CGPoint(x: inlineTarget.rect.midX, y: inlineTarget.rect.midY)
    let displayPoint = CGPoint(x: displayTarget.rect.midX, y: displayTarget.rect.midY)

    model.setCaret(TextPosition(paragraph: 0, offset: 9))
    model.setMarked("へんかん", selected: 0..<4)

    // Act
    let inlineByPositionWithLayout = EditorMathEditor.target(
      at: TextPosition(paragraph: 0, offset: 9), in: model, layout: layout)
    let inlineByPosition = EditorMathEditor.target(
      at: TextPosition(paragraph: 0, offset: 9), in: model)
    let inlineByPoint = EditorMathEditor.target(at: inlinePoint, in: model, layout: layout)
    let displayByPositionWithLayout = EditorMathEditor.target(
      at: TextPosition(paragraph: 2, offset: 2), in: model, layout: layout)
    let displayByPoint = EditorMathEditor.target(at: displayPoint, in: model, layout: layout)

    // Assert
    #expect(inlineByPositionWithLayout == nil)
    #expect(inlineByPosition == nil)
    #expect(inlineByPoint == nil)
    #expect(displayByPositionWithLayout == nil)
    #expect(displayByPoint == nil)
  }
}
