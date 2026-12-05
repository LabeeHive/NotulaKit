import CoreGraphics
import Testing

@testable import NotulaKit

struct LayoutTests {
  @Test(arguments: [125, 299])
  func reflow_NarrowingTheViewport_KeepsTheVisibleCaretInPlace(index: Int) {
    // Arrange
    let source = String(repeating: "折り返しを伴う長い行です。", count: 4)
    let model = EditorModel(markdown: Array(repeating: source, count: 300).joined(separator: "\n"))
    let layout = NoteLayout(width: 900, theme: .standard(dark: false))
    layout.update(model)
    let caret = TextPosition(paragraph: index, offset: source.utf16.count)
    let before = layout.caretRect(caret)
    let top = min(before.minY - 300, layout.totalHeight - 400)
    let visible = CGRect(x: 0, y: top, width: 900, height: 400)

    // Act
    let y = layout.reflow(width: 360, visible: visible, caret: caret)
    let after = layout.caretRect(caret)

    // Assert
    #expect(abs((after.minY - y) - (before.minY - top)) < 0.5)
    #expect(after.minX < 360)
    #expect(after.minY > visible.maxY)
  }

  @Test func reflow_CaretOutsideViewport_PreservesTheReadingPosition() {
    // Arrange
    let model = EditorModel(
      markdown: String(repeating: "a sentence that wraps on a narrow screen\n", count: 300))
    let layout = NoteLayout(width: 800, theme: .standard(dark: false))
    layout.update(model)
    let visible = CGRect(x: 0, y: layout.top(of: 150) + 4, width: 800, height: 420)

    // Act
    let y = layout.reflow(width: 180, visible: visible, caret: model.caret)

    // Assert
    #expect(layout.paragraphIndex(atY: y) == 150)
    #expect(abs(y - layout.top(of: 150) - 4) < 0.5)
  }

  @Test func switchDocuments_AfterLayout_NeverReusesOtherLayouts() {
    // Arrange
    let layout = NoteLayout(width: 400, theme: .standard(dark: false))
    layout.update(EditorModel(markdown: "a much longer first line from the first document"))

    // Act
    layout.update(EditorModel(markdown: "b"))

    // Assert
    #expect(layout.layout(0).length == 1)
  }

  @Test func switchDocuments_EqualVersions_RecalculatesTableWidthsAndAlignments() {
    // Arrange
    let first = EditorModel(markdown: "| a | b |\n| :--- | ---: |\n| c | d |")
    let second = EditorModel(markdown: "| a much longer header |\n| :---: |\n| x |")
    let layout = NoteLayout(width: 440, theme: .standard(dark: false))
    layout.update(first)
    let original = layout.layout(0).table

    // Act
    layout.update(second)
    let changed = layout.layout(2).table
    layout.update(first)

    // Assert
    #expect(original?.alignments == [.left, .right])
    #expect(changed?.alignments == [.center])
    #expect(changed?.columnWidths.count == 1)
    #expect((changed?.totalWidth ?? 0) > (original?.totalWidth ?? 0))
    #expect(layout.layout(0).table == original)
  }

  @Test(arguments: [2, 3, 300])
  func hit_DeletionBeforeLayoutUpdate_UsesOnlySurvivingParagraphs(lines: Int) {
    // Arrange
    let source = String(repeating: "line\n", count: lines - 1) + "last"
    let model = EditorModel(markdown: source)
    let layout = NoteLayout(width: 440, theme: .standard(dark: false))
    layout.update(model)
    let bottom = CGPoint(x: 440, y: layout.totalHeight + 10)
    let original = layout.position(at: bottom)

    // Act
    model.replaceText(linear: 0..<model.linearLength, with: "短い")
    let removed = layout.layout(lines - 1)
    let pending = layout.position(at: bottom)
    layout.update(model)
    let refreshed = layout.position(at: bottom)
    model.undo()
    layout.update(model)
    let restored = layout.position(at: bottom)
    model.redo()
    layout.update(model)

    // Assert
    #expect(original == TextPosition(paragraph: lines - 1, offset: 4))
    #expect(removed.length == 0)
    #expect(pending == TextPosition(paragraph: 0, offset: 2))
    #expect(refreshed == pending)
    #expect(restored == original)
    #expect(layout.position(at: bottom) == refreshed)
    #expect(layout.count == 1)
  }

