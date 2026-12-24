import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct UnsupportedSyntaxTests {
  static let samples: [(String, String)] = [
    ("alert", "> [!NOTE]\n> 補足です"),
    ("footnote", "本文[^1]\n\n[^1]: 脚注"),
    ("reference link", "[説明][ref]\n\n[ref]: https://example.com"),
    ("image", "![ロゴ](https://example.com/a.png)"),
    ("setext h1", "タイトル\n==="),
    ("setext h2", "タイトル\n---"),
    ("indented code", "    let a = 1"),
    ("html block", "<details>\n<summary>詳細</summary>\n中身\n</details>"),
    ("inline html", "改行<br>あり"),
    ("hard break", "一行目  \n二行目\\\n三行目"),
    ("soft break", "同じ段落の\n続き"),
    ("entity", "A &amp; B &copy;"),
    ("email autolink", "連絡は foo@example.com まで"),
    ("emoji shortcode", "完了 :tada:"),
    ("math", "式 $a^2$ と\n$$\nx\n$$"),
    ("mention", "@octocat と #123"),
    ("mermaid", "```mermaid\ngraph TD\n```"),
    ("table without outer pipes", "a | b\n--|--\n1 | 2"),
    ("list continuation", "- 項目\n  続きの行"),
    ("quote with list", "> - 引用の中のリスト"),
    ("ordered task", "1. [ ] 番号付きタスク"),
    ("mailto autolink", "<mailto:foo@example.com>"),
  ]

  @Test(arguments: samples.map(\.0))
  func probe_UnsupportedSyntax_KeepsBytes(name: String) throws {
    // Arrange
    let source = try #require(Self.samples.first { $0.0 == name }).1
    let model = EditorModel(markdown: source)

    // Act
    let untouched = model.document.exportMarkdown()
    let structure = model.document.paragraphs.map { paragraph in
      "\(paragraph.content.block.kind)|\(paragraph.content.string)|\(paragraph.content.spans.map(\.style))"
    }
    model.setCaret(TextPosition(paragraph: 0, offset: model.document.paragraphs[0].length))
    model.insert("!")
    let edited = model.document.exportMarkdown()

    // Assert
    let probe = "PROBE \(name)\n  structure: \(structure)\n  edited: \(edited.debugDescription)"
    #expect(untouched == source, "\(probe)")
    #expect(RoundTrip.problems(model: model.document.contents, exported: edited).isEmpty)
  }

  @Test func edit_AngleAutolinkLine_KeepsForm() {
    // Arrange
    let model = EditorModel(markdown: "<mailto:foo@example.com>")

    // Act
    model.setCaret(TextPosition(paragraph: 0, offset: model.document.paragraphs[0].length))
    model.insert("!")

    // Assert
    #expect(model.document.exportMarkdown() == "<mailto:foo@example.com>!")
  }
}
