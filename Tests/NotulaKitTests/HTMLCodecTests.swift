import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct HTMLCodecTests {
  @Test func export_HeadingsParagraphsAndRule_RendersCleanHTML5() {
    // Arrange
    let source = "# Title\n## Subtitle\n\nFirst line\nSecond line\n\n---\n\nAfter rule"
    let document = NoteDocument(source: source, codec: GFMMarkdownCodec())

    // Act
    let html = document.export(using: HTMLCodec())

    // Assert
    #expect(HTMLCodec.formatIdentifier == "html")
    #expect(
      html == """
        <h1>Title</h1>
        <h2>Subtitle</h2>
        <p>First line
        Second line</p>
        <hr />
        <p>After rule</p>
        """
    )
  }

  @Test func export_InlineStylesAndLinks_RendersSemanticTags() {
    // Arrange
    let source = "**bold** *italic* ~~strike~~ `code` [link](https://example.com?a=1&b=2)"
    let document = NoteDocument(source: source, codec: GFMMarkdownCodec())

    // Act
    let html = document.export(using: HTMLCodec())

    // Assert
    #expect(
      html
        == "<p><strong>bold</strong> <em>italic</em> <del>strike</del> <code>code</code> <a href=\"https://example.com?a=1&amp;b=2\">link</a></p>"
    )
  }

  @Test func export_LinksWithTitles_RendersEscapedTitleAttribute() {
    // Arrange
    let source = #"[doc](https://example.com "Say \"Hi\" & <go>") [empty](/url "")"#
    let document = NoteDocument(source: source, codec: GFMMarkdownCodec())

    // Act
    let html = document.export(using: HTMLCodec())

    // Assert
    #expect(
      html
        == "<p><a href=\"https://example.com\" title=\"Say &quot;Hi&quot; &amp; &lt;go&gt;\">doc</a> <a href=\"/url\">empty</a></p>"
    )
  }

  @Test func export_ListsAndTaskLists_RendersNestedHTMLLists() {
    // Arrange
    let source = """
      - [ ] Open task
      - [x] Done task
        - Nested bullet
      3. Third
      4. Fourth
      """
    let document = NoteDocument(source: source, codec: GFMMarkdownCodec())

    // Act
    let html = document.export(using: HTMLCodec())

    // Assert
    #expect(
      html == """
        <ul>
        <li><input disabled="" type="checkbox"> Open task</li>
        <li><input checked="" disabled="" type="checkbox"> Done task
        <ul>
        <li>Nested bullet</li>
        </ul>
        </li>
        </ul>
        <ol start="3">
        <li>Third</li>
        <li>Fourth</li>
        </ol>
        """
    )
  }

  @Test func export_FencedCodeAndBlockquote_RendersPreCodeAndNestedQuotes() {
    // Arrange
    let source = """
      > Outer
      > > Inner

      ```swift
      let x = a < b && c > d
      ```
      """
    let document = NoteDocument(source: source, codec: GFMMarkdownCodec())

    // Act
    let html = document.export(using: HTMLCodec())

    // Assert
    #expect(
      html == """
        <blockquote>
        <p>Outer</p>
        <blockquote>
        <p>Inner</p>
        </blockquote>
        </blockquote>
        <pre><code class="language-swift">let x = a &lt; b &amp;&amp; c &gt; d
        </code></pre>
        """
    )
  }

  @Test func export_GFMTableWithAlignments_RendersTableAndCellInlineStyles() {
    // Arrange
    let source = """
      | Left | Center | Right |
      | :--- | :---: | ---: |
      | **a** | `b` | c |
      """
    let document = NoteDocument(source: source, codec: GFMMarkdownCodec())

    // Act
    let html = document.export(using: HTMLCodec())

    // Assert
    #expect(
      html == """
        <table>
        <thead>
        <tr>
        <th align="left">Left</th>
        <th align="center">Center</th>
        <th align="right">Right</th>
        </tr>
        </thead>
        <tbody>
        <tr>
        <td align="left"><strong>a</strong></td>
        <td align="center"><code>b</code></td>
        <td align="right">c</td>
        </tr>
        </tbody>
        </table>
        """
    )
  }

  @Test func export_GitHubAlerts_RendersAlertContainersWithTitles() {
    // Arrange
    let source = """
      > [!WARNING]
      > Watch **out**!

      > [!NOTE]
      > Helpful note.
      """
    let document = NoteDocument(source: source, codec: GFMMarkdownCodec())

    // Act
    let html = document.export(using: HTMLCodec())

    // Assert
    #expect(
      html == """
        <div class="markdown-alert markdown-alert-warning">
        <p class="markdown-alert-title">Warning</p>
        <p>Watch <strong>out</strong>!</p>
        </div>
        <div class="markdown-alert markdown-alert-note">
        <p class="markdown-alert-title">Note</p>
        <p>Helpful note.</p>
        </div>
        """
    )
  }

  @Test func export_SpecialHTMLCharacters_EscapesEntitiesSafely() {
    // Arrange
    let source = "5 < 10 & 20 > 15 \"quoted\""
    let document = NoteDocument(source: source, codec: GFMMarkdownCodec())

    // Act
    let html = document.export(using: HTMLCodec())

    // Assert
    #expect(html == "<p>5 &lt; 10 &amp; 20 &gt; 15 &quot;quoted&quot;</p>")
  }

  @Test func conformance_OneWayEncoder_DoesNotConformToBidirectionalCodec() {
    // Arrange
    let encoder: any DocumentEncoderProtocol = HTMLCodec()

    // Act
    let isBidirectional = (encoder as Any) is any DocumentCodecProtocol

    // Assert
    #expect(!isBidirectional)
  }

  @Test func selectedContent_HTMLCodecEncoder_ExportsSelectedFragment() {
    // Arrange
    let model = EditorModel(markdown: "# Title\nHello **world**!")
    model.select(
      anchor: TextPosition(paragraph: 1, offset: 0),
      head: TextPosition(paragraph: 1, offset: 11))

    // Act
    let html = model.selectedContent(using: HTMLCodec())

    // Assert
    #expect(html == "<p>Hello <strong>world</strong></p>")
  }

  @Test func export_ExplicitMetadata_RendersHTMLWithDocumentEncoderProtocol() {
    // Arrange
    let document = NoteDocument(source: "# Heading\n\nBody", codec: GFMMarkdownCodec())
    let metadata = DefaultDocumentMetadata(lineEnding: .crlf)

    // Act
    let html = document.export(using: HTMLCodec(), metadata: metadata)

    // Assert
    #expect(html == "<h1>Heading</h1>\n<p>Body</p>")
  }

  @Test func encode_UnsafeURLSchemes_OmitsDangerousAttributes() {
    // Arrange
    let codec = HTMLCodec()
    let metadata = DefaultDocumentMetadata(lineEnding: .lf)
    let lines = [
      LineContent("a", spans: [InlineSpan(0..<1, .link("javascript:alert(1)"))]),
      LineContent("b", spans: [InlineSpan(0..<1, .link("  JaVaScRiPt:alert(1)"))]),
      LineContent("c", spans: [InlineSpan(0..<1, .link("vbscript:msgbox(1)"))]),
      LineContent(
        "d", spans: [InlineSpan(0..<1, .link("data:text/html,<script>alert(1)</script>"))]),
      LineContent(
        block: BlockStyle(
          kind: .attachment(AttachmentReference(source: "javascript:alert(1)", alt: "x")))),
    ]

    // Act
    let html = codec.encode(lines, metadata: metadata)
    let lowercased = html.lowercased()

    // Assert
    #expect(!lowercased.contains("javascript:"))
    #expect(!lowercased.contains("vbscript:"))
    #expect(!lowercased.contains("data:text/html"))
    #expect(!lowercased.contains("href="))
    #expect(!lowercased.contains("src="))
  }

  @Test func encode_SafeURLSchemesAndRelativePaths_PreservesAttributes() {
    // Arrange
    let codec = HTMLCodec()
    let metadata = DefaultDocumentMetadata(lineEnding: .lf)
    let lines = [
      LineContent("https", spans: [InlineSpan(0..<5, .link("https://example.com"))]),
      LineContent("http", spans: [InlineSpan(0..<4, .link("http://example.com"))]),
      LineContent("mail", spans: [InlineSpan(0..<4, .link("mailto:test@example.com"))]),
      LineContent("anchor", spans: [InlineSpan(0..<6, .link("#section"))]),
      LineContent(
        block: BlockStyle(
          kind: .attachment(AttachmentReference(source: "/images/a.png", alt: "abs")))),
      LineContent(
        block: BlockStyle(
          kind: .attachment(AttachmentReference(source: "images/a.png", alt: "rel")))),
    ]

    // Act
    let html = codec.encode(lines, metadata: metadata)

    // Assert
    #expect(html.contains("<a href=\"https://example.com\">https</a>"))
    #expect(html.contains("<a href=\"http://example.com\">http</a>"))
    #expect(html.contains("<a href=\"mailto:test@example.com\">mail</a>"))
    #expect(html.contains("<a href=\"#section\">anchor</a>"))
    #expect(html.contains("<img src=\"/images/a.png\" alt=\"abs\" />"))
    #expect(html.contains("<img src=\"images/a.png\" alt=\"rel\" />"))
  }

  @Test func encode_ControlCharsAndDisallowedSchemes_OmitsHrefAttribute() {
    // Arrange
    let codec = HTMLCodec()
    let metadata = DefaultDocumentMetadata(lineEnding: .lf)
    let lines = [
      LineContent("ctrl", spans: [InlineSpan(0..<4, .link("\u{0001}javascript:alert(1)"))]),
      LineContent("tab", spans: [InlineSpan(0..<3, .link("java\tscript:alert(1)"))]),
      LineContent("lf", spans: [InlineSpan(0..<2, .link("java\nscript:alert(1)"))]),
      LineContent("del", spans: [InlineSpan(0..<3, .link("\u{007F}javascript:alert(1)"))]),
      LineContent("tel", spans: [InlineSpan(0..<3, .link("tel:1234"))]),
      LineContent("ftp", spans: [InlineSpan(0..<3, .link("ftp://example.com"))]),
    ]

    // Act
    let html = codec.encode(lines, metadata: metadata)

    // Assert
    #expect(!html.lowercased().contains("href="))
    #expect(!html.lowercased().contains("javascript"))
    #expect(!html.lowercased().contains("tel:"))
    #expect(!html.lowercased().contains("ftp://"))
  }

  @Test func encode_EmptyAndRelativeColonURLs_PreservesHrefAttribute() {
    // Arrange
    let codec = HTMLCodec()
    let metadata = DefaultDocumentMetadata(lineEnding: .lf)
    let lines = [
      LineContent("empty", spans: [InlineSpan(0..<5, .link(""))]),
      LineContent("query", spans: [InlineSpan(0..<5, .link("path?a=b:c"))]),
      LineContent("fragment", spans: [InlineSpan(0..<8, .link("#a:b"))]),
      LineContent("path", spans: [InlineSpan(0..<4, .link("foo/bar:baz"))]),
    ]

    // Act
    let html = codec.encode(lines, metadata: metadata)

    // Assert
    #expect(html.contains("<a href=\"\">empty</a>"))
    #expect(html.contains("<a href=\"path?a=b:c\">query</a>"))
    #expect(html.contains("<a href=\"#a:b\">fragment</a>"))
    #expect(html.contains("<a href=\"foo/bar:baz\">path</a>"))
  }
}
