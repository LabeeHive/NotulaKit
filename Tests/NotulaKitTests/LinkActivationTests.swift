import Foundation
import Testing

@testable import NotulaKit

struct LinkActivationTests {
  @Test func linkActivation_TimestampLink_ReturnsExactMetadata() throws {
    // Arrange
    let model = EditorModel(markdown: "Watch [12:34](https://youtu.be/abc?t=754) now")

    // Act
    let activation = model.linkActivation(at: TextPosition(paragraph: 0, offset: 6))
    let insideEnd = model.linkActivation(at: TextPosition(paragraph: 0, offset: 10))
    let afterLink = model.linkActivation(at: TextPosition(paragraph: 0, offset: 11))

    // Assert
    #expect(
      activation
        == LinkActivation(
          url: try #require(URL(string: "https://youtu.be/abc?t=754")),
          rawURL: "https://youtu.be/abc?t=754",
          displayText: "12:34",
          paragraphIndex: 0,
          range: 6..<11
        ))
    #expect(insideEnd == activation)
    #expect(afterLink == nil)
  }

  @Test func linkActivation_JapaneseAndEmojiText_ComputesUTF16RangeAndDisplayText() throws {
    // Arrange
    let model = EditorModel(markdown: "😀前[日本語🎬リンク](https://example.com/jp)後")

    // Act
    let beforeLink = model.linkActivation(at: TextPosition(paragraph: 0, offset: 2))
    let onLink = model.linkActivation(at: TextPosition(paragraph: 0, offset: 3))
    let onEmojiInsideLink = model.linkActivation(at: TextPosition(paragraph: 0, offset: 7))
    let afterLink = model.linkActivation(at: TextPosition(paragraph: 0, offset: 11))

    // Assert
    #expect(beforeLink == nil)
    #expect(
      onLink
        == LinkActivation(
          url: try #require(URL(string: "https://example.com/jp")),
          rawURL: "https://example.com/jp",
          displayText: "日本語🎬リンク",
          paragraphIndex: 0,
          range: 3..<11
        ))
    #expect(onEmojiInsideLink == onLink)
    #expect(afterLink == nil)
  }

  @Test func linkActivation_ReferenceLink_ResolvesDestinationAndParagraphIndex() throws {
    // Arrange
    let markdown =
      "First paragraph\nSee [Reference Guide][guide] here\n\n[guide]: https://example.org/guide"
    let model = EditorModel(markdown: markdown)

    // Act
    let activation = model.linkActivation(at: TextPosition(paragraph: 1, offset: 6))

    // Assert
    #expect(
      activation
        == LinkActivation(
          url: try #require(URL(string: "https://example.org/guide")),
          rawURL: "https://example.org/guide",
          displayText: "Reference Guide",
          paragraphIndex: 1,
          range: 4..<19
        ))
  }

  @Test func linkActivation_DuringIMEComposition_ReturnsNil() {
    // Arrange
    let model = EditorModel(markdown: "Open [Docs](https://example.com/docs)")
    model.setCaret(TextPosition(paragraph: 0, offset: 6))
    model.setMarked("へんかん", selected: 0..<4)

    // Act
    let activation = model.linkActivation(at: TextPosition(paragraph: 0, offset: 6))

    // Assert
    #expect(activation == nil)
  }

  @Test func linkActivation_NonLinkAndOutOfBoundsPositions_ReturnsNil() {
    // Arrange
    let model = EditorModel(markdown: "Plain text without links")

    // Act
    let plainText = model.linkActivation(at: TextPosition(paragraph: 0, offset: 3))
    let negativeParagraph = model.linkActivation(at: TextPosition(paragraph: -1, offset: 0))
    let outOfBoundsParagraph = model.linkActivation(at: TextPosition(paragraph: 2, offset: 0))

    // Assert
    #expect(plainText == nil)
    #expect(negativeParagraph == nil)
    #expect(outOfBoundsParagraph == nil)
  }
}