  @Test func edit_Paragraph_LaysOutOnlyThatParagraphAgain() {
    // Arrange
    let model = EditorModel(markdown: (0..<200).map { "line \($0)" }.joined(separator: "\n"))
    let layout = NoteLayout(width: 400, theme: .standard(dark: false))
    layout.update(model)
    let everything = CGRect(x: 0, y: 0, width: 400, height: 100_000)
    layout.prepare(visible: everything)

    // Act
    model.setCaret(TextPosition(paragraph: 100, offset: 2))
    model.insert("x")
    layout.update(model)
    layout.prepare(visible: everything)

    // Assert
    #expect(layout.lastRebuilt == 1)
    #expect(layout.lastReused == 199)
  }

  @Test func open_ThenPrepare_LaysOutOnlyTheWindow() {
    // Arrange
    let model = EditorModel(
      markdown: (0..<10_000).map { "行 \($0) の本文" }.joined(separator: "\n"))
    let layout = NoteLayout(width: 400, theme: .standard(dark: false))

    // Act
    layout.update(model)
    let afterOpen = layout.liveLayoutCount
    layout.prepare(visible: CGRect(x: 0, y: 0, width: 400, height: 400))
    let afterTop = layout.liveLayoutCount
    let end = layout.totalHeight - 400
    for step in stride(from: CGFloat(0), through: end, by: 2_000) {
      layout.prepare(visible: CGRect(x: 0, y: step, width: 400, height: 400))
    }

    // Assert
    #expect(afterOpen == 0)
    #expect(afterTop > 0 && afterTop < 100)
    #expect(layout.liveLayoutCount <= NoteLayout.liveLimit + 100)
  }

  @Test(arguments: ["plain ascii line", "日本語だけの行", "- [ ] タスク **太字**", "# 見出し", "| a | b |"])
  func estimate_SingleLine_MatchesMeasurement(line: String) {
    // Arrange
    let source = line.hasPrefix("|") ? "\(line)\n|---|---|" : line
    let model = EditorModel(markdown: source)
    let layout = NoteLayout(width: 600, theme: .standard(dark: false))
    layout.update(model)
    let estimated = layout.totalHeight

    // Act
    layout.prepare(visible: CGRect(x: 0, y: 0, width: 600, height: 400))

    // Assert
    #expect(abs(layout.totalHeight - estimated) < 0.5, "\(estimated) vs \(layout.totalHeight)")
  }

  @Test func measure_ParagraphsAbove_KeepsAnchorInPlace() {
    // Arrange
    let long = String(repeating: "長い段落の文章。", count: 40)
    let model = EditorModel(markdown: (0..<400).map { _ in long }.joined(separator: "\n"))
    let layout = NoteLayout(width: 300, theme: .standard(dark: false))
    layout.update(model)
    let visible = CGRect(x: 0, y: layout.top(of: 300) + 5, width: 300, height: 300)
    let anchor = layout.paragraphIndex(atY: visible.minY)
    let offset = visible.minY - layout.top(of: anchor)

    // Act
    let delta = layout.prepare(visible: visible)

    // Assert
    #expect(abs(layout.top(of: anchor) + offset - (visible.minY + delta)) < 0.5)
  }

  @Test func caretRect_UnpreparedParagraph_StillWorks() {
    // Arrange
    let model = EditorModel(markdown: (0..<5_000).map { "line \($0)" }.joined(separator: "\n"))
    let layout = NoteLayout(width: 400, theme: .standard(dark: false))
    layout.update(model)

    // Act
    let rect = layout.caretRect(TextPosition(paragraph: 4_999, offset: 3))
    let hit = layout.position(at: CGPoint(x: rect.midX, y: rect.midY))

    // Assert
    #expect(hit == TextPosition(paragraph: 4_999, offset: 3))
  }

