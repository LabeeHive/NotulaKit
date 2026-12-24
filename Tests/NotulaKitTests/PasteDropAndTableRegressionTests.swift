import Foundation
import Testing

@testable import NotulaKit

struct PasteDropAndTableRegressionTests {
  // MARK: - Nested types

  struct NonTabularSample: CustomTestStringConvertible, Sendable {
    let name: String
    let text: String

    var testDescription: String { name }
  }

  struct GenuineTableSample: CustomTestStringConvertible, Sendable {
    let name: String
    let text: String
    let format: EditorTabularTextFormat
    let rows: [[String]]

    var testDescription: String { name }
  }

  // MARK: - Properties

  static let csvNonTabularSamples: [NonTabularSample] = [
    NonTabularSample(name: "dash bullet list with commas", text: "- 東京, 日本\n- 大阪, 日本"),
    NonTabularSample(name: "star bullet list with commas", text: "* Alpha, one\n* Beta, two"),
    NonTabularSample(name: "plus bullet list with commas", text: "+ a, b\n+ c, d"),
    NonTabularSample(name: "indented dash bullets", text: "  - a, b\n  - c, d"),
    NonTabularSample(name: "bullet only on second line", text: "a, b\n- c, d"),
    NonTabularSample(name: "ordered list with dot", text: "1. First, item\n2. Second, item"),
    NonTabularSample(name: "ordered list with parens", text: "1) first, a\n2) second, b"),
    NonTabularSample(
      name: "task list with commas", text: "- [ ] Buy milk, eggs\n- [x] Call Alice, Bob"),
    NonTabularSample(
      name: "headings with commas", text: "# Section 1, Intro\n## Section 2, Detail"),
    NonTabularSample(name: "blockquotes with commas", text: "> Quote A, line 1\n> Quote B, line 2"),
    NonTabularSample(name: "empty quote line", text: ">\n> a, b"),
    NonTabularSample(name: "prose greeting", text: "Hello, world\nFoo, bar"),
    NonTabularSample(name: "street addresses", text: "1-2-3 Shibuya, Tokyo\n4-5-6 Umeda, Osaka"),
    NonTabularSample(name: "last-first names", text: "Smith, John\nDoe, Jane"),
    NonTabularSample(
      name: "sentences with clauses",
      text: "When it rains, stay inside.\nWhen it clears, go out."),
    NonTabularSample(name: "commas and spaces only", text: " , \n , "),
    NonTabularSample(name: "tabs and spaces only", text: " \t \n \t "),
    NonTabularSample(name: "trailing commas list", text: "apple,\nbanana,"),
    NonTabularSample(name: "trailing commas JSON lines", text: "\"a\": 1,\n\"b\": 2,"),
    NonTabularSample(name: "leading commas only", text: ",foo\n,bar"),
  ]

  static let tabIndentedSamples: [NonTabularSample] = [
    NonTabularSample(name: "tab indented code", text: "if ready {\n\tstart()\n\tfinish()\n}"),
    NonTabularSample(name: "tab indented outline", text: "Groceries\n\tMilk\n\tEggs"),
    NonTabularSample(name: "makefile recipe", text: "build:\n\tswift build\n\tswift test"),
    NonTabularSample(name: "two tab indented lines only", text: "\tfirst\n\tsecond"),
    NonTabularSample(name: "nested tab outline", text: "Root\n\tBranch\n\t\tLeaf1\n\t\tLeaf2"),
    NonTabularSample(
      name: "tab indented code with inline comments",
      text: "\tlet x = 1\t// x\n\tlet y = 2\t// y"),
    NonTabularSample(
      name: "code block header comment plus tab body",
      text: "if ready {\t// check\n\tstart()\n\tfinish()\n}"),
  ]

