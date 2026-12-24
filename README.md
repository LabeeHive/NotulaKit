# NotulaKit

A native rich-text notes editor for macOS and iOS, with Markdown-style input shortcuts.

- Notes live in the editor's own document model. Markdown, HTML and plain text are codecs for import and export, and lines the user did not touch are written back byte for byte.
- Text is laid out and drawn with Core Text, on AppKit and UIKit alike.
- No dependencies beyond Apple's SDKs.

The API can change between minor versions until 1.0.

## Features

- GitHub Flavored Markdown: tables, task lists, strikethrough, extended autolinks, and GitHub alerts
- Obsidian syntax: callouts, `![[embeds]]` with sizes, `[[wiki links]]`, `%% comments %%` and YAML frontmatter, kept as written
- Footnotes, highlights, emoji shortcodes (`:smile:`) and TeX math (`$x^2$`, `$$ … $$`)
- Input rules that turn typed Markdown into formatting, and undo that turns it back
- Japanese and other IME input that stays out of the document until it is committed
- Heading folding, find and replace, block moves, table editing and attachment resizing
- Rich copy and paste between notes, VoiceOver support, and light and dark themes

## Installation

Add the package with [Swift Package Manager](https://www.swift.org/documentation/package-manager/). It needs macOS 15.4 or iOS 17.

```swift
dependencies: [
  .package(url: "https://github.com/LabeeHive/NotulaKit.git", from: "0.1.0")
]
```

Or in Xcode: File → Add Package Dependencies → enter the repository URL.

| Product | Contents |
| --- | --- |
| `NotulaKitEditor` | The SwiftUI editor, `NotulaMarkdownEditor`, and its `NotulaEditorSession`, for macOS and iOS |
| `NotulaKit` | The document model, editing, history, layout, and the HTML and plain text codecs |
| `NotulaMarkdownKit` | The Markdown codec, parser and printer, and the input rules |
| `NotulaKitUIKit` | The UIKit editor view, `NoteEditorView` |
| `NotulaMathKit` | A TeX parser and a math renderer |

## Usage

### Basic

```swift
import NotulaKitEditor
import SwiftUI

struct NoteView: View {
  @State private var markdown = "# Hello"

  var body: some View {
    NotulaMarkdownEditor(markdown: $markdown, accessibilityLabel: "Note")
  }
}
```

### With a session

A `NotulaEditorSession` drives the editor from your own toolbar or menus: formatting, search, outline, tables, blocks and insertion.

```swift
import NotulaKitEditor
import SwiftUI

struct NoteView: View {
  @State private var markdown = "# Hello"
  @State private var session = NotulaEditorSession(documentID: UUID())

  var body: some View {
    NotulaMarkdownEditor(markdown: $markdown, accessibilityLabel: "Note")
      .editorSession(session)
      .onLinkActivate { activation in
        print("Open \(activation.url)")
        return true
      }
      .toolbar {
        Button("Bold") { _ = session.formatting.toggle(.bold) }
      }
  }
}
```

## Development

[mise](https://mise.jdx.dev) provides [caim](https://github.com/tang3cko/Caim) and [regula](https://github.com/corrupt952/regula) at the versions pinned in [`mise.toml`](mise.toml); run `mise install` once in the checkout. `.labee/` is a submodule of `LabeeHive/standards` with only `regula/` checked out (a non-cone sparse checkout of `/regula/`); [`regula.toml`](regula.toml) inherits `.labee/regula/base.toml` from it.

```sh
caim list    # every task
caim check   # what CI checks: format, lint, build, tests, the playground's self-test and the iOS builds
caim ios-test  # NotulaKitEditorTests on the iOS simulator, iOS-only tests included (on demand, not in CI)
```

- `Sources/NotulaPlayground` is the macOS playground and self-test harness. It lives inside the SwiftPM package (not exposed as a library product) so it can exercise `NotulaKitAppKit`'s `package`-level API directly without expanding the public API surface; run `caim app` to build `build/NotulaPlayground.app` or `swift run NotulaPlayground` to launch it.
- `Examples/iOS` is the iOS example and simulator test harness (`NotulaExample.xcodeproj`), built against the public `NotulaKitUIKit` product. The iOS tasks run on a simulator named `NotulaKit` that they create and erase before every run.
- `Sources/NotulaBench` is the macOS release benchmark CLI (`caim bench`).

## License

MIT. See [LICENSE](LICENSE). `spec/gfm-spec.txt`, the [GitHub Flavored Markdown Spec](https://github.github.com/gfm/) the tests run against, is under [CC-BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/).
