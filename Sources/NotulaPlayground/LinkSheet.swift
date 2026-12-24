import SwiftUI

struct LinkSheet: View {
  @Binding var url: String
  let apply: (String?) -> Void
  let cancel: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(String(localized: "playground.linkSheet.title", defaultValue: "Link"))
        .font(.headline)
      TextField(
        String(localized: "playground.linkSheet.urlPlaceholder", defaultValue: "https://"),
        text: $url
      )
      .textFieldStyle(.roundedBorder)
      .frame(width: 360)
      .onSubmit { apply(url) }
      HStack {
        Button(String(localized: "playground.linkSheet.remove", defaultValue: "Remove Link")) {
          apply(nil)
        }
        Spacer()
        Button(
          String(localized: "playground.linkSheet.cancel", defaultValue: "Cancel"),
          role: .cancel
        ) { cancel() }
        .keyboardShortcut(.cancelAction)
        Button(String(localized: "playground.linkSheet.apply", defaultValue: "Apply")) {
          apply(url)
        }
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
