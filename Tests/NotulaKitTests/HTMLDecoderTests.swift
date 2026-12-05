import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct HTMLDecoderTests {
  @Test func decode_HeadingsH1ToH6_ProducesHeadingBlocksWithInlineSpans() {
    // Arrange
    let html = """
      <h1>One</h1>
      <h2>Two <strong>bold</strong></h2>
      <h3>Three</h3>
      <h4>Four</h4>
      <h5>Five</h5>
      <h6>Six</h6>
      """
    let decoder = HTMLDecoder()

    // Act
    let lines = decoder.decode(html)

    // Assert
    #expect(lines.count == 6)
    #expect(
      lines.map(\.block.kind) == [
        .heading(level: 1),
        .heading(level: 2),
        .heading(level: 3),
        .heading(level: 4),
        .heading(level: 5),
        .heading(level: 6),
      ])
    #expect(lines.map(\.string) == ["One", "Two bold", "Three", "Four", "Five", "Six"])
    #expect(lines[1].spans == [InlineSpan(4..<8, .bold)])
  }

  @Test func decode_ParagraphsDivsAndLineBreaks_PreservesStructureAndHardBreaks() {
    // Arrange
    let html = """
      <p>First<br />Second</p>
      <p>Third</p>
      <div>Line A</div><div><br></div><div>Line B</div>
      """
    let decoder = HTMLDecoder()

    // Act
    let lines = decoder.decode(html)

    // Assert
    #expect(lines.map(\.string) == ["First", "Second", "", "Third", "Line A", "", "Line B"])
    #expect(lines[0].block.hardBreak == .spaces)
    #expect(lines[1].block.hardBreak == .none)
    #expect(lines[2].block == .paragraph)
    #expect(lines[3].block == .paragraph)
  }

  @Test func decode_InlineStylesAndCSSSpans_AppliesAllInlineStyleSpans() {
    // Arrange
    let html = """
      <p><b>b</b> <strong>strong</strong> <i>i</i> <em>em</em> <s>s</s> <del>del</del> <strike>strike</strike> <code>code</code> <mark>mark</mark></p>
      <p><span style="font-weight: 700; font-style: italic; text-decoration: line-through">styled</span> <b style="font-weight: normal">plain</b></p>
      """
    let decoder = HTMLDecoder()

    // Act
    let lines = decoder.decode(html)

    // Assert
    #expect(lines.count == 3)
    #expect(lines[0].string == "b strong i em s del strike code mark")
    #expect(lines[0].styles(at: 0) == [.bold])
    #expect(lines[0].styles(at: 2) == [.bold])
    #expect(lines[0].styles(at: 9) == [.italic])
    #expect(lines[0].styles(at: 11) == [.italic])
    #expect(lines[0].styles(at: 14) == [.strike])
    #expect(lines[0].styles(at: 16) == [.strike])
    #expect(lines[0].styles(at: 20) == [.strike])
    #expect(lines[0].styles(at: 27) == [.code])
    #expect(lines[0].styles(at: 32) == [.highlight])
    #expect(lines[2].string == "styled plain")
    #expect(lines[2].styles(at: 0) == [.bold, .italic, .strike])
    #expect(lines[2].styles(at: 7).isEmpty)
  }

  @Test func decode_NestedStylesWithEmojiAndHardBreak_PreservesUTF16Ranges() {
    // Arrange
    let html = "<p>前<strong>絵文字😀<br>続き</strong>後</p>"
    let decoder = HTMLDecoder()

    // Act
    let lines = decoder.decode(html)

    // Assert
    #expect(lines.count == 2)
    #expect(lines[0].string == "前絵文字😀")
    #expect(lines[0].spans == [InlineSpan(1..<6, .bold)])
    #expect(lines[0].block.hardBreak == .spaces)
    #expect(lines[1].string == "続き後")
    #expect(lines[1].spans == [InlineSpan(0..<2, .bold)])
  }

  @Test func decode_LinksWithSafeAndDangerousSchemes_KeepsSafeLinksAndStripsUnsafeSchemes() {
    // Arrange
    let html = """
      <p>
      <a href="https://example.com?a=1&amp;b=2" title="Site &quot;Title&quot;">https</a>
      <a href="http://example.org">http</a>
      <a href="mailto:test@example.com">mail</a>
      <a href="/docs/guide">rel</a>
      <a href="javascript:alert(1)"><strong>js</strong></a>
      <a href="  JaVaScRiPt:alert(2)">mixed</a>
      <a href="java&#x09;script:alert(3)">tab</a>
      <a href="vbscript:msgbox(1)">vbs</a>
      <a href="data:text/html,&lt;script&gt;alert(1)&lt;/script&gt;">data</a>
      </p>
      """
    let decoder = HTMLDecoder()

    // Act
    let lines = decoder.decode(html)

    // Assert
    #expect(lines.count == 1)
    let line = lines[0]
    #expect(line.string == "https http mail rel js mixed tab vbs data")
    let links = line.spans.compactMap { span -> (String, String?)? in
      guard case .link(let url, let title) = span.style else { return nil }
      return (url, title)
    }
    #expect(links.count == 4)
    #expect(links[0].0 == "https://example.com?a=1&b=2")
    #expect(links[0].1 == "Site \"Title\"")
    #expect(links[1].0 == "http://example.org")
    #expect(links[2].0 == "mailto:test@example.com")
    #expect(links[3].0 == "/docs/guide")
    let boldSpans = line.spans.filter { $0.style == .bold }
    #expect(boldSpans.count == 1)
    #expect(line.slice(boldSpans[0].range).string == "js")
  }

  @Test func decode_ImagesSafeAndUnsafe_EmitsAttachmentOrFallsBackToAltText() {
    // Arrange
    let html = """
      <p>Before <img src="https://example.com/pic.png" alt="Photo" title="Caption" /> After</p>
      <figure><img src="/local/a.png" alt="Local" /></figure>
      <p><img src="javascript:alert(1)" alt="Blocked" /><img src="data:image/svg+xml,evil" alt="DataAlt" /></p>
      """
    let decoder = HTMLDecoder()

    // Act
    let lines = decoder.decode(html)

    // Assert
    #expect(lines.count == 5)
    #expect(lines[0].string == "Before")
    #expect(
      lines[1].block.kind
        == .attachment(
          AttachmentReference(source: "https://example.com/pic.png", alt: "Photo", title: "Caption")
        ))
    #expect(lines[2].string == "After")
    #expect(
      lines[3].block.kind
        == .attachment(AttachmentReference(source: "/local/a.png", alt: "Local", title: nil)))
    #expect(lines[4].block.kind == .paragraph)
    #expect(lines[4].string == "BlockedDataAlt")
  }

  @Test func decode_NestedListsAndTaskCheckboxes_PreservesDepthNumberingAndTaskMarks() {
    // Arrange
    let html = """
      <ul>
        <li><input type="checkbox" disabled> Open task</li>
        <li><p><input type="checkbox" checked> Done task</p>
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
    let decoder = HTMLDecoder()

    // Act
    let lines = decoder.decode(html)

    // Assert
    #expect(lines.count == 5)
    #expect(lines[0].string == "Open task")
    #expect(lines[0].block == BlockStyle(kind: .bullet(marker: 0x2D, task: .open), depth: 0))
    #expect(lines[1].string == "Done task")
    #expect(lines[1].block == BlockStyle(kind: .bullet(marker: 0x2D, task: .done), depth: 0))
    #expect(lines[2].string == "Nested bullet")
    #expect(lines[2].block == BlockStyle(kind: .bullet(marker: 0x2D, task: nil), depth: 1))
    #expect(lines[3].string == "Third")
    #expect(
      lines[3].block == BlockStyle(kind: .ordered(number: 3, delimiter: 0x2E, task: nil), depth: 0))
    #expect(lines[4].string == "Fourth")
    #expect(
      lines[4].block == BlockStyle(kind: .ordered(number: 4, delimiter: 0x2E, task: nil), depth: 0))
  }

  @Test func decode_BlockquotesRuleAndCodeBlocks_PreservesQuotesLanguageAndVerbatimText() {
    // Arrange
    let html = """
      <blockquote>
        <p>Outer</p>
        <blockquote>
          <p>Inner</p>
        </blockquote>
      </blockquote>
      <hr />
      <pre><code class="language-swift"><span class="kw">let</span> x = a &lt; b &amp;&amp; c &gt; d
        return x
      </code></pre>
      <pre>plain
      code</pre>
      """
    let decoder = HTMLDecoder()

    // Act
    let lines = decoder.decode(html)

    // Assert
    #expect(lines.count == 11)
    #expect(lines[0].string == "Outer")
    #expect(lines[0].block == BlockStyle(kind: .paragraph, quote: 1))
    #expect(lines[1].string == "Inner")
    #expect(lines[1].block == BlockStyle(kind: .paragraph, quote: 2))
    #expect(lines[2].block == BlockStyle(kind: .rule))
    #expect(lines[3].block == BlockStyle(kind: .fence(marker: "```")))
    #expect(lines[3].string == "swift")
    #expect(lines[4].block == BlockStyle(kind: .code))
    #expect(lines[4].string == "let x = a < b && c > d")
    #expect(lines[5].block == BlockStyle(kind: .code))
    #expect(lines[5].string == "  return x")
    #expect(lines[6].block == BlockStyle(kind: .fence(marker: "```")))
    #expect(lines[7].block == BlockStyle(kind: .fence(marker: "```")))
    #expect(lines[7].string == "")
    #expect(lines[8].string == "plain")
    #expect(lines[9].string == "code")
    #expect(lines[10].block == BlockStyle(kind: .fence(marker: "```")))
  }

  @Test func decode_TableWithAlignmentsAndInlineStyles_ProducesHeaderDelimiterAndRows() {
    // Arrange
    let html = """
      <table>
        <thead>
          <tr>
            <th align="left">Left</th>
            <th style="text-align: center">Center</th>
            <th align="right">Right</th>
          </tr>
        </thead>
        <tbody>
          <tr>
            <td><strong>a</strong></td>
            <td><code>b</code></td>
            <td>c<br>d</td>
          </tr>
        </tbody>
      </table>
      """
    let decoder = HTMLDecoder()

    // Act
    let lines = decoder.decode(html)

    // Assert
    #expect(lines.count == 3)
    #expect(lines[0].block.kind == .tableHeader)
    #expect(lines[0].string == "Left\tCenter\tRight")
    #expect(lines[1].block.kind == .tableDelimiter(alignments: [.left, .center, .right]))
    #expect(lines[2].block.kind == .tableRow)
    #expect(lines[2].string == "a\tb\tc d")
    #expect(lines[2].spans == [InlineSpan(0..<1, .bold), InlineSpan(2..<3, .code)])
  }

  @Test func decode_HiddenAndDangerousTagsWithComments_ExcludesNonContentMarkup() {
    // Arrange
    let html = """
      <!DOCTYPE html>
      <html>
        <head>
          <meta charset="utf-8">
          <title>Ignored Title</title>
          <style>body { color: red; }</style>
          <script>if (a < b) { alert("xss"); }</script>
        </head>
        <body>
          <!-- hidden comment with <b>bold</b> -->
          <p>Visible</p>
          <script type="text/javascript">document.write("bad")</script>
          <style>.hidden { display: none; }</style>
          <noscript>No script</noscript>
        </body>
      </html>
      """
    let decoder = HTMLDecoder()

    // Act
    let lines = decoder.decode(html)

    // Assert
    #expect(lines.count == 1)
    #expect(lines[0].string == "Visible")
  }

  @Test func decode_HTMLEntitiesAndNumericReferences_DecodesSafelyWithoutDoubleDecoding() {
    // Arrange
    let html =
      "<p>&amp; &lt; &gt; &quot; &#39; &apos; &nbsp; &#65; &#x42; &#x1F600; &amp;lt; &#0; &unknown;</p>"
    let decoder = HTMLDecoder()

    // Act
    let lines = decoder.decode(html)

    // Assert
    #expect(lines.count == 1)
    #expect(lines[0].string == "& < > \" ' ' \u{00A0} A B 😀 &lt; \u{FFFD} &unknown;")
  }

  @Test func roundTrip_HTMLCodecEncodeAndDecode_PreservesRichDocumentStructure() {
    // Arrange
    let markdown = """
      # Heading

      **Bold** *italic* ~~strike~~ `code` ==mark== [link](https://example.com "Tip")

      - [ ] Open
      - [x] Done
        - Nested

      3. Third
      4. Fourth

      > Quoted

      ```swift
      let value = 1 < 2 && 3 > 2
      ```

      | Left | Center | Right |
      | :--- | :---: | ---: |
      | **a** | `b` | c |

      > [!WARNING]
      > Watch **out**!

      ---
      """
    let codec = HTMLCodec()
    let original = NoteDocument(source: markdown, codec: GFMMarkdownCodec())

    // Act
    let encodedFirst = original.export(using: codec)
    let decoded = codec.decode(encodedFirst)
    let encodedSecond = codec.encode(decoded.lines, metadata: decoded.metadata)

    // Assert
    #expect(encodedSecond == encodedFirst)
  }

  @Test func hasRichFormatting_PlainVersusStyledLines_DistinguishesPlainWrappersFromRichHTML() {
    // Arrange
    let decoder = HTMLDecoder()
    let plainLines = decoder.decode("<span># Heading</span>")
    let boldLines = decoder.decode("<p><strong>Bold</strong></p>")
    let headingLines = decoder.decode("<h1>Heading</h1>")

    // Act
    let isPlainRich = HTMLDecoder.hasRichFormatting(plainLines)
    let isBoldRich = HTMLDecoder.hasRichFormatting(boldLines)
    let isHeadingRich = HTMLDecoder.hasRichFormatting(headingLines)

    // Assert
    #expect(!isPlainRich)
    #expect(isBoldRich)
    #expect(isHeadingRich)
  }
}
