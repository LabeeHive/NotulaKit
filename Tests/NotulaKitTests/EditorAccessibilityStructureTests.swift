import Foundation
import Testing

@testable import NotulaKit

struct EditorAccessibilityStructureTests {
  @Test func items_HeadingsAndSpecificLevels_ReturnsMatchingHeadingsWithLinearRanges() {
    // Arrange
    let model = EditorModel(markdown: "# Title\nBody text\n## Sub\n### Deep\n## Second")

    // Act
    let allHeadings = EditorAccessibilityNavigator.items(in: model, matching: .headings)
    let level2Headings = EditorAccessibilityNavigator.items(in: model, matching: .headingLevel(2))
    let level4Headings = EditorAccessibilityNavigator.items(in: model, matching: .headingLevel(4))

    // Assert
    #expect(allHeadings.count == 4)
    #expect(
      allHeadings[0]
        == EditorAccessibilityElementInfo(
          paragraphIndex: 0,
          linearRange: 0..<5,
          kind: .heading(level: 1),
          label: "Title"
        )
    )
    #expect(allHeadings[1].kind == .heading(level: 2))
    #expect(allHeadings[1].label == "Sub")
    #expect(allHeadings[2].kind == .heading(level: 3))
    #expect(allHeadings[3].kind == .heading(level: 2))
    #expect(allHeadings[3].label == "Second")
    #expect(level2Headings.map(\.label) == ["Sub", "Second"])
    #expect(level4Headings.isEmpty)
  }

  @Test func items_Links_ReturnsLinkTargetsAndLabels() {
    // Arrange
    let model = EditorModel(
      markdown: "Visit [Example](https://example.com) and [Docs](https://docs.example.com)."
    )

    // Act
    let links = EditorAccessibilityNavigator.items(in: model, matching: .links)

    // Assert
    #expect(links.count == 2)
    #expect(links[0].kind == .link(target: "https://example.com"))
    #expect(links[0].label == "Example")
    #expect(links[0].linearRange == 6..<13)
    #expect(links[1].kind == .link(target: "https://docs.example.com"))
    #expect(links[1].label == "Docs")
    #expect(links[1].linearRange == 18..<22)
  }

  @Test func items_Tasks_ReturnsOpenAndCompletedStates() {
    // Arrange
    let model = EditorModel(markdown: "- [ ] First\n- [x] Second\n- Regular")

    // Act
    let tasks = EditorAccessibilityNavigator.items(in: model, matching: .tasks)

    // Assert
    #expect(tasks.count == 2)
    #expect(tasks[0].kind == .task(isCompleted: false))
    #expect(tasks[0].label == "First")
    #expect(tasks[1].kind == .task(isCompleted: true))
    #expect(tasks[1].label == "Second")
  }

  @Test func items_TablesAndTableCellInfo_ReturnsAccurateDimensionsAndCoordinates() {
    // Arrange
    let markdown = "| Name | Role |\n| --- | --- |\n| Alice | Admin |\n| Bob | User |"
    let model = EditorModel(markdown: markdown)

    // Act
    let tables = EditorAccessibilityNavigator.items(in: model, matching: .tables)
    let headerCol0 = EditorAccessibilityNavigator.tableCellInfo(
      at: TextPosition(paragraph: 0, offset: 0), in: model.document)
    let headerCol1 = EditorAccessibilityNavigator.tableCellInfo(
      at: TextPosition(paragraph: 0, offset: 6), in: model.document)
    let delimiterInfo = EditorAccessibilityNavigator.tableCellInfo(
      at: TextPosition(paragraph: 1, offset: 0), in: model.document)
    let bodyRow1Col0 = EditorAccessibilityNavigator.tableCellInfo(
      at: TextPosition(paragraph: 2, offset: 0), in: model.document)
    let bodyRow2Col1 = EditorAccessibilityNavigator.tableCellInfo(
      at: TextPosition(paragraph: 3, offset: 5), in: model.document)

    // Assert
    #expect(tables.count == 1)
    #expect(tables[0].paragraphIndex == 0)
    #expect(tables[0].kind == .table(rowCount: 3, columnCount: 2))
    #expect(tables[0].label == "Name | Role")
    #expect(
      headerCol0
        == EditorAccessibilityTableCellInfo(
          row: 0, rowCount: 3, column: 0, columnCount: 2, isHeader: true
        )
    )
    #expect(
      headerCol1
        == EditorAccessibilityTableCellInfo(
          row: 0, rowCount: 3, column: 1, columnCount: 2, isHeader: true
        )
    )
    #expect(delimiterInfo == nil)
    #expect(
      bodyRow1Col0
        == EditorAccessibilityTableCellInfo(
          row: 1, rowCount: 3, column: 0, columnCount: 2, isHeader: false
        )
    )
    #expect(
      bodyRow2Col1
        == EditorAccessibilityTableCellInfo(
          row: 2, rowCount: 3, column: 1, columnCount: 2, isHeader: false
        )
    )
  }

  @Test func items_Images_UsesAltThenTitleThenSourceAsLabel() {
    // Arrange
    let contents = [
      LineContent(
        block: BlockStyle(
          kind: .attachment(
            AttachmentReference(source: "photo.png", alt: "Sunset photo", title: "Evening")
          )
        )
      ),
      LineContent(
        block: BlockStyle(
          kind: .attachment(
            AttachmentReference(source: "chart.png", alt: "", title: "Quarterly chart")
          )
        )
      ),
      LineContent(
        block: BlockStyle(
          kind: .attachment(
            AttachmentReference(source: "fallback.png", alt: "   ", title: nil)
          )
        )
      ),
    ]
    let model = makeModel(contents: contents)

    // Act
    let images = EditorAccessibilityNavigator.items(in: model, matching: .images)

    // Assert
    #expect(images.count == 3)
    #expect(images[0].kind == .image(alt: "Sunset photo", source: "photo.png"))
    #expect(images[0].label == "Sunset photo")
    #expect(images[1].kind == .image(alt: "", source: "chart.png"))
    #expect(images[1].label == "Quarterly chart")
    #expect(images[2].kind == .image(alt: "   ", source: "fallback.png"))
    #expect(images[2].label == "fallback.png")
  }

  @Test func listItemMetadataAndItems_NestedMixedAndTaskLists_ComputesIndexLevelAndPrefix() {
    // Arrange
    let markdown = """
      - Alpha
      - Beta
        - Nested one
        - Nested two
      - Gamma
      1. First
      2. Second
      - [ ] Open
      - [x] Done
      """
    let model = EditorModel(markdown: markdown)

    // Act
    let listItems = EditorAccessibilityNavigator.items(in: model, matching: .lists)
    let alpha = EditorAccessibilityNavigator.listItemMetadata(for: 0, in: model.document)
    let nestedTwo = EditorAccessibilityNavigator.listItemMetadata(for: 3, in: model.document)
    let gamma = EditorAccessibilityNavigator.listItemMetadata(for: 4, in: model.document)
    let secondOrdered = EditorAccessibilityNavigator.listItemMetadata(for: 6, in: model.document)
    let openTask = EditorAccessibilityNavigator.listItemMetadata(for: 7, in: model.document)
    let doneTask = EditorAccessibilityNavigator.listItemMetadata(for: 8, in: model.document)

    // Assert
    #expect(listItems.count == 9)
    #expect(alpha == EditorAccessibilityListItemMetadata(prefix: "•", index: 0, level: 0))
    #expect(nestedTwo == EditorAccessibilityListItemMetadata(prefix: "◦", index: 1, level: 1))
    #expect(gamma == EditorAccessibilityListItemMetadata(prefix: "•", index: 2, level: 0))
    #expect(secondOrdered == EditorAccessibilityListItemMetadata(prefix: "2.", index: 1, level: 0))
    #expect(openTask == EditorAccessibilityListItemMetadata(prefix: "☐", index: 0, level: 0))
    #expect(doneTask == EditorAccessibilityListItemMetadata(prefix: "☑", index: 1, level: 0))
    #expect(listItems[0].kind == .listItem(isOrdered: false, index: 0, level: 0))
    #expect(listItems[3].kind == .listItem(isOrdered: false, index: 1, level: 1))
    #expect(listItems[4].kind == .listItem(isOrdered: false, index: 2, level: 0))
    #expect(listItems[5].kind == .listItem(isOrdered: true, index: 0, level: 0))
    #expect(listItems[6].kind == .listItem(isOrdered: true, index: 1, level: 0))
  }

  @Test func listItemMetadata_SeparatedByParagraph_ResetsIndex() {
    // Arrange
    let model = EditorModel(markdown: "- One\n- Two\n\nBreak\n\n- Restart")

    // Act
    let afterBreak = EditorAccessibilityNavigator.listItemMetadata(for: 5, in: model.document)
    let plainMeta = EditorAccessibilityNavigator.listItemMetadata(for: 3, in: model.document)

    // Assert
    #expect(afterBreak == EditorAccessibilityListItemMetadata(prefix: "•", index: 0, level: 0))
    #expect(plainMeta == nil)
  }

  @Test func items_MisspelledWords_SortsClampsAndExtractsLabels() {
    // Arrange
    let model = EditorModel(markdown: "This has teh and wrng words.")

    // Act
    let items = EditorAccessibilityNavigator.items(
      in: model,
      matching: .misspelledWords,
      misspelledRanges: [17..<21, 9..<12, 25..<99, 5..<5]
    )

    // Assert
    #expect(items.count == 3)
    #expect(items[0].linearRange == 9..<12)
    #expect(items[0].label == "teh")
    #expect(items[0].kind == .misspelledWord)
    #expect(items[1].linearRange == 17..<21)
    #expect(items[1].label == "wrng")
    #expect(items[2].linearRange == 25..<28)
    #expect(items[2].label == "ds.")
  }

  @Test func nextItem_ForwardBackwardAndFilter_NavigatesCorrectly() {
    // Arrange
    let items = [
      EditorAccessibilityElementInfo(
        paragraphIndex: 0, linearRange: 0..<5, kind: .heading(level: 1), label: "Intro"
      ),
      EditorAccessibilityElementInfo(
        paragraphIndex: 2, linearRange: 10..<20, kind: .heading(level: 2), label: "Setup Guide"
      ),
      EditorAccessibilityElementInfo(
        paragraphIndex: 4, linearRange: 30..<42, kind: .heading(level: 2), label: "API Reference"
      ),
      EditorAccessibilityElementInfo(
        paragraphIndex: 6, linearRange: 50..<61, kind: .heading(level: 2), label: "Setup Tests"
      ),
    ]

    // Act
    let firstForward = EditorAccessibilityNavigator.nextItem(
      in: items, from: nil, forward: true)
    let firstBackward = EditorAccessibilityNavigator.nextItem(
      in: items, from: nil, forward: false)
    let afterFirst = EditorAccessibilityNavigator.nextItem(
      in: items, from: 0..<5, forward: true)
    let beforeLast = EditorAccessibilityNavigator.nextItem(
      in: items, from: 50..<61, forward: false)
    let pastEnd = EditorAccessibilityNavigator.nextItem(
      in: items, from: 50..<61, forward: true)
    let filteredForward = EditorAccessibilityNavigator.nextItem(
      in: items, from: nil, forward: true, filter: "setup")
    let filteredNext = EditorAccessibilityNavigator.nextItem(
      in: items, from: 10..<20, forward: true, filter: "SETUP")
    let filteredMiss = EditorAccessibilityNavigator.nextItem(
      in: items, from: nil, forward: true, filter: "nonexistent")

    // Assert
    #expect(firstForward == items[0])
    #expect(firstBackward == items[3])
    #expect(afterFirst == items[1])
    #expect(beforeLast == items[2])
    #expect(pastEnd == nil)
    #expect(filteredForward == items[1])
    #expect(filteredNext == items[3])
    #expect(filteredMiss == nil)
  }

  @Test func structuralDescription_VariousBlocksAndOutOfBounds_ReturnsStructuredMetadata() {
    // Arrange
    let contents = [
      LineContent(text: Array("Title".utf16), block: BlockStyle(kind: .heading(level: 2))),
      LineContent(
        text: Array("Ship it".utf16),
        block: BlockStyle(kind: .bullet(marker: 0x2D, task: .done))
      ),
      LineContent(
        block: BlockStyle(
          kind: .attachment(
            AttachmentReference(source: "diagram.svg", alt: "Architecture", title: "v2"))
        )
      ),
      LineContent(text: Array("Plain".utf16)),
    ]
    let model = makeModel(contents: contents)

    // Act
    let heading = EditorAccessibilityNavigator.structuralDescription(
      at: TextPosition(paragraph: 0, offset: 0), in: model.document)
    let task = EditorAccessibilityNavigator.structuralDescription(
      at: TextPosition(paragraph: 1, offset: 0), in: model.document)
    let image = EditorAccessibilityNavigator.structuralDescription(
      at: TextPosition(paragraph: 2, offset: 0), in: model.document)
    let plain = EditorAccessibilityNavigator.structuralDescription(
      at: TextPosition(paragraph: 3, offset: 0), in: model.document)
    let outOfBounds = EditorAccessibilityNavigator.structuralDescription(
      at: TextPosition(paragraph: 99, offset: 0), in: model.document)

    // Assert
    #expect(heading?.headingLevel == 2)
    #expect(heading?.taskIsCompleted == nil)
    #expect(task?.taskIsCompleted == true)
    #expect(task?.listItem == EditorAccessibilityListItemMetadata(prefix: "☑", index: 0, level: 0))
    #expect(
      image?.attachment
        == EditorAccessibilityAttachmentInfo(
          alt: "Architecture", title: "v2", source: "diagram.svg")
    )
    #expect(
      plain
        == EditorAccessibilityParagraphStructure(
          headingLevel: nil,
          listItem: nil,
          taskIsCompleted: nil,
          tableCell: nil,
          attachment: nil
        )
    )
    #expect(outOfBounds == nil)
  }

  private func makeModel(contents: [LineContent]) -> EditorModel {
    EditorModel(
      document: NoteDocument(contents: contents),
      history: History(
        groupDelay: 0.5, maxEntries: 200, now: { Date.timeIntervalSinceReferenceDate })
    )
  }
}
