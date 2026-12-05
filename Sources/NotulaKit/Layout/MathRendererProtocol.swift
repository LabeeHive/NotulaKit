import CoreGraphics

public protocol MathRendererProtocol: AnyObject {
  func measure(_ request: MathRenderRequest) -> MathMetrics?
  func draw(
    _ request: MathRenderRequest, in context: CGContext, rect: CGRect,
    baseline: CGFloat, theme: NoteTheme
  )
}
