import Testing

@testable import NotulaKit

struct EditorTabularTextParserTests {
  // MARK: - Tests

  @Test func parse_ExcelTSVOutsideTable_ReturnsRectangularTSV() {
    // Arrange
    let input = "Name\tScore\r\nAlice\t95\r\nBob\t88\r\n"

    // Act
    let result = EditorTabularTextParser.parse(input, insideTable: false)

    // Assert
    #expect(
      result
        == EditorParsedTabularText(
          format: .tsv,
          rows: [
            ["Name", "Score"],
            ["Alice", "95"],
            ["Bob", "88"],
          ]
        )
    )
    #expect(result?.rowCount == 3)
    #expect(result?.columnCount == 2)
  }

  @Test func parse_TSVWithRaggedRows_PadsToMaxColumnCount() {
    // Arrange
    let input = "A\tB\tC\n1\t2\n3"

    // Act
    let result = EditorTabularTextParser.parse(input, insideTable: false)

    // Assert
    #expect(
      result
        == EditorParsedTabularText(
          format: .tsv,
          rows: [
            ["A", "B", "C"],
            ["1", "2", ""],
            ["3", "", ""],
          ]
        )
    )
  }

  @Test func parse_TSVInsideTableVsOutsideTable_AppliesContextRules() {
    // Arrange
    let singleRow = "A\tB"
    let twoRowsOneTab = "A\t\nB"

    // Act
    let singleRowOutside = EditorTabularTextParser.parse(singleRow, insideTable: false)
    let singleRowInside = EditorTabularTextParser.parse(singleRow, insideTable: true)
    let twoRowsOutside = EditorTabularTextParser.parse(twoRowsOneTab, insideTable: false)
    let twoRowsInside = EditorTabularTextParser.parse(twoRowsOneTab, insideTable: true)

    // Assert
    #expect(singleRowOutside == nil)
    #expect(singleRowInside == EditorParsedTabularText(format: .tsv, rows: [["A", "B"]]))
    #expect(twoRowsOutside == nil)
    #expect(
      twoRowsInside == EditorParsedTabularText(format: .tsv, rows: [["A", ""], ["B", ""]])
    )
  }

  @Test func parse_SingleTabIndentedProse_ReturnsNil() {
    // Arrange
    let input = "\tIndented paragraph text.\nSecond plain line."

    // Act
    let result = EditorTabularTextParser.parse(input, insideTable: false)

    // Assert
    #expect(result == nil)
  }

  @Test func parse_CSVWithQuotesCommasAndNewlines_ReturnsParsedCSV() {
    // Arrange
    let input = "\"a,1\",\"line1\r\nline2\"\r\n\"x\"\"y\",normal\r\n"

    // Act
    let result = EditorTabularTextParser.parse(input, insideTable: false)

    // Assert
    #expect(
      result
        == EditorParsedTabularText(
          format: .csv,
          rows: [
            ["a,1", "line1\nline2"],
            ["x\"y", "normal"],
          ]
        )
    )
  }

  @Test func parse_PlainProseAndSingleLineCSV_ReturnsNil() {
    // Arrange
    let empty = ""
    let whitespace = "   \n\t  "
    let greeting = "Hello, world"
    let shortPair = "a, b"
    let mismatchedLines = "Hello, world.\nThis line has no comma."

    // Act
    let emptyResult = EditorTabularTextParser.parse(empty, insideTable: true)
    let whitespaceResult = EditorTabularTextParser.parse(whitespace, insideTable: true)
    let greetingOutside = EditorTabularTextParser.parse(greeting, insideTable: false)
    let greetingInside = EditorTabularTextParser.parse(greeting, insideTable: true)
    let shortPairInside = EditorTabularTextParser.parse(shortPair, insideTable: true)
    let mismatchedOutside = EditorTabularTextParser.parse(mismatchedLines, insideTable: false)
    let mismatchedInside = EditorTabularTextParser.parse(mismatchedLines, insideTable: true)

    // Assert
    #expect(emptyResult == nil)
    #expect(whitespaceResult == nil)
    #expect(greetingOutside == nil)
    #expect(greetingInside == nil)
    #expect(shortPairInside == nil)
    #expect(mismatchedOutside == nil)
    #expect(mismatchedInside == nil)
  }

  @Test func parse_SingleRowExplicitQuotedCSV_AcceptsOnlyInsideTable() {
    // Arrange
    let quotedBoth = "\"hello, world\",\"value\""
    let quotedFirst = "\"a\",b"
    let quotedProse = "He said \"hi\", bye"

    // Act
    let bothOutside = EditorTabularTextParser.parse(quotedBoth, insideTable: false)
    let bothInside = EditorTabularTextParser.parse(quotedBoth, insideTable: true)
    let firstInside = EditorTabularTextParser.parse(quotedFirst, insideTable: true)
    let proseInside = EditorTabularTextParser.parse(quotedProse, insideTable: true)

    // Assert
    #expect(bothOutside == nil)
    #expect(
      bothInside == EditorParsedTabularText(format: .csv, rows: [["hello, world", "value"]])
    )
    #expect(firstInside == EditorParsedTabularText(format: .csv, rows: [["a", "b"]]))
    #expect(proseInside == nil)
  }

  @Test func parse_MarkdownPipeTable_ReturnsNil() {
    // Arrange
    let plainMarkdown = "| A | B |\n| --- | --- |\n| 1 | 2 |"
    let commaMarkdown = "| A,B | C |\n| :---: | ---: |\n| 1 | 2 |"
    let tabMarkdown = "| A\tB | C |\n| --- | --- |\n| 1 | 2 |"
    let shortDelimiterMarkdown = "| A,B | C\tD | E |\n| :-- | :-: | --: |\n| 1 | 2 | 3 |"
    let singleDashDelimiter = "| A,B | C |\n| - | - |\n| 1 | 2 |"

    // Act
    let plainResult = EditorTabularTextParser.parse(plainMarkdown, insideTable: true)
    let commaResult = EditorTabularTextParser.parse(commaMarkdown, insideTable: true)
    let tabResult = EditorTabularTextParser.parse(tabMarkdown, insideTable: true)
    let shortResult = EditorTabularTextParser.parse(shortDelimiterMarkdown, insideTable: true)
    let singleDashResult = EditorTabularTextParser.parse(singleDashDelimiter, insideTable: true)

    // Assert
    #expect(plainResult == nil)
    #expect(commaResult == nil)
    #expect(tabResult == nil)
    #expect(shortResult == nil)
    #expect(singleDashResult == nil)
  }

  @Test func parse_MismatchedLongCSVProse_RejectsEarlyAndReturnsNil() {
    // Arrange
    let prose =
      "First, sentence, with, commas.\nSecond line without enough commas\nThird, line"

    // Act
    let outsideResult = EditorTabularTextParser.parse(prose, insideTable: false)
    let insideResult = EditorTabularTextParser.parse(prose, insideTable: true)

    // Assert
    #expect(outsideResult == nil)
    #expect(insideResult == nil)
  }

  @Test func parse_CSVWithEmptyDataRow_PreservesEmptyRow() {
    // Arrange
    let input = "a,b\n,\nc,d"

    // Act
    let result = EditorTabularTextParser.parse(input, insideTable: false)

    // Assert
    #expect(
      result
        == EditorParsedTabularText(
          format: .csv,
          rows: [
            ["a", "b"],
            ["", ""],
            ["c", "d"],
          ]
        )
    )
  }

  @Test func parseDelimited_EdgeCases_FollowsRFC4180() {
    // Arrange
    let trailingNewline = "a,b\n"
    let carriageReturnInQuotes = "\"a\rb\",\"c\r\nd\""
    let emptyEdgeFields = ",b,"
    let midFieldQuote = "foo\"bar,baz"
    let unclosedQuote = "\"abc,def"

    // Act
    let emptyRows = EditorTabularTextParser.parseDelimited("", delimiter: ",")
    let newlineRows = EditorTabularTextParser.parseDelimited(trailingNewline, delimiter: ",")
    let crRows = EditorTabularTextParser.parseDelimited(carriageReturnInQuotes, delimiter: ",")
    let edgeRows = EditorTabularTextParser.parseDelimited(emptyEdgeFields, delimiter: ",")
    let midQuoteRows = EditorTabularTextParser.parseDelimited(midFieldQuote, delimiter: ",")
    let unclosedRows = EditorTabularTextParser.parseDelimited(unclosedQuote, delimiter: ",")

    // Assert
    #expect(emptyRows.isEmpty)
    #expect(newlineRows == [["a", "b"]])
    #expect(crRows == [["a\nb", "c\nd"]])
    #expect(edgeRows == [["", "b", ""]])
    #expect(midQuoteRows == [["foo\"bar", "baz"]])
    #expect(unclosedRows == [["abc,def"]])
  }
}
