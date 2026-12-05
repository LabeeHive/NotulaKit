import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct FootnoteTests {
  @Test func parseDefinitionHeader_SimpleDefinition_ReturnsIdentifierAndBody() throws {
    // Arrange
    let line = "[^1]: 脚注の本文"

    // Act
    let parsed = try #require(FootnoteSyntax.parseDefinitionHeader(line))

    // Assert
    #expect(parsed.identifier == "1")
    #expect(parsed.body == "脚注の本文")
  }

  @Test func parseDefinitionHeader_LeadingUpToThreeSpaces_ParsesSuccessfully() throws {
    // Arrange
    let line = "   [^note-1]:   \t余白トリム後の本文"

    // Act
    let parsed = try #require(FootnoteSyntax.parseDefinitionHeader(line))

    // Assert
    #expect(parsed.identifier == "note-1")
    #expect(parsed.body == "余白トリム後の本文")
  }

  @Test func parseDefinitionHeader_EmptyBody_ReturnsEmptyStringBody() throws {
    // Arrange
    let withoutSpaces = "[^empty]:"
    let withSpaces = "[^empty]:   "

    // Act
    let parsedWithoutSpaces = try #require(FootnoteSyntax.parseDefinitionHeader(withoutSpaces))
    let parsedWithSpaces = try #require(FootnoteSyntax.parseDefinitionHeader(withSpaces))

    // Assert
    #expect(parsedWithoutSpaces.identifier == "empty")
    #expect(parsedWithoutSpaces.body.isEmpty)
    #expect(parsedWithSpaces.identifier == "empty")
    #expect(parsedWithSpaces.body.isEmpty)
  }

  @Test func parseDefinitionHeader_InvalidInputs_ReturnsNil() {
    // Arrange
    let invalidLines = [
      "",
      "[^]: 空識別子",
      "[^a b]: 空白を含む識別子",
      "[^a\tb]: タブを含む識別子",
      "[^a　b]: 全角空白を含む識別子",
      "[^a^b]: ハットを含む識別子",
      "[^a[b]: 開き角括弧を含む識別子",
      "    [^1]: インデント4スペース",
      "\t[^1]: タブインデント",
      "[1]: ハットなし",
      "[^1] コロンなし",
    ]

    // Act
    let results = invalidLines.map { FootnoteSyntax.parseDefinitionHeader($0) }

    // Assert
    #expect(results.allSatisfy { $0 == nil })
  }

  @Test func scanReferences_MultipleAndJapaneseText_ReturnsExactUTF16Ranges() {
    // Arrange
    let text = "日本語の本文[^1]と絵文字😀の後ろ[^注釈-2]です。"
    let units = Array(text.utf16)

    // Act
    let matches = FootnoteSyntax.scanReferences(in: text)

    // Assert
    #expect(matches.count == 2)
    #expect(String(decoding: units[matches[0].range], as: UTF16.self) == "[^1]")
    #expect(matches[0].reference == FootnoteReference(identifier: "1"))
    #expect(String(decoding: units[matches[1].range], as: UTF16.self) == "[^注釈-2]")
    #expect(matches[1].reference == FootnoteReference(identifier: "注釈-2"))
  }

  @Test func scanReferences_EscapesAndCodeSpans_ExcludesProtectedSyntax() {
    // Arrange
    let text = #"\[^除外1] `[^除外2]` ``[^除外3]`` \\[^有効1] [^有効2]"#
    let units = Array(text.utf16)

    // Act
    let matches = FootnoteSyntax.scanReferences(in: text)

    // Assert
    #expect(matches.count == 2)
    #expect(String(decoding: units[matches[0].range], as: UTF16.self) == "[^有効1]")
    #expect(matches[0].reference == FootnoteReference(identifier: "有効1"))
    #expect(String(decoding: units[matches[1].range], as: UTF16.self) == "[^有効2]")
    #expect(matches[1].reference == FootnoteReference(identifier: "有効2"))
  }

  @Test func scanReferences_DefinitionHeaderAndStandardLinks_ExcludesNonReferences() {
    // Arrange
    let text = "[^def]: 定義行の中の[^inside]\n標準リンク[^link](https://example.com)と[^ref][id]と[^ok]"
    let units = Array(text.utf16)

    // Act
    let matches = FootnoteSyntax.scanReferences(in: text)

    // Assert
    #expect(matches.count == 2)
    #expect(String(decoding: units[matches[0].range], as: UTF16.self) == "[^inside]")
    #expect(matches[0].reference == FootnoteReference(identifier: "inside"))
    #expect(String(decoding: units[matches[1].range], as: UTF16.self) == "[^ok]")
    #expect(matches[1].reference == FootnoteReference(identifier: "ok"))
  }

  @Test func scanReferences_MalformedPrefixBeforeValidReference_RecoversValidReference() {
    // Arrange
    let text = "[^未閉じ [^有効] [^] [^a b]"
    let units = Array(text.utf16)

    // Act
    let matches = FootnoteSyntax.scanReferences(in: text)

    // Assert
    #expect(matches.count == 1)
    #expect(String(decoding: units[matches[0].range], as: UTF16.self) == "[^有効]")
    #expect(matches[0].reference == FootnoteReference(identifier: "有効"))
  }

  @Test func collectDefinitions_MultilineContinuations_CollectsIndentedLines() {
    // Arrange
    let lines = [
      "本文[^1]と[^2]",
      "",
      "[^1]: 1行目",
      "    2行目（4スペース）",
      "\t3行目（タブ）",
      "",
      "    空行を挟んだ継続行",
      "",
      "通常段落",
      "[^2]:",
      "    空ヘッダの継続行",
    ]

    // Act
    let definitions = FootnoteSyntax.collectDefinitions(in: lines)

    // Assert
    #expect(
      definitions["1"] == [
        "1行目",
        "2行目（4スペース）",
        "3行目（タブ）",
        "",
        "空行を挟んだ継続行",
      ])
    #expect(definitions["2"] == ["空ヘッダの継続行"])
    #expect(definitions.count == 2)
  }

  @Test func collectDefinitions_FencedCodeBlocks_ExcludesDefinitionsInsideFences() {
    // Arrange
    let lines = [
      "```markdown",
      "[^in-backtick]: 無視されるべき定義",
      "```",
      "~~~",
      "[^in-tilde]: これも無視されるべき定義",
      "~~~",
      "[^outside]: 有効な定義",
    ]

    // Act
    let definitions = FootnoteSyntax.collectDefinitions(in: lines)

    // Assert
    #expect(definitions == ["outside": ["有効な定義"]])
  }

  @Test func collectDefinitions_DuplicateIdentifiers_KeepsFirstDefinition() {
    // Arrange
    let lines = [
      "[^dup]: 最初の定義",
      "    最初の継続行",
      "[^dup]: 2番目の定義",
      "    2番目の継続行",
    ]

    // Act
    let definitions = FootnoteSyntax.collectDefinitions(in: lines)

    // Assert
    #expect(definitions == ["dup": ["最初の定義", "最初の継続行"]])
  }

  @Test func print_ReferenceAndDefinition_RoundTripsCleanly() throws {
    // Arrange
    let reference = FootnoteReference(identifier: "note-1")
    let body = "往復テストの本文"

    // Act
    let printedReference = FootnoteSyntax.printReference(reference)
    let scannedReferences = FootnoteSyntax.scanReferences(in: printedReference)
    let printedDefinition = FootnoteSyntax.printDefinition(
      identifier: reference.identifier, body: body)
    let parsedDefinition = try #require(FootnoteSyntax.parseDefinitionHeader(printedDefinition))

    // Assert
    #expect(printedReference == "[^note-1]")
    #expect(scannedReferences.count == 1)
    #expect(scannedReferences[0].reference == reference)
    #expect(printedDefinition == "[^note-1]: 往復テストの本文")
    #expect(parsedDefinition.identifier == reference.identifier)
    #expect(parsedDefinition.body == body)
  }
}
