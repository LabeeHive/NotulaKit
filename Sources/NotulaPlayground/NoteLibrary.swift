import AppKit
import Observation
import UniformTypeIdentifiers

@MainActor
@Observable
final class NoteLibrary {
  var files: [NoteFile] = SampleNotes.all.map {
    NoteFile(id: $0.id, title: $0.title, original: $0.markdown, current: $0.markdown)
  }
  var selection: NoteFile.ID? = SampleNotes.all.first?.id
  private var counter = 0

  var currentIndex: Int? { files.firstIndex { $0.id == selection } }

  func add(title: String, markdown: String, url: URL? = nil) {
    counter += 1
    let file = NoteFile(
      id: "added-\(counter)", title: title, original: markdown, current: markdown, url: url)
    files.append(file)
    selection = file.id
  }

  func revert() {
    guard let index = currentIndex else { return }
    files[index].current = files[index].original
    files[index].revision += 1
  }

  func updateMarkdown(_ markdown: String, for id: NoteFile.ID, expectedRevision: Int) {
    guard let index = files.firstIndex(where: { $0.id == id }),
      files[index].revision == expectedRevision,
      !files[index].current.utf8.elementsEqual(markdown.utf8)
    else { return }
    files[index].current = markdown
  }

  func openFile() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.plainText, UTType(filenameExtension: "md") ?? .plainText]
    panel.allowsMultipleSelection = false
    guard panel.runModal() == .OK, let url = panel.url else { return }
    Task {
      do {
        let text = try await Self.readText(at: url)
        add(title: url.lastPathComponent, markdown: text, url: url)
      } catch {
        NSAlert(error: error).runModal()
      }
    }
  }

  func saveFile(flushing controller: NoteEditorController) {
    controller.view?.flushExport()
    guard let index = currentIndex else { return }
    let panel = NSSavePanel()
    panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
    panel.nameFieldStringValue = files[index].url?.lastPathComponent ?? "\(files[index].title).md"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
      try files[index].current.write(to: url, atomically: true, encoding: .utf8)
      files[index].url = url
    } catch {
      NSAlert(error: error).runModal()
    }
  }

  func openClipboard(from pasteboard: NSPasteboard) {
    guard let text = pasteboard.string(forType: .string) else { return }
    add(title: "Clipboard \(counter + 1)", markdown: text)
  }

  @concurrent
  private nonisolated static func readText(at url: URL) async throws -> String {
    try String(contentsOf: url, encoding: .utf8)
  }
}