  @Test func caretRect_AndHitTest_Agree() {
    // Arrange
    let model = EditorModel(markdown: "# 見出し\n- **太字** と `code`\n本文の行")
    let layout = NoteLayout(width: 400, theme: .standard(dark: false))
    layout.update(model)

    // Act & Assert
    for paragraph in 0..<model.document.count {
      for offset in 0...model.document.paragraphs[paragraph].length {
        let position = TextPosition(paragraph: paragraph, offset: offset)
        let rect = layout.caretRect(position)
        let hit = layout.position(at: CGPoint(x: rect.minX + 0.5, y: rect.midY))
        #expect(hit == position, "paragraph \(paragraph) offset \(offset)")
      }
    }
  }

  @Test func narrowWidth_OnLongLine_WrapsAndGrowsHeight() {
    // Arrange
    let model = EditorModel(markdown: String(repeating: "吾輩は猫である。", count: 20))
    let layout = NoteLayout(width: 800, theme: .standard(dark: false))
    layout.update(model)
    let wide = layout.totalHeight

    // Act
    layout.setWidth(200)
    layout.update(model)

    // Assert
    #expect(layout.layout(0).lineCount > 1)
    #expect(layout.totalHeight > wide)
  }

  @Test func moveVertically_AtParagraphEdge_CrossesParagraphs() {
    // Arrange
    let model = EditorModel(markdown: "first\nsecond")
    let layout = NoteLayout(width: 400, theme: .standard(dark: false))
    layout.update(model)
    let start = TextPosition(paragraph: 0, offset: 3)
    let goal = layout.caretRect(start).minX

    // Act
    let down = layout.vertical(from: start, up: false, goalX: goal).position

    // Assert
    #expect(down.paragraph == 1)
    let neighbors = [down.offset - 1, down.offset + 1].filter { (0...6).contains($0) }
    let distance = abs(layout.caretRect(down).minX - goal)
    for offset in neighbors {
      let other = abs(layout.caretRect(TextPosition(paragraph: 1, offset: offset)).minX - goal)
      #expect(distance <= other)
    }
  }

  @Test func offsetMap_Identity_PreservesOffsetsAndRanges() {
    // Arrange
    let map = OffsetMap.identity

    // Act
    let displayOffset = map.modelToDisplay(12)
    let modelOffset = map.displayToModel(12)
    let displayRange = map.modelToDisplay(3..<9)
    let modelRange = map.displayToModel(3..<9)

    // Assert
    #expect(map.isIdentity)
    #expect(displayOffset == 12)
    #expect(modelOffset == 12)
    #expect(displayRange == 3..<9)
    #expect(modelRange == 3..<9)
  }

  @Test func offsetMap_WithReplacements_ConvertsBidirectionally() {
    // Arrange
    let map = OffsetMap(entries: [
      OffsetMap.Entry(modelRange: 2..<5, displayLength: 1),
      OffsetMap.Entry(modelRange: 8..<10, displayLength: 4),
      OffsetMap.Entry(modelRange: 12..<15, displayLength: 0),
    ])

    // Act & Assert
    #expect(!map.isIdentity)
    #expect(map.modelToDisplay(0) == 0)
    #expect(map.modelToDisplay(2) == 2)
    #expect(map.modelToDisplay(3) == 2)
    #expect(map.modelToDisplay(5) == 3)
    #expect(map.modelToDisplay(7) == 5)
    #expect(map.modelToDisplay(8) == 6)
    #expect(map.modelToDisplay(10) == 10)
    #expect(map.modelToDisplay(12) == 12)
    #expect(map.modelToDisplay(14) == 12)
    #expect(map.modelToDisplay(15) == 12)
    #expect(map.modelToDisplay(18) == 15)

    #expect(map.displayToModel(0) == 0)
    #expect(map.displayToModel(2) == 2)
    #expect(map.displayToModel(3) == 5)
    #expect(map.displayToModel(5) == 7)
    #expect(map.displayToModel(6) == 8)
    #expect(map.displayToModel(8) == 8)
    #expect(map.displayToModel(10) == 10)
    #expect(map.displayToModel(12) == 12)
    #expect(map.displayToModel(15) == 18)

    #expect(map.modelToDisplay(2..<10) == 2..<10)
    #expect(map.displayToModel(2..<6) == 2..<8)
  }

