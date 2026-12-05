import Foundation
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct EditorClipboardBoldPunctuationTests {
  @Test(arguments: [("abc!x", 0, 4), ("abc.x", 0, 4), ("abc?x", 0, 4), ("a!bcx", 1, 4)])
  func paste_BoldIncludingPunctuationWithFragment_KeepsFullBoldRange(
    source: String, from: Int, to: Int
  ) {
    // Arrange
    let model = EditorModel(markdown: source)
    model.select(
      anchor: TextPosition(paragraph: 0, offset: from),
      head: TextPosition(paragraph: 0, offset: to))
    model.toggle(.bold)
    let originalSpans = model.document.paragraphs[0].content.spans
    model.selectAll()
    let copied = model.selectedMarkdown() ?? ""
    let data = model.selectedClipboardFragment()?.data
    let withFragment = EditorModel(markdown: "")
    let markdownOnly = EditorModel(markdown: "")

    // Act
    withFragment.insertMarkdown(copied, fragment: data.flatMap { ClipboardFragment(data: $0) })
    let pastedSpans = withFragment.document.paragraphs[0].content.spans
    withFragment.undo()
    withFragment.redo()
    markdownOnly.insertMarkdown(copied)

    // Assert
    #expect(originalSpans == [InlineSpan(from..<to, .bold)])
    #expect(data != nil)
    #expect(withFragment.document.paragraphs[0].content.string == source)
    #expect(pastedSpans == originalSpans)
    #expect(withFragment.document.paragraphs[0].content.spans == originalSpans)
    #expect(markdownOnly.document.paragraphs[0].content.spans != originalSpans)
    #expect(model.document.exportMarkdown() == copied)
  }

  @Test func paste_FragmentForDifferentMarkdown_IsIgnored() {
    // Arrange
    let model = EditorModel(markdown: "abc!x")
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 0), head: TextPosition(paragraph: 0, offset: 4))
    model.toggle(.bold)
    model.selectAll()
    let fragment = model.selectedClipboardFragment()
    let destination = EditorModel(markdown: "")

    // Act
    destination.insertMarkdown("**uvw**!z", fragment: fragment)

    // Assert
    #expect(fragment != nil)
    #expect(destination.document.paragraphs[0].content.spans == [InlineSpan(0..<3, .bold)])
  }

  @Test func selectedClipboardFragment_LosslessSelection_IsNil() {
    // Arrange
    let model = EditorModel(markdown: "**abc** x")
    model.selectAll()

    // Act
    let fragment = model.selectedClipboardFragment()

    // Assert
    #expect(fragment == nil)
  }
}
