import Foundation

struct NoteFile: Identifiable, Hashable {
  let id: String
  var title: String
  var original: String
  var current: String
  var revision = 0
  var url: URL?
}
