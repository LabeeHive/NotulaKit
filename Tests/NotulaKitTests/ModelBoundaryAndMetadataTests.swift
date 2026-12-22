import Foundation
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct ModelBoundaryAndMetadataTests {
  // MARK: - Tests

  @Test func apply_InsertParagraphBeforeFirstWithBOM_TransfersBOMAndRestoresOnUndoRedo() {
    // Arrange
    let source = "\u{FEFF}first\nsecond"
    let model = EditorModel(markdown: source)
    let newID = model.document.allocateID()
    let inserted = ParagraphItem(id: newID, content: LineContent("inserted"))

    // Act
    let applied = model.run(
      [.insertParagraphs(afterID: nil, items: [inserted])],
      origin: .command,
      caretAfter: ModelPosition(id: newID, offset: 0))
    let afterInsertBOMs = model.document.paragraphs.map(\.content.hasLeadingBOM)
    let afterInsertExport = model.document.exportMarkdown()

    model.undo()
    let afterUndoBOMs = model.document.paragraphs.map(\.content.hasLeadingBOM)
    let afterUndoExport = model.document.exportMarkdown()

    model.redo()
    let afterRedoBOMs = model.document.paragraphs.map(\.content.hasLeadingBOM)
    let afterRedoExport = model.document.exportMarkdown()

    // Assert
    #expect(applied != nil)
    #expect(afterInsertBOMs == [true, false, false])
    #expect(afterInsertExport == "\u{FEFF}inserted\nfirst\nsecond")
    #expect(afterUndoBOMs == [true, false])
    #expect(afterUndoExport == source)
    #expect(afterRedoBOMs == [true, false, false])
    #expect(afterRedoExport == "\u{FEFF}inserted\nfirst\nsecond")
  }

  @Test func apply_RemoveFirstParagraphWithBOM_TransfersBOMToNextAndRestoresOnUndoRedo() {
    // Arrange
    let source = "\u{FEFF}first\nsecond\nthird"
    let model = EditorModel(markdown: source)
    let firstID = model.document.paragraphs[0].id

    // Act
    let applied = model.run(
      [.removeParagraphs(ids: [firstID])],
      origin: .command,
      caretAfter: ModelPosition(id: model.document.paragraphs[1].id, offset: 0))
    let afterRemoveBOMs = model.document.paragraphs.map(\.content.hasLeadingBOM)
    let afterRemoveExport = model.document.exportMarkdown()

    model.undo()
    let afterUndoBOMs = model.document.paragraphs.map(\.content.hasLeadingBOM)
    let afterUndoExport = model.document.exportMarkdown()

    model.redo()
    let afterRedoBOMs = model.document.paragraphs.map(\.content.hasLeadingBOM)
    let afterRedoExport = model.document.exportMarkdown()

    // Assert
    #expect(applied != nil)
    #expect(afterRemoveBOMs == [true, false])
    #expect(afterRemoveExport == "\u{FEFF}second\nthird")
    #expect(afterUndoBOMs == [true, false, false])
    #expect(afterUndoExport == source)
    #expect(afterRedoBOMs == [true, false])
    #expect(afterRedoExport == "\u{FEFF}second\nthird")
  }

  @Test(arguments: [
    Origin.input, Origin.ime, Origin.paste, Origin.cut, Origin.command, Origin.inputRule,
  ])
  func apply_SetContentClearingBOMOnFirstParagraph_PreservesBOMAcrossEditingOrigins(
    origin: Origin
  ) throws {
    // Arrange
    let document = NoteDocument(markdown: "\u{FEFF}original\nsecond")
    let firstID = document.paragraphs[0].id

    // Act
    let applied = try document.apply(
      TransactionSpecification(
        operations: [.setContent(id: firstID, content: LineContent("replaced"))],
        origin: origin))
    let afterEditBOM = document.paragraphs[0].content.hasLeadingBOM
    let afterEditExport = document.exportMarkdown()

    try document.apply(TransactionSpecification(operations: applied.inverse, origin: .undo))
    let afterUndoBOM = document.paragraphs[0].content.hasLeadingBOM
    let afterUndoExport = document.exportMarkdown()

    try document.apply(
      TransactionSpecification(operations: applied.specification.operations, origin: .redo))
    let afterRedoBOM = document.paragraphs[0].content.hasLeadingBOM
    let afterRedoExport = document.exportMarkdown()

    // Assert
    #expect(afterEditBOM)
    #expect(afterEditExport == "\u{FEFF}replaced\nsecond")
    #expect(afterUndoBOM)
    #expect(afterUndoExport == "\u{FEFF}original\nsecond")
    #expect(afterRedoBOM)
    #expect(afterRedoExport == "\u{FEFF}replaced\nsecond")
  }

  @Test func apply_StrayBOMOnNonFirstParagraph_ClearedAndRestoredOnUndo() throws {
    // Arrange
    let document = NoteDocument(markdown: "alpha\nbeta")
    let secondID = document.paragraphs[1].id
    var stray = LineContent("beta updated")
    stray.hasLeadingBOM = true
    var inserted = LineContent("gamma")
    inserted.hasLeadingBOM = true
    let insertedID = document.allocateID()

    // Act
    let applied = try document.apply(
      TransactionSpecification(
        operations: [
          .setContent(id: secondID, content: stray),
          .insertParagraphs(
            afterID: secondID, items: [ParagraphItem(id: insertedID, content: inserted)]),
        ],
        origin: .paste))
    let afterEditBOMs = document.paragraphs.map(\.content.hasLeadingBOM)

    try document.apply(TransactionSpecification(operations: applied.inverse, origin: .undo))
    let afterUndoBOMs = document.paragraphs.map(\.content.hasLeadingBOM)
    let afterUndoTexts = document.paragraphs.map(\.content.string)

    // Assert
    #expect(afterEditBOMs == [false, false, false])
    #expect(afterUndoBOMs == [false, false])
    #expect(afterUndoTexts == ["alpha", "beta"])
  }

  @Test func applyExternal_WhenTogglingLeadingBOM_UpdatesDocumentAndExport() {
    // Arrange
    let model = EditorModel(markdown: "\u{FEFF}hello\nworld")

    // Act
    let removed = model.applyExternal(markdown: "hello\nworld")
    let withoutBOM = model.document.paragraphs.map(\.content.hasLeadingBOM)
    let exportWithoutBOM = model.document.exportMarkdown()

    let added = model.applyExternal(markdown: "\u{FEFF}hello\nworld")
    let withBOM = model.document.paragraphs.map(\.content.hasLeadingBOM)
    let exportWithBOM = model.document.exportMarkdown()

    // Assert
    #expect(removed)
    #expect(withoutBOM == [false, false])
    #expect(exportWithoutBOM == "hello\nworld")
    #expect(added)
    #expect(withBOM == [true, false])
    #expect(exportWithBOM == "\u{FEFF}hello\nworld")
  }

  @Test func edit_RemovingFirstParagraphWithFixups_UndoAndRedoPreserveLeadingBOM() {
    // Arrange
    let source = "\u{FEFF}intro\n| A | B |\n| 1 | 2 |"
    let model = EditorModel(markdown: source)
    let firstID = model.document.paragraphs[0].id
    let secondID = model.document.paragraphs[1].id
    let orphanedDoc = NoteDocument(contents: [
      {
        var line = LineContent("intro")
        line.hasLeadingBOM = true
        return line
      }(),
      LineContent("A\tB", block: BlockStyle(kind: .tableHeader)),
      LineContent("1\t2", block: BlockStyle(kind: .tableRow)),
    ])
    let fixupModel = EditorModel(document: orphanedDoc, history: Live.makeHistory())
    let docFirstID = fixupModel.document.paragraphs[0].id

    // Act
    let applied = fixupModel.run(
      [.removeParagraphs(ids: [docFirstID])],
      origin: .command,
      caretAfter: ModelPosition(id: fixupModel.document.paragraphs[1].id, offset: 0))
    let afterEditBOMs = fixupModel.document.paragraphs.map(\.content.hasLeadingBOM)
    let afterEditKinds = fixupModel.document.paragraphs.map(\.content.block.kind)

    fixupModel.undo()
    let afterUndoBOMs = fixupModel.document.paragraphs.map(\.content.hasLeadingBOM)
    let afterUndoKinds = fixupModel.document.paragraphs.map(\.content.block.kind)

    fixupModel.redo()
    let afterRedoBOMs = fixupModel.document.paragraphs.map(\.content.hasLeadingBOM)
    let afterRedoKinds = fixupModel.document.paragraphs.map(\.content.block.kind)
    let tableSource = "\u{FEFF}| A | B |\n| --- | --- |\n| 1 | 2 |"
    let tableModel = EditorModel(markdown: tableSource)
    _ = tableModel.run(
      [.removeParagraphs(ids: [tableModel.document.paragraphs[0].id])],
      origin: .command,
      caretAfter: ModelPosition(id: tableModel.document.paragraphs[1].id, offset: 0))
    let tableAfterEditBOMs = tableModel.document.paragraphs.map(\.content.hasLeadingBOM)
    tableModel.undo()
    let tableAfterUndo = tableModel.document.exportMarkdown()
    tableModel.redo()
    let tableAfterRedoBOMs = tableModel.document.paragraphs.map(\.content.hasLeadingBOM)

    // Assert
    #expect(firstID != secondID)
    #expect(model.document.paragraphs[0].content.hasLeadingBOM)
    #expect(applied != nil)
    #expect(afterEditBOMs == [true, false])
    #expect(afterEditKinds == [.paragraph, .paragraph])
    #expect(afterUndoBOMs == [true, false, false])
    #expect(afterUndoKinds == [.paragraph, .tableHeader, .tableRow])
    #expect(afterRedoBOMs == [true, false])
    #expect(afterRedoKinds == [.paragraph, .paragraph])
    #expect(tableAfterEditBOMs == [true, false])
    #expect(tableAfterUndo == tableSource)
    #expect(tableAfterRedoBOMs == [true, false])
  }

  @Test func edit_TypingOnFirstParagraphWithBOM_PreservesHistoryCoalescing() {
    // Arrange
    let model = EditorModel(markdown: "\u{FEFF}a")
    model.setCaret(TextPosition(paragraph: 0, offset: 1))

    // Act
    model.insert("b")
    model.insert("c")
    let depth = model.history.depth
    let edited = model.document.exportMarkdown()
    model.undo()
    let undone = model.document.exportMarkdown()

    // Assert
    #expect(depth == 1)
    #expect(edited == "\u{FEFF}abc")
    #expect(undone == "\u{FEFF}a")
  }

  @Test func split_FinalLiteralContextAtAllOffsets_AssignsExpectedLiteralContextBOMAndLineEnding() {
    // Arrange
    var closing = LineContent("---")
    closing.literalContext = .final
    closing.hasLeadingBOM = true
    closing.originalLineEnding = .crlf

    var emptyClosing = LineContent("")
    emptyClosing.literalContext = .final
    emptyClosing.hasLeadingBOM = true
    emptyClosing.originalLineEnding = .cr

    var continuing = LineContent("abc")
    continuing.literalContext = .continuing
    continuing.hasLeadingBOM = true
    continuing.originalLineEnding = .crlf

    // Act
    let (endHead, endTail) = closing.split(at: 3, tailBlock: .paragraph)
    let (startHead, startTail) = closing.split(at: 0, tailBlock: .paragraph)
    let (midHead, midTail) = closing.split(at: 1, tailBlock: .paragraph)
    let (emptyHead, emptyTail) = emptyClosing.split(at: 0, tailBlock: .paragraph)
    let (contHead, contTail) = continuing.split(at: 3, tailBlock: .paragraph)

    // Assert
    #expect(endHead.string == "---")
    #expect(endTail.string == "")
    #expect(endHead.literalContext == .final)
    #expect(endTail.literalContext == .none)
    #expect(endHead.hasLeadingBOM)
    #expect(!endTail.hasLeadingBOM)
    #expect(endHead.originalLineEnding == nil)
    #expect(endTail.originalLineEnding == .crlf)

    #expect(startHead.string == "")
    #expect(startTail.string == "---")
    #expect(startHead.literalContext == .continuing)
    #expect(startTail.literalContext == .final)
    #expect(startHead.hasLeadingBOM)
    #expect(!startTail.hasLeadingBOM)
    #expect(startHead.originalLineEnding == nil)
    #expect(startTail.originalLineEnding == .crlf)

    #expect(midHead.string == "-")
    #expect(midTail.string == "--")
    #expect(midHead.literalContext == .continuing)
    #expect(midTail.literalContext == .final)
    #expect(midHead.hasLeadingBOM)
    #expect(!midTail.hasLeadingBOM)

    #expect(emptyHead.literalContext == .final)
    #expect(emptyTail.literalContext == .none)
    #expect(emptyHead.hasLeadingBOM)
    #expect(!emptyTail.hasLeadingBOM)
    #expect(emptyTail.originalLineEnding == .cr)

    #expect(contHead.literalContext == .continuing)
    #expect(contTail.literalContext == .continuing)
  }

  @Test(arguments: [
    ("---\ntitle: note\n---", 2),
    ("$$\na_1 + b_2\n$$", 2),
    ("<pre>\n*raw*\n</pre>", 2),
    ("<!--\n*raw*\n-->", 2),
    ("%%\n*raw*\n%%", 2),
  ])
  func split_AtEndOfFinalClosingLine_RestoresInputRulesAndMarkdownPaste(
    source: String, closingIndex: Int
  ) throws {
    // Arrange
    let document = NoteDocument(markdown: source)
    let closingParagraph = document.paragraphs[closingIndex]
    let newID = document.allocateID()

    // Act
    try document.apply(
      TransactionSpecification(
        operations: [
          .split(id: closingParagraph.id, at: closingParagraph.length, newID: newID, parts: nil)
        ],
        origin: .input))

    let model = EditorModel(markdown: source)
    model.setCaret(
      TextPosition(
        paragraph: closingIndex, offset: model.document.paragraphs[closingIndex].length))
    model.newline()
    model.insert("#")
    model.insert(" ")
    model.insertMarkdown("**bold**")

    // Assert
    #expect(document.paragraphs[closingIndex].content.literalContext == .final)
    #expect(document.paragraphs[closingIndex + 1].content.literalContext == .none)
    #expect(model.document.paragraphs[closingIndex].content.literalContext == .final)
    #expect(model.document.paragraphs[closingIndex + 1].content.literalContext == .none)
    #expect(model.document.paragraphs[closingIndex + 1].content.block.kind == .heading(level: 1))
    #expect(model.document.paragraphs[closingIndex + 1].content.string == "bold")
    #expect(
      model.document.paragraphs[closingIndex + 1].content.spans == [InlineSpan(0..<4, .bold)])
  }

  @Test func append_LiteralContextTransitions_MatchesExactStateMachine() {
    // Arrange
    let cases:
      [(
        LinePreservation.LiteralContext,
        LinePreservation.LiteralContext,
        LinePreservation.LiteralContext
      )] = [
        (.none, .none, .none),
        (.none, .continuing, .none),
        (.none, .final, .none),
        (.continuing, .none, .none),
        (.continuing, .continuing, .continuing),
        (.continuing, .final, .final),
        (.final, .none, .none),
        (.final, .continuing, .continuing),
        (.final, .final, .final),
      ]

    // Act & Assert
    for (lhsContext, rhsContext, expected) in cases {
      var lhs = LineContent("a")
      lhs.literalContext = lhsContext
      var rhs = LineContent("b")
      rhs.literalContext = rhsContext
      lhs.append(rhs)
      #expect(lhs.literalContext == expected)
    }
    let model = EditorModel(markdown: "$$\nx\n$$\nafter")
    model.setCaret(TextPosition(paragraph: 2, offset: 2))
    model.deleteForward()
    #expect(model.document.paragraphs[2].content.string == "$$after")
    #expect(model.document.paragraphs[2].content.literalContext == .none)
  }

  @Test(arguments: [
    LinePreservation.LiteralContext.continuing,
    LinePreservation.LiteralContext.final,
  ])
  func togglingAndRemoving_WithLiteralContext_PreservesMetadata(
    context: LinePreservation.LiteralContext
  ) {
    // Arrange
    var line = LineContent("hello world", spans: [InlineSpan(0..<5, .bold)])
    line.literalContext = context
    line.hasLeadingBOM = true
    line.originalLineEnding = .crlf

    // Act
    let toggled = line.toggling(.italic, in: 6..<11)
    let removed = toggled.removing(in: 0..<5, where: { $0 == .bold })

    // Assert
    #expect(toggled.literalContext == context)
    #expect(toggled.hasLeadingBOM)
    #expect(toggled.originalLineEnding == .crlf)
    #expect(removed.literalContext == context)
    #expect(removed.hasLeadingBOM)
    #expect(removed.originalLineEnding == .crlf)
  }

  @Test func hasSameOriginal_WhenMetadataDiffers_DetectsMismatch() {
    // Arrange
    let base = LineContent(
      rawText: Array("item".utf16), rawSpans: [], block: .paragraph,
      original: "item", lineEnding: .lf, hasLeadingBOM: false,
      originalQuote: 0, originalLeadingSpaces: 2, originalContentColumn: 4,
      originalParagraphIndent: 2, literalContext: .none)
    let diffQuote = LineContent(
      rawText: Array("item".utf16), rawSpans: [], block: .paragraph,
      original: "item", lineEnding: .lf, hasLeadingBOM: false,
      originalQuote: 1, originalLeadingSpaces: 2, originalContentColumn: 4,
      originalParagraphIndent: 2, literalContext: .none)
    let diffSpaces = LineContent(
      rawText: Array("item".utf16), rawSpans: [], block: .paragraph,
      original: "item", lineEnding: .lf, hasLeadingBOM: false,
      originalQuote: 0, originalLeadingSpaces: 4, originalContentColumn: 4,
      originalParagraphIndent: 2, literalContext: .none)
    let diffColumn = LineContent(
      rawText: Array("item".utf16), rawSpans: [], block: .paragraph,
      original: "item", lineEnding: .lf, hasLeadingBOM: false,
      originalQuote: 0, originalLeadingSpaces: 2, originalContentColumn: 6,
      originalParagraphIndent: 2, literalContext: .none)
    let diffIndent = LineContent(
      rawText: Array("item".utf16), rawSpans: [], block: .paragraph,
      original: "item", lineEnding: .lf, hasLeadingBOM: false,
      originalQuote: 0, originalLeadingSpaces: 2, originalContentColumn: 4,
      originalParagraphIndent: 3, literalContext: .none)

    // Act
    let document = NoteDocument(contents: [base])
    let ops = Edits.diffOperations(document, contents: [diffColumn])

    // Assert
    #expect(base.hasSameOriginal(as: base))
    #expect(!base.hasSameOriginal(as: diffQuote))
    #expect(!base.hasSameOriginal(as: diffSpaces))
    #expect(!base.hasSameOriginal(as: diffColumn))
    #expect(!base.hasSameOriginal(as: diffIndent))
    #expect(ops.count == 1)
  }

  @Test
  func insertPlain_MultiLineInQuotedParagraphWithStyles_PreservesQuoteAndAppliesStylesToMiddle()
    throws
  {
    // Arrange
    let document = NoteDocument(markdown: "> Hello world")
    let id = document.paragraphs[0].id

    // Act
    let result = Edits.insertPlain(
      document, at: ModelPosition(id: id, offset: 6), "A\nB\n\nC", styles: [.bold])
    try document.apply(TransactionSpecification(operations: result.operations, origin: .paste))

    // Assert
    #expect(document.count == 4)
    #expect(document.paragraphs.map(\.content.string) == ["Hello A", "B", "", "Cworld"])
    #expect(document.paragraphs.map(\.content.block.quote) == [1, 1, 1, 1])
    #expect(document.paragraphs[0].content.spans == [InlineSpan(6..<7, .bold)])
    #expect(document.paragraphs[1].content.spans == [InlineSpan(0..<1, .bold)])
    #expect(document.paragraphs[2].content.spans.isEmpty)
    #expect(document.paragraphs[3].content.spans == [InlineSpan(0..<1, .bold)])
  }

  @Test func insertPlain_MultiLineInQuotedFenceAndCode_KeepsMiddleLinesAsCodeWithSameQuote() throws
  {
    // Arrange
    let fenceDoc = NoteDocument(markdown: "> ```swift\n> body\n> ```")
    let fenceID = fenceDoc.paragraphs[0].id
    let codeDoc = NoteDocument(markdown: ">     first")
    let codeID = codeDoc.paragraphs[0].id

    // Act
    let fenceResult = Edits.insertPlain(
      fenceDoc, at: ModelPosition(id: fenceID, offset: 5), "1\nmid\n2", styles: [.bold])
    try fenceDoc.apply(TransactionSpecification(operations: fenceResult.operations, origin: .paste))

    let codeResult = Edits.insertPlain(
      codeDoc, at: ModelPosition(id: codeID, offset: 5), "1\nmid\n2", styles: [.bold])
    try codeDoc.apply(TransactionSpecification(operations: codeResult.operations, origin: .paste))

    // Assert
    #expect(fenceDoc.paragraphs[1].content.block == BlockStyle(kind: .code, quote: 1))
    #expect(fenceDoc.paragraphs[1].content.string == "mid")
    #expect(fenceDoc.paragraphs[1].content.spans.isEmpty)
    #expect(fenceDoc.paragraphs[2].content.block == BlockStyle(kind: .code, quote: 1))

    #expect(codeDoc.paragraphs[1].content.block == BlockStyle(kind: .code, quote: 1))
    #expect(codeDoc.paragraphs[1].content.string == "mid")
    #expect(codeDoc.paragraphs[1].content.spans.isEmpty)
    #expect(codeDoc.paragraphs[2].content.block == BlockStyle(kind: .code, quote: 1))
  }

  @Test func insertPlain_MultiLineOnFinalLiteralLine_EndVsMidSetsExactLiteralContext() throws {
    // Arrange
    let endDoc = NoteDocument(markdown: "$$\na\n$$")
    let endID = endDoc.paragraphs[2].id
    let midDoc = NoteDocument(markdown: "$$\na\n$$")
    let midID = midDoc.paragraphs[2].id

    // Act
    let endResult = Edits.insertPlain(
      endDoc, at: ModelPosition(id: endID, offset: 2), "x\ny\nz", styles: nil)
    try endDoc.apply(TransactionSpecification(operations: endResult.operations, origin: .paste))

    let midResult = Edits.insertPlain(
      midDoc, at: ModelPosition(id: midID, offset: 1), "x\ny\nz", styles: nil)
    try midDoc.apply(TransactionSpecification(operations: midResult.operations, origin: .paste))

    // Assert
    #expect(endDoc.paragraphs[2].content.literalContext == .final)
    #expect(endDoc.paragraphs[3].content.literalContext == .none)
    #expect(endDoc.paragraphs[4].content.literalContext == .none)

    #expect(midDoc.paragraphs[2].content.literalContext == .continuing)
    #expect(midDoc.paragraphs[3].content.literalContext == .continuing)
    #expect(midDoc.paragraphs[4].content.literalContext == .final)
  }

  @Test func insertLines_WithForeignLineEndingsAndBOM_SanitizesInBothDirections() {
    // Arrange
    let crlfModel = EditorModel(markdown: "one\r\ntwo")
    crlfModel.setCaret(TextPosition(paragraph: 0, offset: 3))

    let lfModel = EditorModel(markdown: "one\ntwo")
    lfModel.setCaret(TextPosition(paragraph: 0, offset: 3))

    let bomCrlfModel = EditorModel(markdown: "\u{FEFF}one\r\ntwo")
    bomCrlfModel.setCaret(TextPosition(paragraph: 0, offset: 0))

    // Act
    crlfModel.insertMarkdown("\u{FEFF}alpha\nbeta")
    let crlfExport = crlfModel.document.exportMarkdown()
    let crlfBOMs = crlfModel.document.paragraphs.map(\.content.hasLeadingBOM)

    lfModel.insertMarkdown("\u{FEFF}alpha\r\nbeta")
    let lfExport = lfModel.document.exportMarkdown()
    let lfBOMs = lfModel.document.paragraphs.map(\.content.hasLeadingBOM)

    bomCrlfModel.insertMarkdown("pre\n\n---")
    let bomCrlfExport = bomCrlfModel.document.exportMarkdown()
    let bomCrlfBOMs = bomCrlfModel.document.paragraphs.map(\.content.hasLeadingBOM)

    // Assert
    #expect(crlfBOMs == [false, false, false])
    #expect(crlfExport == "onealpha\r\nbeta\r\ntwo")
    #expect(!crlfExport.contains("\u{FEFF}"))

    #expect(lfBOMs == [false, false, false])
    #expect(lfExport == "onealpha\nbeta\ntwo")
    #expect(!lfExport.contains("\r"))
    #expect(!lfExport.contains("\u{FEFF}"))

    #expect(bomCrlfBOMs == [true, false, false, false, false])
    #expect(bomCrlfExport == "\u{FEFF}pre\r\n\r\n---\r\none\r\ntwo")
  }

  @Test(arguments: [0, 6, 11])
  func insertLines_IndentedCodeIntoFormattedParagraph_SplitsBoundaryAndPreservesBoldSpan(
    offset: Int
  ) {
    // Arrange
    let source = "hello **world**"
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 0, offset: offset))

    // Act
    model.insertMarkdown("    let x = 1")
    let contents = model.document.contents
    let depth = model.history.depth
    model.undo()
    let undone = model.document.exportMarkdown()

    // Assert
    #expect(depth == 1)
    #expect(undone == source)
    #expect(contents.contains { $0.block.kind == .code && $0.string == "let x = 1" })
    #expect(
      contents.contains { line in
        line.block.kind == .paragraph && line.string.contains("world")
          && line.spans.contains { $0.style == .bold }
      })
  }

  @Test func insertLines_IndentedCodeIntoEmptyParagraph_AdoptsCodeBlock() {
    // Arrange
    let model = EditorModel(markdown: "")

    // Act
    model.insertMarkdown("    let x = 1")

    // Assert
    #expect(model.document.count == 1)
    #expect(model.document.paragraphs[0].content.block.kind == .code)
    #expect(model.document.paragraphs[0].content.string == "let x = 1")
  }

  @Test(arguments: [0, 6, 11])
  func insertLines_ProtectedLiteralBlockIntoFormattedParagraph_PreservesLiteralContextAndSpans(
    offset: Int
  ) throws {
    // Arrange
    let source = "hello **world**"
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 0, offset: offset))

    // Act
    model.insertMarkdown("$$\na_1\n$$")
    let contents = model.document.contents
    let depth = model.history.depth
    model.undo()
    let undone = model.document.exportMarkdown()

    // Assert
    #expect(depth == 1)
    #expect(undone == source)
    let mathStart = try #require(
      contents.firstIndex { $0.string == "$$" && $0.literalContext == .continuing })
    #expect(contents[mathStart + 1].string == "a_1")
    #expect(contents[mathStart + 1].literalContext == .continuing)
    #expect(contents[mathStart + 2].string == "$$")
    #expect(contents[mathStart + 2].literalContext == .final)
    #expect(
      contents.contains { line in
        line.literalContext == .none && line.string.contains("world")
          && line.spans.contains { $0.style == .bold }
      })
  }

  @Test func insertLines_ProtectedLiteralBlockIntoEmptyParagraph_PreservesLiteralContext() {
    // Arrange
    let multiModel = EditorModel(markdown: "")
    let singleModel = EditorModel(markdown: "")

    // Act
    multiModel.insertMarkdown("$$\na_1\n$$")
    singleModel.insertMarkdown("<pre>raw</pre>")

    // Assert
    #expect(
      multiModel.document.paragraphs.map(\.content.literalContext) == [
        .continuing, .continuing, .final,
      ])
    #expect(singleModel.document.paragraphs.map(\.content.literalContext) == [.final])
  }

  @Test(arguments: [
    ("> ", 0, "> [!NOTE]\n> body"),
    ("> ", 0, "> [!TIP] Custom Title\n> body"),
    ("> hello world", 0, "> [!NOTE]\n> body"),
    ("> hello world", 6, "> [!NOTE]\n> body"),
    ("> hello world", 11, "> [!NOTE]\n> body"),
  ])
  func insertLines_AlertIntoQuotedParagraph_NeverProducesNestedAlertAndRoundTrips(
    destination: String, offset: Int, pasted: String
  ) {
    // Arrange
    let model = EditorModel(markdown: destination)
    model.setCaret(TextPosition(paragraph: 0, offset: offset))

    // Act
    model.insertMarkdown(pasted)
    let contents = model.document.contents
    let exported = model.document.exportMarkdown()
    let reopened = NoteDocument(markdown: exported).contents
    let depth = model.history.depth
    model.undo()
    let undone = model.document.exportMarkdown()

    // Assert
    #expect(depth == 1)
    #expect(undone == destination)
    #expect(contents.allSatisfy { !($0.block.kind.isAlert && $0.block.quote >= 2) })
    #expect(RoundTrip.problems(model: contents, exported: exported).isEmpty)
    #expect(reopened.filter { !$0.isEmpty } == contents.filter { !$0.isEmpty })
  }

  @Test func deleteRange_CrossParagraphFromBlockOnlyStarts_PreservesQuoteBOMAndPreventsSpill() {
    // Arrange
    let ruleSource = "\u{FEFF}> ---\n> hello"
    let ruleModel = EditorModel(markdown: ruleSource)
    ruleModel.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 1, offset: 2))

    let adapters: [any AttachmentSyntaxAdapterProtocol] = [GFMAttachmentSyntaxAdapter()]
    let attachmentImported = MarkdownCodec.importMarkdown(
      "\u{FEFF}> ![img](a.png)\n> hello", attachmentAdapters: adapters)
    let attachmentDoc = NoteDocument(
      contents: attachmentImported.lines,
      lineEnding: attachmentImported.lineEnding,
      syntaxAdapter: MarkdownDocumentSyntaxAdapter())
    let attachmentModel = EditorModel(document: attachmentDoc, history: Live.makeHistory())
    attachmentModel.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 1, offset: 2))

    let alertSource = "\u{FEFF}> [!NOTE]\n> hello"
    let alertModel = EditorModel(markdown: alertSource)
    alertModel.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 1, offset: 2))

    let tableSource = "| A | B |\n| --- | --- |\n| 1 | 2 |"
    let tableModel = EditorModel(markdown: tableSource)
    tableModel.select(
      anchor: TextPosition(paragraph: 1, offset: 0),
      head: TextPosition(paragraph: 2, offset: 1))

    let fenceSource = "> ```\n> code\n> ```\n> after"
    let fenceModel = EditorModel(markdown: fenceSource)
    fenceModel.select(
      anchor: TextPosition(paragraph: 2, offset: 0),
      head: TextPosition(paragraph: 3, offset: 2))

    // Act
    ruleModel.deleteSelection()
    let ruleAfter = ruleModel.document.contents
    let ruleBOM = ruleModel.document.paragraphs[0].content.hasLeadingBOM
    ruleModel.undo()

    attachmentModel.deleteSelection()
    let attachmentAfter = attachmentModel.document.contents
    let attachmentBOM = attachmentModel.document.paragraphs[0].content.hasLeadingBOM
    attachmentModel.undo()

    alertModel.deleteSelection()
    let alertAfter = alertModel.document.contents
    let alertBOM = alertModel.document.paragraphs[0].content.hasLeadingBOM
    alertModel.undo()

    tableModel.deleteSelection()
    let tableAfter = tableModel.document.contents
    tableModel.undo()

    fenceModel.deleteSelection()
    let fenceAfter = fenceModel.document.contents
    fenceModel.undo()

    // Assert
    #expect(ruleAfter.count == 1)
    #expect(ruleAfter[0].block == BlockStyle(kind: .paragraph, quote: 1))
    #expect(ruleAfter[0].string == "llo")
    #expect(ruleBOM)
    #expect(ruleModel.document.exportMarkdown() == ruleSource)

    #expect(attachmentAfter.count == 1)
    #expect(attachmentAfter[0].block == BlockStyle(kind: .paragraph, quote: 1))
    #expect(attachmentAfter[0].string == "llo")
    #expect(attachmentBOM)
    #expect(attachmentModel.document.paragraphs[0].content.block.kind.isAttachment)

    #expect(alertAfter.count == 1)
    #expect(alertAfter[0].block == BlockStyle(kind: .paragraph, quote: 1))
    #expect(alertAfter[0].string == "llo")
    #expect(alertBOM)
    #expect(alertModel.document.exportMarkdown() == alertSource)

    #expect(tableAfter.count == 2)
    #expect(tableAfter.allSatisfy { $0.block.kind == .paragraph })
    #expect(tableModel.document.exportMarkdown() == tableSource)

    #expect(fenceAfter.count == 3)
    #expect(fenceAfter.map(\.block.quote) == [1, 1, 1])
    #expect(fenceAfter[2].block.kind == .code)
    #expect(fenceAfter[2].string == "ter")
    #expect(fenceModel.document.exportMarkdown() == fenceSource)
  }

  @Test func fixups_AllRewriteBranches_PreserveBOMLineEndingAndSpilledAnnotations() throws {
    // Arrange
    var orphanedFence = LineContent("swift", block: BlockStyle(kind: .fence(marker: "```")))
    orphanedFence.hasLeadingBOM = true
    orphanedFence.originalLineEnding = .crlf
    let fenceDoc = NoteDocument(contents: [orphanedFence, LineContent("plain")])

    var blankCode = LineContent("  ", block: BlockStyle(kind: .code))
    blankCode.hasLeadingBOM = true
    blankCode.originalLineEnding = .crlf
    let blankCodeDoc = NoteDocument(contents: [blankCode, LineContent("after")])

    let link = InlineStyle.link("https://example.com", title: nil)
    var richAlert = LineContent(
      rawText: Array("bold link &amp;".utf16),
      rawSpans: [InlineSpan(0..<4, .bold), InlineSpan(5..<9, link)],
      linkReferences: [LinkReferenceAnnotation(5..<9, .full(rawLabel: "ref"))],
      inlineDelimiters: [InlineDelimiterAnnotation(0..<4, .boldUnderscore)],
      inlineSources: [InlineSourceAnnotation(10..<15, source: "&amp;")],
      inlineLinkFormats: [InlineLinkFormatAnnotation(5..<9, rawSuffix: "(<https://example.com>)")],
      block: BlockStyle(kind: .alert(.note), quote: 1),
      original: nil,
      lineEnding: .crlf,
      hasLeadingBOM: true)
    richAlert.hasLeadingBOM = true
    let alertDoc = NoteDocument(contents: [richAlert])

    var orphanedHeader = LineContent("A\tB", block: BlockStyle(kind: .tableHeader))
    orphanedHeader.hasLeadingBOM = true
    orphanedHeader.originalLineEnding = .crlf
    let plainTableDoc = NoteDocument(contents: [orphanedHeader])
    let markdownTableDoc = NoteDocument(
      contents: [orphanedHeader],
      lineEnding: .crlf,
      syntaxAdapter: MarkdownDocumentSyntaxAdapter())

    var headerLine = LineContent("A\tB", block: BlockStyle(kind: .tableHeader))
    headerLine.hasLeadingBOM = true
    headerLine.originalLineEnding = .crlf
    var badDelim = LineContent(
      "extra", block: BlockStyle(kind: .tableDelimiter(alignments: [.left])))
    badDelim.originalLineEnding = .crlf
    let delimDoc = NoteDocument(contents: [headerLine, badDelim])

    // Act
    let fenceFixups = StructureRules.fixups(fenceDoc)
    try fenceDoc.apply(TransactionSpecification(operations: fenceFixups, origin: .command))

    let blankCodeFixups = StructureRules.fixups(blankCodeDoc)
    try blankCodeDoc.apply(TransactionSpecification(operations: blankCodeFixups, origin: .command))

    let alertFixups = StructureRules.fixups(alertDoc)
    try alertDoc.apply(TransactionSpecification(operations: alertFixups, origin: .command))
    let spilled = alertDoc.paragraphs[1].content

    try plainTableDoc.apply(
      TransactionSpecification(
        operations: StructureRules.fixups(plainTableDoc), origin: .command))
    try markdownTableDoc.apply(
      TransactionSpecification(
        operations: StructureRules.fixups(markdownTableDoc), origin: .command))

    try delimDoc.apply(
      TransactionSpecification(operations: StructureRules.fixups(delimDoc), origin: .command))

    // Assert
    #expect(fenceDoc.paragraphs[0].content.block == .paragraph)
    #expect(fenceDoc.paragraphs[0].content.hasLeadingBOM)
    #expect(fenceDoc.paragraphs[0].content.originalLineEnding == .crlf)

    #expect(blankCodeDoc.paragraphs[0].content.block == .paragraph)
    #expect(blankCodeDoc.paragraphs[0].content.hasLeadingBOM)
    #expect(blankCodeDoc.paragraphs[0].content.originalLineEnding == .crlf)

    #expect(alertDoc.count == 2)
    #expect(alertDoc.paragraphs[0].content.block == BlockStyle(kind: .alert(.note), quote: 1))
    #expect(alertDoc.paragraphs[0].content.text.isEmpty)
    #expect(alertDoc.paragraphs[0].content.hasLeadingBOM)
    #expect(alertDoc.paragraphs[0].content.originalLineEnding == .crlf)
    #expect(spilled.block == BlockStyle(kind: .paragraph, quote: 1))
    #expect(!spilled.hasLeadingBOM)
    #expect(spilled.originalLineEnding == .crlf)
    #expect(spilled.literalContext == .none)
    #expect(spilled.spans == [InlineSpan(0..<4, .bold), InlineSpan(5..<9, link)])
    #expect(spilled.linkReferences == [LinkReferenceAnnotation(5..<9, .full(rawLabel: "ref"))])
    #expect(spilled.inlineDelimiters == [InlineDelimiterAnnotation(0..<4, .boldUnderscore)])
    #expect(spilled.inlineSources == [InlineSourceAnnotation(10..<15, source: "&amp;")])
    #expect(
      spilled.inlineLinkFormats == [
        InlineLinkFormatAnnotation(5..<9, rawSuffix: "(<https://example.com>)")
      ])

    #expect(plainTableDoc.paragraphs[0].content.hasLeadingBOM)
    #expect(plainTableDoc.paragraphs[0].content.originalLineEnding == .crlf)

    #expect(markdownTableDoc.paragraphs[0].content.hasLeadingBOM)
    #expect(markdownTableDoc.paragraphs[0].content.originalLineEnding == .crlf)

    #expect(delimDoc.count == 3)
    #expect(
      delimDoc.paragraphs[1].content.block.kind == .tableDelimiter(alignments: [.left, .none]))
    #expect(delimDoc.paragraphs[1].content.originalLineEnding == .crlf)
    #expect(delimDoc.paragraphs[2].content.string == "extra")
    #expect(delimDoc.paragraphs[2].content.originalLineEnding == .crlf)
    #expect(!delimDoc.paragraphs[2].content.hasLeadingBOM)
  }

  @Test func fixups_NestedListWithIndentedCodeAndContinuation_PreservesValidContinuations() throws {
    // Arrange
    let nestedSource = """
      - First
        - Nested

              indented code

          inner continuation

        outer continuation
      """
    let singleSource = """
      10. First

              indented code

          continuation
      """

    // Act
    let nestedModel = EditorModel(markdown: nestedSource)
    let nestedInitialFixups = StructureRules.fixups(nestedModel.document)
    nestedModel.setCaret(TextPosition(paragraph: 3, offset: 0))
    nestedModel.insert("x")
    let nestedEditedExport = nestedModel.document.exportMarkdown()
    let nestedReopened = NoteDocument(markdown: nestedEditedExport)

    let singleModel = EditorModel(markdown: singleSource)
    let singleInitialFixups = StructureRules.fixups(singleModel.document)
    singleModel.setCaret(TextPosition(paragraph: 2, offset: 0))
    singleModel.insert("x")
    let singleEditedExport = singleModel.document.exportMarkdown()
    let singleReopened = NoteDocument(markdown: singleEditedExport)

    let brokenListLines =
      MarkdownCodec.importMarkdown("100. item\n\n    top code").lines + [
        LineContent(
          "orphaned",
          block: BlockStyle(kind: .paragraph, depth: 0, isListContinuation: true))
      ]
    let brokenDoc = NoteDocument(contents: brokenListLines)
    let brokenFixups = StructureRules.fixups(brokenDoc)
    try brokenDoc.apply(TransactionSpecification(operations: brokenFixups, origin: .command))

    let partialLines =
      MarkdownCodec.importMarkdown(
        "10. outer\n\n    1000. inner\n\n        outer code"
      ).lines + [
        LineContent(
          "bad inner",
          block: BlockStyle(kind: .paragraph, depth: 1, isListContinuation: true)),
        LineContent(
          "valid outer",
          block: BlockStyle(kind: .paragraph, depth: 0, isListContinuation: true)),
      ]
    let partialDoc = NoteDocument(contents: partialLines)
    let partialFixups = StructureRules.fixups(partialDoc)
    try partialDoc.apply(TransactionSpecification(operations: partialFixups, origin: .command))

    // Assert
    #expect(nestedInitialFixups.isEmpty)
    #expect(StructureRules.fixups(nestedModel.document).isEmpty)
    #expect(nestedModel.document.paragraphs[5].content.block.isListContinuation)
    #expect(nestedModel.document.paragraphs[5].content.block.depth == 1)
    #expect(nestedModel.document.paragraphs[7].content.block.isListContinuation)
    #expect(nestedModel.document.paragraphs[7].content.block.depth == 0)
    #expect(nestedReopened.contents == nestedModel.document.contents)

    #expect(singleInitialFixups.isEmpty)
    #expect(StructureRules.fixups(singleModel.document).isEmpty)
    #expect(singleModel.document.paragraphs[4].content.block.isListContinuation)
    #expect(singleReopened.contents == singleModel.document.contents)

    #expect(!brokenFixups.isEmpty)
    let lastBrokenParagraph = try #require(brokenDoc.paragraphs.last)
    #expect(!lastBrokenParagraph.content.block.isListContinuation)

    #expect(!partialFixups.isEmpty)
    #expect(!partialDoc.paragraphs[5].content.block.isListContinuation)
    #expect(!partialDoc.paragraphs[6].content.block.isListContinuation)
  }

  @Test func fixups_PartiallyOutdentedCodeFollowedByOuterContinuation_KeepsOuterContinuation() {
    // Arrange
    let source = """
      10. outer

          1000. inner

              outer code

          outer continuation
      """
    let model = EditorModel(markdown: source)

    // Act
    let initialFixups = StructureRules.fixups(model.document)
    model.setCaret(TextPosition(paragraph: 4, offset: 0))
    model.insert("x")
    let exported = model.document.exportMarkdown()
    let reopened = NoteDocument(markdown: exported)

    // Assert
    #expect(initialFixups.isEmpty)
    #expect(StructureRules.fixups(model.document).isEmpty)
    #expect(model.document.paragraphs[6].content.block.isListContinuation)
    #expect(model.document.paragraphs[6].content.block.depth == 0)
    #expect(reopened.contents == model.document.contents)
  }

  @Test func fixups_OpenFence_NormalizesDeeperQuotesAndIgnoresMismatchedQuoteFence() throws {
    // Arrange
    var deepCode = LineContent("deep", block: BlockStyle(kind: .code, quote: 2))
    deepCode.originalLineEnding = .crlf
    var deepParagraph = LineContent("para", block: BlockStyle(kind: .paragraph, quote: 1))
    deepParagraph.originalLineEnding = .crlf
    var mismatchedFence = LineContent("", block: BlockStyle(kind: .fence(marker: "```"), quote: 1))
    mismatchedFence.originalLineEnding = .crlf

    let document = NoteDocument(contents: [
      LineContent("swift", block: BlockStyle(kind: .fence(marker: "```"), quote: 0)),
      deepCode,
      deepParagraph,
      mismatchedFence,
      LineContent("still code", block: BlockStyle(kind: .code, quote: 0)),
      LineContent("", block: BlockStyle(kind: .fence(marker: "```"), quote: 0)),
    ])

    let verbatimFenceDoc = NoteDocument(contents: [
      LineContent("swift", block: BlockStyle(kind: .fence(marker: "```"), quote: 0)),
      LineContent("code", block: BlockStyle(kind: .code, quote: 0)),
      LineContent("", block: BlockStyle(kind: .fence(marker: "```"), quote: 1)),
      LineContent("still code", block: BlockStyle(kind: .code, quote: 0)),
      LineContent("", block: BlockStyle(kind: .fence(marker: "```"), quote: 0)),
    ])
    let mismatchedNeedsFollowing = StructureRules.needsFollowingParagraph(
      verbatimFenceDoc.paragraphs[2], in: verbatimFenceDoc)
    let closingNeedsFollowing = StructureRules.needsFollowingParagraph(
      verbatimFenceDoc.paragraphs[4], in: verbatimFenceDoc)

    // Act
    let fixups = StructureRules.fixups(document)
    try document.apply(TransactionSpecification(operations: fixups, origin: .command))
    let secondPass = StructureRules.fixups(document)
    let exported = MarkdownCodec.exportMarkdown(document.contents)
    let reopened = NoteDocument(markdown: exported)

    // Assert
    #expect(!mismatchedNeedsFollowing)
    #expect(closingNeedsFollowing)
    #expect(secondPass.isEmpty)
    #expect(
      document.contents.map(\.block) == [
        BlockStyle(kind: .fence(marker: "```"), quote: 0),
        BlockStyle(kind: .code, quote: 0),
        BlockStyle(kind: .code, quote: 0),
        BlockStyle(kind: .code, quote: 0),
        BlockStyle(kind: .code, quote: 0),
        BlockStyle(kind: .fence(marker: "```"), quote: 0),
      ])
    #expect(document.paragraphs[1].content.originalLineEnding == .crlf)
    #expect(document.paragraphs[2].content.originalLineEnding == .crlf)
    #expect(document.paragraphs[3].content.originalLineEnding == .crlf)
    #expect(reopened.contents == document.contents)
  }
}
