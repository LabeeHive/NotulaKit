import NotulaKit

public struct InlineParseResult: Equatable {
  public var text: [UInt16]
  public var spans: [InlineSpan]
  public var linkReferences: [LinkReferenceAnnotation]
  public var inlineDelimiters: [InlineDelimiterAnnotation]
  public var inlineSources: [InlineSourceAnnotation]
  public var inlineLinkFormats: [InlineLinkFormatAnnotation]

  public init(
    text: [UInt16], spans: [InlineSpan], linkReferences: [LinkReferenceAnnotation] = [],
    inlineDelimiters: [InlineDelimiterAnnotation] = [],
    inlineSources: [InlineSourceAnnotation] = [],
    inlineLinkFormats: [InlineLinkFormatAnnotation] = []
  ) {
    self.text = text
    self.spans = spans
    self.linkReferences = linkReferences
    self.inlineDelimiters = inlineDelimiters
    self.inlineSources = inlineSources
    self.inlineLinkFormats = inlineLinkFormats
  }
}
