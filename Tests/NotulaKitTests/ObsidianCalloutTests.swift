import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct ObsidianCalloutTests {
  @Test func parse_GitHubFiveAlerts_ReturnsExpectedAlertKindAndNoFold() throws {
    // Arrange
    let cases: [(String, String, AlertKind)] = [
      ("[!NOTE]", "NOTE", .note),
      ("[!TIP]", "TIP", .tip),
      ("[!IMPORTANT]", "IMPORTANT", .important),
      ("[!WARNING]", "WARNING", .warning),
      ("[!CAUTION]", "CAUTION", .caution),
    ]

    // Act
    let parsed = try cases.map { source, _, _ in
      try #require(ObsidianCalloutHeader.parse(Array(source.utf16)))
    }

    // Assert
    for (index, item) in cases.enumerated() {
      #expect(parsed[index].type == item.1)
      #expect(parsed[index].alertKind == item.2)
      #expect(parsed[index].fold == .none)
      #expect(parsed[index].title == nil)
    }
  }

  @Test func parse_FoldExpandedWithTitle_ReturnsExpandedAndTitle() throws {
    // Arrange
    let source = "[!TIP]+ Pro tip"

    // Act
    let parsed = try #require(ObsidianCalloutHeader.parse(Array(source.utf16)))

    // Assert
    #expect(parsed.type == "TIP")
    #expect(parsed.alertKind == .tip)
    #expect(parsed.fold == .expanded)
    #expect(parsed.title == "Pro tip")
  }

  @Test func parse_FoldCollapsedWithTitle_ReturnsCollapsedAndTitle() throws {
    // Arrange
    let source = "[!WARNING]- Caution ahead"

    // Act
    let parsed = try #require(ObsidianCalloutHeader.parse(Array(source.utf16)))

    // Assert
    #expect(parsed.type == "WARNING")
    #expect(parsed.alertKind == .warning)
    #expect(parsed.fold == .collapsed)
    #expect(parsed.title == "Caution ahead")
  }

  @Test func parse_CustomCalloutWithFoldAndTitle_ReturnsNilAlertKind() throws {
    // Arrange
    let source = "[!ABSTRACT]- Summary"

    // Act
    let parsed = try #require(ObsidianCalloutHeader.parse(Array(source.utf16)))

    // Assert
    #expect(parsed.type == "ABSTRACT")
    #expect(parsed.alertKind == nil)
    #expect(parsed.fold == .collapsed)
    #expect(parsed.title == "Summary")
  }

  @Test func parse_CustomCalloutWithHyphenAndUnderscore_ReturnsHeader() throws {
    // Arrange
    let source = "[!my-custom_1]+ 日本語タイトル"

    // Act
    let parsed = try #require(ObsidianCalloutHeader.parse(Array(source.utf16)))

    // Assert
    #expect(parsed.type == "my-custom_1")
    #expect(parsed.alertKind == nil)
    #expect(parsed.fold == .expanded)
    #expect(parsed.title == "日本語タイトル")
  }

  @Test func parse_LowercaseAlertWithFoldAndNoTitle_NormalizesAlertKindAndPreservesType() throws {
    // Arrange
    let expandedSource = "[!note]+"
    let collapsedSource = "[!warning]-"

    // Act
    let expanded = try #require(ObsidianCalloutHeader.parse(Array(expandedSource.utf16)))
    let collapsed = try #require(ObsidianCalloutHeader.parse(Array(collapsedSource.utf16)))

    // Assert
    #expect(expanded.type == "note")
    #expect(expanded.alertKind == .note)
    #expect(expanded.fold == .expanded)
    #expect(expanded.title == nil)
    #expect(collapsed.type == "warning")
    #expect(collapsed.alertKind == .warning)
    #expect(collapsed.fold == .collapsed)
    #expect(collapsed.title == nil)
  }

  @Test func parse_LeadingAndTrailingWhitespace_TrimsSurroundingSpaces() throws {
    // Arrange
    let source = "  \t[!NOTE]   Custom title  \t"

    // Act
    let parsed = try #require(ObsidianCalloutHeader.parse(Array(source.utf16)))

    // Assert
    #expect(parsed.type == "NOTE")
    #expect(parsed.alertKind == .note)
    #expect(parsed.fold == .none)
    #expect(parsed.title == "Custom title")
  }

  @Test func parse_InvalidSyntax_ReturnsNil() {
    // Arrange
    let invalidInputs = [
      "[!]",
      "[!NOTE]x",
      "[!NOTE]+x",
      "[!NOTE]-x",
      "[!NOTE]++ Title",
      "[!NOTE-- Title",
      "[!NOTE",
      "!NOTE]",
      "[!NO TE]",
      "[!NOTE]\nBody",
      "",
      "   ",
    ]

    // Act
    let results = invalidInputs.map { ObsidianCalloutHeader.parse(Array($0.utf16)) }

    // Assert
    #expect(results.allSatisfy { $0 == nil })
  }

  @Test func printMarker_RoundTripAllVariants_PreservesHeader() throws {
    // Arrange
    let sources = [
      "[!NOTE]",
      "[!TIP]+ Pro tip",
      "[!WARNING]- Caution ahead",
      "[!ABSTRACT]- Summary",
      "[!note]+",
      "[!caution]-",
      "[!IMPORTANT] Custom Title",
    ]

    // Act
    let roundTripped = try sources.map {
      source -> (String, ObsidianCalloutHeader, ObsidianCalloutHeader) in
      let parsed = try #require(ObsidianCalloutHeader.parse(Array(source.utf16)))
      let printed = String(decoding: parsed.printMarker(), as: UTF16.self)
      let reparsed = try #require(ObsidianCalloutHeader.parse(Array(printed.utf16)))
      return (printed, parsed, reparsed)
    }

    // Assert
    for (index, item) in roundTripped.enumerated() {
      #expect(item.0 == sources[index])
      #expect(item.2 == item.1)
    }
  }

  @Test func importExport_CollapsedTipCalloutWithCustomTitle_RecognizesAlertAndRoundTripsBytes() {
    // Arrange
    let source = "> [!TIP]- 折りたたみコールアウトの題名\n> 本文"

    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let exported = MarkdownCodec.exportMarkdown(imported.lines, lineEnding: imported.lineEnding)

    // Assert
    #expect(imported.lines.count == 2)
    #expect(imported.lines[0].block == BlockStyle(kind: .alert(.tip), quote: 1))
    #expect(imported.lines[0].string == "折りたたみコールアウトの題名")
    #expect(imported.lines[0].original == "> [!TIP]- 折りたたみコールアウトの題名")
    #expect(imported.lines[1].block == BlockStyle(kind: .paragraph, quote: 1))
    #expect(imported.lines[1].string == "本文")
    #expect(exported == source)
  }

  @Test func importExport_ExpandedAlertWithoutTitle_UsesDefaultTitleAndRoundTripsBytes() {
    // Arrange
    let source = "> [!WARNING]+\n> 注意本文"

    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let exported = MarkdownCodec.exportMarkdown(imported.lines, lineEnding: imported.lineEnding)

    // Assert
    #expect(imported.lines.count == 2)
    #expect(imported.lines[0].block == BlockStyle(kind: .alert(.warning), quote: 1))
    #expect(imported.lines[0].string == AlertKind.warning.title)
    #expect(exported == source)
  }

  @Test func importExport_UnknownCustomCalloutType_RemainsParagraphAndRoundTripsBytes() {
    // Arrange
    let source = "> [!ABSTRACT]- Summary\n> Body"

    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let exported = MarkdownCodec.exportMarkdown(imported.lines, lineEnding: imported.lineEnding)

    // Assert
    #expect(imported.lines.count == 2)
    #expect(imported.lines[0].block == BlockStyle(kind: .paragraph, quote: 1))
    #expect(exported == source)
  }

  @Test func export_LiteralCalloutParagraphInQuote_EscapesBracketToPreserveParagraph() {
    // Arrange
    let lines = [
      LineContent("[!TIP]- 折りたたみコールアウトの題名", block: BlockStyle(quote: 1)),
      LineContent("本文", block: BlockStyle(quote: 1)),
    ]

    // Act
    let exported = MarkdownCodec.exportMarkdown(lines)
    let reimported = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(reimported == lines)
  }
}
