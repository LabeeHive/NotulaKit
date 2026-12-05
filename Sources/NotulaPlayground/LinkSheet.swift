import SwiftUI

struct LinkSheet: View {
  @Binding var url: String
  let apply: (String?) -> Void
  let cancel: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Link").font(.headline)
      TextField("https://", text: $url)
        .textFieldStyle(.roundedBorder)
        .frame(width: 360)
        .onSubmit { apply(url) }
      HStack {
        Button("Remove Link") { apply(nil) }
        Spacer()
        Button("Cancel", role: .cancel) { cancel() }
          .keyboardShortcut(.cancelAction)
        Button("Apply") { apply(url) }
          .keyboardShortcut(.defaultAction)
          .disabled(url.isEmpty)
      }
    }
    .padding(20)
  }
}

#Preview {
  LinkSheet(url: .constant("https://example.com"), apply: { _ in }, cancel: {})
}