  @Test func noteTheme_IsDark_ControlsAlertColorIndependentlyOfIdentifier() {
    // Arrange
    let light = NoteTheme.standard(dark: false)
    let dark = NoteTheme.standard(dark: true)
    let customDark = NoteTheme(
      identifier: 99, bodySize: 13, textColor: dark.textColor,
      secondaryColor: dark.secondaryColor, linkColor: dark.linkColor,
      accentColor: dark.accentColor, codeBackground: dark.codeBackground,
      quoteBar: dark.quoteBar, selection: dark.selection,
      markedUnderline: dark.markedUnderline, isDark: true)
    let defaultLight = NoteTheme(
      identifier: 2, bodySize: 13, textColor: light.textColor,
      secondaryColor: light.secondaryColor, linkColor: light.linkColor,
      accentColor: light.accentColor, codeBackground: light.codeBackground,
      quoteBar: light.quoteBar, selection: light.selection,
      markedUnderline: light.markedUnderline)

    // Act
    let darkNote = dark.alertColor(.note)
    let customDarkNote = customDark.alertColor(.note)
    let lightNote = light.alertColor(.note)
    let defaultLightNote = defaultLight.alertColor(.note)

    // Assert
    #expect(!light.isDark)
    #expect(dark.isDark)
    #expect(customDark.isDark)
    #expect(!defaultLight.isDark)
    #expect(customDarkNote == darkNote)
    #expect(defaultLightNote == lightNote)
    #expect(darkNote != lightNote)
  }

  @Test func invalidateParagraphs_TargetIDs_RebuildsOnlyTargetedParagraphs() {
    // Arrange
    let model = EditorModel(markdown: (0..<50).map { "line \($0)" }.joined(separator: "\n"))
    let layout = NoteLayout(width: 400, theme: .standard(dark: false))
    layout.update(model)
    let everything = CGRect(x: 0, y: 0, width: 400, height: 100_000)
    layout.prepare(visible: everything)
    let target = model.document.paragraphs[10]
    let untouched = model.document.paragraphs[11]

    // Act
    layout.invalidateParagraphs(ids: [target.id], visible: everything)
    let rebuiltAfterInvalidate = layout.lastRebuilt
    layout.update(model)
    layout.prepare(visible: everything)

    // Assert
    #expect(rebuiltAfterInvalidate == 1)
    #expect(target.heightStamp.metricsGeneration == 1)
    #expect(untouched.heightStamp.metricsGeneration == 0)
    #expect(layout.lastRebuilt == 0)
    #expect(layout.lastReused == 50)
  }

  @Test func invalidateParagraphs_AboveViewport_ReturnsAnchorDelta() {
    // Arrange
    let long = String(repeating: "長い段落の文章。", count: 40)
    let model = EditorModel(markdown: (0..<200).map { _ in long }.joined(separator: "\n"))
    let layout = NoteLayout(width: 300, theme: .standard(dark: false))
    layout.update(model)
    let visible = CGRect(x: 0, y: layout.top(of: 150) + 5, width: 300, height: 300)
    layout.prepare(visible: visible)
    let anchor = layout.paragraphIndex(atY: visible.minY)
    let offset = visible.minY - layout.top(of: anchor)
    let beforeTop = layout.top(of: anchor)
    let aboveID = model.document.paragraphs[0].id

    // Act
    let delta = layout.invalidateParagraphs(ids: [aboveID], visible: visible, pinned: [0])

    // Assert
    #expect(layout.lastRebuilt == 1)
    #expect(abs(layout.top(of: anchor) + offset - (visible.minY + delta)) < 0.5)
    #expect(abs(delta - (layout.top(of: anchor) - beforeTop)) < 0.5)
  }