  static let tabMarkdownSamples: [NonTabularSample] = [
    NonTabularSample(name: "tab after dash bullet", text: "-\ta, b\n-\tc, d"),
    NonTabularSample(name: "indented tab after dash bullet", text: "  -\ta, b\n  -\tc, d"),
    NonTabularSample(name: "title then tab dash bullets", text: "Title\n-\ta\n-\tb"),
    NonTabularSample(name: "tab after star bullet", text: "*\ta\n*\tb"),
    NonTabularSample(name: "tab after plus bullet", text: "+\ta\n+\tb"),
    NonTabularSample(name: "tab after ordered dot list", text: "1.\tfirst\n2.\tsecond"),
    NonTabularSample(name: "tab after ordered paren list", text: "1)\tfirst\n2)\tsecond"),
    NonTabularSample(name: "tab after heading hashes", text: "#\tSection 1\n##\tSection 2"),
    NonTabularSample(name: "tab after blockquote", text: ">\tQuote 1\n>\tQuote 2"),
    NonTabularSample(name: "tab after unicode bullet", text: "•\tFirst item\n•\tSecond item"),
    NonTabularSample(name: "tab after japanese middot bullet", text: "・\t項目1\n・\t項目2"),
    NonTabularSample(name: "space bullet with inline tab", text: "- alpha\t1\n- beta\t2"),
    NonTabularSample(name: "three-column bullet list with tabs", text: "- a\tb\tc\n- d\te\tf"),
  ]

  static let unquotedSpacedCSVSamples: [NonTabularSample] = [
    NonTabularSample(
      name: "two-column CSV with space after comma", text: "name, qty\nmilk, 2\neggs, 10"),
    NonTabularSample(
      name: "three-column CSV with space after comma", text: "id, name, price\n1, milk, 200"),
  ]

  static let ambiguousSpreadsheetTSVSamples: [GenuineTableSample] = [
    GenuineTableSample(
      name: "TSV with empty first column under the header",
      text: "Name\tScore\n\t10\n\t20",
      format: .tsv,
      rows: [["Name", "Score"], ["", "10"], ["", "20"]]),
    GenuineTableSample(
      name: "three-column TSV with numbered first column and no header",
      text: "1.\tTokyo\t13M\n2.\tOsaka\t8M",
      format: .tsv,
      rows: [["1.", "Tokyo", "13M"], ["2.", "Osaka", "8M"]]),
  ]

