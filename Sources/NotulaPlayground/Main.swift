import AppKit
import NotulaKit
import SwiftUI

@main
enum Main {
  static func main() {
    let arguments = CommandLine.arguments
    if let index = arguments.firstIndex(of: "--selftest") {
      let directory = index + 1 < arguments.count ? arguments[index + 1] : "."
      MainActor.assumeIsolated { SelfTest.run(outputDirectory: directory) }
      return
    }
    PlaygroundApp.main()
  }
}

private struct PlaygroundApp: App {
  var body: some Scene {
    WindowGroup("NotulaKit Playground") {
      ContentView()
        .frame(minWidth: 900, minHeight: 560)
    }
    .commands { EditorCommands() }
  }

  init() {
    NSApplication.shared.setActivationPolicy(.regular)
    NSApplication.shared.activate()
    if CommandLine.arguments.contains("--dump-menu") {
      Task { @MainActor in
        do {
          try await Task.sleep(for: .seconds(2))
        } catch {
          return
        }
        MenuDump.run()
      }
    }
  }
}

private struct EditorCommands: Commands {
  @FocusedValue(\.noteController) private var controller
  @FocusedValue(\.noteLibrary) private var library

  var body: some Commands {
    CommandGroup(replacing: .newItem) {
      Button("Open Markdown File…") { library?.openFile() }
        .keyboardShortcut("o")
      Button("Open Markdown from Clipboard") { library?.openClipboard(from: NSPasteboard.general) }
        .keyboardShortcut("v", modifiers: [.command, .control])
      Divider()
      Button("Save as Markdown…") {
        if let controller { library?.saveFile(flushing: controller) }
      }
      .keyboardShortcut("s")
      Button("Revert to Loaded Text") { library?.revert() }
    }
    CommandGroup(after: .pasteboard) {
      Button("Paste as Plain Text") {
        NSApp.sendAction(#selector(NSTextView.pasteAsPlainText(_:)), to: nil, from: nil)
      }
      .keyboardShortcut("v", modifiers: [.command, .option, .shift])
    }
    CommandGroup(after: .textEditing) {
      Button("Find") { controller?.requestFind() }
        .keyboardShortcut("f")
      Button("Find Next") { controller?.find() }
        .keyboardShortcut("g")
      Button("Find Previous") { controller?.find(backwards: true) }
        .keyboardShortcut("g", modifiers: [.command, .shift])
    }
    CommandMenu("Format") {
      Button("Bold") { controller?.toggle(.bold) }.keyboardShortcut("b")
      Button("Italic") { controller?.toggle(.italic) }.keyboardShortcut("i")
      Button("Strikethrough") { controller?.toggle(.strike) }
        .keyboardShortcut("x", modifiers: [.command, .shift])
      Button("Code") { controller?.toggle(.code) }.keyboardShortcut("e")
      Button("Link…") { controller?.requestLink() }.keyboardShortcut("k")
      Divider()
      Button("Heading 1") { controller?.setHeading(1) }.keyboardShortcut(
        "1", modifiers: [.command, .option])
      Button("Heading 2") { controller?.setHeading(2) }.keyboardShortcut(
        "2", modifiers: [.command, .option])
      Button("Heading 3") { controller?.setHeading(3) }.keyboardShortcut(
        "3", modifiers: [.command, .option])
      Button("Bulleted List") { controller?.toggleList(ordered: false, task: false) }
        .keyboardShortcut("8", modifiers: [.command, .shift])
      Button("Numbered List") { controller?.toggleList(ordered: true, task: false) }
        .keyboardShortcut("7", modifiers: [.command, .shift])
      Button("Task List") { controller?.toggleList(ordered: false, task: true) }
        .keyboardShortcut("l", modifiers: [.command, .shift])
      Button("Quote") { controller?.toggleQuote() }
        .keyboardShortcut("'", modifiers: [.command, .shift])
      Button("Insert Table") { controller?.insertTable() }
        .keyboardShortcut("t", modifiers: [.command, .option])
      Menu("Alert") {
        ForEach(AlertKind.allCases, id: \.self) { kind in
          Button(kind.title) { controller?.setAlert(kind) }
        }
      }
    }
  }
}

@MainActor
private enum MenuDump {
  static func run() {
    var lines: [String] = []
    func walk(_ menu: NSMenu, depth: Int) {
      for item in menu.items where !item.isSeparatorItem {
        let action = item.action.map { NSStringFromSelector($0) } ?? "-"
        let key =
          item.keyEquivalent.isEmpty
          ? "" : " [\(item.keyEquivalentModifierMask.rawValue)+\(item.keyEquivalent)]"
        lines.append(String(repeating: "  ", count: depth) + "\(item.title) -> \(action)\(key)")
        if let submenu = item.submenu { walk(submenu, depth: depth + 1) }
      }
    }
    if let menu = NSApp.mainMenu { walk(menu, depth: 0) }
    let window = NSApp.windows.first { $0.isVisible && $0.contentView != nil }
    lines.append(
      "firstResponder of main window: \(window?.firstResponder.map { $0.className } ?? "nil")")
    print(lines.joined(separator: "\n"))
    fflush(stdout)
    NSApp.terminate(nil)
  }
}