  @Test func setCollapsed_ToggleParagraphs_UpdatesTotalHeightAndCollapsedHeight() {
    // Arrange
    let model = EditorModel(markdown: "# Heading\nline 1\nline 2\nline 3")
    let layout = NoteLayout(width: 400, theme: .standard(dark: false))
    layout.update(model)
    let visible = CGRect(x: 0, y: 0, width: 400, height: 400)
    layout.prepare(visible: visible)
    let initialHeight = layout.totalHeight
    let hiddenIDs = [model.document.paragraphs[1].id, model.document.paragraphs[2].id]
    let removedHeight = layout.layout(1).height + layout.layout(2).height

    // Act
    layout.setCollapsed(true, paragraphIDs: hiddenIDs, visible: visible)
    let collapsedTotal = layout.totalHeight
    let collapsedFirstHeight = layout.layout(1).height
    let collapsedSecondHeight = layout.layout(2).height
    let isFirstCollapsed = layout.isCollapsed(paragraphID: hiddenIDs[0])
    layout.setCollapsed(false, paragraphIDs: hiddenIDs, visible: visible)
    let restoredTotal = layout.totalHeight
    let restoredFirstHeight = layout.layout(1).height

    // Assert
    #expect(isFirstCollapsed)
    #expect(collapsedFirstHeight == 0)
    #expect(collapsedSecondHeight == 0)
    #expect(abs(collapsedTotal - (initialHeight - removedHeight)) < 0.5)
    #expect(!layout.isCollapsed(paragraphID: hiddenIDs[0]))
    #expect(layout.collapsedParagraphIDs.isEmpty)
    #expect(restoredFirstHeight > 0)
    #expect(abs(restoredTotal - initialHeight) < 0.5)
  }

  @Test func setCollapsed_AboveViewport_ReturnsAnchorDelta() {
    // Arrange
    let model = EditorModel(markdown: (0..<100).map { "line \($0)" }.joined(separator: "\n"))
    let layout = NoteLayout(width: 400, theme: .standard(dark: false))
    layout.update(model)
    let visible = CGRect(x: 0, y: layout.top(of: 60) + 4, width: 400, height: 300)
    layout.prepare(visible: visible)
    let anchor = layout.paragraphIndex(atY: visible.minY)
    let offset = visible.minY - layout.top(of: anchor)
    let beforeTop = layout.top(of: anchor)
    let aboveIDs = (0..<10).map { model.document.paragraphs[$0].id }

    // Act
    let collapseDelta = layout.setCollapsed(true, paragraphIDs: aboveIDs, visible: visible)
    let topAfterCollapse = layout.top(of: anchor)
    let shiftedVisible = CGRect(
      x: visible.minX, y: visible.minY + collapseDelta, width: visible.width, height: visible.height
    )
    let expandDelta = layout.setCollapsed(false, paragraphIDs: aboveIDs, visible: shiftedVisible)
    let topAfterExpand = layout.top(of: anchor)

    // Assert
    #expect(collapseDelta < 0)
    #expect(abs(topAfterCollapse + offset - (visible.minY + collapseDelta)) < 0.5)
    #expect(abs(collapseDelta - (topAfterCollapse - beforeTop)) < 0.5)
    #expect(expandDelta > 0)
    #expect(abs(topAfterExpand - beforeTop) < 0.5)
  }

  @Test func paragraphIndexAndVertical_ConsecutiveCollapsed_SkipsToVisibleParagraphs() {
    // Arrange
    let model = EditorModel(markdown: "p0\np1\np2\np3\np4\np5")
    let layout = NoteLayout(width: 400, theme: .standard(dark: false))
    layout.update(model)
    let visible = CGRect(x: 0, y: 0, width: 400, height: 400)
    layout.prepare(visible: visible)
    let ids = model.document.paragraphs.map(\.id)
    layout.setCollapsed(true, paragraphIDs: [ids[1], ids[2], ids[4], ids[5]], visible: visible)
    let goal = layout.caretRect(TextPosition(paragraph: 0, offset: 1)).minX

    // Act
    let boundaryIndex = layout.paragraphIndex(atY: layout.top(of: 3) + 1)
    let trailingIndex = layout.paragraphIndex(atY: layout.totalHeight + 100)
    let down = layout.vertical(from: TextPosition(paragraph: 0, offset: 1), up: false, goalX: goal)
    let up = layout.vertical(from: TextPosition(paragraph: 3, offset: 1), up: true, goalX: goal)
    let downAtTrailing = layout.vertical(
      from: TextPosition(paragraph: 3, offset: 1), up: false, goalX: goal)

    // Assert
    #expect(boundaryIndex == 3)
    #expect(trailingIndex == 3)
    #expect(down.position.paragraph == 3)
    #expect(up.position.paragraph == 0)
    #expect(downAtTrailing.position == TextPosition(paragraph: 3, offset: 2))
  }