  static let genuineTableSamples: [GenuineTableSample] = [
    GenuineTableSample(
      name: "compact RFC 4180 CSV",
      text: "name,qty\nmilk,2\neggs,10",
      format: .csv,
      rows: [["name", "qty"], ["milk", "2"], ["eggs", "10"]]),
    GenuineTableSample(
      name: "partially empty genuine CSV",
      text: "name,qty\nmilk,\neggs,",
      format: .csv,
      rows: [["name", "qty"], ["milk", ""], ["eggs", ""]]),
    GenuineTableSample(
      name: "quoted CSV with internal spaces and commas",
      text: "\"Hello, world\",\"Foo, bar\"\n\"A, B\",\"C, D\"",
      format: .csv,
      rows: [["Hello, world", "Foo, bar"], ["A, B", "C, D"]]),
    GenuineTableSample(
      name: "negative numbers CSV",
      text: "-1,2\n-3,4",
      format: .csv,
      rows: [["-1", "2"], ["-3", "4"]]),
    GenuineTableSample(
      name: "hash without space CSV",
      text: "#1,a\n#2,b",
      format: .csv,
      rows: [["#1", "a"], ["#2", "b"]]),
    GenuineTableSample(
      name: "quoted field starting with dash",
      text: "\"- a\",b\n\"- c\",d",
      format: .csv,
      rows: [["- a", "b"], ["- c", "d"]]),
    GenuineTableSample(
      name: "standard TSV",
      text: "a\tb\n1\t2",
      format: .tsv,
      rows: [["a", "b"], ["1", "2"]]),
    GenuineTableSample(
      name: "pivot TSV with blank top-left corner",
      text: "\tQ1\tQ2\nRevenue\t100\t200",
      format: .tsv,
      rows: [["", "Q1", "Q2"], ["Revenue", "100", "200"]]),
    GenuineTableSample(
      name: "TSV with single dash body placeholder",
      text: "Item\tQty\n-\t0\nApple\t5",
      format: .tsv,
      rows: [["Item", "Qty"], ["-", "0"], ["Apple", "5"]]),
    GenuineTableSample(
      name: "TSV with multiple dash placeholders under header",
      text:
        "Assignee\tTask\tStatus\n-\tInvestigate crash\tOpen\n-\tUpdate docs\tOpen\nAlice\tFix parser\tDone",
      format: .tsv,
      rows: [
        ["Assignee", "Task", "Status"],
        ["-", "Investigate crash", "Open"],
        ["-", "Update docs", "Open"],
        ["Alice", "Fix parser", "Done"],
      ]),
    GenuineTableSample(
      name: "TSV with hash rank header column",
      text: "#\tName\tScore\n1\tAlice\t95\n2\tBob\t88",
      format: .tsv,
      rows: [["#", "Name", "Score"], ["1", "Alice", "95"], ["2", "Bob", "88"]]),
    GenuineTableSample(
      name: "two-column TSV with hash header column",
      text: "#\tItem\n1\tApple\n2\tBanana",
      format: .tsv,
      rows: [["#", "Item"], ["1", "Apple"], ["2", "Banana"]]),
    GenuineTableSample(
      name: "TSV with plus and minus sign column",
      text: "Sign\tMetric\tDelta\n+\tRevenue\t+15%\n-\tChurn\t-2%",
      format: .tsv,
      rows: [["Sign", "Metric", "Delta"], ["+", "Revenue", "+15%"], ["-", "Churn", "-2%"]]),
    GenuineTableSample(
      name: "TSV with numbered index column under header",
      text: "No\tItem\tPrice\n1.\tApple\t100\n2.\tBanana\t200",
      format: .tsv,
      rows: [["No", "Item", "Price"], ["1.", "Apple", "100"], ["2.", "Banana", "200"]]),
    GenuineTableSample(
      name: "TSV with comparison operator and phase prefix in body",
      text: "Range\tTax Rate\n<= 1000\t10%\n> 1000\t20%",
      format: .tsv,
      rows: [["Range", "Tax Rate"], ["<= 1000", "10%"], ["> 1000", "20%"]]),
    GenuineTableSample(
      name: "TSV with numbered phase labels under header",
      text: "Phase\tOwner\tETA\n1. Discovery\tAlice\tJan\n2. Build\tBob\tFeb",
      format: .tsv,
      rows: [
        ["Phase", "Owner", "ETA"],
        ["1. Discovery", "Alice", "Jan"],
        ["2. Build", "Bob", "Feb"],
      ]),
    GenuineTableSample(
      name: "ragged three-column TSV",
      text: "A\tB\tC\n1\t2\n3\t4\t5",
      format: .tsv,
      rows: [["A", "B", "C"], ["1", "2", ""], ["3", "4", "5"]]),
    GenuineTableSample(
      name: "TSV with empty second cell in second row",
      text: "Name\tNote\nAlice\t",
      format: .tsv,
      rows: [["Name", "Note"], ["Alice", ""]]),
    GenuineTableSample(
      name: "TSV with quoted dash cell",
      text: "\"-\"\ta\n\"-\"\tb",
      format: .tsv,
      rows: [["-", "a"], ["-", "b"]]),
  ]

  // MARK: - Tests

  @Test(arguments: csvNonTabularSamples)
  func tabularParser_NonTabularCSVOutsideTable_ReturnsNil(sample: NonTabularSample) {
    // Act
    let parsed = EditorTabularTextParser.parse(sample.text, insideTable: false)

    // Assert
    #expect(parsed == nil)
  }

  @Test(arguments: tabIndentedSamples)
  func tabularParser_TabIndentedTextOutsideTable_ReturnsNil(sample: NonTabularSample) {
    // Act
    let parsed = EditorTabularTextParser.parse(sample.text, insideTable: false)

    // Assert
    #expect(parsed == nil)
  }

  @Test(arguments: tabMarkdownSamples)
  func tabularParser_TabAfterMarkdownBlockMarkerOutsideTable_ReturnsNil(sample: NonTabularSample) {
    // Act
    let parsed = EditorTabularTextParser.parse(sample.text, insideTable: false)

    // Assert
    #expect(parsed == nil)
  }

  @Test(arguments: unquotedSpacedCSVSamples)
  func tabularParser_UnquotedSpacedCSV_RejectsOutsideTableAndAcceptsInsideTable(
    sample: NonTabularSample
  ) {
    // Act
    let outsideResult = EditorTabularTextParser.parse(sample.text, insideTable: false)
    let insideResult = EditorTabularTextParser.parse(sample.text, insideTable: true)

    // Assert
    #expect(outsideResult == nil)
    #expect(insideResult?.format == .csv)
  }

