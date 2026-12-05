import Foundation

enum Samples {
  static let all: [(name: String, markdown: String)] = [
    (
      "foreign",
      "* star の箇条書き（`-` に書き換えない）\n1) 括弧の番号\n__下線2本の太字__ と _下線の斜体_\n<https://www.apple.com/>\n| 表 | も |\n|---|---|\n| 1 | 2 |\n<div>HTML はそのまま</div>\n末尾に空白2つで改行  \n[タイトル付きリンク](https://example.com \"title\")"
    ),
    (
      "gfm",
      "# GFM のサンプル\n\n| 項目 | 状態 |\n| :-- | --: |\n| 見積もり | **済** |\n\n- [x] 仕様を確認する\n- [ ] https://github.com/ にリポジトリを作る\n  - [ ] 入れ子のタスク\n1. 番号付き\n\n~~二重チルダ~~ と ~一重チルダ~ と `code`\n\n> 引用\n\n> [!NOTE]\n> 補足"
    ),
    ("bold", "a **太字の中** b\n2行目はそのまま"),
    (
      "media",
      "---\ntitle: 拡張サンプル\ntags: [notulakit, media, math]\n---\n\n# 画像・動画・数式\n\n![スクリーンショット](images/preview.png \"Preview\")\n![[paper.pdf#page=2|400x300]]\nhttps://www.youtube.com/watch?v=dQw4w9WgXcQ&t=42\n\nインライン数式 $a_1 + b_2 = c_3$ と価格 $5 〜 $10。\n\n$$\n\\sum_{k=1}^{n} k = \\frac{n(n+1)}{2}\n$$\n\n> [!TIP]- 折りたたみコールアウト\n> %%コメント *非装飾*%% と [参照][ref]\n\n[ref]: https://github.github.com/gfm/"
    ),
  ]

  static func source(_ name: String) -> String {
    all.first { $0.name == name }?.markdown ?? ""
  }

  static func stress(lines: Int) -> String {
    (0..<lines).map { index -> String in
      switch index % 10 {
      case 0: return "## セクション \(index / 10)"
      case 1, 2: return "- [ ] タスク \(index) **重要** と `code` と [リンク](https://example.com/\(index))"
      case 3: return "  - 入れ子 \(index) *斜体* ~~取り消し~~"
      case 4: return "> 引用 \(index) 日本語の文章がここに続きます。折り返しが起きる程度の長さにしておきます。"
      default:
        return
          "本文 \(index): 吾輩は猫である。名前はまだ無い。どこで生れたかとんと見当がつかぬ。何でも薄暗いじめじめした所でニャーニャー泣いていた事だけは記憶している。"
      }
    }.joined(separator: "\n")
  }
}
