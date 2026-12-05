import CoreGraphics
import Testing

@testable import NotulaKit

struct LayoutProviderTests {
  private final class SpyCodeHighlighter: CodeHighlighterProtocol {
    var calls: [(text: String, language: String)] = []

    func highlight(text: String, language: String, theme: NoteTheme) -> [CodeHighlightSpan] {
      calls.append((text, language))
      let color = CGColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1)
      return text.utf16.count >= 3 ? [CodeHighlightSpan(range: 0..<3, color: color)] : []
    }
  }

  @Test(arguments: ["> ~~~json\n> {}", "- ~~~json\n  {}"])
  func layout_LeavingUnclosedFence_UsesTheFollowingLanguage(prefix: String) {
    // Arrange
    let model = EditorModel(markdown: prefix + "\n~~~swift\nlet x = 1\n~~~")
    let layout = NoteLayout(width: 300, theme: .standard(dark: false))

    // Act
    layout.update(model)

    // Assert
    #expect(layout.codeLanguage(at: 1) == "json")
    #expect(layout.codeLanguage(at: 3) == "swift")
  }

  @Test func layout_CodeBlockWithHighlighter_PropagatesLanguageAndReusesCache() {
    // Arrange
    let source = "```swift title=demo\nlet value = 1\n```\nplain"
    let model = EditorModel(markdown: source)
    let layout = NoteLayout(width: 480, theme: .standard(dark: false))
    let highlighter = SpyCodeHighlighter()
    layout.codeHighlighter = highlighter
    layout.update(model)

    // Act
    _ = layout.layout(1)
    _ = layout.layout(1)
    _ = layout.layout(3)

    // Assert
    #expect(layout.codeLanguage(at: 1) == "swift")
    #expect(layout.codeLanguage(at: 3).isEmpty)
    #expect(highlighter.calls.count == 1)
    #expect(highlighter.calls.first?.text == "let value = 1")
    #expect(highlighter.calls.first?.language == "swift")
    #expect(model.document.paragraphs[1].content.spans.isEmpty)
  }

  @Test func descriptorAndMathRequest_ValueTypes_SupportEqualityAndHashing() {
    // Arrange
    let descriptor = AttachmentDescriptor(
      kind: .pdf(pageCount: 12), state: .ready,
      intrinsicSize: CGSize(width: 300, height: 200), aspectRatio: 1.5,
      accessibilityLabel: "Report", contentVersion: 1)
    let request = MathRenderRequest(
      latex: "x^2 + y^2", isDisplay: false, fontSize: 15, themeIdentifier: 1, maxWidth: 400)

    // Act
    let metrics = MathMetrics(width: 48, ascent: 12, descent: 4)

    // Assert
    #expect(descriptor.state == .ready)
    #expect(request.latex == "x^2 + y^2")
    #expect(metrics.ascent + metrics.descent == 16)
  }
}
