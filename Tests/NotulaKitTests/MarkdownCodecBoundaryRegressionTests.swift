import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct MarkdownCodecBoundaryRegressionTests {
  // MARK: - Nested types

  private struct CustomAttachmentAdapter: AttachmentSyntaxAdapterProtocol {
    let syntaxID: String
    let prefix: String
    let suffix: String

    func parseBlock(_ units: [UInt16]) -> AttachmentReference? {
      let text = String(decoding: units, as: UTF16.self)
      guard text.hasPrefix(prefix), text.hasSuffix(suffix) else { return nil }
      let inner = String(text.dropFirst(prefix.count).dropLast(suffix.count))
      guard !inner.isEmpty else { return nil }
      return AttachmentReference(source: inner, alt: inner, syntaxID: syntaxID)
    }

    func printBlock(_ reference: AttachmentReference) -> [UInt16]? {
      guard reference.syntaxID == syntaxID else { return nil }
      return Array("\(prefix)\(reference.source)\(suffix)".utf16)
    }
  }

  // MARK: - Tests

  @Test(arguments: [
    "```\ncode\n```\n> [!NOTE]\n> body",
    "~~~\ncode\n~~~\n> [!TIP]\n> body",
    "    indented\n> [!WARNING]\n> body",
  ])
  func export_TopLevelCodeBlockFollowedByAlert_DoesNotInsertSpuriousBlankLine(source: String) {
    // Arrange
    let imported = MarkdownCodec.importMarkdown(source)
    let normalized = RoundTrip.stripped(imported.lines)

    // Act
    let preserved = MarkdownCodec.exportMarkdown(imported.lines, lineEnding: imported.lineEnding)
    let exported = MarkdownCodec.exportMarkdown(normalized)
    let reimported = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(preserved == source)
    #expect(exported == source)
    #expect(reimported == normalized)
  }

  @Test func export_QuotedCodeBlockDirectlyFollowedByAlert_InsertsSeparatorAndRoundTrips() {
    // Arrange
    let lines = [
      LineContent("", block: BlockStyle(kind: .fence(marker: "```"), quote: 1)),
      LineContent("code", block: BlockStyle(kind: .code, quote: 1)),
      LineContent("", block: BlockStyle(kind: .fence(marker: "```"), quote: 1)),
      LineContent("", block: BlockStyle(kind: .alert(.note), quote: 1)),
      LineContent("body", block: BlockStyle(kind: .paragraph, quote: 1)),
    ]

    // Act
    let exported = MarkdownCodec.exportMarkdown(lines)
    let reimported = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(exported == "> ```\n> code\n> ```\n\n> [!NOTE]\n> body")
    #expect(reimported.contains { $0.block == BlockStyle(kind: .alert(.note), quote: 1) })
    #expect(reimported.last == LineContent("body", block: BlockStyle(kind: .paragraph, quote: 1)))
    #expect(MarkdownCodec.exportMarkdown(reimported) == exported)
  }

  @Test func export_QuotedCodeBlockWithBlankBeforeAlert_IsByteIdentical() {
    // Arrange
    let source = "> ```\n> code\n> ```\n\n> [!NOTE]\n> body"
    let imported = MarkdownCodec.importMarkdown(source)

    // Act
    let exported = MarkdownCodec.exportMarkdown(imported.lines, lineEnding: imported.lineEnding)

    // Assert
    #expect(exported == source)
    #expect(imported.lines.contains { $0.block == BlockStyle(kind: .alert(.note), quote: 1) })
  }

  @Test func export_UnclosedTopLevelFenceFollowedByAlert_ClosesFenceWithoutExtraBlankLine() {
    // Arrange
    let lines = [
      LineContent("", block: BlockStyle(kind: .fence(marker: "```"), quote: 0)),
      LineContent("code", block: BlockStyle(kind: .code, quote: 0)),
      LineContent("", block: BlockStyle(kind: .alert(.important), quote: 1)),
      LineContent("body", block: BlockStyle(kind: .paragraph, quote: 1)),
    ]

    // Act
    let exported = MarkdownCodec.exportMarkdown(lines)
    let reimported = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(exported == "```\ncode\n```\n> [!IMPORTANT]\n> body")
    #expect(reimported[3].block == BlockStyle(kind: .alert(.important), quote: 1))
    #expect(reimported[4] == LineContent("body", block: BlockStyle(kind: .paragraph, quote: 1)))
  }

  @Test(arguments: [0, 1])
  func export_TableDirectlyFollowedByAttachmentInSameQuote_SeparatesSoAttachmentIsNotSwallowed(
    quote: Int
  ) {
    // Arrange
    let adapter = GFMAttachmentSyntaxAdapter()
    let attachment = AttachmentReference(source: "img.png", alt: "alt", syntaxID: adapter.syntaxID)
    let lines = [
      LineContent("a", block: BlockStyle(kind: .tableHeader, quote: quote)),
      LineContent("", block: BlockStyle(kind: .tableDelimiter(alignments: [.none]), quote: quote)),
      LineContent("1", block: BlockStyle(kind: .tableRow, quote: quote)),
      LineContent("", block: BlockStyle(kind: .attachment(attachment), quote: quote)),
    ]

    // Act
    let exported = MarkdownCodec.exportMarkdown(lines, attachmentAdapters: [adapter])
    let reimported = MarkdownCodec.importMarkdown(exported, attachmentAdapters: [adapter]).lines

    // Assert
    #expect(reimported.last?.block == BlockStyle(kind: .attachment(attachment), quote: quote))
    #expect(reimported.count == 5)
    #expect(reimported[3] == LineContent("", block: BlockStyle(kind: .paragraph, quote: quote)))
  }

  @Test func export_TableDirectlyFollowedByAttachmentInDifferentQuote_DoesNotInsertBlankLine() {
    // Arrange
    let adapter = GFMAttachmentSyntaxAdapter()
    let attachment = AttachmentReference(source: "img.png", alt: "alt", syntaxID: adapter.syntaxID)
    let lines = [
      LineContent("a", block: BlockStyle(kind: .tableHeader, quote: 0)),
      LineContent("", block: BlockStyle(kind: .tableDelimiter(alignments: [.none]), quote: 0)),
      LineContent("", block: BlockStyle(kind: .attachment(attachment), quote: 1)),
    ]

    // Act
    let exported = MarkdownCodec.exportMarkdown(lines, attachmentAdapters: [adapter])
    let reimported = MarkdownCodec.importMarkdown(exported, attachmentAdapters: [adapter]).lines

    // Assert
    #expect(reimported == lines)
  }

  @Test(arguments: [
    "| a |\n| - |\n   ",
    "| a |\n| - |\n\t",
    "| a |\n| - |\n ",
    "> | a |\n> | - |\n>   ",
  ])
  func export_TableFollowedByWhitespaceOnlyParagraph_DoesNotInsertSpuriousBlankLine(
    source: String
  ) {
    // Arrange
    let imported = MarkdownCodec.importMarkdown(source)
    let normalized = RoundTrip.stripped(imported.lines)

    // Act
    let preserved = MarkdownCodec.exportMarkdown(imported.lines, lineEnding: imported.lineEnding)
    let exported = MarkdownCodec.exportMarkdown(normalized)
    let reimported = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(preserved == source)
    #expect(reimported == normalized)
    #expect(reimported.count == 3)
    #expect(reimported[2].block.kind == .paragraph)
  }

  @Test func export_TableFollowedByCodeSpanWhitespaceParagraph_InsertsSeparator() {
    // Arrange
    let lines = [
      LineContent("a", block: BlockStyle(kind: .tableHeader)),
      LineContent("", block: BlockStyle(kind: .tableDelimiter(alignments: [.none]))),
      LineContent(" ", spans: [InlineSpan(0..<1, .code)], block: .paragraph),
    ]

    // Act
    let exported = MarkdownCodec.exportMarkdown(lines)
    let reimported = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(reimported.last == lines.last)
    #expect(reimported.last?.block.kind == .paragraph)
  }

  @Test(arguments: [
    "| a |\n| - |\n<textarea>\nhello\n</textarea>",
    "| a |\n| - |\n<TEXTAREA rows=\"2\">\nhello\n</TEXTAREA>",
    "| a |\n| - |\n<textarea>inline</textarea>",
  ])
  func importAndExport_TableFollowedByTextareaHTMLBlock_InterruptsTableCleanly(source: String) {
    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let preserved = MarkdownCodec.exportMarkdown(imported.lines, lineEnding: imported.lineEnding)
    let normalized = RoundTrip.stripped(imported.lines)
    let exported = MarkdownCodec.exportMarkdown(normalized)
    let reimported = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(imported.lines[2].block.kind == .paragraph)
    #expect(preserved == source)
    #expect(reimported == normalized)
  }

  @Test func startsInterruptingHTMLBlock_TextareaTagVariants_MatchesCommonMarkType1() {
    // Act
    let openingTag = BlockSyntax.startsInterruptingHTMLBlock(Array("<textarea>".utf16))
    let indentedUpperWithAttrs = BlockSyntax.startsInterruptingHTMLBlock(
      Array("   <TEXTAREA rows=2>".utf16))
    let trailingTab = BlockSyntax.startsInterruptingHTMLBlock(Array("<textarea\t".utf16))
    let bareTag = BlockSyntax.startsInterruptingHTMLBlock(Array("<textarea".utf16))
    let prefixCollision = BlockSyntax.startsInterruptingHTMLBlock(Array("<textareax>".utf16))
    let fourSpaceIndented = BlockSyntax.startsInterruptingHTMLBlock(
      Array("    <textarea>".utf16))

    // Assert
    #expect(openingTag)
    #expect(indentedUpperWithAttrs)
    #expect(trailingTab)
    #expect(bareTag)
    #expect(!prefixCollision)
    #expect(!fourSpaceIndented)
  }

  @Test func export_PromotedIndentedBacktickFenceWithDeepBodyFence_RoundTripsWithoutPrematureClose()
  {
    // Arrange
    let imported = MarkdownCodec.importMarkdown("  ```\n  body\n  ```")
    var lines = imported.lines
    lines[1] = LineContent(" ```", block: BlockStyle(kind: .code))
    lines.insert(LineContent("  ````", block: BlockStyle(kind: .code)), at: 2)

    // Act
    let exported = MarkdownCodec.exportMarkdown(lines)
    let reimported = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(reimported.count == 4)
    #expect(reimported[0].block.kind == .fence(marker: "`````"))
    #expect(reimported[1] == LineContent(" ```", block: BlockStyle(kind: .code)))
    #expect(reimported[2] == LineContent("  ````", block: BlockStyle(kind: .code)))
    #expect(reimported[3].block.kind == .fence(marker: "`````"))
  }

  @Test func export_PromotedIndentedTildeFenceWithDeepBodyFence_RoundTripsWithoutPrematureClose() {
    // Arrange
    let imported = MarkdownCodec.importMarkdown("  ~~~\n  body\n  ~~~")
    var lines = imported.lines
    lines[1] = LineContent(" ~~~", block: BlockStyle(kind: .code))
    lines.insert(LineContent("  ~~~~", block: BlockStyle(kind: .code)), at: 2)

    // Act
    let exported = MarkdownCodec.exportMarkdown(lines)
    let reimported = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(reimported.count == 4)
    #expect(reimported[0].block.kind == .fence(marker: "~~~~~"))
    #expect(reimported[1] == LineContent(" ~~~", block: BlockStyle(kind: .code)))
    #expect(reimported[2] == LineContent("  ~~~~", block: BlockStyle(kind: .code)))
    #expect(reimported[3].block.kind == .fence(marker: "~~~~~"))
  }

  @Test func export_PromotedQuotedIndentedFence_RoundTripsWithoutPrematureClose() {
    // Arrange
    let imported = MarkdownCodec.importMarkdown(">   ```\n>   body\n>   ```")
    var lines = imported.lines
    lines[1] = LineContent(" ```", block: BlockStyle(kind: .code, quote: 1))
    lines.insert(LineContent("  ````", block: BlockStyle(kind: .code, quote: 1)), at: 2)

    // Act
    let exported = MarkdownCodec.exportMarkdown(lines)
    let reimported = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(reimported.count == 4)
    #expect(reimported[0].block == BlockStyle(kind: .fence(marker: "`````"), quote: 1))
    #expect(reimported[1] == LineContent(" ```", block: BlockStyle(kind: .code, quote: 1)))
    #expect(reimported[2] == LineContent("  ````", block: BlockStyle(kind: .code, quote: 1)))
    #expect(reimported[3].block == BlockStyle(kind: .fence(marker: "`````"), quote: 1))
  }

  @Test func export_IndentedFenceUnpromotedWithFourSpaceCodeFenceLine_RemainsByteIdentical() {
    // Arrange
    let source = "  ```\n    ```\n  ```"
    let imported = MarkdownCodec.importMarkdown(source)

    // Act
    let exported = MarkdownCodec.exportMarkdown(imported.lines, lineEnding: imported.lineEnding)

    // Assert
    #expect(exported == source)
    #expect(imported.lines[1].string == "  ```")
  }

  @Test func export_MathOpenerFollowedByQuotedMathLineAndHeading_PreservesQuoteAndHeading() {
    // Arrange
    let lines = [
      LineContent("$$", block: BlockStyle(quote: 0)),
      LineContent("$$", block: BlockStyle(quote: 1)),
      LineContent("Title", block: BlockStyle(kind: .heading(level: 1), quote: 0)),
    ]

    // Act
    let exported = MarkdownCodec.exportMarkdown(lines)
    let reimported = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(reimported == lines, "exported:\n\(exported)")
  }

  @Test func export_MathOpenerWithNestedQuotedMathAndRealCloser_PreservesAllQuotes() {
    // Arrange
    let lines = [
      LineContent("$$", block: BlockStyle(quote: 0)),
      LineContent("$$", block: BlockStyle(quote: 1)),
      LineContent("$$", block: BlockStyle(quote: 0)),
    ]

    // Act
    let exported = MarkdownCodec.exportMarkdown(lines)
    let reimported = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(RoundTrip.problems(model: lines, exported: exported).isEmpty, "exported:\n\(exported)")
    let nonBlank = reimported.filter { !$0.isEmpty }
    #expect(nonBlank == lines, "exported:\n\(exported)")
  }

  @Test func export_MathOpenerWithHeadingBeforeClosingMath_DoesNotSwallowHeading() {
    // Arrange
    let lines = [
      LineContent("$$", block: BlockStyle(quote: 0)),
      LineContent("Title", block: BlockStyle(kind: .heading(level: 1), quote: 0)),
      LineContent("$$", block: BlockStyle(quote: 0)),
    ]

    // Act
    let exported = MarkdownCodec.exportMarkdown(lines)
    let reimported = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(reimported == lines, "exported:\n\(exported)")
  }

  @Test func export_ObsidianCommentOpenerWithQuotedCloserAndHeading_PreservesQuoteAndHeading() {
    // Arrange
    let lines = [
      LineContent("%%", block: BlockStyle(quote: 0)),
      LineContent("%%", block: BlockStyle(quote: 1)),
      LineContent("Title", block: BlockStyle(kind: .heading(level: 1), quote: 0)),
    ]

    // Act
    let exported = MarkdownCodec.exportMarkdown(lines)
    let reimported = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(reimported == lines, "exported:\n\(exported)")
  }

  @Test(arguments: ["<!--", "<pre>", "<script>", "<style>", "<textarea>", "<?xml", "<![CDATA["])
  func export_UnclosedOriginalProtectedOpenerBeforeHeading_EscapesOpenerSoHeadingSurvives(
    opener: String
  ) {
    // Arrange
    let closer: String
    switch opener {
    case "<!--": closer = "-->"
    case "<pre>": closer = "</pre>"
    case "<script>": closer = "</script>"
    case "<style>": closer = "</style>"
    case "<textarea>": closer = "</textarea>"
    case "<?xml": closer = "?>"
    default: closer = "]]>"
    }
    let imported = MarkdownCodec.importMarkdown("\(opener)\nhello\n\(closer)")
    var lines = Array(imported.lines.prefix(2))
    lines.append(LineContent("Heading", block: BlockStyle(kind: .heading(level: 1))))

    // Act
    let exported = MarkdownCodec.exportMarkdown(lines)
    let reimported = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(reimported.count == 3, "exported:\n\(exported)")
    #expect(reimported[0] == LineContent(opener))
    #expect(reimported[1] == LineContent("hello"))
    #expect(reimported[2] == LineContent("Heading", block: BlockStyle(kind: .heading(level: 1))))
  }

  @Test func export_UnclosedOriginalHTMLCommentBeforeStyledParagraph_EscapesOpener() {
    // Arrange
    let imported = MarkdownCodec.importMarkdown("<!--\nhello\n-->")
    var lines = Array(imported.lines.prefix(2))
    lines.append(LineContent("bold", spans: [InlineSpan(0..<4, .bold)]))

    // Act
    let exported = MarkdownCodec.exportMarkdown(lines)
    let reimported = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(reimported.count == 3, "exported:\n\(exported)")
    #expect(reimported[0] == LineContent("<!--"))
    #expect(reimported[2] == LineContent("bold", spans: [InlineSpan(0..<4, .bold)]))
  }

  @Test(arguments: [HardBreakKind.spaces, HardBreakKind.backslash])
  func export_UnclosedProtectedOpenerEscapeBranch_PreservesHardBreak(hardBreak: HardBreakKind) {
    // Arrange
    let lines = [
      LineContent("<!--", block: BlockStyle(kind: .paragraph, hardBreak: hardBreak)),
      LineContent("next"),
      LineContent("Heading", block: BlockStyle(kind: .heading(level: 1))),
    ]

    // Act
    let exported = MarkdownCodec.exportMarkdown(lines)
    let reimported = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(reimported == lines, "exported:\n\(exported)")
    #expect(reimported[0].block.hardBreak == hardBreak)
  }

  @Test(arguments: [HardBreakKind.spaces, HardBreakKind.backslash])
  func export_ProtectedOpenerWithHardBreakAndFollowingParagraph_PreservesHardBreak(
    hardBreak: HardBreakKind
  ) {
    // Arrange
    let lines = [
      LineContent("<div>", block: BlockStyle(kind: .paragraph, hardBreak: hardBreak)),
      LineContent("next"),
    ]

    // Act
    let exported = MarkdownCodec.exportMarkdown(lines)
    let reimported = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(reimported == lines, "exported:\n\(exported)")
    #expect(reimported[0].block.hardBreak == hardBreak)
  }

  @Test func export_HTMLUntilBlankFollowedByQuotedEmptyLineAndHeading_DoesNotSwallowHeading() {
    // Arrange
    let lines = [
      LineContent("<div>", block: BlockStyle(quote: 0)),
      LineContent("", block: BlockStyle(quote: 1)),
      LineContent("Title", block: BlockStyle(kind: .heading(level: 1), quote: 0)),
    ]

    // Act
    let exported = MarkdownCodec.exportMarkdown(lines)
    let reimported = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(reimported.last == LineContent("Title", block: BlockStyle(kind: .heading(level: 1))))
    #expect(reimported.contains { $0 == LineContent("", block: BlockStyle(quote: 1)) })
  }

  @Test(arguments: [
    LineContent("  Title", block: BlockStyle(kind: .heading(level: 1))),
    LineContent("\tTitle", block: BlockStyle(kind: .heading(level: 2))),
    LineContent("  Title  ", block: BlockStyle(kind: .heading(level: 3))),
    LineContent("  Title ##", block: BlockStyle(kind: .heading(level: 1))),
    LineContent("  Title ## ", block: BlockStyle(kind: .heading(level: 1))),
    LineContent(" ", block: BlockStyle(kind: .heading(level: 1))),
    LineContent("  ", block: BlockStyle(kind: .heading(level: 1))),
    LineContent("  foo", block: BlockStyle(kind: .bullet(marker: 0x2D, task: nil))),
    LineContent("   foo", block: BlockStyle(kind: .bullet(marker: 0x2A, task: nil))),
    LineContent("\tfoo", block: BlockStyle(kind: .bullet(marker: 0x2B, task: nil))),
    LineContent(" ", block: BlockStyle(kind: .bullet(marker: 0x2D, task: nil))),
    LineContent("  [ ] foo", block: BlockStyle(kind: .bullet(marker: 0x2D, task: nil))),
    LineContent("  foo", block: BlockStyle(kind: .ordered(number: 1, delimiter: 0x2E, task: nil))),
    LineContent("\tfoo", block: BlockStyle(kind: .ordered(number: 3, delimiter: 0x29, task: nil))),
    LineContent("  Title", block: BlockStyle(kind: .heading(level: 2), quote: 1)),
    LineContent("  foo", block: BlockStyle(kind: .bullet(marker: 0x2D, task: nil), quote: 1)),
  ])
  func export_LeadingWhitespaceInHeadingOrList_RoundTripsExactly(line: LineContent) {
    // Act
    let exported = MarkdownCodec.exportMarkdown([line])
    let reimported = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(reimported == [line], "exported: \(exported.debugDescription)")
  }

  @Test func export_NestedListWithLeadingWhitespaceAtFourSpaceIndent_RoundTripsExactly() {
    // Arrange
    let lines = [
      LineContent(
        "parent", block: BlockStyle(kind: .ordered(number: 10, delimiter: 0x2E, task: nil))),
      LineContent("  child", block: BlockStyle(kind: .bullet(marker: 0x2D, task: nil), depth: 1)),
    ]

    // Act
    let exported = MarkdownCodec.exportMarkdown(lines)
    let reimported = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(reimported == lines, "exported:\n\(exported)")
  }

  @Test func export_QuotedWhitespaceOnlyBulletFollowedByIndentedCode_SeparatesAndRoundTrips() {
    // Arrange
    let lines = [
      LineContent(" ", block: BlockStyle(kind: .bullet(marker: 0x2D, task: nil), quote: 1)),
      LineContent("`x **y**", block: BlockStyle(kind: .code, quote: 0)),
      LineContent("", block: BlockStyle(kind: .alert(.caution), quote: 1)),
    ]

    // Act
    let exported = MarkdownCodec.exportMarkdown(lines)
    let reimported = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(RoundTrip.problems(model: lines, exported: exported).isEmpty, "exported:\n\(exported)")
    #expect(reimported.contains { $0 == LineContent("`x **y**", block: BlockStyle(kind: .code)) })
    #expect(reimported.contains { $0.block == BlockStyle(kind: .alert(.caution), quote: 1) })
  }

  @Test func export_NormalHeadingAndListWithoutLeadingWhitespace_DoesNotEscapeUnnecessarily() {
    // Arrange
    let lines = [
      LineContent("Title", block: BlockStyle(kind: .heading(level: 1))),
      LineContent("item", block: BlockStyle(kind: .bullet(marker: 0x2D, task: nil))),
      LineContent("one", block: BlockStyle(kind: .ordered(number: 1, delimiter: 0x2E, task: nil))),
    ]

    // Act
    let exported = MarkdownCodec.exportMarkdown(lines)

    // Assert
    #expect(exported == "# Title\n- item\n1. one")
  }

  @Test func export_TogglingAttachmentAdapters_NeverReturnsStaleCachedOutput() {
    // Arrange
    let adapterA = CustomAttachmentAdapter(syntaxID: "custom-a", prefix: "@@[", suffix: "]@@")
    let adapterB = CustomAttachmentAdapter(syntaxID: "custom-a", prefix: "{{", suffix: "}}")
    let adapterC = CustomAttachmentAdapter(syntaxID: "custom-c", prefix: "((", suffix: "))")
    let ref = AttachmentReference(source: "photo.png", alt: "photo", syntaxID: "custom-a")
    let document = NoteDocument(contents: [
      LineContent("Intro"),
      LineContent("", block: BlockStyle(kind: .attachment(ref))),
      LineContent("Outro"),
    ])
    let exporter = IncrementalMarkdownExporter()

    // Act
    let rDefault1 = exporter.export(document: document, attachmentAdapters: [])
    let rA1 = exporter.export(document: document, attachmentAdapters: [adapterA])
    let rDefault2 = exporter.export(document: document, attachmentAdapters: [])
    let rB1 = exporter.export(document: document, attachmentAdapters: [adapterB])
    let rA2 = exporter.export(document: document, attachmentAdapters: [adapterA])
    let rC1 = exporter.export(document: document, attachmentAdapters: [adapterC])

    // Assert
    let expectedDefault = MarkdownCodec.exportMarkdown(document.contents, attachmentAdapters: [])
    let expectedA = MarkdownCodec.exportMarkdown(document.contents, attachmentAdapters: [adapterA])
    let expectedB = MarkdownCodec.exportMarkdown(document.contents, attachmentAdapters: [adapterB])
    let expectedC = MarkdownCodec.exportMarkdown(document.contents, attachmentAdapters: [adapterC])
    #expect(rDefault1 == expectedDefault)
    #expect(rA1 == expectedA)
    #expect(rA1.contains("@@[photo.png]@@"))
    #expect(rDefault2 == expectedDefault)
    #expect(!rDefault2.contains("@@[photo.png]@@"))
    #expect(rB1 == expectedB)
    #expect(rB1.contains("{{photo.png}}"))
    #expect(rA2 == expectedA)
    #expect(rC1 == expectedC)
  }

  @Test func export_EditParagraphAfterCustomAdapterExportThenSwitchToDefault_MatchesFullExport() {
    // Arrange
    let adapterA = CustomAttachmentAdapter(syntaxID: "custom-a", prefix: "@@[", suffix: "]@@")
    let ref = AttachmentReference(source: "photo.png", alt: "photo", syntaxID: "custom-a")
    let model = EditorModel(
      document: NoteDocument(contents: [
        LineContent("Intro"),
        LineContent("", block: BlockStyle(kind: .attachment(ref))),
        LineContent("Outro"),
      ]),
      history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    let exporter = IncrementalMarkdownExporter()
    _ = exporter.export(document: model.document, attachmentAdapters: [adapterA])

    // Act
    model.setCaret(TextPosition(paragraph: 0, offset: 5))
    model.insert("!")
    let exportedDefault = exporter.export(document: model.document, attachmentAdapters: [])
    let expectedDefault = MarkdownCodec.exportMarkdown(
      model.document.contents, attachmentAdapters: [])

    // Assert
    #expect(exportedDefault == expectedDefault)
    #expect(!exportedDefault.contains("@@[photo.png]@@"))
  }

  @Test(arguments: [LineEnding.lf, LineEnding.crlf, LineEnding.cr])
  func inputRules_BlockPrefix_PreservesBOMAndLineEnding(ending: LineEnding) throws {
    // Arrange
    let line = LineContent(
      rawText: Array("# hello".utf16), rawSpans: [], block: .paragraph,
      original: nil, lineEnding: ending, hasLeadingBOM: true)

    // Act
    let result = try #require(InputRules.blockPrefix(line, caret: 2))

    // Assert
    #expect(result.content.block.kind == .heading(level: 1))
    #expect(result.content.string == "hello")
    #expect(result.content.hasLeadingBOM)
    #expect(result.content.originalLineEnding == ending)
  }

  @Test(arguments: [LineEnding.lf, LineEnding.crlf, LineEnding.cr])
  func inputRules_InlineClosing_PreservesBOMAndLineEnding(ending: LineEnding) throws {
    // Arrange
    let line = LineContent(
      rawText: Array("**bold** ".utf16), rawSpans: [], block: .paragraph,
      original: nil, lineEnding: ending, hasLeadingBOM: true)

    // Act
    let result = try #require(InputRules.inline(line, typedAt: line.length))

    // Assert
    #expect(result.content.string == "bold ")
    #expect(result.content.spans == [InlineSpan(0..<4, .bold)])
    #expect(result.content.hasLeadingBOM)
    #expect(result.content.originalLineEnding == ending)
  }

  @Test(arguments: [LineEnding.lf, LineEnding.crlf, LineEnding.cr])
  func inputRules_Linkify_PreservesBOMAndLineEnding(ending: LineEnding) throws {
    // Arrange
    let line = LineContent(
      rawText: Array("https://example.com ".utf16), rawSpans: [], block: .paragraph,
      original: nil, lineEnding: ending, hasLeadingBOM: true)

    // Act
    let result = try #require(InputRules.inline(line, typedAt: line.length))

    // Assert
    #expect(result.content.spans == [InlineSpan(0..<19, .link("https://example.com"))])
    #expect(result.content.hasLeadingBOM)
    #expect(result.content.originalLineEnding == ending)
  }

  @Test(arguments: [LineEnding.lf, LineEnding.crlf, LineEnding.cr])
  func inputRules_Pending_PreservesBOMAndLineEnding(ending: LineEnding) throws {
    // Arrange
    let linkLine = LineContent(
      rawText: Array("https://example.com".utf16), rawSpans: [], block: .paragraph,
      original: nil, lineEnding: ending, hasLeadingBOM: true)
    let boldLine = LineContent(
      rawText: Array("**bold**".utf16), rawSpans: [], block: .paragraph,
      original: nil, lineEnding: ending, hasLeadingBOM: true)

    // Act
    let linkResult = try #require(InputRules.pending(linkLine, at: linkLine.length))
    let boldResult = try #require(InputRules.pending(boldLine, at: boldLine.length))

    // Assert
    #expect(linkResult.content.hasLeadingBOM)
    #expect(linkResult.content.originalLineEnding == ending)
    #expect(boldResult.content.hasLeadingBOM)
    #expect(boldResult.content.originalLineEnding == ending)
  }

  @Test(arguments: [
    LinePreservation.LiteralContext.continuing, LinePreservation.LiteralContext.final,
  ])
  func inputRules_WhenAutomaticFormattingDisabled_DisablesBlockPrefixFenceAndPending(
    context: LinePreservation.LiteralContext
  ) {
    // Arrange
    let headingCandidate = LineContent(
      rawText: Array("# ".utf16), rawSpans: [], block: .paragraph,
      original: nil, literalContext: context)
    let fenceCandidate = LineContent(
      rawText: Array("```swift".utf16), rawSpans: [], block: .paragraph,
      original: nil, literalContext: context)
    let pendingBold = LineContent(
      rawText: Array("**bold**".utf16), rawSpans: [], block: .paragraph,
      original: nil, literalContext: context)
    let pendingLink = LineContent(
      rawText: Array("https://example.com".utf16), rawSpans: [], block: .paragraph,
      original: nil, literalContext: context)

    // Act
    let blockPrefix = InputRules.blockPrefix(headingCandidate, caret: 2)
    let fence = InputRules.fence(fenceCandidate)
    let boldPending = InputRules.pending(pendingBold, at: pendingBold.length)
    let linkPending = InputRules.pending(pendingLink, at: pendingLink.length)

    // Assert
    #expect(blockPrefix == nil)
    #expect(fence == nil)
    #expect(boldPending == nil)
    #expect(linkPending == nil)
  }

  @Test(arguments: [LineEnding.lf, LineEnding.crlf, LineEnding.cr])
  func adapter_DemoteTableLine_PreservesBOMAndLineEnding(ending: LineEnding) {
    // Arrange
    let adapter = MarkdownDocumentSyntaxAdapter()
    let header = LineContent(
      rawText: Array("a\tb".utf16), rawSpans: [], block: BlockStyle(kind: .tableHeader, quote: 1),
      original: nil, lineEnding: ending, hasLeadingBOM: true)
    let delimiter = LineContent(
      rawText: [], rawSpans: [],
      block: BlockStyle(kind: .tableDelimiter(alignments: [.left, .right]), quote: 1),
      original: nil, lineEnding: ending, hasLeadingBOM: true)
    let row = LineContent(
      rawText: Array("1\t2".utf16), rawSpans: [], block: BlockStyle(kind: .tableRow, quote: 0),
      original: nil, lineEnding: ending, hasLeadingBOM: false)

    // Act
    let demotedHeader = adapter.demoteTableLine(header)
    let demotedDelimiter = adapter.demoteTableLine(delimiter)
    let demotedRow = adapter.demoteTableLine(row)

    // Assert
    #expect(demotedHeader.block == BlockStyle(quote: 1))
    #expect(demotedHeader.hasLeadingBOM)
    #expect(demotedHeader.originalLineEnding == ending)
    #expect(demotedDelimiter.block == BlockStyle(quote: 1))
    #expect(demotedDelimiter.hasLeadingBOM)
    #expect(demotedDelimiter.originalLineEnding == ending)
    #expect(demotedRow.block == BlockStyle(quote: 0))
    #expect(!demotedRow.hasLeadingBOM)
    #expect(demotedRow.originalLineEnding == ending)
  }
}
