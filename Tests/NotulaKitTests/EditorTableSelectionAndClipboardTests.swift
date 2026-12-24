import Testing

@testable import NotulaKit

struct EditorTableSelectionAndClipboardTests {
  // MARK: - Tests

  @Test func selection_ForwardAndReverseRectangle_NormalizesRangesAndCounts() {
    // Arrange
    let forward = EditorTableCellSelection(
      tableStartParagraph: 2,
      anchorRow: 1,
      anchorColumn: 1,
      headRow: 3,
      headColumn: 2
    )
    let reverse = EditorTableCellSelection(
      tableStartParagraph: 2,
      anchorRow: 3,
      anchorColumn: 2,
      headRow: 1,
      headColumn: 1
    )

    // Act
    let isForwardContained = forward.contains(row: 2, column: 2)
    let isOutsideContained = forward.contains(row: 0, column: 1)

    // Assert
    #expect(forward.rowRange == 1...3)
    #expect(forward.columnRange == 1...2)
    #expect(reverse.rowRange == 1...3)
    #expect(reverse.columnRange == 1...2)
    #expect(forward.selectedRowCount == 3)
    #expect(forward.selectedColumnCount == 2)
    #expect(!forward.isSingleCell)
    #expect(isForwardContained)
    #expect(!isOutsideContained)
  }

  @Test func selection_Factories_ProduceExpectedSingleRowAndColumnRanges() {
    // Arrange
    let single = EditorTableCellSelection.cell(tableStartParagraph: 4, row: 2, column: 1)
    let fullRow = EditorTableCellSelection.row(1, columnCount: 4, tableStartParagraph: 4)
    let fullColumn = EditorTableCellSelection.column(2, rowCount: 3, tableStartParagraph: 4)
    let emptyRow = EditorTableCellSelection.row(0, columnCount: 0, tableStartParagraph: 4)
    let emptyColumn = EditorTableCellSelection.column(0, rowCount: 0, tableStartParagraph: 4)

    // Act
    let singleContainsTarget = single.contains(row: 2, column: 1)
    let singleContainsNeighbor = single.contains(row: 2, column: 2)

    // Assert
    #expect(single.isSingleCell)
    #expect(singleContainsTarget)
    #expect(!singleContainsNeighbor)
    #expect(fullRow.rowRange == 1...1)
    #expect(fullRow.columnRange == 0...3)
    #expect(fullRow.selectedColumnCount == 4)
    #expect(fullColumn.rowRange == 0...2)
    #expect(fullColumn.columnRange == 2...2)
    #expect(fullColumn.selectedRowCount == 3)
    #expect(emptyRow.columnRange == 0...0)
    #expect(emptyColumn.rowRange == 0...0)
  }

  @Test func selection_NegativeCoordinates_ClampsToZero() {
    // Arrange
    let negativeValue = -3

    // Act
    let selection = EditorTableCellSelection(
      tableStartParagraph: negativeValue,
      anchorRow: -1,
      anchorColumn: -2,
      headRow: -5,
      headColumn: -4
    )

    // Assert
    #expect(selection.tableStartParagraph == 0)
    #expect(selection.anchorRow == 0)
    #expect(selection.anchorColumn == 0)
    #expect(selection.headRow == 0)
    #expect(selection.headColumn == 0)
    #expect(selection.isSingleCell)
  }

  @Test func clipboardFormatter_HeaderAndAlignments_FormatsTSVHTMLAndMarkdown() {
    // Arrange
    let rows = [
      ["Name", "Count", "Ratio", "Note"],
      ["Alpha", "10", "0.5", "ok"],
    ]
    let alignments: [TableAlignment] = [.left, .center, .right, .none]

    // Act
    let data = EditorTableClipboardFormatter.format(
      rows: rows,
      includesHeaderRow: true,
      alignments: alignments
    )

    // Assert
    #expect(data.plainTextTSV == "Name\tCount\tRatio\tNote\nAlpha\t10\t0.5\tok")
    #expect(
      data.html
        == "<table><thead><tr><th style=\"text-align:left\">Name</th><th style=\"text-align:center\">Count</th><th style=\"text-align:right\">Ratio</th><th>Note</th></tr></thead><tbody><tr><td style=\"text-align:left\">Alpha</td><td style=\"text-align:center\">10</td><td style=\"text-align:right\">0.5</td><td>ok</td></tr></tbody></table>"
    )
    #expect(
      data.markdown
        == "| Name | Count | Ratio | Note |\n| :--- | :---: | ---: | --- |\n| Alpha | 10 | 0.5 | ok |"
    )
  }

  @Test func clipboardFormatter_WithoutHeaderRow_UsesTbodyAndEmptyMarkdownHeader() {
    // Arrange
    let rows = [
      ["A", "B"],
      ["1", "2"],
    ]

    // Act
    let data = EditorTableClipboardFormatter.format(rows: rows, includesHeaderRow: false)

    // Assert
    #expect(data.plainTextTSV == "A\tB\n1\t2")
    #expect(
      data.html
        == "<table><tbody><tr><td>A</td><td>B</td></tr><tr><td>1</td><td>2</td></tr></tbody></table>"
    )
    #expect(data.markdown == "|  |  |\n| --- | --- |\n| A | B |\n| 1 | 2 |")
  }

  @Test func clipboardFormatter_SpecialCharactersAndNewlines_EscapesPerFormat() {
    // Arrange
    let rows = [
      ["H1", "H2"],
      ["a\tb\n\"c\"", "x & <y> | \"z\"\r\nline2"],
    ]

    // Act
    let data = EditorTableClipboardFormatter.format(rows: rows, includesHeaderRow: true)

    // Assert
    #expect(data.plainTextTSV == "H1\tH2\n\"a\tb\n\"\"c\"\"\"\t\"x & <y> | \"\"z\"\"\r\nline2\"")
    #expect(
      data.html
        == "<table><thead><tr><th>H1</th><th>H2</th></tr></thead><tbody><tr><td>a\tb<br>&quot;c&quot;</td><td>x &amp; &lt;y&gt; | &quot;z&quot;<br>line2</td></tr></tbody></table>"
    )
    #expect(
      data.markdown
        == "| H1 | H2 |\n| --- | --- |\n| a\tb<br>\"c\" | x & <y> \\| \"z\"<br>line2 |"
    )
  }

  @Test func clipboardFormatter_EmptyAndRaggedRows_NormalizesOrReturnsEmpty() {
    // Arrange
    let emptyRows: [[String]] = []
    let zeroColumnRows: [[String]] = [[]]
    let raggedRows = [["A", "B", "C"], ["1"]]

    // Act
    let emptyData = EditorTableClipboardFormatter.format(rows: emptyRows)
    let zeroColumnData = EditorTableClipboardFormatter.format(rows: zeroColumnRows)
    let raggedData = EditorTableClipboardFormatter.format(rows: raggedRows)

    // Assert
    #expect(emptyData == EditorTableClipboardData(plainTextTSV: "", html: "", markdown: ""))
    #expect(zeroColumnData == EditorTableClipboardData(plainTextTSV: "", html: "", markdown: ""))
    #expect(raggedData.plainTextTSV == "A\tB\tC\n1\t\t")
    #expect(
      raggedData.html
        == "<table><thead><tr><th>A</th><th>B</th><th>C</th></tr></thead><tbody><tr><td>1</td><td></td><td></td></tr></tbody></table>"
    )
    #expect(raggedData.markdown == "| A | B | C |\n| --- | --- | --- |\n| 1 |  |  |")
  }
}
