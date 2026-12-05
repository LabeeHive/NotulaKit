import CoreGraphics
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct MathLayoutIntegrationTests {
  private final class SpyMathRenderer: MathRendererProtocol {
    struct DrawCall {
      var request: MathRenderRequest
      var rect: CGRect
      var baseline: CGFloat
    }

    var measuredRequests: [MathRenderRequest] = []
    var drawCalls: [DrawCall] = []

    func measure(_ request: MathRenderRequest) -> MathMetrics? {
      measuredRequests.append(request)
      if request.isDisplay {
        return MathMetrics(width: 120, ascent: 20, descent: 10)
      }
      return MathMetrics(width: 48, ascent: 12, descent: 4)
    }

    func draw(
      _ request: MathRenderRequest, in context: CGContext, rect: CGRect,
      baseline: CGFloat, theme: NoteTheme
    ) {
      drawCalls.append(DrawCall(request: request, rect: rect, baseline: baseline))
      context.saveGState()
      defer { context.restoreGState() }
      context.setFillColor(theme.textColor)
      context.fill(rect)
    }
  }

  @Test(arguments: ["Price $15 or $20", "\\$x\\$", "`$x$`", "~~~\n$x$\n~~~", "$$   $$"])
  func containsMath_TextAndCode_StaysLiteral(source: String) {
    // Act & Assert
    #expect(!NoteLayout.containsMath(in: source))
  }

  @Test(arguments: ["$E=mc^2$", "$$\\frac{1}{2}$$", "$$\na+b\n$$", "`$x$` と $y$"])
  func containsMath_InlineAndDisplay_RecognizesFormula(source: String) {
    // Act & Assert
    #expect(NoteLayout.containsMath(in: source))
  }

  @Test func inlineMath_MixedWithPrice_OnlyMeasuresAndDrawsValidMath() throws {
    // Arrange
    let source = "価格は $5 〜 $10 で、エネルギーは $E = mc^2$ です"
    let model = EditorModel(markdown: source)
    let layout = NoteLayout(width: 480, theme: .standard(dark: false))
    let renderer = SpyMathRenderer()
    layout.mathRenderer = renderer
    layout.update(model)

    // Act
    let paragraphLayout = layout.layout(0)
    let context = try makeOffscreenContext(width: 480, height: 120)
    layout.draw(in: context, rect: CGRect(x: 0, y: 0, width: 480, height: 120))

    // Assert
    #expect(renderer.measuredRequests.count == 1)
    #expect(renderer.measuredRequests[0].latex == "E = mc^2")
    #expect(renderer.measuredRequests[0].isDisplay == false)
    #expect(renderer.drawCalls.count == 1)
    #expect(renderer.drawCalls[0].request.latex == "E = mc^2")
    #expect(renderer.drawCalls[0].request.isDisplay == false)
    #expect(renderer.drawCalls[0].rect.width == 48)
    #expect(paragraphLayout.length == source.utf16.count)
    let endCaret = layout.caretRect(TextPosition(paragraph: 0, offset: source.utf16.count))
    #expect(endCaret.minX > layout.padding)
  }

  @Test func displayMath_MultilineAndSingleLine_MeasuresAndDrawsWithDisplayStyle() throws {
    // Arrange
    let source = """
      $$
      \\frac{1}{2}
      $$
      $$x^2$$
      """
    let model = EditorModel(markdown: source)
    let layout = NoteLayout(width: 480, theme: .standard(dark: false))
    let renderer = SpyMathRenderer()
    layout.mathRenderer = renderer
    layout.update(model)

    // Act
    let totalHeight = max(60, Int(ceil(layout.totalHeight)) + 40)
    let context = try makeOffscreenContext(width: 480, height: totalHeight)
    layout.draw(in: context, rect: CGRect(x: 0, y: 0, width: 480, height: CGFloat(totalHeight)))

    // Assert
    #expect(renderer.measuredRequests.count == 2)
    #expect(renderer.measuredRequests[0].latex == "\\frac{1}{2}")
    #expect(renderer.measuredRequests[0].isDisplay == true)
    #expect(renderer.measuredRequests[1].latex == "x^2")
    #expect(renderer.measuredRequests[1].isDisplay == true)
    #expect(renderer.drawCalls.count == 2)
    #expect(renderer.drawCalls.allSatisfy { $0.request.isDisplay })
    #expect(renderer.drawCalls[0].request.latex == "\\frac{1}{2}")
    #expect(renderer.drawCalls[1].request.latex == "x^2")
    #expect(layout.layout(1).height >= 50)
    #expect(layout.layout(3).height >= 50)
  }

  @Test func displayMath_HidingDelimiters_KeepsBodyAndMarkdown() {
    // Arrange
    let source = "$$\n\\frac{1}{2}\n$$"
    let model = EditorModel(markdown: source)
    let layout = NoteLayout(width: 320, theme: .standard(dark: false))
    layout.mathRenderer = SpyMathRenderer()
    layout.update(model)

    // Act
    layout.setCollapsed(true, paragraphIDs: layout.mathDelimiterParagraphIDs, visible: .zero)
    layout.prepare(visible: CGRect(x: 0, y: 0, width: 320, height: 320))

    // Assert
    #expect(
      layout.mathDelimiterParagraphIDs == [
        model.document.paragraphs[0].id, model.document.paragraphs[2].id,
      ])
    #expect(layout.top(of: 0) == layout.top(of: 1))
    #expect(layout.layout(1).height > 0)
    #expect(model.document.exportMarkdown() == source)
  }

  @Test func displayMath_InsideQuote_MeasuresAndDrawsWithDisplayStyle() throws {
    // Arrange
    let source = """
      > $$
      > a^2 + b^2 = c^2
      > $$
      """
    let model = EditorModel(markdown: source)
    let layout = NoteLayout(width: 480, theme: .standard(dark: false))
    let renderer = SpyMathRenderer()
    layout.mathRenderer = renderer
    layout.update(model)

    // Act
    let context = try makeOffscreenContext(width: 480, height: 160)
    layout.draw(in: context, rect: CGRect(x: 0, y: 0, width: 480, height: 160))

    // Assert
    #expect(renderer.measuredRequests.count == 1)
    #expect(renderer.measuredRequests[0].latex == "a^2 + b^2 = c^2")
    #expect(renderer.measuredRequests[0].isDisplay == true)
    #expect(renderer.drawCalls.count == 1)
    #expect(renderer.drawCalls[0].rect.minX > layout.padding + 14)
  }

  @Test func mathRenderer_WhenNilThenAssigned_InvalidatesCacheAndRenders() throws {
    // Arrange
    let source = "式 $E = mc^2$ と\n$$\n\\frac{1}{2}\n$$"
    let model = EditorModel(markdown: source)
    let layout = NoteLayout(width: 480, theme: .standard(dark: false))
    layout.update(model)

    // Act
    _ = layout.layout(0)
    _ = layout.layout(2)
    let liveBefore = layout.liveLayoutCount
    let renderer = SpyMathRenderer()
    layout.mathRenderer = renderer
    let liveAfterSet = layout.liveLayoutCount
    let context = try makeOffscreenContext(width: 480, height: 200)
    layout.draw(in: context, rect: CGRect(x: 0, y: 0, width: 480, height: 200))

    // Assert
    #expect(liveBefore == 2)
    #expect(liveAfterSet == 0)
    #expect(renderer.measuredRequests.count == 2)
    #expect(renderer.measuredRequests[0].latex == "E = mc^2")
    #expect(renderer.measuredRequests[0].isDisplay == false)
    #expect(renderer.measuredRequests[1].latex == "\\frac{1}{2}")
    #expect(renderer.measuredRequests[1].isDisplay == true)
    #expect(renderer.drawCalls.count == 2)
  }

  private func makeOffscreenContext(width: Int, height: Int) throws -> CGContext {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    return try #require(
      CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8,
        bytesPerRow: width * 4, space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
  }
}