  @Test(arguments: ambiguousSpreadsheetTSVSamples)
  func tabularParser_AmbiguousSpreadsheetTSV_KeepsTextOutsideTableAndParsesInsideTable(
    sample: GenuineTableSample
  ) {
    // Act
    let outsideResult = EditorTabularTextParser.parse(sample.text, insideTable: false)
    let insideResult = EditorTabularTextParser.parse(sample.text, insideTable: true)

    // Assert
    #expect(outsideResult == nil)
    #expect(insideResult?.format == sample.format)
    #expect(insideResult?.rows == sample.rows)
  }

  @Test(arguments: genuineTableSamples)
  func tabularParser_GenuineTabularTextOutsideTable_ParsesExpectedRows(
    sample: GenuineTableSample
  ) throws {
    // Act
    let parsed = try #require(EditorTabularTextParser.parse(sample.text, insideTable: false))

    // Assert
    #expect(parsed.format == sample.format)
    #expect(parsed.rows == sample.rows)
  }

  @Test func pasteResolver_ExplicitMarkdownOutsideTable_InsertsVerbatimWithoutTabularExpansion() {
    // Arrange
    let explicitCSVLikeMarkdown = "a,b\n1,2"

    // Act
    let resolution = EditorTablePasteResolver.resolve(
      fragmentData: nil,
      hasValidFragment: false,
      explicitMarkdown: explicitCSVLikeMarkdown,
      plainText: explicitCSVLikeMarkdown,
      htmlLines: [],
      isInsideTable: false,
      pastePosition: nil,
      tabularPasteMode: .automatic)

    // Assert
    #expect(resolution == .insertText(explicitCSVLikeMarkdown))
  }

  @Test(arguments: [EditorTabularPasteMode.insideTableOnly, .disabled])
  func pasteResolver_OutsideTableNonAutomaticMode_InsertsCSVAndTSVAsPlainText(
    mode: EditorTabularPasteMode
  ) {
    // Arrange
    let csv = "name,qty\nmilk,2"
    let tsv = "A\tB\n1\t2"

    // Act
    let csvResolution = EditorTablePasteResolver.resolve(
      fragmentData: nil,
      hasValidFragment: false,
      explicitMarkdown: nil,
      plainText: csv,
      htmlLines: [],
      isInsideTable: false,
      pastePosition: nil,
      tabularPasteMode: mode)
    let tsvResolution = EditorTablePasteResolver.resolve(
      fragmentData: nil,
      hasValidFragment: false,
      explicitMarkdown: nil,
      plainText: tsv,
      htmlLines: [],
      isInsideTable: false,
      pastePosition: nil,
      tabularPasteMode: mode)

    // Assert
    #expect(csvResolution == .insertText(csv))
    #expect(tsvResolution == .insertText(tsv))
  }

