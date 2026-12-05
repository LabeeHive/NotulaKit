import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct ReferenceLinkPreservationTests {
  @Test func exportMarkdown_AppendingPeriodOnFullReferenceLine_PreservesReferenceLink() {
    // Arrange
    let source = """
      __見出し__
      [資料][a] を読む

      [a]: https://example.org/
      """
    let model = EditorModel(markdown: source)
    let lineLength = model.document.paragraphs[1].content.length
    model.setCaret(TextPosition(paragraph: 1, offset: lineLength))

    // Act
    model.insert("。")
    let exported = model.document.exportMarkdown()

    // Assert
    let expected = """
      __見出し__
      [資料][a] を読む。

      [a]: https://example.org/
      """
    #expect(exported == expected)
  }

  @Test(arguments: [
    (
      "[資料][a] を読む\n\n[a]: https://example.org/",
      "[資料][a] を読む。\n\n[a]: https://example.org/",
      "まず [資料][a] を読む。\n\n[a]: https://example.org/"
    ),
    (
      "[資料][] を読む\n\n[資料]: https://example.org/",
      "[資料][] を読む。\n\n[資料]: https://example.org/",
      "まず [資料][] を読む。\n\n[資料]: https://example.org/"
    ),
    (
      "[資料] を読む\n\n[資料]: https://example.org/",
      "[資料] を読む。\n\n[資料]: https://example.org/",
      "まず [資料] を読む。\n\n[資料]: https://example.org/"
    ),
  ])
  func exportMarkdown_SameLineTrailingAndLeadingEdits_PreservesAllReferenceForms(
    source: String, expectedAfterAppend: String, expectedAfterPrepend: String
  ) {
    // Arrange
    let model = EditorModel(markdown: source)
    let lineLength = model.document.paragraphs[0].content.length

    // Act
    model.setCaret(TextPosition(paragraph: 0, offset: lineLength))
    model.insert("。")
    let afterAppend = model.document.exportMarkdown()

    model.setCaret(TextPosition(paragraph: 0, offset: 0))
    model.insert("まず ")
    let afterPrepend = model.document.exportMarkdown()

    // Assert
    #expect(afterAppend == expectedAfterAppend)
    #expect(afterPrepend == expectedAfterPrepend)
  }

  @Test func exportMarkdown_SameURLDifferentLabelsAndInlineLink_DoesNotSwapOrInferLabels() {
    // Arrange
    let source = """
      [x][a] [y][b] [z](https://example.org/)

      [a]: https://example.org/
      [b]: https://example.org/
      """
    let model = EditorModel(markdown: source)
    let lineLength = model.document.paragraphs[0].content.length
    model.setCaret(TextPosition(paragraph: 0, offset: lineLength))

    // Act
    model.insert("。")
    let exported = model.document.exportMarkdown()

    // Assert
    let expected = """
      [x][a] [y][b] [z](https://example.org/)。

      [a]: https://example.org/
      [b]: https://example.org/
      """
    #expect(exported == expected)
  }

  @Test(arguments: [
    (
      "[資料][] を読む\n\n[資料]: https://example.org/",
      "[資新料][資料] を読む\n\n[資料]: https://example.org/"
    ),
    (
      "[資料] を読む\n\n[資料]: https://example.org/",
      "[資新料][資料] を読む\n\n[資料]: https://example.org/"
    ),
    (
      "[資料][a] を読む\n\n[a]: https://example.org/",
      "[資新料][a] を読む\n\n[a]: https://example.org/"
    ),
  ])
  func exportMarkdown_EditingDisplayTextOfReferenceLink_PromotesImplicitFormsToFullReference(
    source: String, expected: String
  ) {
    // Arrange
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 0, offset: 1))

    // Act
    model.insert("新")
    let exported = model.document.exportMarkdown()

    // Assert
    #expect(exported == expected)
  }

  @Test func exportMarkdown_SetLinkNilOnSingleReference_RemovesOnlyTargetedLink() {
    // Arrange
    let source = """
      [x][a] [y][a]

      [a]: https://example.org/
      """
    let model = EditorModel(markdown: source)
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 0, offset: 1))

    // Act
    model.setLink(nil)
    let exported = model.document.exportMarkdown()

    // Assert
    let expected = """
      x [y][a]

      [a]: https://example.org/
      """
    #expect(exported == expected)
  }

  @Test func exportMarkdown_SetLinkNewURLOnSingleReference_InlinesOnlyTargetedLink() {
    // Arrange
    let source = """
      [x][a] [y][a]

      [a]: https://example.org/
      """
    let model = EditorModel(markdown: source)
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 0, offset: 1))

    // Act
    model.setLink("https://other.example/")
    let exported = model.document.exportMarkdown()

    // Assert
    let expected = """
      [x](https://other.example/) [y][a]

      [a]: https://example.org/
      """
    #expect(exported == expected)
  }

  @Test func exportMarkdown_DeleteDefinitionAndUndo_FallsBackToInlineThenRestoresReference() {
    // Arrange
    let source = """
      [資料][a] を読む

      [a]: https://example.org/ "参考"
      """
    let model = EditorModel(markdown: source)
    let firstLineLength = model.document.paragraphs[0].content.length
    model.setCaret(TextPosition(paragraph: 0, offset: firstLineLength))
    model.insert("。")
    let definitionLength = model.document.paragraphs[2].content.length
    model.select(
      anchor: TextPosition(paragraph: 2, offset: 0),
      head: TextPosition(paragraph: 2, offset: definitionLength))

    // Act
    model.deleteBackward()
    let afterDelete = model.document.exportMarkdown()
    model.undo()
    let afterUndo = model.document.exportMarkdown()

    // Assert
    let expectedAfterDelete = "[資料](https://example.org/ \"参考\") を読む。\n\n"
    let expectedAfterUndo = """
      [資料][a] を読む。

      [a]: https://example.org/ "参考"
      """
    #expect(afterDelete == expectedAfterDelete)
    #expect(afterUndo == expectedAfterUndo)
  }

  @Test func exportMarkdown_SplitAndJoinLineWithReferenceLinks_PreservesReferences() {
    // Arrange
    let source = """
      [x][a] と [y][b]

      [a]: https://example.org/a
      [b]: https://example.org/b
      """
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 0, offset: 4))

    // Act
    model.newline()
    let afterSplit = model.document.exportMarkdown()
    model.deleteBackward()
    let afterJoin = model.document.exportMarkdown()

    // Assert
    let expectedAfterSplit = """
      [x][a] と 
      [y][b]

      [a]: https://example.org/a
      [b]: https://example.org/b
      """
    #expect(afterSplit == expectedAfterSplit)
    #expect(afterJoin == source)
  }

  @Test func exportMarkdown_ToggleBoldOnReferenceLink_PreservesReferenceLink() {
    // Arrange
    let source = """
      [資料][a] を読む

      [a]: https://example.org/
      """
    let model = EditorModel(markdown: source)
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 0, offset: 2))

    // Act
    model.toggle(.bold)
    let exported = model.document.exportMarkdown()

    // Assert
    let expected = """
      [**資料**][a] を読む

      [a]: https://example.org/
      """
    #expect(exported == expected)
  }

  @Test func importAndExport_TableCellReferenceLink_ResolvesAndPreservesOnSiblingCellEdit() {
    // Arrange
    let source = """
      | [見出し][h] | メモ |
      | --- | --- |
      | [資料][a] | 未編集 |

      [h]: https://example.org/header
      [a]: https://example.org/doc
      """
    let model = EditorModel(markdown: source)

    // Act
    let headerSpans = model.document.paragraphs[0].content.spans
    let rowSpans = model.document.paragraphs[2].content.spans
    let rowLength = model.document.paragraphs[2].content.length
    model.setCaret(TextPosition(paragraph: 2, offset: rowLength))
    model.insert("済み")
    let exported = model.document.exportMarkdown()

    // Assert
    #expect(headerSpans == [InlineSpan(0..<3, .link("https://example.org/header"))])
    #expect(rowSpans == [InlineSpan(0..<2, .link("https://example.org/doc"))])
    let expected = """
      | [見出し][h] | メモ |
      | --- | --- |
      | [資料][a] | 未編集済み |

      [h]: https://example.org/header
      [a]: https://example.org/doc
      """
    #expect(exported == expected)
  }

  @Test
  func exportMarkdown_UpdatingDefinitionURLAndTitle_PreservesReferenceSyntaxAndFollowsNewTarget() {
    // Arrange
    let source = """
      [x][a] [y][b] [z](https://example.org/old)
      別段落の [資料][a]

      [a]: https://example.org/old
      [b]: https://example.org/old
      """
    let model = EditorModel(markdown: source)
    let defLength = model.document.paragraphs[3].content.length
    model.select(
      anchor: TextPosition(paragraph: 3, offset: 0),
      head: TextPosition(paragraph: 3, offset: defLength))

    // Act
    model.insert("[a]: https://example.org/new \"新タイトル\"")
    let exported = model.document.exportMarkdown()
    let reloaded = EditorModel(markdown: exported)

    // Assert
    let expected = """
      [x][a] [y][b] [z](https://example.org/old)
      別段落の [資料][a]

      [a]: https://example.org/new "新タイトル"
      [b]: https://example.org/old
      """
    #expect(exported == expected)
    #expect(
      reloaded.document.paragraphs[0].content.spans == [
        InlineSpan(0..<1, .link("https://example.org/new", title: "新タイトル")),
        InlineSpan(2..<3, .link("https://example.org/old")),
        InlineSpan(4..<5, .link("https://example.org/old")),
      ])
    #expect(
      reloaded.document.paragraphs[1].content.spans == [
        InlineSpan(5..<7, .link("https://example.org/new", title: "新タイトル"))
      ])
  }

  @Test func exportMarkdown_EditingBothReferenceLineAndDefinitionURL_PreservesReferenceSyntax() {
    // Arrange
    let source = """
      [資料][a] を読む

      [a]: https://example.org/old
      """
    let model = EditorModel(markdown: source)
    let lineLength = model.document.paragraphs[0].content.length
    model.setCaret(TextPosition(paragraph: 0, offset: lineLength))
    model.insert("。")
    let defLength = model.document.paragraphs[2].content.length
    model.select(
      anchor: TextPosition(paragraph: 2, offset: 0),
      head: TextPosition(paragraph: 2, offset: defLength))

    // Act
    model.insert("[a]: https://example.org/new")
    let exported = model.document.exportMarkdown()

    // Assert
    let expected = """
      [資料][a] を読む。

      [a]: https://example.org/new
      """
    #expect(exported == expected)
  }

  @Test(arguments: [
    ("__重要__ です", "__重要__ です。"),
    ("_大事_ です", "_大事_ です。"),
    ("~旧~ です", "~旧~ です。"),
    ("``code`` です", "``code`` です。"),
    ("___強調___ です", "___強調___ です。"),
  ])
  func exportMarkdown_AppendingPeriodOnStyledLine_PreservesOriginalInlineDelimiters(
    source: String, expected: String
  ) {
    // Arrange
    let model = EditorModel(markdown: source)
    let lineLength = model.document.paragraphs[0].content.length
    model.setCaret(TextPosition(paragraph: 0, offset: lineLength))

    // Act
    model.insert("。")
    let exported = model.document.exportMarkdown()

    // Assert
    #expect(exported == expected)
  }

  @Test func exportMarkdown_CombinedDelimitersAndReferenceLinkOnEditedLine_PreservesAllSyntax() {
    // Arrange
    let source = """
      __重要__ _大事_ ~旧~ ``code`` [資料][a]

      [a]: https://example.org/
      """
    let model = EditorModel(markdown: source)
    let lineLength = model.document.paragraphs[0].content.length
    model.setCaret(TextPosition(paragraph: 0, offset: lineLength))

    // Act
    model.insert("。")
    let exported = model.document.exportMarkdown()

    // Assert
    let expected = """
      __重要__ _大事_ ~旧~ ``code`` [資料][a]。

      [a]: https://example.org/
      """
    #expect(exported == expected)
  }

  @Test func exportMarkdown_UnderscoreItalicBecomingIntraword_FallsBackToAsterisk() {
    // Arrange
    let model = EditorModel(markdown: "_foo_ bar")
    model.setCaret(TextPosition(paragraph: 0, offset: 4))

    // Act
    model.deleteBackward()
    let exported = model.document.exportMarkdown()

    // Assert
    #expect(exported == "*foo*bar")
  }

  @Test func exportMarkdown_TableRowWithInlineDelimiters_PreservesDelimitersOnSiblingCellEdit() {
    // Arrange
    let source = """
      | 項目 | 値 |
      | --- | --- |
      | __重要__ と _大事_ | 旧 |
      """
    let model = EditorModel(markdown: source)
    let rowLength = model.document.paragraphs[2].content.length
    model.setCaret(TextPosition(paragraph: 2, offset: rowLength))

    // Act
    model.insert("値")
    let exported = model.document.exportMarkdown()

    // Assert
    let expected = """
      | 項目 | 値 |
      | --- | --- |
      | __重要__ と _大事_ | 旧値 |
      """
    #expect(exported == expected)
  }

  @Test func exportMarkdown_ToggleBoldOffAndOn_ResetsUnderscoreDelimiterToDefault() {
    // Arrange
    let model = EditorModel(markdown: "__重要__ です")
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 0, offset: 2))

    // Act
    model.toggle(.bold)
    model.toggle(.bold)
    let exported = model.document.exportMarkdown()

    // Assert
    #expect(exported == "**重要** です")
  }

  @Test(arguments: [
    ("[資料][a] を読む\n\n[a]: /old", "[a]: /new", "[資料](/new) を読む\n\n"),
    ("[a][] を読む\n\n[a]: /old", "[a]: /new", "[a](/new) を読む\n\n"),
    ("[a] を読む\n\n[a]: /old", "[a]: /new", "[a](/new) を読む\n\n"),
    ("[資料][A] を読む\n\n[a]: /old", "[a]: /new", "[資料](/new) を読む\n\n"),
  ])
  func liveReResolution_UpdatingThenDeletingDefinition_UpdatesModelAndExportsLatestResolvedURL(
    source: String, replacementDefinition: String, expectedAfterDelete: String
  ) {
    // Arrange
    let model = EditorModel(markdown: source)
    let defLength = model.document.paragraphs[2].content.length
    model.select(
      anchor: TextPosition(paragraph: 2, offset: 0),
      head: TextPosition(paragraph: 2, offset: defLength))

    // Act
    let depthBefore = model.history.depth
    model.insert(replacementDefinition)
    model.setCaret(TextPosition(paragraph: 0, offset: 1))
    let depthAfterUpdate = model.history.depth
    let selectedAfterUpdate = model.selectedLinkURL
    let styleAfterUpdate = model.document.paragraphs[0].content.spans.first?.style
    _ = model.document.exportMarkdown()
    let selectedAfterExport = model.selectedLinkURL

    let updatedDefLength = model.document.paragraphs[2].content.length
    model.select(
      anchor: TextPosition(paragraph: 2, offset: 0),
      head: TextPosition(paragraph: 2, offset: updatedDefLength))
    model.deleteBackward()
    let exportedAfterDelete = model.document.exportMarkdown()
    model.setCaret(TextPosition(paragraph: 0, offset: 1))
    let selectedAfterDelete = model.selectedLinkURL

    // Assert
    #expect(depthAfterUpdate == depthBefore + 1)
    #expect(selectedAfterUpdate == "/new")
    #expect(styleAfterUpdate == .link("/new"))
    #expect(selectedAfterExport == "/new")
    #expect(exportedAfterDelete == expectedAfterDelete)
    #expect(selectedAfterDelete == "/new")
  }

  @Test(arguments: [
    (
      "[a]: /new \"旧タイトル\"",
      "/new",
      "旧タイトル" as String?
    ),
    (
      "[a]: /old \"新タイトル\"",
      "/old",
      "新タイトル" as String?
    ),
    (
      "[a]: /new \"新タイトル\"",
      "/new",
      "新タイトル" as String?
    ),
    (
      "[a]: /new",
      "/new",
      nil as String?
    ),
  ])
  func liveReResolution_URLAndTitleChanges_TrackAcrossSaveUndoRedoAndReload(
    replacement: String, expectedURL: String, expectedTitle: String?
  ) {
    // Arrange
    let source = """
      [資料][a] を読む

      [a]: /old "旧タイトル"
      """
    let model = EditorModel(markdown: source)
    let defLength = model.document.paragraphs[2].content.length
    model.select(
      anchor: TextPosition(paragraph: 2, offset: 0),
      head: TextPosition(paragraph: 2, offset: defLength))

    // Act
    let depthBefore = model.history.depth
    model.insert(replacement)
    model.setCaret(TextPosition(paragraph: 0, offset: 1))
    let depthAfter = model.history.depth
    let selectedBeforeSave = model.selectedLinkURL
    let spansBeforeSave = model.document.paragraphs[0].content.spans

    let exported = model.document.exportMarkdown()
    let selectedAfterExport = model.selectedLinkURL
    let spansAfterExport = model.document.paragraphs[0].content.spans
    let reloaded = EditorModel(markdown: exported)
    reloaded.setCaret(TextPosition(paragraph: 0, offset: 1))
    let selectedAfterReload = reloaded.selectedLinkURL
    let spansAfterReload = reloaded.document.paragraphs[0].content.spans

    model.undo()
    model.setCaret(TextPosition(paragraph: 0, offset: 1))
    let selectedAfterUndo = model.selectedLinkURL
    let spansAfterUndo = model.document.paragraphs[0].content.spans

    model.redo()
    model.setCaret(TextPosition(paragraph: 0, offset: 1))
    let selectedAfterRedo = model.selectedLinkURL
    let spansAfterRedo = model.document.paragraphs[0].content.spans

    // Assert
    let expectedSpans = [InlineSpan(0..<2, .link(expectedURL, title: expectedTitle))]
    let originalSpans = [InlineSpan(0..<2, .link("/old", title: "旧タイトル"))]
    #expect(depthAfter == depthBefore + 1)
    #expect(selectedBeforeSave == expectedURL)
    #expect(spansBeforeSave == expectedSpans)
    #expect(selectedAfterExport == expectedURL)
    #expect(spansAfterExport == expectedSpans)
    #expect(selectedAfterReload == expectedURL)
    #expect(spansAfterReload == expectedSpans)
    #expect(selectedAfterUndo == "/old")
    #expect(spansAfterUndo == originalSpans)
    #expect(selectedAfterRedo == expectedURL)
    #expect(spansAfterRedo == expectedSpans)
  }

  @Test
  func liveReResolution_SameLabelAcrossParagraphsAndTable_DoesNotAffectSameURLOtherLabelOrInline() {
    // Arrange
    let source = """
      [x][a] [a][] [a] [y][b] [z](/old)
      別段落の [資料][A]

      | [表資料][a] | [表別][b] |
      | --- | --- |
      | [a][] | [直](/old) |

      [a]: /old "旧A"
      [b]: /old "旧B"
      """
    let model = EditorModel(markdown: source)
    let defIndex = 7
    let defLength = model.document.paragraphs[defIndex].content.length
    model.select(
      anchor: TextPosition(paragraph: defIndex, offset: 0),
      head: TextPosition(paragraph: defIndex, offset: defLength))

    // Act
    model.insert("[a]: /new \"新A\"")
    let exported = model.document.exportMarkdown()

    // Assert
    #expect(
      model.document.paragraphs[0].content.spans == [
        InlineSpan(0..<1, .link("/new", title: "新A")),
        InlineSpan(2..<3, .link("/new", title: "新A")),
        InlineSpan(4..<5, .link("/new", title: "新A")),
        InlineSpan(6..<7, .link("/old", title: "旧B")),
        InlineSpan(8..<9, .link("/old")),
      ])
    #expect(
      model.document.paragraphs[1].content.spans == [
        InlineSpan(5..<7, .link("/new", title: "新A"))
      ])
    #expect(
      model.document.paragraphs[3].content.spans == [
        InlineSpan(0..<3, .link("/new", title: "新A")),
        InlineSpan(4..<6, .link("/old", title: "旧B")),
      ])
    #expect(
      model.document.paragraphs[5].content.spans == [
        InlineSpan(0..<1, .link("/new", title: "新A")),
        InlineSpan(2..<3, .link("/old")),
      ])
    let expected = """
      [x][a] [a][] [a] [y][b] [z](/old)
      別段落の [資料][A]

      | [表資料][a] | [表別][b] |
      | --- | --- |
      | [a][] | [直](/old) |

      [a]: /new "新A"
      [b]: /old "旧B"
      """
    #expect(exported == expected)
  }

  @Test func liveReResolution_DeleteUndoReAddAndDuplicateHeadRemoval_FollowsActiveDefinition() {
    // Arrange
    let source = """
      [資料][a] を読む

      [a]: /first "一"
      [a]: /second "二"
      """
    let model = EditorModel(markdown: source)

    // Act
    model.setCaret(TextPosition(paragraph: 0, offset: 1))
    let initialURL = model.selectedLinkURL

    let firstDefLen = model.document.paragraphs[2].content.length
    model.select(
      anchor: TextPosition(paragraph: 2, offset: 0),
      head: TextPosition(paragraph: 2, offset: firstDefLen))
    model.deleteBackward()
    model.setCaret(TextPosition(paragraph: 0, offset: 1))
    let urlAfterHeadDelete = model.selectedLinkURL
    let spansAfterHeadDelete = model.document.paragraphs[0].content.spans

    model.undo()
    model.setCaret(TextPosition(paragraph: 0, offset: 1))
    let urlAfterHeadUndo = model.selectedLinkURL
    let spansAfterHeadUndo = model.document.paragraphs[0].content.spans

    let updatedFirstLen = model.document.paragraphs[2].content.length
    model.select(
      anchor: TextPosition(paragraph: 2, offset: 0),
      head: TextPosition(paragraph: 2, offset: updatedFirstLen))
    model.insert("[a]: /updated \"更新\"")
    model.select(
      anchor: TextPosition(paragraph: 2, offset: 0),
      head: TextPosition(paragraph: 3, offset: model.document.paragraphs[3].content.length))
    model.deleteBackward()
    let exportedWhenDeleted = model.document.exportMarkdown()
    model.setCaret(TextPosition(paragraph: 0, offset: 1))
    let urlWhenDeleted = model.selectedLinkURL

    model.undo()
    let exportedAfterDeleteUndo = model.document.exportMarkdown()
    model.setCaret(TextPosition(paragraph: 0, offset: 1))
    let urlAfterDeleteUndo = model.selectedLinkURL

    model.redo()
    model.setCaret(TextPosition(paragraph: 2, offset: 0))
    model.insert("[a]: /readded \"再追加\"")
    model.setCaret(TextPosition(paragraph: 0, offset: 1))
    let urlAfterReAdd = model.selectedLinkURL
    let spansAfterReAdd = model.document.paragraphs[0].content.spans
    let exportedAfterReAdd = model.document.exportMarkdown()

    // Assert
    #expect(initialURL == "/first")
    #expect(urlAfterHeadDelete == "/second")
    #expect(spansAfterHeadDelete == [InlineSpan(0..<2, .link("/second", title: "二"))])
    #expect(urlAfterHeadUndo == "/first")
    #expect(spansAfterHeadUndo == [InlineSpan(0..<2, .link("/first", title: "一"))])
    #expect(exportedWhenDeleted == "[資料](/updated \"更新\") を読む\n\n")
    #expect(urlWhenDeleted == "/updated")
    #expect(
      exportedAfterDeleteUndo == """
        [資料][a] を読む

        [a]: /updated "更新"
        [a]: /second "二"
        """)
    #expect(urlAfterDeleteUndo == "/updated")
    #expect(urlAfterReAdd == "/readded")
    #expect(spansAfterReAdd == [InlineSpan(0..<2, .link("/readded", title: "再追加"))])
    #expect(
      exportedAfterReAdd == """
        [資料][a] を読む

        [a]: /readded "再追加"
        """)
  }

  @Test func liveReResolution_PeriodAppendAndDefinitionUpdateInBothOrders_StayConsistent() {
    // Arrange
    let source = """
      [資料][a] を読む

      [a]: /old
      """
    let model1 = EditorModel(markdown: source)
    let model2 = EditorModel(markdown: source)

    // Act
    let len1 = model1.document.paragraphs[0].content.length
    model1.setCaret(TextPosition(paragraph: 0, offset: len1))
    model1.insert("。")
    let defLen1 = model1.document.paragraphs[2].content.length
    model1.select(
      anchor: TextPosition(paragraph: 2, offset: 0),
      head: TextPosition(paragraph: 2, offset: defLen1))
    model1.insert("[a]: /new \"T\"")
    model1.setCaret(TextPosition(paragraph: 0, offset: 1))

    let defLen2 = model2.document.paragraphs[2].content.length
    model2.select(
      anchor: TextPosition(paragraph: 2, offset: 0),
      head: TextPosition(paragraph: 2, offset: defLen2))
    model2.insert("[a]: /new \"T\"")
    let len2 = model2.document.paragraphs[0].content.length
    model2.setCaret(TextPosition(paragraph: 0, offset: len2))
    model2.insert("。")
    model2.setCaret(TextPosition(paragraph: 0, offset: 1))

    // Assert
    #expect(model1.selectedLinkURL == "/new")
    #expect(
      model1.document.paragraphs[0].content.spans == [
        InlineSpan(0..<2, .link("/new", title: "T"))
      ])
    #expect(model2.selectedLinkURL == "/new")
    #expect(
      model2.document.paragraphs[0].content.spans == [
        InlineSpan(0..<2, .link("/new", title: "T"))
      ])
    #expect(model1.document.exportMarkdown() == model2.document.exportMarkdown())
  }

  @Test func liveReResolution_CodeFenceOrParagraphContinuationDefinition_IsIgnored() {
    // Arrange
    let source = """
      [資料][a] を読む

      ```
      [a]: /inside-fence
      ```

      通常段落の続き
      [a]: /lazy-continuation

      [a]: /real
      """
    let model = EditorModel(markdown: source)
    let lastIndex = model.document.count - 1
    let lastLen = model.document.paragraphs[lastIndex].content.length
    model.select(
      anchor: TextPosition(paragraph: lastIndex, offset: 0),
      head: TextPosition(paragraph: lastIndex, offset: lastLen))

    // Act
    model.insert("[a]: /updated")
    model.setCaret(TextPosition(paragraph: 0, offset: 1))

    // Assert
    #expect(model.selectedLinkURL == "/updated")
  }

  @Test
  func liveReResolution_EditingInlineCodeExample_PreservesFallbackTargetAcrossUndoRedoAndReload() {
    // Arrange
    let source = """
      [資料][a]

      `[a]: /fake`

      [a]: /fallback "元"
      """
    let model = EditorModel(markdown: source)
    let codeLineLen = model.document.paragraphs[2].content.length
    model.setCaret(TextPosition(paragraph: 2, offset: codeLineLen))

    // Act
    model.insert(" ")
    model.setCaret(TextPosition(paragraph: 0, offset: 1))
    let urlAfterEdit = model.selectedLinkURL
    let spansAfterEdit = model.document.paragraphs[0].content.spans
    let exportedAfterEdit = model.document.exportMarkdown()
    let reloadedAfterEdit = EditorModel(markdown: exportedAfterEdit)
    reloadedAfterEdit.setCaret(TextPosition(paragraph: 0, offset: 1))

    model.undo()
    model.setCaret(TextPosition(paragraph: 0, offset: 1))
    let urlAfterUndo = model.selectedLinkURL
    let spansAfterUndo = model.document.paragraphs[0].content.spans

    model.redo()
    model.setCaret(TextPosition(paragraph: 0, offset: 1))
    let urlAfterRedo = model.selectedLinkURL
    let spansAfterRedo = model.document.paragraphs[0].content.spans

    // Assert
    let expectedSpans = [InlineSpan(0..<2, .link("/fallback", title: "元"))]
    #expect(urlAfterEdit == "/fallback")
    #expect(spansAfterEdit == expectedSpans)
    #expect(reloadedAfterEdit.selectedLinkURL == "/fallback")
    #expect(reloadedAfterEdit.document.paragraphs[0].content.spans == expectedSpans)
    #expect(urlAfterUndo == "/fallback")
    #expect(spansAfterUndo == expectedSpans)
    #expect(urlAfterRedo == "/fallback")
    #expect(spansAfterRedo == expectedSpans)
  }

  @Test func liveReResolution_EditingDefinitionWithAsterisksOrStyledFake_MatchesExportAndReload() {
    // Arrange
    let source = """
      [資料][a]

      **[a]: /bold-fake**

      > `[a]: /quote-code-fake`

      [a]: /a*x*y "強調記号"
      [a]: /second "二番目"
      """
    let model = EditorModel(markdown: source)

    // Act
    let boldLen = model.document.paragraphs[2].content.length
    model.setCaret(TextPosition(paragraph: 2, offset: boldLen))
    model.insert(" ")
    let quoteCodeLen = model.document.paragraphs[4].content.length
    model.setCaret(TextPosition(paragraph: 4, offset: quoteCodeLen))
    model.insert(" ")
    let defLen = model.document.paragraphs[6].content.length
    model.setCaret(TextPosition(paragraph: 6, offset: defLen))
    model.insert(" ")

    model.setCaret(TextPosition(paragraph: 0, offset: 1))
    let urlAfterAppend = model.selectedLinkURL
    let spansAfterAppend = model.document.paragraphs[0].content.spans
    let exported = model.document.exportMarkdown()
    let reloaded = EditorModel(markdown: exported)
    reloaded.setCaret(TextPosition(paragraph: 0, offset: 1))

    let editedDefLen = model.document.paragraphs[6].content.length
    model.select(
      anchor: TextPosition(paragraph: 6, offset: 0),
      head: TextPosition(paragraph: 6, offset: editedDefLen))
    model.deleteBackward()
    model.setCaret(TextPosition(paragraph: 0, offset: 1))
    let urlAfterDeleteFirst = model.selectedLinkURL
    let spansAfterDeleteFirst = model.document.paragraphs[0].content.spans

    model.undo()
    model.setCaret(TextPosition(paragraph: 0, offset: 1))
    let urlAfterUndoDelete = model.selectedLinkURL

    // Assert
    let expectedSpans = [InlineSpan(0..<2, .link("/a*x*y", title: "強調記号"))]
    #expect(urlAfterAppend == "/a*x*y")
    #expect(spansAfterAppend == expectedSpans)
    #expect(reloaded.selectedLinkURL == "/a*x*y")
    #expect(reloaded.document.paragraphs[0].content.spans == expectedSpans)
    #expect(urlAfterDeleteFirst == "/second")
    #expect(spansAfterDeleteFirst == [InlineSpan(0..<2, .link("/second", title: "二番目"))])
    #expect(urlAfterUndoDelete == "/a*x*y")
  }

  @Test(arguments: [
    ("\\[a]: /fake", "\\[a]: /fake "),
    ("&#91;a]: /fake", "&#91;a]: /fake "),
  ])
  func exportAndLiveReResolution_EscapedOrEntityFakeDefinition_PreservesSyntaxAndFallbackTarget(
    fakeLine: String, expectedFakeLine: String
  ) {
    // Arrange
    let source = """
      [資料][a]

      \(fakeLine)

      [a]: /fallback
      """
    let model = EditorModel(markdown: source)
    let fakeLen = model.document.paragraphs[2].content.length
    model.setCaret(TextPosition(paragraph: 2, offset: fakeLen))

    // Act
    model.insert(" ")
    model.setCaret(TextPosition(paragraph: 0, offset: 1))
    let urlAfterEdit = model.selectedLinkURL
    let exported = model.document.exportMarkdown()
    let reloaded = EditorModel(markdown: exported)
    reloaded.setCaret(TextPosition(paragraph: 0, offset: 1))

    model.undo()
    let exportedAfterUndo = model.document.exportMarkdown()
    model.redo()
    let exportedAfterRedo = model.document.exportMarkdown()

    let realDefLen = model.document.paragraphs[4].content.length
    model.select(
      anchor: TextPosition(paragraph: 4, offset: 0),
      head: TextPosition(paragraph: 4, offset: realDefLen))
    model.insert("[a]: /real")
    model.setCaret(TextPosition(paragraph: 0, offset: 1))
    let urlAfterRealUpdate = model.selectedLinkURL

    // Assert
    let expectedExported = """
      [資料][a]

      \(expectedFakeLine)

      [a]: /fallback
      """
    #expect(urlAfterEdit == "/fallback")
    #expect(exported == expectedExported)
    #expect(reloaded.selectedLinkURL == "/fallback")
    #expect(exportedAfterUndo == source)
    #expect(exportedAfterRedo == expectedExported)
    #expect(urlAfterRealUpdate == "/real")
  }

  @Test(arguments: [
    ("\\[a]: /fake", "\\[a]: /fake "),
    ("&#91;a]: /fake", "&#91;a]: /fake "),
    ("> \\[a]: /fake", "> \\[a]: /fake "),
  ])
  func exportMarkdown_EscapedFakeDefinitionWithoutRealDefinition_DoesNotBecomeDefinition(
    fakeLine: String, expectedFakeLine: String
  ) {
    // Arrange
    let source = """
      [資料][a]

      \(fakeLine)
      """
    let model = EditorModel(markdown: source)
    let fakeLen = model.document.paragraphs[2].content.length
    model.setCaret(TextPosition(paragraph: 2, offset: fakeLen))

    // Act
    model.insert(" ")
    let exported = model.document.exportMarkdown()
    let reloaded = EditorModel(markdown: exported)

    // Assert
    let expected = """
      [資料][a]

      \(expectedFakeLine)
      """
    #expect(exported == expected)
    #expect(reloaded.document.paragraphs[0].content.spans.isEmpty)
  }

  @Test func exportMarkdown_EscapedFakeDefinitionMidLineEdit_PreservesLeadingEscape() {
    // Arrange
    let source = """
      [資料][a]

      \\[a]: /fake

      [a]: /fallback
      """
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 2, offset: 5))

    // Act
    model.insert("x")
    model.setCaret(TextPosition(paragraph: 0, offset: 1))
    let urlAfterEdit = model.selectedLinkURL
    let exported = model.document.exportMarkdown()
    let reloaded = EditorModel(markdown: exported)
    reloaded.setCaret(TextPosition(paragraph: 0, offset: 1))

    // Assert
    #expect(urlAfterEdit == "/fallback")
    #expect(
      exported == """
        [資料][a]

        \\[a]: x/fake

        [a]: /fallback
        """)
    #expect(reloaded.selectedLinkURL == "/fallback")
  }

  @Test(arguments: [
    ("[資料][a] [他][b] [直接](/direct)\n\n[a]: /old\n[b]: /keep", "[資料][a]"),
    ("[a][] [他][b] [直接](/direct)\n\n[a]: /old\n[b]: /keep", "[a][]"),
    ("[a] [他][b] [直接](/direct)\n\n[a]: /old\n[b]: /keep", "[a]"),
  ])
  func insertMarkdown_SingleAndMultiLinePaste_PreservesReferenceLinksAndLiveUpdates(
    source: String, expectedReferencePrefix: String
  ) {
    // Arrange
    let singleModel = EditorModel(markdown: source)
    let singleLen = singleModel.document.paragraphs[0].content.length
    singleModel.setCaret(TextPosition(paragraph: 0, offset: singleLen))

    let multiModel = EditorModel(markdown: source)
    let multiLen = multiModel.document.paragraphs[0].content.length
    multiModel.setCaret(TextPosition(paragraph: 0, offset: multiLen))

    // Act
    singleModel.insertMarkdown("。")
    let defLen1 = singleModel.document.paragraphs[2].content.length
    singleModel.select(
      anchor: TextPosition(paragraph: 2, offset: 0),
      head: TextPosition(paragraph: 2, offset: defLen1))
    singleModel.insert("[a]: /new")
    let singleExported = singleModel.document.exportMarkdown()
    let singleReloaded = EditorModel(markdown: singleExported)
    singleModel.setCaret(TextPosition(paragraph: 0, offset: 0))

    multiModel.insertMarkdown("。\nNext")
    let defIndex2 = 3
    let defLen2 = multiModel.document.paragraphs[defIndex2].content.length
    multiModel.select(
      anchor: TextPosition(paragraph: defIndex2, offset: 0),
      head: TextPosition(paragraph: defIndex2, offset: defLen2))
    multiModel.insert("[a]: /new")
    let multiExported = multiModel.document.exportMarkdown()
    let multiReloaded = EditorModel(markdown: multiExported)
    multiModel.setCaret(TextPosition(paragraph: 0, offset: 0))

    // Assert
    #expect(singleModel.document.paragraphs[0].content.linkReferences.count == 2)
    #expect(singleModel.selectedLinkURL == "/new")
    #expect(
      singleExported == """
        \(expectedReferencePrefix) [他][b] [直接](/direct)。

        [a]: /new
        [b]: /keep
        """)
    #expect(singleReloaded.document.exportMarkdown() == singleExported)

    #expect(multiModel.document.paragraphs[0].content.linkReferences.count == 2)
    #expect(multiModel.selectedLinkURL == "/new")
    #expect(
      multiExported == """
        \(expectedReferencePrefix) [他][b] [直接](/direct)。
        Next

        [a]: /new
        [b]: /keep
        """)
    #expect(multiReloaded.document.exportMarkdown() == multiExported)
  }

  @Test(arguments: [
    ("**追加** ", "**追加** "),
    ("https://example.com ", "https://example.com "),
    ("[続き](/add) ", "[続き](/add) "),
  ])
  func inputRules_TypingFormattedTextOnReferenceLine_PreservesReferenceLinksAndLiveUpdates(
    typed: String, expectedSuffix: String
  ) {
    // Arrange
    let source = """
      [資料][a] を読む

      [a]: /old
      """
    let model = EditorModel(markdown: source)
    let len = model.document.paragraphs[0].content.length
    model.setCaret(TextPosition(paragraph: 0, offset: len))

    // Act
    model.insert(" ")
    for ch in typed {
      model.insert(String(ch))
    }
    let refsAfterTyping = model.document.paragraphs[0].content.linkReferences.count
    let defLen = model.document.paragraphs[2].content.length
    model.select(
      anchor: TextPosition(paragraph: 2, offset: 0),
      head: TextPosition(paragraph: 2, offset: defLen))
    model.insert("[a]: /new")
    model.setCaret(TextPosition(paragraph: 0, offset: 1))
    let urlAfterDefUpdate = model.selectedLinkURL
    let exported = model.document.exportMarkdown()
    let reloaded = EditorModel(markdown: exported)
    reloaded.setCaret(TextPosition(paragraph: 0, offset: 1))

    model.undo()
    model.setCaret(TextPosition(paragraph: 0, offset: 1))
    let urlAfterUndo = model.selectedLinkURL
    model.redo()
    model.setCaret(TextPosition(paragraph: 0, offset: 1))
    let urlAfterRedo = model.selectedLinkURL

    // Assert
    #expect(refsAfterTyping == 1)
    #expect(urlAfterDefUpdate == "/new")
    #expect(
      exported == """
        [資料][a] を読む \(expectedSuffix)

        [a]: /new
        """)
    #expect(reloaded.selectedLinkURL == "/new")
    #expect(urlAfterUndo == "/old")
    #expect(urlAfterRedo == "/new")
  }

  @Test
  func liveReResolution_BlankLineAndQuoteAndCodeTransitionsBeforeDefinition_MatchExportReload() {
    // Arrange
    let source = """
      [資料][a]

      通常段落
      [a]: /lazy

      [a]: /fallback
      """
    let model = EditorModel(markdown: source)

    // Act
    let prevLen = model.document.paragraphs[2].content.length
    model.select(
      anchor: TextPosition(paragraph: 2, offset: 0),
      head: TextPosition(paragraph: 2, offset: prevLen))
    model.deleteBackward()
    model.setCaret(TextPosition(paragraph: 0, offset: 1))
    let urlWhenBlanked = model.selectedLinkURL
    let reloadedWhenBlanked = EditorModel(markdown: model.document.exportMarkdown())
    reloadedWhenBlanked.setCaret(TextPosition(paragraph: 0, offset: 1))

    model.undo()
    model.setCaret(TextPosition(paragraph: 0, offset: 1))
    let urlAfterUndo = model.selectedLinkURL
    let reloadedAfterUndo = EditorModel(markdown: model.document.exportMarkdown())
    reloadedAfterUndo.setCaret(TextPosition(paragraph: 0, offset: 1))

    model.redo()
    model.setCaret(TextPosition(paragraph: 0, offset: 1))
    let urlAfterRedo = model.selectedLinkURL

    model.setCaret(TextPosition(paragraph: 2, offset: 0))
    model.insert("再開")
    model.setCaret(TextPosition(paragraph: 0, offset: 1))
    let urlWhenResumed = model.selectedLinkURL
    let reloadedWhenResumed = EditorModel(markdown: model.document.exportMarkdown())
    reloadedWhenResumed.setCaret(TextPosition(paragraph: 0, offset: 1))

    // Assert
    #expect(urlWhenBlanked == "/lazy")
    #expect(reloadedWhenBlanked.selectedLinkURL == "/lazy")
    #expect(urlAfterUndo == "/fallback")
    #expect(reloadedAfterUndo.selectedLinkURL == "/fallback")
    #expect(urlAfterRedo == "/lazy")
    #expect(urlWhenResumed == "/fallback")
    #expect(reloadedWhenResumed.selectedLinkURL == "/fallback")
  }
}
