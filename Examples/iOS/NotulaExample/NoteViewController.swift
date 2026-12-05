import NotulaKit
import NotulaKitUIKit
import UIKit

final class NoteViewController: UIViewController {
  private let launchArguments = ProcessInfo.processInfo.arguments
  private var editor: NoteEditorView?
  private let exportProbe = UILabel()
  private let selectionProbe = UILabel()
  private let caretProbe = UILabel()
  private let checkboxProbe = UILabel()
  private let linkStatusLabel = UILabel()
  private var isCheckboxProbeInstalled = false
  private var isExportProbeInstalled = false
  private var isSelectionProbeInstalled = false
  private var frameProbe: FrameProbe?

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .systemBackground
  }

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    if launchArguments.contains("--selftest") {
      let status = SelfTestRunner(host: self).run()
      exit(status)
    }
    if let lines = value(after: "--bench").flatMap(Int.init) {
      exit(BenchRunner(host: self, lines: lines).run())
    }
    if launchArguments.contains("--soak") {
      let steps = value(after: "--soak-steps").flatMap(Int.init).map { max(1, $0) } ?? 20_000
      let lines = value(after: "--soak-lines").flatMap(Int.init).map { max(1, $0) } ?? 300
      exit(BenchRunner(host: self, lines: lines).runSoak(steps: steps))
    }
    guard editor == nil else { return }
    let editor = NoteEditorView(markdown: initialMarkdown(), width: view.bounds.width)
    self.editor = editor
    view.addSubview(editor)
    editor.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      editor.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
      editor.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      editor.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      editor.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
    ])
    installLinkStatusLabel()
    editor.onLinkActivate = { [weak self] activation in
      self?.didActivateLink(activation) ?? false
    }
    editor.onFootnoteActivate = { [weak self] activation in
      self?.didActivateFootnote(activation) ?? false
    }
    editor.onMathActivate = { [weak self] target in
      self?.didActivateMath(target) ?? false
    }
    if launchArguments.contains("--export-probe") { installExportProbe() }
    if launchArguments.contains("--selection-probe") { installSelectionProbe() }
    if launchArguments.contains("--checkbox-probe") { installCheckboxProbe() }
    if isExportProbeInstalled || isSelectionProbeInstalled || isCheckboxProbeInstalled {
      editor.onEdit = { [weak self] in
        self?.updateExportProbe()
        self?.updateSelectionProbe()
        self?.updateCaretProbe()
        self?.updateCheckboxProbe()
      }
    }
    if isSelectionProbeInstalled {
      editor.onBridgeStateChange = { [weak self] in
        self?.updateSelectionProbe()
      }
    }
    if launchArguments.contains("--frame-probe") { installFrameProbe(for: editor) }
    layoutEditor()
    updateExportProbe()
    if launchArguments.contains("--focus") { _ = editor.becomeFirstResponder() }
  }

  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    layoutEditor()
  }

  private func initialMarkdown() -> String {
    if let lines = value(after: "--stress").flatMap(Int.init) {
      return Samples.stress(lines: lines)
    }
    return Samples.source(value(after: "--sample") ?? "gfm")
  }

  private func installLinkStatusLabel() {
    linkStatusLabel.accessibilityIdentifier = "link-status"
    linkStatusLabel.font = .preferredFont(forTextStyle: .footnote)
    linkStatusLabel.textColor = .label
    linkStatusLabel.backgroundColor = .secondarySystemBackground
    linkStatusLabel.textAlignment = .center
    linkStatusLabel.numberOfLines = 1
    linkStatusLabel.isHidden = true
    linkStatusLabel.isUserInteractionEnabled = false
    linkStatusLabel.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(linkStatusLabel)
    NSLayoutConstraint.activate([
      linkStatusLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
      linkStatusLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
      linkStatusLabel.bottomAnchor.constraint(
        equalTo: view.keyboardLayoutGuide.topAnchor, constant: -8),
    ])
  }

  private func didActivateLink(_ activation: LinkActivation) -> Bool {
    guard activation.url.scheme == "notula" else { return false }
    linkStatusLabel.text = "\(activation.displayText): \(activation.rawURL)"
    linkStatusLabel.isHidden = false
    return true
  }

  private func didActivateFootnote(_ activation: FootnoteActivation) -> Bool {
    linkStatusLabel.text = "Footnote [^\(activation.identifier)]"
    linkStatusLabel.isHidden = false
    return false
  }

  private func didActivateMath(_ target: EditorMathTarget) -> Bool {
    linkStatusLabel.text = "Math: \(target.latex)"
    linkStatusLabel.isHidden = false
    return false
  }

  private func installExportProbe() {
    exportProbe.accessibilityIdentifier = "export"
    exportProbe.alpha = 0.02
    exportProbe.numberOfLines = 1
    exportProbe.text = " "
    view.addSubview(exportProbe)
    isExportProbeInstalled = true
  }

  private func installSelectionProbe() {
    selectionProbe.accessibilityIdentifier = "selection"
    selectionProbe.alpha = 0.02
    selectionProbe.numberOfLines = 1
    selectionProbe.text = " "
    view.addSubview(selectionProbe)
    caretProbe.accessibilityIdentifier = "carets"
    caretProbe.alpha = 0.02
    caretProbe.numberOfLines = 1
    caretProbe.text = " "
    view.addSubview(caretProbe)
    isSelectionProbeInstalled = true
  }

  private func installCheckboxProbe() {
    checkboxProbe.accessibilityIdentifier = "checkboxes"
    checkboxProbe.alpha = 0.02
    checkboxProbe.numberOfLines = 1
    checkboxProbe.text = " "
    view.addSubview(checkboxProbe)
    isCheckboxProbeInstalled = true
  }

  private func updateCheckboxProbe() {
    guard isCheckboxProbeInstalled, let editor else { return }
    let offset = editor.contentOffset
    let visible = CGRect(origin: offset, size: editor.bounds.size)
    let points = editor.layout.checkboxRects(in: visible).map { rect in
      String(format: "%.2f,%.2f", rect.midX - offset.x, rect.midY - offset.y)
    }
    checkboxProbe.accessibilityLabel = points.joined(separator: " ")
  }

  private func updateExportProbe() {
    guard isExportProbeInstalled else { return }
    exportProbe.accessibilityLabel = editor?.exportedMarkdown ?? ""
  }

  private func updateSelectionProbe() {
    guard isSelectionProbeInstalled, let editor else { return }
    let selectedRange = editor.selectedTextRange
    let lower =
      selectedRange.map { editor.offset(from: editor.beginningOfDocument, to: $0.start) } ?? 0
    let upper =
      selectedRange.map { editor.offset(from: editor.beginningOfDocument, to: $0.end) } ?? lower
    var fields = ["\(lower)", "\(upper)"]
    if lower < upper, let selectedRange {
      let rects = editor.selectionRects(for: selectedRange).map(\.rect)
      if let first = rects.first, let last = rects.last {
        let offset = editor.contentOffset
        let values = [
          first.minX - offset.x, first.minY - offset.y,
          last.maxX - offset.x, last.maxY - offset.y,
          first.midX - offset.x, first.midY - offset.y,
        ]
        fields.append(contentsOf: values.map { String(format: "%.2f", $0) })
      }
    }
    selectionProbe.accessibilityLabel = fields.joined(separator: " ")
  }

  private func updateCaretProbe() {
    guard isSelectionProbeInstalled, let editor else { return }
    let total = editor.offset(from: editor.beginningOfDocument, to: editor.endOfDocument)
    let offset = editor.contentOffset
    let points = (0...total).map { index -> String in
      let position =
        editor.position(from: editor.beginningOfDocument, offset: index) ?? editor.endOfDocument
      let rect = editor.caretRect(for: position)
      return String(format: "%.2f,%.2f", rect.midX - offset.x, rect.midY - offset.y)
    }
    caretProbe.accessibilityLabel = points.joined(separator: " ")
  }

  private func installFrameProbe(for editor: NoteEditorView) {
    let label = UILabel(frame: CGRect(x: 4, y: view.bounds.height - 2, width: 2, height: 2))
    label.accessibilityIdentifier = "frames"
    label.alpha = 0.02
    label.text = " "
    view.addSubview(label)
    let probe = FrameProbe(label: label) { [weak editor] in
      editor.map { $0.isDragging || $0.isDecelerating } ?? false
    }
    probe.start()
    frameProbe = probe
  }

  private func layoutEditor() {
    exportProbe.frame = CGRect(x: 0, y: view.bounds.height - 2, width: 2, height: 2)
    selectionProbe.frame = CGRect(x: 2, y: view.bounds.height - 2, width: 2, height: 2)
    caretProbe.frame = CGRect(x: 6, y: view.bounds.height - 2, width: 2, height: 2)
    checkboxProbe.frame = CGRect(x: 8, y: view.bounds.height - 2, width: 2, height: 2)
    updateSelectionProbe()
    updateCaretProbe()
    updateCheckboxProbe()
  }

  private func value(after flag: String) -> String? {
    guard let index = launchArguments.firstIndex(of: flag), index + 1 < launchArguments.count
    else { return nil }
    return launchArguments[index + 1]
  }
}
