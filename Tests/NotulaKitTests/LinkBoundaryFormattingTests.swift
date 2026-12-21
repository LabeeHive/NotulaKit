import Foundation
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct LinkBoundaryFormattingTests {
  private static let nonContainerStyles: [InlineStyle] = [.bold, .italic, .strike, .highlight]

  @Test(arguments: nonContainerStyles, [true, false])
  func toggleStyle_TrailingLinkBoundary_AppliesAndTogglesOffAllSelectedCharacters(
    style: InlineStyle, isForward: Bool
  ) {
    // Arrange
    let source = "前[資料](/a '題')後"
    let link = InlineStyle.link("/a", title: "題")
    let start = TextPosition(paragraph: 0, offset: 2)
    let end = TextPosition(paragraph: 0, offset: 4)
    let model = EditorModel(markdown: source)

    // Act
    model.select(anchor: isForward ? start : end, head: isForward ? end : start)
    model.toggle(style)

    let styledLine = model.document.paragraphs[0].content
    let forwardStyles: Set<InlineStyle>
    let backwardStyles: Set<InlineStyle>
    if isForward {
      forwardStyles = model.activeStyles
      model.select(anchor: end, head: start)
      backwardStyles = model.activeStyles
      model.select(anchor: start, head: end)
    } else {
      backwardStyles = model.activeStyles
      model.select(anchor: start, head: end)
      forwardStyles = model.activeStyles
      model.select(anchor: end, head: start)
    }

    let exported = model.document.exportMarkdown()
    let reloaded = EditorModel(markdown: exported)
    reloaded.select(anchor: start, head: end)

    model.toggle(style)
    let afterOff = model.document.paragraphs[0].content
    let activeAfterOff = model.activeStyles
    let markdownAfterOff = model.document.exportMarkdown()

    model.undo()
    model.select(anchor: isForward ? start : end, head: isForward ? end : start)
    let lineAfterUndo = model.document.paragraphs[0].content
    let activeAfterUndo = model.activeStyles

    model.redo()
    model.select(anchor: isForward ? start : end, head: isForward ? end : start)
    let lineAfterRedo = model.document.paragraphs[0].content
    let activeAfterRedo = model.activeStyles

    // Assert
    #expect(!styledLine.styles(at: 0).contains(style))
    #expect(!styledLine.styles(at: 1).contains(style))
    #expect(styledLine.styles(at: 1).contains(link))
    #expect(styledLine.styles(at: 2).contains(link))
    #expect(styledLine.styles(at: 2).contains(style))
    #expect(styledLine.styles(at: 3).contains(style))
    #expect(!styledLine.styles(at: 3).contains(link))
    #expect(
      styledLine.inlineLinkFormats == [InlineLinkFormatAnnotation(1..<3, rawSuffix: "(/a '題')")])
    #expect(forwardStyles == [style])
    #expect(backwardStyles == [style])
    #expect(reloaded.document.paragraphs[0].content == styledLine)
    #expect(reloaded.activeStyles == [style])
    #expect(activeAfterOff.isEmpty)
    #expect(!afterOff.styles(at: 2).contains(style))
    #expect(!afterOff.styles(at: 3).contains(style))
    #expect(afterOff.styles(at: 1) == [link])
    #expect(afterOff.styles(at: 2) == [link])
    #expect(markdownAfterOff == source)
    #expect(lineAfterUndo == styledLine)
    #expect(activeAfterUndo == [style])
    #expect(lineAfterRedo == afterOff)
    #expect(activeAfterRedo.isEmpty)
  }

  @Test(arguments: nonContainerStyles, [true, false])
  func toggleStyle_LeadingLinkBoundary_AppliesAndTogglesOffAllSelectedCharacters(
    style: InlineStyle, isForward: Bool
  ) {
    // Arrange
    let source = "前[資料](/a '題')後"
    let link = InlineStyle.link("/a", title: "題")
    let start = TextPosition(paragraph: 0, offset: 0)
    let end = TextPosition(paragraph: 0, offset: 2)
    let model = EditorModel(markdown: source)

    // Act
    model.select(anchor: isForward ? start : end, head: isForward ? end : start)
    model.toggle(style)

    let styledLine = model.document.paragraphs[0].content
    let activeAfterApply = model.activeStyles
    let exported = model.document.exportMarkdown()
    let reloaded = EditorModel(markdown: exported)
    reloaded.select(anchor: start, head: end)

    model.toggle(style)
    let activeAfterOff = model.activeStyles
    let markdownAfterOff = model.document.exportMarkdown()

    model.undo()
    model.select(anchor: isForward ? start : end, head: isForward ? end : start)
    let activeAfterUndo = model.activeStyles

    model.redo()
    model.select(anchor: isForward ? start : end, head: isForward ? end : start)
    let activeAfterRedo = model.activeStyles

    // Assert
    #expect(styledLine.styles(at: 0).contains(style))
    #expect(!styledLine.styles(at: 0).contains(link))
    #expect(styledLine.styles(at: 1).contains(style))
    #expect(styledLine.styles(at: 1).contains(link))
    #expect(styledLine.styles(at: 2) == [link])
    #expect(styledLine.styles(at: 3).isEmpty)
    #expect(
      styledLine.inlineLinkFormats == [InlineLinkFormatAnnotation(1..<3, rawSuffix: "(/a '題')")])
    #expect(activeAfterApply == [style])
    #expect(reloaded.document.paragraphs[0].content == styledLine)
    #expect(reloaded.activeStyles == [style])
    #expect(activeAfterOff.isEmpty)
    #expect(markdownAfterOff == source)
    #expect(activeAfterUndo == [style])
    #expect(activeAfterRedo.isEmpty)
  }

  @Test(arguments: nonContainerStyles)
  func toggleStyle_ReferenceLinkBoundary_PreservesReferenceAssociation(style: InlineStyle) {
    // Arrange
    let source = "前[資料][ref]後\n\n[ref]: /a '題'"
    let model = EditorModel(markdown: source)
    let start = TextPosition(paragraph: 0, offset: 2)
    let end = TextPosition(paragraph: 0, offset: 4)

    // Act
    model.select(anchor: start, head: end)
    model.toggle(style)
    let styledLine = model.document.paragraphs[0].content
    let exported = model.document.exportMarkdown()
    let reloaded = EditorModel(markdown: exported)
    reloaded.select(anchor: start, head: end)

    // Assert
    #expect(styledLine.linkReferences == [LinkReferenceAnnotation(1..<3, .full(rawLabel: "ref"))])
    #expect(exported.contains("[ref]"))
    #expect(reloaded.document.paragraphs[0].content == styledLine)
    #expect(reloaded.document.paragraphs[0].content.linkReferences == styledLine.linkReferences)
    #expect(reloaded.activeStyles == [style])
  }

  @Test func toggleStyle_PartAlreadyDecorated_PreservesExistingDecoration() {
    // Arrange
    let source = "前[資*料*](/a '題')後"
    let link = InlineStyle.link("/a", title: "題")
    let model = EditorModel(markdown: source)
    let start = TextPosition(paragraph: 0, offset: 2)
    let end = TextPosition(paragraph: 0, offset: 4)

    // Act
    model.select(anchor: start, head: end)
    model.toggle(.bold)
    let styledLine = model.document.paragraphs[0].content
    let activeAfterBold = model.activeStyles
    let reloaded = EditorModel(markdown: model.document.exportMarkdown())
    model.toggle(.bold)
    let afterOffLine = model.document.paragraphs[0].content

    // Assert
    #expect(styledLine.styles(at: 1) == [link])
    #expect(styledLine.styles(at: 2) == [link, .italic, .bold])
    #expect(styledLine.styles(at: 3) == [.bold])
    #expect(activeAfterBold == [.bold])
    #expect(reloaded.document.paragraphs[0].content == styledLine)
    #expect(afterOffLine.styles(at: 2) == [link, .italic])
    #expect(afterOffLine.styles(at: 3).isEmpty)
  }

  @Test func toggleStyle_PartAlreadySameStyle_ExtendsToFullSelectionThenTogglesOff() {
    // Arrange
    let source = "前[資**料**](/a '題')後"
    let model = EditorModel(markdown: source)
    let start = TextPosition(paragraph: 0, offset: 2)
    let end = TextPosition(paragraph: 0, offset: 4)

    // Act
    model.select(anchor: start, head: end)
    model.toggle(.bold)
    let activeAfterApply = model.activeStyles
    let lineAfterApply = model.document.paragraphs[0].content
    model.toggle(.bold)
    let activeAfterOff = model.activeStyles
    let lineAfterOff = model.document.paragraphs[0].content

    // Assert
    #expect(activeAfterApply == [.bold])
    #expect(lineAfterApply.styles(at: 2).contains(.bold))
    #expect(lineAfterApply.styles(at: 3).contains(.bold))
    #expect(activeAfterOff.isEmpty)
    #expect(!lineAfterOff.styles(at: 2).contains(.bold))
    #expect(!lineAfterOff.styles(at: 3).contains(.bold))
  }

  @Test func toggleStyle_SpanningAcrossTwoLinks_AppliesToAllSelectedCharacters() {
    // Arrange
    let model = EditorModel(markdown: "[AB](/1)[CD](/2)")
    let start = TextPosition(paragraph: 0, offset: 1)
    let end = TextPosition(paragraph: 0, offset: 3)

    // Act
    model.select(anchor: start, head: end)
    model.toggle(.bold)
    let styledLine = model.document.paragraphs[0].content
    let active = model.activeStyles
    let reloaded = EditorModel(markdown: model.document.exportMarkdown())

    // Assert
    #expect(!styledLine.styles(at: 0).contains(.bold))
    #expect(styledLine.styles(at: 1) == [.link("/1", title: nil), .bold])
    #expect(styledLine.styles(at: 2) == [.link("/2", title: nil), .bold])
    #expect(!styledLine.styles(at: 3).contains(.bold))
    #expect(active == [.bold])
    #expect(reloaded.document.paragraphs[0].content == styledLine)
  }

  @Test(arguments: [true, false])
  func toggleCode_TrailingLinkBoundary_PreservesUnselectedDirectLink(isForward: Bool) {
    // Arrange
    let source = "前[資料](/a)後"
    let link = InlineStyle.link("/a", title: nil)
    let model = EditorModel(markdown: source)
    let start = TextPosition(paragraph: 0, offset: 2)
    let end = TextPosition(paragraph: 0, offset: 4)

    // Act
    model.select(anchor: isForward ? start : end, head: isForward ? end : start)
    model.toggle(.code)
    let codedLine = model.document.paragraphs[0].content
    let activeAfterCode = model.activeStyles
    let exported = model.document.exportMarkdown()
    let reloaded = EditorModel(markdown: exported)

    model.toggle(.code)
    let afterRemoveCode = model.document.paragraphs[0].content

    model.undo()
    let afterFirstUndo = model.document.paragraphs[0].content

    model.undo()
    let afterSecondUndo = model.document.paragraphs[0].content

    model.redo()
    let afterRedo = model.document.paragraphs[0].content

    // Assert
    #expect(codedLine.styles(at: 0).isEmpty)
    #expect(codedLine.styles(at: 1) == [link])
    #expect(codedLine.styles(at: 2) == [.code])
    #expect(codedLine.styles(at: 3) == [.code])
    #expect(activeAfterCode == [.code])
    #expect(exported == "前[資](/a)`料後`")
    #expect(reloaded.document.paragraphs[0].content == codedLine)
    #expect(afterRemoveCode.styles(at: 1) == [link])
    #expect(afterRemoveCode.styles(at: 2).isEmpty)
    #expect(afterRemoveCode.styles(at: 3).isEmpty)
    #expect(afterFirstUndo == codedLine)
    #expect(afterSecondUndo.styles(at: 1) == [link])
    #expect(afterSecondUndo.styles(at: 2) == [link])
    #expect(afterRedo == codedLine)
  }

  @Test(arguments: [true, false])
  func toggleCode_LeadingLinkBoundary_PreservesUnselectedTitledLink(isForward: Bool) {
    // Arrange
    let source = "前[資料](/a '題')後"
    let link = InlineStyle.link("/a", title: "題")
    let model = EditorModel(markdown: source)
    let start = TextPosition(paragraph: 0, offset: 0)
    let end = TextPosition(paragraph: 0, offset: 2)

    // Act
    model.select(anchor: isForward ? start : end, head: isForward ? end : start)
    model.toggle(.code)
    let codedLine = model.document.paragraphs[0].content
    let exported = model.document.exportMarkdown()
    let reloaded = EditorModel(markdown: exported)

    model.undo()
    let afterUndo = model.document.paragraphs[0].content
    model.redo()
    let afterRedo = model.document.paragraphs[0].content

    // Assert
    #expect(codedLine.styles(at: 0) == [.code])
    #expect(codedLine.styles(at: 1) == [.code])
    #expect(codedLine.styles(at: 2) == [link])
    #expect(codedLine.styles(at: 3).isEmpty)
    #expect(
      codedLine.inlineLinkFormats == [InlineLinkFormatAnnotation(2..<3, rawSuffix: "(/a '題')")])
    #expect(exported == "`前資`[料](/a '題')後")
    #expect(reloaded.document.paragraphs[0].content == codedLine)
    #expect(
      reloaded.document.paragraphs[0].content.inlineLinkFormats == codedLine.inlineLinkFormats)
    #expect(afterUndo.styles(at: 1) == [link])
    #expect(afterUndo.styles(at: 2) == [link])
    #expect(afterRedo == codedLine)
  }

  @Test func toggleCode_ReferenceLinkBoundary_PreservesReferenceLinkTracking() {
    // Arrange
    let cases: [(markdown: String, expectedKind: LinkReferenceKind, expectedOutputPrefix: String)] =
      [
        ("前[資料][ref]後\n\n[ref]: /a '題'", .full(rawLabel: "ref"), "前[資][ref]`料後`"),
        ("前[資料][]後\n\n[資料]: /a '題'", .collapsed(rawLabel: "資料"), "前[資][資料]`料後`"),
        ("前[資料]後\n\n[資料]: /a '題'", .shortcut(rawLabel: "資料"), "前[資][資料]`料後`"),
      ]
    let link = InlineStyle.link("/a", title: "題")
    let start = TextPosition(paragraph: 0, offset: 2)
    let end = TextPosition(paragraph: 0, offset: 4)

    // Act & Assert
    for testCase in cases {
      let model = EditorModel(markdown: testCase.markdown)
      model.select(anchor: start, head: end)
      model.toggle(.code)

      let codedLine = model.document.paragraphs[0].content
      let exported = model.document.exportMarkdown()
      let reloaded = EditorModel(markdown: exported)

      #expect(codedLine.styles(at: 1) == [link])
      #expect(codedLine.styles(at: 2) == [.code])
      #expect(codedLine.styles(at: 3) == [.code])
      #expect(codedLine.linkReferences == [LinkReferenceAnnotation(1..<2, testCase.expectedKind)])
      #expect(exported.hasPrefix(testCase.expectedOutputPrefix))
      #expect(reloaded.document.paragraphs[0].content == codedLine)
      #expect(reloaded.document.paragraphs[0].content.linkReferences.count == 1)
      #expect(reloaded.document.paragraphs[0].content.linkReferences[0].range == 1..<2)

      model.undo()
      #expect(
        model.document.paragraphs[0].content.linkReferences == [
          LinkReferenceAnnotation(1..<3, testCase.expectedKind)
        ])
    }
  }

  @Test func toggleCode_EmojiAndCombiningCharacters_PreservesUTF16LinkRange() {
    // Arrange
    let source = "前[😀e\u{0301}](/a '題')後"
    let link = InlineStyle.link("/a", title: "題")

    // Act
    let trailingModel = EditorModel(markdown: source)
    trailingModel.select(
      anchor: TextPosition(paragraph: 0, offset: 3), head: TextPosition(paragraph: 0, offset: 6))
    trailingModel.toggle(.code)
    let trailingLine = trailingModel.document.paragraphs[0].content
    let trailingReloaded = EditorModel(markdown: trailingModel.document.exportMarkdown())

    let leadingModel = EditorModel(markdown: source)
    leadingModel.select(
      anchor: TextPosition(paragraph: 0, offset: 0), head: TextPosition(paragraph: 0, offset: 3))
    leadingModel.toggle(.code)
    let leadingLine = leadingModel.document.paragraphs[0].content
    let leadingReloaded = EditorModel(markdown: leadingModel.document.exportMarkdown())

    // Assert
    #expect(trailingLine.spans == [InlineSpan(1..<3, link), InlineSpan(3..<6, .code)])
    #expect(
      trailingLine.inlineLinkFormats == [InlineLinkFormatAnnotation(1..<3, rawSuffix: "(/a '題')")])
    #expect(trailingReloaded.document.paragraphs[0].content == trailingLine)

    #expect(leadingLine.spans == [InlineSpan(0..<3, .code), InlineSpan(3..<5, link)])
    #expect(
      leadingLine.inlineLinkFormats == [InlineLinkFormatAnnotation(3..<5, rawSuffix: "(/a '題')")])
    #expect(leadingReloaded.document.paragraphs[0].content == leadingLine)
  }

  @Test func toggleCode_CopyPasteUnselectedLinkText_PreservesLinkTarget() throws {
    // Arrange
    let model = EditorModel(markdown: "前[資料](/a '題')後")
    let link = InlineStyle.link("/a", title: "題")

    // Act
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 2), head: TextPosition(paragraph: 0, offset: 4))
    model.toggle(.code)
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 1), head: TextPosition(paragraph: 0, offset: 2))
    let copied = try #require(model.selectedMarkdown())
    let target = EditorModel(markdown: "")
    target.insertMarkdown(copied)

    // Assert
    #expect(copied == "[資](/a '題')")
    #expect(target.document.paragraphs[0].content.string == "資")
    #expect(target.document.paragraphs[0].content.styles(at: 0) == [link])
  }

  @Test func toggleCode_CoveringEntireLinkAndOutside_RemovesLink() {
    // Arrange
    let model = EditorModel(markdown: "前[資料](/a '題')後")

    // Act
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 0), head: TextPosition(paragraph: 0, offset: 3))
    model.toggle(.code)
    let line = model.document.paragraphs[0].content

    // Assert
    #expect(line.spans == [InlineSpan(0..<3, .code)])
    #expect(line.inlineLinkFormats.isEmpty)
    #expect(line.linkReferences.isEmpty)
  }

  @Test func toggleCode_StrictlyInsideLink_KeepsLinkWrappingCode() {
    // Arrange
    let model = EditorModel(markdown: "前[資料](/a '題')後")
    let link = InlineStyle.link("/a", title: "題")

    // Act
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 2), head: TextPosition(paragraph: 0, offset: 3))
    model.toggle(.code)
    let line = model.document.paragraphs[0].content
    let exported = model.document.exportMarkdown()
    let reloaded = EditorModel(markdown: exported)

    // Assert
    #expect(line.spans == [InlineSpan(1..<3, link), InlineSpan(2..<3, .code)])
    #expect(line.inlineLinkFormats == [InlineLinkFormatAnnotation(1..<3, rawSuffix: "(/a '題')")])
    #expect(exported == "前[資`料`](/a '題')後")
    #expect(reloaded.document.paragraphs[0].content == line)
  }
}