  @Test func update_DifferentLineHeightMultipliersInEitherOrder_MatchesMeasuredHeightAndPositions()
  {
    // Arrange
    struct Measurement {
      let initialHeight: CGFloat
      let measuredHeight: CGFloat
      let initialTop500: CGFloat
      let measuredTop500: CGFloat
    }
    let source = Array(repeating: "Sample", count: 1_000).joined(separator: "\n")

    func measure(multiplier: CGFloat) -> Measurement {
      let model = EditorModel(markdown: source)
      let theme = NoteTheme.standard(dark: false, bodySize: 13).with(
        lineHeightMultiplier: multiplier)
      let layout = NoteLayout(width: 400, theme: theme)
      layout.update(model)
      let initialHeight = layout.totalHeight
      let initialTop500 = layout.top(of: 500)
      for index in 0..<layout.count {
        _ = layout.layout(index)
      }
      return Measurement(
        initialHeight: initialHeight, measuredHeight: layout.totalHeight,
        initialTop500: initialTop500, measuredTop500: layout.top(of: 500))
    }

    // Act
    let firstOne = measure(multiplier: 1.0)
    let thenTight = measure(multiplier: 0.98)
    let firstTight = measure(multiplier: 0.98)
    let thenOne = measure(multiplier: 1.0)

    // Assert
    #expect(firstOne.initialHeight == firstOne.measuredHeight)
    #expect(firstOne.initialTop500 == firstOne.measuredTop500)
    #expect(thenTight.initialHeight == thenTight.measuredHeight)
    #expect(thenTight.initialTop500 == thenTight.measuredTop500)
    #expect(firstTight.initialHeight == firstTight.measuredHeight)
    #expect(firstTight.initialTop500 == firstTight.measuredTop500)
    #expect(thenOne.initialHeight == thenOne.measuredHeight)
    #expect(thenOne.initialTop500 == thenOne.measuredTop500)
    #expect(firstOne.initialHeight == thenOne.initialHeight)
    #expect(firstOne.initialTop500 == thenOne.initialTop500)
    #expect(thenTight.initialHeight == firstTight.initialHeight)
    #expect(thenTight.initialTop500 == firstTight.initialTop500)
    #expect(firstOne.initialHeight != firstTight.initialHeight)
  }

  @Test func update_SimultaneousThemesSizesBoldAndMono_IsolatesDocumentMetrics() {
    // Arrange
    struct OpenedDocument {
      let layout: NoteLayout
      let initialHeight: CGFloat
      let initialMidTop: CGFloat
    }
    let bodySource = Array(repeating: "Sample", count: 60).joined(separator: "\n")
    let headingSource = Array(repeating: "# Sample", count: 60).joined(separator: "\n")
    let codeSource =
      "```\n" + Array(repeating: "Sample", count: 58).joined(separator: "\n") + "\n```"

    let configurations: [(source: String, theme: NoteTheme)] = [
      (bodySource, NoteTheme.standard(dark: false, bodySize: 13).with(lineHeightMultiplier: 1.0)),
      (bodySource, NoteTheme.standard(dark: false, bodySize: 13).with(lineHeightMultiplier: 0.98)),
      (bodySource, NoteTheme.standard(dark: false, bodySize: 15).with(lineHeightMultiplier: 0.98)),
      (bodySource, NoteTheme.editorial(dark: false, bodySize: 15)),
      (bodySource, NoteTheme.monospaced(dark: false, bodySize: 13)),
      (
        headingSource,
        NoteTheme.standard(dark: false, bodySize: 13).with(lineHeightMultiplier: 1.0)
      ),
      (
        headingSource,
        NoteTheme.standard(dark: false, bodySize: 13).with(lineHeightMultiplier: 0.98)
      ),
      (codeSource, NoteTheme.standard(dark: false, bodySize: 13).with(lineHeightMultiplier: 1.0)),
      (codeSource, NoteTheme.standard(dark: false, bodySize: 13).with(lineHeightMultiplier: 0.98)),
    ]

    // Act
    var opened: [OpenedDocument] = []
    for config in configurations {
      let model = EditorModel(markdown: config.source)
      let layout = NoteLayout(width: 400, theme: config.theme)
      layout.update(model)
      opened.append(
        OpenedDocument(
          layout: layout, initialHeight: layout.totalHeight, initialMidTop: layout.top(of: 30)))
    }

    // Assert
    for entry in opened {
      for index in 0..<entry.layout.count {
        _ = entry.layout.layout(index)
      }
      #expect(entry.initialHeight == entry.layout.totalHeight)
      #expect(entry.initialMidTop == entry.layout.top(of: 30))
    }
  }

