import Foundation

enum SampleNotes {
  static let gfm = SampleNote(
    id: "gfm", title: "GFM (tables, autolinks, strikethrough)",
    markdown: """
      # GFM sample

      | Item | Status | Due |
      | :-- | :-: | --: |
      | Estimate | **Done** | 12/10 |
      | Contract | ~Missing~ | 12/15 |
      | Invoice `INV-42` | In review | 12/20 |
      | Cell with a \\| pipe | [Link](https://example.com) | |

      - [x] Check the spec
      - [ ] Create a repository at https://github.com/ (the URL becomes a link)
      - [ ] www.example.com also becomes a link. The trailing period is not included.

      ~~Double tilde~~ and ~single tilde~ strikethrough
      """)

  static let alerts = SampleNote(
    id: "alerts", title: "Alerts (> [!NOTE] and friends)",
    markdown: """
      # Alerts sample

      > [!NOTE]
      > Information users should know, even when skimming.

      > [!TIP]
      > Helpful **advice** for doing things better or more easily.

      > [!IMPORTANT]
      > Key information users need to know to achieve their goal.
      > - Lists work inside alerts too

      > [!WARNING]
      > Urgent info that needs immediate user attention.

      > [!CAUTION]
      > Advises about risks or negative outcomes of certain actions.

      Type `> [!TIP]` inside a quote and press Return to start a new alert.
      """)

  static let richMedia = SampleNote(
    id: "rich-media", title: "Extensions (images, YouTube, LaTeX, Obsidian)",
    markdown: """
      ---
      title: Extensions sample
      tags: [notulakit, media, math]
      ---

      # Images, video, math and Obsidian extensions

      ## Images and file embeds
      ![Screenshot](images/preview.png "NotulaKit preview")
      ![[architecture.pdf#page=2|480x320]]

      ## Video embeds (YouTube / Vimeo)
      https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=42
      ![Intro video](https://youtu.be/dQw4w9WgXcQ)
      https://vimeo.com/123456789

      ## LaTeX math (protected regions)
      Inline math: $E = mc^2$ and $a_1 + b_2 = c_3$ (prices like $5 to $10 stay text).

      $$
      \\int_0^\\infty e^{-x^2}\\,dx = \\frac{\\sqrt{\\pi}}{2}
      $$

      ## Obsidian callouts, comments and reference links
      > [!TIP]- Collapsible callout title
      > The body survives round trips even with %%a hidden *comment*%% inside.

      See the [official spec][gfm-spec] for details.

      [gfm-spec]: https://github.github.com/gfm/ "GFM Specification"
      """)

  static let cjkIME = SampleNote(
    id: "cjk-ime", title: "Japanese / CJK text (IME, wrapping)",
    markdown: """
      # 日本語と IME の確認

      変換中の文字（マークドテキスト）が文書に入らないこと、確定後に Markdown として書き出されることを確認するためのノートです。

      - [ ] 牛乳
      - [x] 卵（**Mサイズ**）
        - [ ] *浅煎りも見る*

      > 吾輩は猫である。名前はまだ無い。どこで生れたかとんと見当がつかぬ。何でも薄暗いじめじめした所でニャーニャー泣いていた事だけは記憶している。

      | 品目 | 数量 | 備考 |
      | --- | --- | --- |
      | 牛乳 | 2 | **低脂肪** |

      全角の括弧（かっこ）や句読点、、。。が行頭や行末に来ても折り返しが崩れないこと。

      Mixed 英語 and 日本語 in one line, with `コード` and [リンク](https://example.com).
      """)

  static let all: [SampleNote] = [
    gfm,
    alerts,
    richMedia,
    cjkIME,
    SampleNote(
      id: "shopping", title: "Shopping (lists, tasks)",
      markdown: """
        # Weekend shopping

        - [ ] Milk
        - [x] Eggs (**size M**)
        - [ ] Coffee beans
          - [ ] Dark roast
          - [ ] *Check the light roast too*
        - The bakery opens at `9:00`

        1. Post office first
        2. Then the [supermarket](https://example.com/store)
        """),
    SampleNote(
      id: "meeting", title: "Meeting notes (headings, quotes, code)",
      markdown: """
        ## Decisions
        Release **next Tuesday**. The ~~Friday~~ plan is dropped.

        > Show performance numbers side by side, before and after the switch.
        > > Nested quotes are kept as they are.

        ### Steps
        ```bash
        caim test
        caim lint
        ```

        ---
        Next: 12/11
        """),
    SampleNote(
      id: "foreign", title: "Note written by another app (round trip)",
      markdown: """
        * star bullet (not rewritten to `-`)
        1) Parenthesis numbering
        __Double underscore bold__ and _underscore italic_
        <https://www.apple.com/>
        | Table | Too |
        |---|---|
        | 1 | 2 |
        <div>HTML is kept as is</div>
        Two trailing spaces for a line break
        [Link with title](https://example.com "title")
        """),
    SampleNote(id: "empty", title: "Empty note", markdown: ""),
    SampleNote(id: "stress", title: "Stress: 3,000 lines", markdown: stress(lines: 3000)),
  ]

  static func stress(lines: Int) -> String {
    var output: [String] = []
    output.reserveCapacity(lines)
    for index in 0..<lines {
      switch index % 10 {
      case 0: output.append("## Section \(index / 10)")
      case 1, 2:
        output.append(
          "- [ ] Task \(index) **important** and `code` and [link](https://example.com/\(index))")
      case 3: output.append("  - Nested \(index) *italic* ~~struck~~")
      case 4:
        output.append(
          "> Quote \(index): long enough that this line wraps in a normal editor window.")
      case 9:
        output.append(
          "本文 \(index): 吾輩は猫である。名前はまだ無い。どこで生れたかとんと見当がつかぬ。何でも薄暗いじめじめした所でニャーニャー泣いていた事だけは記憶している。"
        )
      default:
        output.append(
          "Body \(index): It was the best of times, it was the worst of times, it was the age of wisdom, it was the age of foolishness, it was the epoch of belief."
        )
      }
    }
    return output.joined(separator: "\n")
  }
}
