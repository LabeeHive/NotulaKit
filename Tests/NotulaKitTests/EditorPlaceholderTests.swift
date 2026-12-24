import CoreGraphics
import Foundation
import Testing

@testable import NotulaKit

struct EditorPlaceholderTests {
  // MARK: - Tests

  @Test func placeholder_EmptyDocIMETypingAndBlocks_TogglesVisibilityWithoutMutatingMarkdown()
    throws
  {
    // Arrange
    let theme = NoteTheme.standard(dark: false, bodySize: 15)
    let model = EditorModel(markdown: "")
    let layout = NoteLayout(width: 320, theme: theme)
    layout.update(model)

    // Act
    let showingWhenNil = layout.isShowingPlaceholder
    let bytesWithoutPlaceholder = try renderRGBA(layout: layout, width: 320, height: 60)

    layout.placeholder = ""
    let showingWhenEmptyString = layout.isShowingPlaceholder

    layout.placeholder = "Write a note..."
    let showingWhenEmptyDoc = layout.isShowingPlaceholder
    let bytesWithPlaceholder = try renderRGBA(layout: layout, width: 320, height: 60)

    model.setMarked("あ", selected: 1..<1)
    layout.update(model)
    let showingDuringIME = layout.isShowingPlaceholder
    model.cancelComposition()
    layout.update(model)
    let showingAfterIMECancel = layout.isShowingPlaceholder

    model.setBlock { _ in BlockStyle(kind: .heading(level: 1)) }
    layout.update(model)
    let showingOnEmptyHeading = layout.isShowingPlaceholder
    model.setBlock { _ in BlockStyle(kind: .paragraph) }
    layout.update(model)

    model.newline()
    layout.update(model)
    let showingOnTwoEmptyParagraphs = layout.isShowingPlaceholder
    model.deleteBackward()
    layout.update(model)

    model.insert("Hello")
    layout.update(model)
    let showingWithText = layout.isShowingPlaceholder
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 0, offset: 5))
    model.deleteBackward()
    layout.update(model)
    let showingAfterCleared = layout.isShowingPlaceholder

    // Assert
    #expect(!showingWhenNil)
    #expect(!showingWhenEmptyString)
    #expect(showingWhenEmptyDoc)
    #expect(bytesWithPlaceholder != bytesWithoutPlaceholder)
    #expect(!showingDuringIME)
    #expect(showingAfterIMECancel)
    #expect(!showingOnEmptyHeading)
    #expect(!showingOnTwoEmptyParagraphs)
    #expect(!showingWithText)
    #expect(showingAfterCleared)
    #expect(model.document.exportMarkdown().isEmpty)
  }

  @Test func placeholder_ThemeAndWidthChanges_InvalidatesCacheAndRendersUpdatedStyle() throws {
    // Arrange
    let model = EditorModel(markdown: "")
    let lightTheme = NoteTheme.standard(dark: false, bodySize: 15)
    let largeTheme = lightTheme.with(bodySize: 28)
    let layout = NoteLayout(width: 240, theme: lightTheme)
    layout.placeholder = "A longer placeholder string that wraps when narrow"
    layout.update(model)

    // Act
    let smallBytes = try renderRGBA(layout: layout, width: 240, height: 80)
    _ = layout.setTheme(largeTheme)
    layout.update(model)
    let largeBytes = try renderRGBA(layout: layout, width: 240, height: 80)
    layout.setWidth(90)
    layout.update(model)
    let narrowBytes = try renderRGBA(layout: layout, width: 90, height: 80)

    // Assert
    #expect(layout.isShowingPlaceholder)
    #expect(smallBytes != largeBytes)
    #expect(!narrowBytes.allSatisfy { $0 == 0 })
  }

  @Test func placeholder_WithFixedBlankLineMode_PreservesFullFirstLineHeightForCaret() {
    // Arrange
    let model = EditorModel(markdown: "")
    let fixedTheme = NoteTheme.standard(dark: false, bodySize: 15).with(
      blankLineDisplayMode: .fixed(8))
    let layout = NoteLayout(width: 320, theme: fixedTheme)
    layout.update(model)

    // Act
    let heightWithoutPlaceholder = layout.layout(0).height
    layout.placeholder = "Write here..."
    layout.update(model)
    let heightWithPlaceholder = layout.layout(0).height

    // Assert
    #expect(heightWithoutPlaceholder == 8)
    #expect(heightWithPlaceholder > 12)
  }

  // MARK: - Private methods

  private func renderRGBA(layout: NoteLayout, width: Int, height: Int) throws -> [UInt8] {
    var buffer = [UInt8](repeating: 0, count: width * height * 4)
    let context = try #require(
      buffer.withUnsafeMutableBytes { raw in
        CGContext(
          data: raw.baseAddress,
          width: width,
          height: height,
          bitsPerComponent: 8,
          bytesPerRow: width * 4,
          space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      })
    layout.draw(in: context, rect: CGRect(x: 0, y: 0, width: width, height: height))
    return buffer
  }
}