  @Test func setTheme_ChangingMultiplierThemeAndBodySize_MatchesMeasuredMetrics() {
    // Arrange
    struct TransitionResult {
      let initialHeight: CGFloat
      let measuredHeight: CGFloat
      let initialMidTop: CGFloat
      let measuredMidTop: CGFloat
    }
    let bodySource = Array(repeating: "Sample", count: 60).joined(separator: "\n")
    let model = EditorModel(markdown: bodySource)
    let layout = NoteLayout(
      width: 400,
      theme: NoteTheme.standard(dark: false, bodySize: 13).with(lineHeightMultiplier: 1.0))
    let sequence: [NoteTheme] = [
      NoteTheme.standard(dark: false, bodySize: 13).with(lineHeightMultiplier: 0.98),
      NoteTheme.standard(dark: false, bodySize: 13).with(lineHeightMultiplier: 1.0),
      NoteTheme.standard(dark: false, bodySize: 16).with(lineHeightMultiplier: 0.98),
      NoteTheme.editorial(dark: false, bodySize: 15),
      NoteTheme.monospaced(dark: false, bodySize: 13),
    ]

    // Act
    var results: [TransitionResult] = []
    for nextTheme in sequence {
      layout.setTheme(nextTheme)
      layout.update(model)
      let initialHeight = layout.totalHeight
      let initialMidTop = layout.top(of: 30)
      for index in 0..<layout.count {
        _ = layout.layout(index)
      }
      results.append(
        TransitionResult(
          initialHeight: initialHeight, measuredHeight: layout.totalHeight,
          initialMidTop: initialMidTop, measuredMidTop: layout.top(of: 30)))
    }

    // Assert
    for result in results {
      #expect(result.initialHeight == result.measuredHeight)
      #expect(result.initialMidTop == result.measuredMidTop)
    }
  }