  @Test func pasteResolver_InsideTableModes_ControlCSVAndTSVExpansion() {
    // Arrange
    let targetPos = TextPosition(paragraph: 2, offset: 0)
    let tsv = "A\tB\n1\t2"
    let csv = "name,qty\nmilk,2"

    // Act
    let insideOnlyTSV = EditorTablePasteResolver.resolve(
      fragmentData: nil,
      hasValidFragment: false,
      explicitMarkdown: nil,
      plainText: tsv,
      htmlLines: [],
      isInsideTable: true,
      pastePosition: targetPos,
      tabularPasteMode: .insideTableOnly)
    let insideOnlyCSV = EditorTablePasteResolver.resolve(
      fragmentData: nil,
      hasValidFragment: false,
      explicitMarkdown: nil,
      plainText: csv,
      htmlLines: [],
      isInsideTable: true,
      pastePosition: targetPos,
      tabularPasteMode: .insideTableOnly)
    let disabledTSV = EditorTablePasteResolver.resolve(
      fragmentData: nil,
      hasValidFragment: false,
      explicitMarkdown: nil,
      plainText: tsv,
      htmlLines: [],
      isInsideTable: true,
      pastePosition: targetPos,
      tabularPasteMode: .disabled)
    let disabledCSV = EditorTablePasteResolver.resolve(
      fragmentData: nil,
      hasValidFragment: false,
      explicitMarkdown: nil,
      plainText: csv,
      htmlLines: [],
      isInsideTable: true,
      pastePosition: targetPos,
      tabularPasteMode: .disabled)

    // Assert
    #expect(
      insideOnlyTSV
        == .pasteTableRows([["A", "B"], ["1", "2"]], at: targetPos, hasHeaderRow: false)
    )
    #expect(
      insideOnlyCSV
        == .pasteTableRows([["name", "qty"], ["milk", "2"]], at: targetPos, hasHeaderRow: false))
    #expect(disabledTSV == .insertText(tsv))
    #expect(disabledCSV == .insertText(csv))
  }

  @Test(arguments: [EditorTabularPasteMode.automatic, .insideTableOnly, .disabled])
  func pasteResolver_RichHTMLOutsideTable_TakesPrecedenceAcrossAllModes(
    mode: EditorTabularPasteMode
  ) {
    // Arrange
    let richHTML = [LineContent("bold", spans: [InlineSpan(0..<4, .bold)])]

    // Act
    let resolution = EditorTablePasteResolver.resolve(
      fragmentData: nil,
      hasValidFragment: false,
      explicitMarkdown: nil,
      plainText: "A\tB\n1\t2",
      htmlLines: richHTML,
      isInsideTable: false,
      pastePosition: nil,
      tabularPasteMode: mode)

    // Assert
    #expect(resolution == .insertDecodedLines(richHTML))
  }

  @Test func pasteResolver_SingleHTMLTableInsideTable_RespectsDisabledMode() {
    // Arrange
    let targetPos = TextPosition(paragraph: 2, offset: 0)
    let htmlTable: [LineContent] = [
      LineContent("H1\tH2", block: BlockStyle(kind: .tableHeader)),
      LineContent(block: BlockStyle(kind: .tableDelimiter(alignments: [.none, .none]))),
      LineContent("1\t2", block: BlockStyle(kind: .tableRow)),
    ]

    // Act
    let automatic = EditorTablePasteResolver.resolve(
      fragmentData: nil,
      hasValidFragment: false,
      explicitMarkdown: nil,
      plainText: nil,
      htmlLines: htmlTable,
      isInsideTable: true,
      pastePosition: targetPos,
      tabularPasteMode: .automatic)
    let insideOnly = EditorTablePasteResolver.resolve(
      fragmentData: nil,
      hasValidFragment: false,
      explicitMarkdown: nil,
      plainText: nil,
      htmlLines: htmlTable,
      isInsideTable: true,
      pastePosition: targetPos,
      tabularPasteMode: .insideTableOnly)
    let disabled = EditorTablePasteResolver.resolve(
      fragmentData: nil,
      hasValidFragment: false,
      explicitMarkdown: nil,
      plainText: nil,
      htmlLines: htmlTable,
      isInsideTable: true,
      pastePosition: targetPos,
      tabularPasteMode: .disabled)

    // Assert
    #expect(
      automatic
        == .pasteTableRows([["H1", "H2"], ["1", "2"]], at: targetPos, hasHeaderRow: false))
    #expect(
      insideOnly
        == .pasteTableRows([["H1", "H2"], ["1", "2"]], at: targetPos, hasHeaderRow: false))
    #expect(disabled == .insertDecodedLines(htmlTable))
  }

  @Test func dropFallback_TextEndingWithCRLFOrCR_DoesNotInsertDuplicateNewline() {
    // Arrange
    let crlfItems: [EditorDropItem] = [.text("first\r\n"), .text("second")]
    let crItems: [EditorDropItem] = [.text("first\r"), .text("second")]
    let lfItems: [EditorDropItem] = [.text("first\n"), .text("second")]
    let plainItems: [EditorDropItem] = [.text("first"), .text("second")]

    // Act
    let crlfPayload = EditorDropFallback.insertionPayload(for: crlfItems)
    let crPayload = EditorDropFallback.insertionPayload(for: crItems)
    let lfPayload = EditorDropFallback.insertionPayload(for: lfItems)
    let plainPayload = EditorDropFallback.insertionPayload(for: plainItems)

    // Assert
    #expect(crlfPayload == .items([.text("first\r\n"), .text("second")]))
    #expect(crPayload == .items([.text("first\r"), .text("second")]))
    #expect(lfPayload == .items([.text("first\n"), .text("second")]))
    #expect(plainPayload == .items([.text("first"), .text("\n"), .text("second")]))
  }
}
