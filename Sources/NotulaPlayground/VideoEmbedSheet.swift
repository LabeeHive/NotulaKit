import NotulaKit
import SwiftUI
import WebKit

struct VideoEmbedSheet: View {
  @Environment(\.openURL) private var openURL

  let reference: AttachmentReference
  let dismiss: () -> Void

  private var provider: EmbedProvider {
    EmbedProvider.detect(urlString: reference.source)
  }

  private var providerName: String {
    switch provider {
    case .youtube: "YouTube"
    case .vimeo: "Vimeo"
    case .videoFile: "Video"
    case .audioFile: "Audio"
    case .pdf: "PDF"
    case .image: "Image"
    case .generic: "Attachment"
    }
  }

  private var badgeColor: Color {
    switch provider {
    case .youtube: Color(red: 0.90, green: 0.13, blue: 0.09)
    case .vimeo: Color(red: 0.10, green: 0.72, blue: 0.92)
    case .videoFile, .audioFile, .pdf, .image, .generic: .accentColor
    }
  }

  private var displayTitle: String {
    let trimmedTitle = reference.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    if !trimmedTitle.isEmpty {
      return trimmedTitle
    }
    let trimmedAlt = reference.alt.trimmingCharacters(in: .whitespacesAndNewlines)
    if !trimmedAlt.isEmpty {
      return trimmedAlt
    }
    switch provider {
    case .youtube(let videoID, _):
      return "YouTube Video (\(videoID))"
    case .vimeo(let videoID):
      return "Vimeo Video (\(videoID))"
    case .videoFile, .audioFile, .pdf, .image, .generic:
      return reference.source
    }
  }

  private var embedURL: URL? {
    Self.embedURL(for: provider)
  }

  private var externalURL: URL? {
    guard let url = URL(string: reference.source),
      let scheme = url.scheme?.lowercased(),
      scheme == "http" || scheme == "https"
    else { return nil }
    return url
  }

  var body: some View {
    VStack(spacing: 0) {
      headerBar
      Divider()
      playerArea
    }
    .frame(minWidth: 640, idealWidth: 800, minHeight: 420, idealHeight: 500)
  }

  private var headerBar: some View {
    HStack(spacing: 10) {
      Text(providerName)
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(badgeColor.opacity(0.16), in: Capsule())
        .foregroundStyle(badgeColor)
      Text(displayTitle)
        .font(.headline)
        .lineLimit(1)
        .truncationMode(.tail)
      Spacer()
      if let externalURL {
        Button {
          openURL(externalURL)
        } label: {
          Label(
            String(localized: "playground.video.openInBrowser", defaultValue: "Open in Browser"),
            systemImage: "safari"
          )
        }
        .controlSize(.small)
      }
      Button(
        String(localized: "playground.video.close", defaultValue: "Close"),
        role: .cancel
      ) {
        dismiss()
      }
      .keyboardShortcut(.cancelAction)
      .controlSize(.small)
    }
    .padding(.horizontal, 14)
    .padding(.vertical, 10)
    .background(Color(nsColor: .windowBackgroundColor))
  }

  @ViewBuilder
  private var playerArea: some View {
    if let embedURL {
      VideoWebView(url: embedURL)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    } else {
      VStack(spacing: 10) {
        Image(systemName: "play.slash")
          .font(.largeTitle)
          .foregroundStyle(.secondary)
          .accessibilityLabel(
            String(
              localized: "playground.video.unavailableAccessibility",
              defaultValue: "Video cannot be played"
            )
          )
        Text(
          String(
            localized: "playground.video.unavailableMessage",
            defaultValue: "Could not build an embed URL for this video"
          )
        )
        .font(.callout)
        .foregroundStyle(.secondary)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }

  static func embedURL(for provider: EmbedProvider) -> URL? {
    switch provider {
    case .youtube(let videoID, let startSeconds):
      var components = URLComponents()
      components.scheme = "https"
      components.host = "www.youtube.com"
      components.path = "/embed/\(videoID)"
      var queryItems = [URLQueryItem(name: "autoplay", value: "1")]
      if let startSeconds, startSeconds > 0 {
        queryItems.append(URLQueryItem(name: "start", value: String(startSeconds)))
      }
      components.queryItems = queryItems
      return components.url
    case .vimeo(let videoID):
      var components = URLComponents()
      components.scheme = "https"
      components.host = "player.vimeo.com"
      components.path = "/video/\(videoID)"
      components.queryItems = [URLQueryItem(name: "autoplay", value: "1")]
      return components.url
    case .videoFile, .audioFile, .pdf, .image, .generic:
      return nil
    }
  }
}

private struct VideoWebView: NSViewRepresentable {
  final class Coordinator {
    var loadedURL: URL?
  }

  let url: URL

  func makeCoordinator() -> Coordinator {
    Coordinator()
  }

  func makeNSView(context: Context) -> WKWebView {
    let configuration = WKWebViewConfiguration()
    configuration.mediaTypesRequiringUserActionForPlayback = []
    configuration.preferences.isElementFullscreenEnabled = true
    let webView = WKWebView(frame: .zero, configuration: configuration)
    loadIfNeeded(in: webView, coordinator: context.coordinator)
    return webView
  }

  func updateNSView(_ webView: WKWebView, context: Context) {
    loadIfNeeded(in: webView, coordinator: context.coordinator)
  }

  static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
    webView.stopLoading()
    webView.loadHTMLString("", baseURL: nil)
    coordinator.loadedURL = nil
  }

  private func loadIfNeeded(in webView: WKWebView, coordinator: Coordinator) {
    guard coordinator.loadedURL != url else { return }
    coordinator.loadedURL = url
    webView.load(URLRequest(url: url))
  }
}

#Preview {
  VideoEmbedSheet(
    reference: AttachmentReference(
      source: "https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=42",
      alt: "Sample Video",
      title: "Sample YouTube Video"
    ),
    dismiss: {}
  )
}