  @Test func update_ConcurrentDocumentsWithDifferentSettings_ProduceOrderIndependentMetrics() async
  {
    // Arrange
    struct Spec: Sendable {
      let key: Int
      let source: String
      let bodySize: CGFloat
      let multiplier: CGFloat
      let kind: Int
    }
    struct Snapshot: Equatable, Sendable {
      let key: Int
      let initialHeight: CGFloat
      let measuredHeight: CGFloat
      let initialTop: CGFloat
      let measuredTop: CGFloat
    }

    let bodySource = Array(repeating: "Sample", count: 200).joined(separator: "\n")
    let headingSource = Array(repeating: "# Sample", count: 200).joined(separator: "\n")
    let codeSource =
      "```\n" + Array(repeating: "Sample", count: 198).joined(separator: "\n") + "\n```"

    let specs: [Spec] = [
      Spec(key: 0, source: bodySource, bodySize: 13, multiplier: 1.0, kind: 0),
      Spec(key: 1, source: bodySource, bodySize: 13, multiplier: 0.98, kind: 0),
      Spec(key: 2, source: bodySource, bodySize: 15, multiplier: 1.2, kind: 1),
      Spec(key: 3, source: headingSource, bodySize: 13, multiplier: 1.0, kind: 0),
      Spec(key: 4, source: headingSource, bodySize: 13, multiplier: 0.98, kind: 0),
      Spec(key: 5, source: codeSource, bodySize: 13, multiplier: 1.0, kind: 2),
      Spec(key: 6, source: codeSource, bodySize: 13, multiplier: 0.98, kind: 2),
    ]

    // Act
    let snapshots = await withTaskGroup(of: Snapshot.self) { group in
      for _ in 0..<4 {
        for spec in specs {
          group.addTask {
            let base: NoteTheme =
              switch spec.kind {
              case 1: NoteTheme.editorial(dark: false, bodySize: spec.bodySize)
              case 2: NoteTheme.monospaced(dark: false, bodySize: spec.bodySize)
              default: NoteTheme.standard(dark: false, bodySize: spec.bodySize)
              }
            let theme = base.with(lineHeightMultiplier: spec.multiplier)
            let model = EditorModel(markdown: spec.source)
            let layout = NoteLayout(width: 400, theme: theme)
            layout.update(model)
            let initialHeight = layout.totalHeight
            let initialTop = layout.top(of: 100)
            for index in 0..<layout.count {
              _ = layout.layout(index)
            }
            return Snapshot(
              key: spec.key, initialHeight: initialHeight, measuredHeight: layout.totalHeight,
              initialTop: initialTop, measuredTop: layout.top(of: 100))
          }
        }
      }
      var results: [Snapshot] = []
      for await item in group {
        results.append(item)
      }
      return results
    }

    // Assert
    var baseline: [Int: Snapshot] = [:]
    for snapshot in snapshots {
      #expect(snapshot.initialHeight == snapshot.measuredHeight)
      #expect(snapshot.initialTop == snapshot.measuredTop)
      if let expected = baseline[snapshot.key] {
        #expect(snapshot == expected)
      } else {
        baseline[snapshot.key] = snapshot
      }
    }
    #expect(baseline.count == specs.count)
    #expect(baseline[0]?.initialHeight != baseline[1]?.initialHeight)
  }

  @Test func layout_OrderedListWithSurrogateDelimiter_DoesNotCrash() {
    // Arrange
    let content = LineContent(
      "item", block: BlockStyle(kind: .ordered(number: 1, delimiter: 0xD800, task: nil)))
    let document = NoteDocument(contents: [content])
    let model = EditorModel(
      document: document, history: History(groupDelay: 0, maxEntries: 20, now: { 0 }))
    let layout = NoteLayout(width: 400, theme: .standard(dark: false))
    layout.update(model)

    // Act
    let paragraphLayout = layout.layout(0)

    // Assert
    #expect(paragraphLayout.height.isFinite)
    #expect(paragraphLayout.height > 0)
  }

  @Test func selectionRects_OutOfBoundsOrReversedWithoutClip_ReturnsFiniteRectsWithoutCrash() {
    // Arrange
    let model = EditorModel(markdown: "hello\nworld")
    let layout = NoteLayout(width: 400, theme: .standard(dark: false))
    layout.update(model)

    // Act
    let reversedInParagraph = layout.selectionRects(
      from: TextPosition(paragraph: 0, offset: 5),
      to: TextPosition(paragraph: 0, offset: 2),
      model: model, in: nil)
    let outOfBoundsParagraphs = layout.selectionRects(
      from: TextPosition(paragraph: -1, offset: 0),
      to: TextPosition(paragraph: 99, offset: 99),
      model: model, in: nil)
    let oversizedOffset = layout.selectionRects(
      from: TextPosition(paragraph: 0, offset: 999),
      to: TextPosition(paragraph: 1, offset: 0),
      model: model, in: nil)
    let allRects = reversedInParagraph + outOfBoundsParagraphs + oversizedOffset

    // Assert
    #expect(!outOfBoundsParagraphs.isEmpty)
    #expect(
      allRects.allSatisfy {
        $0.origin.x.isFinite && $0.origin.y.isFinite && $0.width.isFinite && $0.height.isFinite
      })
  }
}
