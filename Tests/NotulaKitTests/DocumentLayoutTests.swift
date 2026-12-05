import CoreGraphics
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct DocumentLayoutTests {
  private final class StubMathRenderer: MathRendererProtocol {
    private let displayAscent: CGFloat
    private let displayDescent: CGFloat

    init(displayAscent: CGFloat, displayDescent: CGFloat) {
      self.displayAscent = displayAscent
      self.displayDescent = displayDescent
    }

    func measure(_ request: MathRenderRequest) -> MathMetrics? {
      if request.isDisplay {
        return MathMetrics(width: 120, ascent: displayAscent, descent: displayDescent)
      }
      return MathMetrics(width: 48, ascent: 12, descent: 4)
    }

    func draw(
      _ request: MathRenderRequest, in context: CGContext, rect: CGRect,
      baseline: CGFloat, theme: NoteTheme
    ) {}
  }

  private final class StubAttachmentProvider: AttachmentProviderProtocol {
    private let size: CGSize

    init(size: CGSize) {
      self.size = size
    }

    func cachedDescriptor(
      for reference: AttachmentReference, maxWidth: CGFloat
    ) -> AttachmentDescriptor {
      AttachmentDescriptor(kind: .image, state: .ready, intrinsicSize: size)
    }

    func updateVisibleAttachments(
      visible: [AttachmentRequest], prefetch: [AttachmentRequest]
    ) {}

    func drawAttachment(
      _ reference: AttachmentReference, descriptor: AttachmentDescriptor,
      in context: CGContext, rect: CGRect, theme: NoteTheme
    ) -> Bool {
      true
    }
  }

  private var theme: NoteTheme {
    .standard(dark: false, bodySize: 15)
      .with(horizontalPadding: 24, verticalPadding: 16, maximumTextWidth: 720)
  }

  @Test(arguments: [320, 660, 768, 1121])
  func layout_ChangingColumnWidth_CentersContentAndPreservesHitTesting(width: Int) {
    // Arrange
    let model = EditorModel(markdown: "先頭\n本文\n末尾")
    let layout = NoteLayout(width: 440, theme: theme)
    layout.update(model)
    _ = layout.layout(1)

    // Act
    layout.setWidth(CGFloat(width))
    layout.update(model)
    let paragraphHeight = (0..<3).map { layout.layout($0).height }.reduce(0, +)
    let start = TextPosition(paragraph: 1, offset: 0)
    let caret = layout.caretRect(start)

    // Assert
    #expect(layout.width - 2 * layout.padding == min(720, CGFloat(width - 48)))
    #expect(layout.top(of: 0) == 16)
    #expect(layout.totalHeight == 32 + paragraphHeight)
    #expect(caret.minX == layout.padding)
    #expect(layout.position(at: CGPoint(x: caret.minX, y: caret.midY)) == start)
    #expect(layout.position(at: CGPoint(x: 0, y: caret.midY)) == start)
  }

  @Test func setTheme_ChangingOnlyMargins_ReflowsAndRestoresTheOriginalWidth() {
    // Arrange
    let model = EditorModel(markdown: String(repeating: "文章", count: 34))
    let layout = NoteLayout(width: 1200, theme: theme)
    layout.update(model)
    let initial = layout.layout(0)

    // Act
    let expanded = theme.with(
      horizontalPadding: 8, verticalPadding: 0, maximumTextWidth: .some(nil))
    layout.setTheme(expanded)
    layout.update(model)
    let wide = layout.layout(0)

    // Assert
    #expect(expanded.identifier != theme.identifier)
    #expect(layout.padding == 8)
    #expect(layout.top(of: 0) == 0)
    #expect(wide.lineCount < initial.lineCount)
    #expect(layout.totalHeight == wide.height)
  }

  @Test func displayNumbers_ChangingDelimiter_StartsSeparateGroupsWithoutRewritingSource() {
    // Arrange
    let source = "9. a\n1. b\n   continued\n1. c\n\n98) d\n1) e\n1) f\n\n- end\n\n0. start"
    let model = EditorModel(markdown: source)
    let layout = NoteLayout(width: 440, theme: theme)
    layout.update(model)

    // Act
    let numbers = model.displayNumbers()
    let insets = (0..<model.document.count).map { layout.layout($0).inset }

    // Assert
    #expect(numbers == [0: 9, 1: 10, 3: 11, 5: 98, 6: 99, 7: 100, 11: 0])
    #expect(Set(insets[0...3]).count == 1)
    #expect(Set(insets[5...7]).count == 1)
    #expect(insets[5] > insets[0])
    #expect(model.document.exportMarkdown() == source)
  }

  @Test func layout_OrderedChecklist_AlignsTasksAndContinuationsWithTheirSiblings() throws {
    // Arrange
    let model = EditorModel(markdown: "99. start\n100. [ ] check\n     continue\n101. end")
    let layout = NoteLayout(width: 360, theme: theme)
    layout.update(model)

    // Act
    let rows = (0..<4).map { layout.layout($0) }
    let checkbox = try #require(rows[1].checkboxRect())

    // Assert
    #expect(Set(rows.map(\.inset)).count == 1)
    #expect(rows[1].inset > 22)
    #expect(checkbox.maxX < rows[1].inset)
  }

  @Test func update_ListGrowingPastNine_RealignsPreviousItemsAfterUndo() {
    // Arrange
    let model = EditorModel(markdown: "9. a\n- b")
    let layout = NoteLayout(width: 360, theme: theme)
    layout.update(model)
    let initial = layout.layout(0).inset
    model.setCaret(TextPosition(paragraph: 1, offset: 0))

    // Act
    model.setBlock { _ in BlockStyle(kind: .ordered(number: 1, delimiter: 0x2E, task: nil)) }
    layout.update(model)
    let beforeUndo = layout.layout(0).inset
    let second = layout.layout(1).inset
    model.undo()
    layout.update(model)

    // Assert
    #expect(beforeUndo > initial)
    #expect(beforeUndo == second)
    #expect(layout.layout(0).inset == initial)
  }

  @Test(arguments: [13, 15, 24])
  func checkboxHit_WrappedQuotedTask_CentersOnFirstLineAndAlignsBody(size: Int) throws {
    // Arrange
    let model = EditorModel(markdown: "> - 一覧\n> - [ ] " + String(repeating: "折り返し", count: 10))
    let layout = NoteLayout(width: 230, theme: theme.with(bodySize: CGFloat(size)))
    layout.update(model)
    let bullet = layout.layout(0)
    let task = layout.layout(1)

    // Act
    let box = try #require(
      layout.checkboxRects(in: CGRect(x: 0, y: 0, width: 230, height: 500)).first)
    let caret = layout.caretRect(TextPosition(paragraph: 1, offset: 0))

    // Assert
    #expect(task.lineCount > 1)
    #expect(task.inset == bullet.inset)
    #expect(abs(box.midY - caret.midY) <= 0.5)
    #expect(layout.checkboxHit(at: CGPoint(x: box.midX, y: box.midY)) == 1)
    #expect(layout.checkboxHit(at: CGPoint(x: caret.minX, y: box.midY)) == nil)
  }

  @Test func layout_AdjacentFences_PadsEachBlockWithoutSpacingItsInteriorLines() {
    // Arrange
    let model = EditorModel(markdown: "```swift\na\nb\n```\n```\nc\n```")
    let layout = NoteLayout(width: 390, theme: theme)
    layout.update(model)

    // Act
    let rows = (0..<7).map { layout.layout($0) }

    // Assert
    #expect(rows[0].lines[0].top == 6)
    #expect(rows[1].inset == 10)
    #expect(rows[1].lines[0].top == 0)
    #expect(rows[1].height == rows[1].lines[0].height)
    #expect(rows[3].height == rows[3].lines[0].height + 6)
    #expect(rows[4].lines[0].top == 6)
    #expect(rows[6].height == rows[6].lines[0].height + 6)
  }

  @Test func layout_UnclosedFence_PadsTheLastLine() {
    // Arrange
    let model = EditorModel(markdown: "```\nabc\ndef")
    let layout = NoteLayout(width: 390, theme: theme)
    layout.update(model)

    // Act
    let last = layout.layout(2)

    // Assert
    #expect(last.height == last.lines[0].height + 6)
    #expect(last.inset == 10)
  }

  @Test func layout_ConsecutiveAlerts_SeparatesTitlesAndBodies() {
    // Arrange
    let model = EditorModel(markdown: "> [!NOTE]\n> テスト\n\n> [!TIP]\n> 追加\n\n本文")
    let layout = NoteLayout(width: 390, theme: theme)
    layout.update(model)

    // Act
    let rows = (0..<7).map { layout.layout($0) }

    // Assert
    #expect(rows[0].lines[0].top == 6)
    #expect(rows[3].lines[0].top == 6)
    #expect(rows[1].height == rows[1].lines[0].height + 6)
    #expect(rows[4].height == rows[4].lines[0].height + 6)
    #expect(rows[6].lines[0].top == 0)
  }

  @Test func layout_CustomCalloutTitle_ReservesOnlyTheIconBeforeEditableText() {
    // Arrange
    let source = "> [!tip]- 題名と長い補足の折り返しを確認する\n> 説明\n\n> [!TIP]\n> 補足"
    let model = EditorModel(markdown: source)
    let layout = NoteLayout(width: 196, theme: theme)
    layout.update(model)

    // Act
    let title = layout.layout(0)
    let body = layout.layout(1)
    let preset = layout.layout(3)
    let caret = layout.caretRect(TextPosition(paragraph: 0, offset: 1))

    // Assert
    #expect(title.inset > body.inset + 6)
    #expect(title.inset < preset.inset)
    #expect(title.lineCount > 1)
    #expect(layout.position(at: CGPoint(x: caret.minX, y: caret.midY)).offset == 1)
    #expect(model.document.exportMarkdown() == source)
  }

  @Test func layout_HeadingHierarchy_SeparatesSixLevelsFromBody() {
    // Arrange
    let source = (1...6).map { String(repeating: "#", count: $0) + " Title" }.joined(
      separator: "\n")
    let model = EditorModel(markdown: source + "\nText")
    let layout = NoteLayout(width: 360, theme: theme)
    layout.update(model)

    // Act
    let rows = (0..<7).map { layout.layout($0) }

    // Assert
    #expect(rows[0].height > rows[1].height)
    #expect(rows[1].height > rows[2].height)
    #expect(rows.prefix(6).allSatisfy { $0.lines[0].top >= 7 })
    #expect(rows.prefix(6).allSatisfy { $0.height >= $0.lines[0].top + $0.lines[0].height + 2 })
    #expect(rows[6].lines[0].top == 0)
  }

  @Test(arguments: [CGFloat.nan, .infinity, 1e21, 1e22, -10])
  func update_NonFiniteOrExtremeBodySize_ProducesFinitePositiveHeight(bodySize: CGFloat) {
    // Arrange
    let standardModel = EditorModel(markdown: "hello")
    let overriddenModel = EditorModel(markdown: "hello")
    let standardLayout = NoteLayout(
      width: 400, theme: NoteTheme.standard(dark: false, bodySize: bodySize))
    let overriddenLayout = NoteLayout(width: 400, theme: theme.with(bodySize: bodySize))

    // Act
    standardLayout.update(standardModel)
    overriddenLayout.update(overriddenModel)
    let standardHeight = standardLayout.totalHeight
    let overriddenHeight = overriddenLayout.totalHeight

    // Assert
    #expect(standardHeight.isFinite)
    #expect(standardHeight > 0)
    #expect(overriddenHeight.isFinite)
    #expect(overriddenHeight > 0)
  }

  @Test(arguments: [CGFloat.infinity, -.infinity, .nan, -50])
  func heightIndex_NonFiniteOrNegativeHeight_NeverPoisonsTotalOrOffsets(invalidHeight: CGFloat) {
    // Arrange
    var heightIndex = HeightIndex()
    heightIndex.rebuild([20, 30, 40])

    // Act
    heightIndex.set(1, invalidHeight)
    let afterInvalidTotal = heightIndex.total
    let afterInvalidOffset = heightIndex.prefix(2)
    let afterInvalidHeight = heightIndex.heights[1]
    heightIndex.set(1, 30)
    let recoveredTotal = heightIndex.total
    let recoveredOffset = heightIndex.prefix(2)

    // Assert
    #expect(afterInvalidTotal.isFinite)
    #expect(afterInvalidTotal >= 0)
    #expect(afterInvalidOffset.isFinite)
    #expect(afterInvalidOffset >= 0)
    #expect(afterInvalidHeight.isFinite)
    #expect(afterInvalidHeight >= 0)
    #expect(recoveredTotal == 90)
    #expect(recoveredOffset == 50)
  }

  @Test func update_ClosingMathFenceEdited_UpdatesBodyParagraphHeightInIndex() {
    // Arrange
    let model = EditorModel(markdown: "$$\n\\frac{a}{b}\n$$")
    let layout = NoteLayout(width: 400, theme: theme)
    layout.mathRenderer = StubMathRenderer(displayAscent: 140, displayDescent: 60)
    layout.update(model)
    layout.prepare(visible: CGRect(x: 0, y: 0, width: 400, height: 600))
    let mathTotalHeight = layout.totalHeight
    let mathBodyHeight = layout.top(of: 2) - layout.top(of: 1)

    // Act
    model.setCaret(TextPosition(paragraph: 2, offset: 0))
    model.select(
      anchor: TextPosition(paragraph: 2, offset: 0),
      head: TextPosition(paragraph: 2, offset: 2))
    model.insert("x")
    layout.update(model)
    let updatedTotalHeight = layout.totalHeight
    let updatedBodyHeight = layout.top(of: 2) - layout.top(of: 1)

    // Assert
    #expect(mathBodyHeight >= 200)
    #expect(updatedBodyHeight < 60)
    #expect(updatedTotalHeight < mathTotalHeight - 100)
  }

  @Test func update_ReplacingMathRenderer_RecomputesHeightWithoutStaleStamp() {
    // Arrange
    let model = EditorModel(markdown: "$$\n\\frac{a}{b}\n$$")
    let layout = NoteLayout(width: 400, theme: theme)
    layout.update(model)
    layout.prepare(visible: CGRect(x: 0, y: 0, width: 400, height: 600))
    let initialHeight = layout.totalHeight

    // Act
    layout.mathRenderer = StubMathRenderer(displayAscent: 180, displayDescent: 60)
    layout.update(model)
    let updatedHeight = layout.totalHeight

    // Assert
    #expect(initialHeight < 150)
    #expect(updatedHeight > initialHeight + 150)
  }

  @Test func update_ReplacingAttachmentProvider_RecomputesHeightWithoutStaleStamp() {
    // Arrange
    let codec = GFMMarkdownCodec(attachmentAdapters: [GFMAttachmentSyntaxAdapter()])
    let document = NoteDocument(source: "![Photo](photo.png)", codec: codec)
    let model = EditorModel(
      document: document, history: History(groupDelay: 0, maxEntries: 20, now: { 0 }))
    let layout = NoteLayout(width: 400, theme: theme)
    layout.attachmentProvider = StubAttachmentProvider(size: CGSize(width: 200, height: 80))
    layout.update(model)
    layout.prepare(visible: CGRect(x: 0, y: 0, width: 400, height: 600))
    let initialHeight = layout.totalHeight

    // Act
    layout.attachmentProvider = StubAttachmentProvider(size: CGSize(width: 200, height: 320))
    layout.update(model)
    let updatedHeight = layout.totalHeight

    // Assert
    #expect(initialHeight < 200)
    #expect(updatedHeight > initialHeight + 150)
  }

  @Test func rebuildDisplayMathRoles_HeadingBetweenFences_DoesNotSwallowHeading() {
    // Arrange
    let headingOnlyDoc = NoteDocument(contents: [
      LineContent("$$"),
      LineContent("Title", block: BlockStyle(kind: .heading(level: 1))),
      LineContent("$$"),
    ])
    let mixedDoc = NoteDocument(contents: [
      LineContent("$$"),
      LineContent("x = 1"),
      LineContent("Heading", block: BlockStyle(kind: .heading(level: 1))),
      LineContent("$$"),
    ])
    let baselineDoc = NoteDocument(contents: [
      LineContent("Title", block: BlockStyle(kind: .heading(level: 1)))
    ])
    let headingOnlyModel = EditorModel(
      document: headingOnlyDoc, history: History(groupDelay: 0, maxEntries: 20, now: { 0 }))
    let mixedModel = EditorModel(
      document: mixedDoc, history: History(groupDelay: 0, maxEntries: 20, now: { 0 }))
    let baselineModel = EditorModel(
      document: baselineDoc, history: History(groupDelay: 0, maxEntries: 20, now: { 0 }))
    let headingOnlyLayout = NoteLayout(width: 400, theme: theme)
    let mixedLayout = NoteLayout(width: 400, theme: theme)
    let baselineLayout = NoteLayout(width: 400, theme: theme)
    headingOnlyLayout.mathRenderer = StubMathRenderer(displayAscent: 180, displayDescent: 60)
    mixedLayout.mathRenderer = StubMathRenderer(displayAscent: 180, displayDescent: 60)

    // Act
    headingOnlyLayout.update(headingOnlyModel)
    mixedLayout.update(mixedModel)
    baselineLayout.update(baselineModel)
    let headingOnlyRow = headingOnlyLayout.layout(1)
    let mixedHeadingRow = mixedLayout.layout(2)
    let baselineHeadingRow = baselineLayout.layout(0)
    let headingOnlyDelimiters = headingOnlyLayout.mathDelimiterParagraphIDs
    let mixedDelimiters = mixedLayout.mathDelimiterParagraphIDs

    // Assert
    #expect(!headingOnlyDelimiters.contains(headingOnlyDoc.paragraphs[1].id))
    #expect(headingOnlyRow.height == baselineHeadingRow.height)
    #expect(!mixedDelimiters.contains(mixedDoc.paragraphs[2].id))
    #expect(mixedHeadingRow.height == baselineHeadingRow.height)
  }

  @Test func layout_DisplayMathWithMarkedText_RendersEditableTextInsteadOfCard() {
    // Arrange
    let model = EditorModel(markdown: "$$ x + y $$")
    let layout = NoteLayout(width: 400, theme: theme)
    layout.mathRenderer = StubMathRenderer(displayAscent: 180, displayDescent: 60)
    layout.update(model)
    let unmarkedHeight = layout.layout(0).height

    // Act
    model.setCaret(TextPosition(paragraph: 0, offset: 3))
    model.setMarked("あ", selected: 1..<1)
    layout.update(model)
    let markedLayout = layout.layout(0)

    // Assert
    #expect(unmarkedHeight >= 260)
    #expect(markedLayout.displayMath == nil)
    #expect(markedLayout.height < 60)
  }

  @Test func layout_WrappedDisplayMathParagraph_AlignsLastLineBottomWithHeight() throws {
    // Arrange
    let source = "$$ \\frac{a+b+c+d+e+f+g+h+i+j}{k+l+m+n+o+p+q+r+s+t} $$"
    let model = EditorModel(markdown: source)
    let layout = NoteLayout(width: 150, theme: theme)
    layout.mathRenderer = StubMathRenderer(displayAscent: 120, displayDescent: 40)
    layout.update(model)

    // Act
    let paragraphLayout = layout.layout(0)
    let lastLine = try #require(paragraphLayout.lines.last)

    // Assert
    #expect(paragraphLayout.lines.count >= 2)
    #expect(paragraphLayout.height >= 180)
    #expect(lastLine.top + lastLine.height == paragraphLayout.height)
  }

  @Test func update_SwitchingToAnotherModelWithSameParagraphID_InvalidatesStaleStamp() {
    // Arrange
    let codec = GFMMarkdownCodec(attachmentAdapters: [GFMAttachmentSyntaxAdapter()])
    let firstDocument = NoteDocument(source: "![A](a.png)", codec: codec)
    let secondDocument = NoteDocument(source: "![B](b.png)", codec: codec)
    let firstModel = EditorModel(
      document: firstDocument, history: History(groupDelay: 0, maxEntries: 20, now: { 0 }))
    let secondModel = EditorModel(
      document: secondDocument, history: History(groupDelay: 0, maxEntries: 20, now: { 0 }))
    let staleStamper = NoteLayout(width: 400, theme: theme)
    staleStamper.attachmentProvider = StubAttachmentProvider(size: CGSize(width: 200, height: 80))
    staleStamper.update(secondModel)
    staleStamper.prepare(visible: CGRect(x: 0, y: 0, width: 400, height: 600))
    let staleHeight = staleStamper.totalHeight

    let layout = NoteLayout(width: 400, theme: theme)
    layout.attachmentProvider = StubAttachmentProvider(size: CGSize(width: 200, height: 320))
    layout.update(firstModel)
    layout.prepare(visible: CGRect(x: 0, y: 0, width: 400, height: 600))

    // Act
    layout.update(secondModel)
    let switchedHeight = layout.totalHeight

    // Assert
    #expect(firstDocument.paragraphs[0].id == secondDocument.paragraphs[0].id)
    #expect(staleHeight < 200)
    #expect(switchedHeight > staleHeight + 150)
  }

  @Test func estimatedHeight_ExtremeWidthAndCJKText_ReturnsFinitePositiveHeight() {
    // Arrange
    let cjkContent = LineContent(String(repeating: "日本語の文章テスト", count: 8))
    let hugeCjkContent = LineContent(String(repeating: "漢", count: 200_000))
    let nanWidthLayout = NoteLayout(width: .nan, theme: theme)
    let infWidthLayout = NoteLayout(width: .infinity, theme: theme)
    let negativeWidthLayout = NoteLayout(width: -50, theme: theme)
    let narrowLayout = NoteLayout(width: 40, theme: theme)

    // Act
    let nanHeight = nanWidthLayout.estimatedHeight(cjkContent)
    let infHeight = infWidthLayout.estimatedHeight(cjkContent)
    let negativeHeight = negativeWidthLayout.estimatedHeight(cjkContent)
    let cappedHugeHeight = narrowLayout.estimatedHeight(hugeCjkContent)

    // Assert
    #expect(nanHeight.isFinite)
    #expect(nanHeight > 0)
    #expect(infHeight.isFinite)
    #expect(infHeight > 0)
    #expect(negativeHeight.isFinite)
    #expect(negativeHeight > 0)
    #expect(cappedHugeHeight.isFinite)
    #expect(cappedHugeHeight > 0)
  }

  @Test func heightIndex_OffsetLookupAndMaxHeightClamp_HandlesEdgeValuesSafely() {
    // Arrange
    let emptyIndex = HeightIndex()
    var populatedIndex = HeightIndex()
    populatedIndex.rebuild([20, 30, 40])

    // Act
    let emptyZero = emptyIndex.index(atOffset: 0)
    let emptyNan = emptyIndex.index(atOffset: .nan)
    let emptyInf = emptyIndex.index(atOffset: .infinity)
    let emptyNeg = emptyIndex.index(atOffset: -10)

    let populatedNan = populatedIndex.index(atOffset: .nan)
    let populatedNegInf = populatedIndex.index(atOffset: -.infinity)
    let populatedNeg = populatedIndex.index(atOffset: -10)
    let populatedInf = populatedIndex.index(atOffset: .infinity)

    populatedIndex.set(0, .greatestFiniteMagnitude)
    populatedIndex.set(1, .greatestFiniteMagnitude)
    let clampedFirst = populatedIndex.heights[0]
    let clampedSecond = populatedIndex.heights[1]
    let clampedTotal = populatedIndex.total
    populatedIndex.set(0, 20)
    populatedIndex.set(1, 30)
    let restoredTotal = populatedIndex.total

    // Assert
    #expect(emptyZero == 0)
    #expect(emptyNan == 0)
    #expect(emptyInf == 0)
    #expect(emptyNeg == 0)
    #expect(populatedNan == 0)
    #expect(populatedNegInf == 0)
    #expect(populatedNeg == 0)
    #expect(populatedInf == 2)
    #expect(clampedFirst.isFinite)
    #expect(clampedFirst <= 1_000_000_000)
    #expect(clampedSecond.isFinite)
    #expect(clampedSecond <= 1_000_000_000)
    #expect(clampedTotal.isFinite)
    #expect(restoredTotal == 90)
  }

  @Test func layout_NestedQuoteAlertReturningToOuterQuote_EndsAlertBeforeOuterParagraph() {
    // Arrange
    let document = NoteDocument(contents: [
      LineContent("Note", block: BlockStyle(kind: .alert(.note), quote: 2)),
      LineContent("Inner", block: BlockStyle(kind: .paragraph, quote: 2)),
      LineContent("Outer", block: BlockStyle(kind: .paragraph, quote: 1)),
    ])
    let model = EditorModel(
      document: document, history: History(groupDelay: 0, maxEntries: 20, now: { 0 }))
    let layout = NoteLayout(width: 400, theme: theme)
    layout.update(model)

    // Act
    let rows = (0..<3).map { layout.layout($0) }

    // Assert
    #expect(rows[0].alert == .note)
    #expect(rows[1].alert == .note)
    #expect(rows[1].height == rows[1].lines[0].height + 6)
    #expect(rows[2].alert == nil)
    #expect(rows[2].height == rows[2].lines[0].height)
  }
}
