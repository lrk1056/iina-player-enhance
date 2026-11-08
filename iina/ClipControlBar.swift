//
//  ClipControlBar.swift
//  iina
//
//  Created by IINA contributors.
//  Copyright © 2025 IINA. All rights reserved.
//

import Cocoa

/// Floating control bar shown at the bottom of the window while the clip editor is active.
///
/// The bar is intentionally model agnostic: it reads the current `ClipSession` to update its
/// labels and enabled states, and reports user actions through closures.
final class ClipControlBar: NSVisualEffectView {
  var onSplit: (() -> Void)?
  var onDelete: (() -> Void)?
  var onKeepOnly: (() -> Void)?
  var onPreview: (() -> Void)?
  var onUndo: (() -> Void)?
  var onRedo: (() -> Void)?
  var onReset: (() -> Void)?
  var onCancel: (() -> Void)?
  var onSave: (() -> Void)?
  var onCancelExport: (() -> Void)?

  private(set) var isExporting = false

  private let selectionLabel = NSTextField(labelWithString: "")
  private let progressIndicator = NSProgressIndicator()

  private let splitButton = ClipControlBar.makeButton(symbol: "scissors", fallbackTitle: "Split")
  private let deleteButton = ClipControlBar.makeButton(symbol: "trash", fallbackTitle: "Delete")
  private let keepOnlyButton = ClipControlBar.makeButton(symbol: "rectangle.compress.vertical", fallbackTitle: "Keep Only")
  private let previewButton = ClipControlBar.makeButton(symbol: "play.circle", fallbackTitle: "Preview")
  private let undoButton = ClipControlBar.makeButton(symbol: "arrow.uturn.backward", fallbackTitle: "Undo")
  private let redoButton = ClipControlBar.makeButton(symbol: "arrow.uturn.forward", fallbackTitle: "Redo")
  private let resetButton = ClipControlBar.makeButton(symbol: "arrow.counterclockwise", fallbackTitle: "Reset")
  private let cancelButton = ClipControlBar.makeTextButton(title: ClipControlBar.localized("clip.cancel", "Cancel"))
  private let saveButton = ClipControlBar.makeTextButton(title: ClipControlBar.localized("clip.save", "Save Clip…"))

  private var lastSession: ClipSession?
  private var lastPlayhead: Double = 0

  /// Index of the segment shown in the label, used to animate the switch between segments.
  private var displayedSegmentIndex = -1

  // MARK: - Setup

  init() {
    super.init(frame: .zero)
    setup()
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  private func setup() {
    material = .hudWindow
    blendingMode = .withinWindow
    state = .active
    wantsLayer = true
    layer?.cornerRadius = 8
    layer?.masksToBounds = true
    translatesAutoresizingMaskIntoConstraints = false

    selectionLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
    selectionLabel.textColor = .labelColor
    selectionLabel.lineBreakMode = .byTruncatingTail
    selectionLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

    progressIndicator.style = .bar
    progressIndicator.isIndeterminate = false
    progressIndicator.minValue = 0
    progressIndicator.maxValue = 1
    progressIndicator.isHidden = true
    progressIndicator.translatesAutoresizingMaskIntoConstraints = false
    progressIndicator.widthAnchor.constraint(equalToConstant: 96).isActive = true

    splitButton.toolTip = ClipControlBar.localized("clip.split_tooltip", "Split at the playhead (⌘Y)")
    deleteButton.toolTip = ClipControlBar.localized("clip.delete_tooltip", "Delete the selected segment (⌘⌫)")
    keepOnlyButton.toolTip = ClipControlBar.localized("clip.keep_only_tooltip", "Keep only the selected segment")
    previewButton.toolTip = ClipControlBar.localized("clip.preview_tooltip", "Preview the selected segment")
    undoButton.toolTip = ClipControlBar.localized("clip.undo_unavailable", "Nothing to undo (⌘Z)")
    redoButton.toolTip = ClipControlBar.localized("clip.redo_unavailable", "Nothing to redo (⇧⌘Z)")
    undoButton.isEnabled = false
    redoButton.isEnabled = false
    resetButton.toolTip = ClipControlBar.localized("clip.reset_tooltip", "Discard all edits")
    cancelButton.toolTip = ClipControlBar.localized("clip.cancel_tooltip", "Exit the clip editor (⌘T)")
    saveButton.toolTip = ClipControlBar.localized("clip.save_tooltip", "Save the clip (⌘E)")

    splitButton.target = self
    splitButton.action = #selector(splitAction)
    deleteButton.target = self
    deleteButton.action = #selector(deleteAction)
    keepOnlyButton.target = self
    keepOnlyButton.action = #selector(keepOnlyAction)
    previewButton.target = self
    previewButton.action = #selector(previewAction)
    undoButton.target = self
    undoButton.action = #selector(undoAction)
    redoButton.target = self
    redoButton.action = #selector(redoAction)
    resetButton.target = self
    resetButton.action = #selector(resetAction)
    cancelButton.target = self
    cancelButton.action = #selector(cancelAction)
    saveButton.target = self
    saveButton.action = #selector(saveAction)

    let spacer = NSView()
    spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
    spacer.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

    let separator = ClipControlBar.makeSeparator()

    let stack = NSStackView(views: [
      selectionLabel, spacer,
      undoButton, redoButton, splitButton, deleteButton, keepOnlyButton, previewButton, resetButton,
      separator, progressIndicator, cancelButton, saveButton
    ])
    stack.orientation = .horizontal
    stack.alignment = .centerY
    stack.spacing = 6
    stack.setCustomSpacing(10, after: redoButton)
    stack.setCustomSpacing(10, after: resetButton)
    stack.setCustomSpacing(10, after: separator)
    stack.translatesAutoresizingMaskIntoConstraints = false
    addSubview(stack)
    stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12).isActive = true
    stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12).isActive = true
    stack.topAnchor.constraint(equalTo: topAnchor, constant: 8).isActive = true
    stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8).isActive = true
  }

  // MARK: - Updating

  func update(session: ClipSession, playhead: Double) {
    lastSession = session
    lastPlayhead = playhead
    guard !isExporting else { return }

    // Fade the label in when the selection moves to another segment so the switch is not abrupt.
    if displayedSegmentIndex >= 0 && displayedSegmentIndex != session.activeIndex {
      selectionLabel.alphaValue = 0.35
      NSAnimationContext.runAnimationGroup { context in
        context.duration = AccessibilityPreferences.adjustedDuration(0.2)
        selectionLabel.animator().alphaValue = 1
      }
    }
    displayedSegmentIndex = session.activeIndex

    let segment = session.activeSegment
    let start = VideoTime(segment.start).stringRepresentationWithPrecision(3)
    let end = VideoTime(segment.end).stringRepresentationWithPrecision(3)
    let duration = VideoTime(segment.duration).stringRepresentationWithPrecision(3)
    selectionLabel.stringValue = "\(start) – \(end)  ·  \(duration)  ·  \(session.activeIndex + 1)/\(session.segments.count)"

    splitButton.isEnabled = playhead > segment.start + ClipSession.minimumDuration &&
      playhead < segment.end - ClipSession.minimumDuration
    deleteButton.isEnabled = session.segments.count > 1
    keepOnlyButton.isEnabled = session.segments.count > 1
    previewButton.isEnabled = true
    undoButton.isEnabled = session.canUndo
    redoButton.isEnabled = session.canRedo
    undoButton.toolTip = session.canUndo
      ? ClipControlBar.localized("clip.undo_tooltip", "Undo the last clip edit (⌘Z)")
      : ClipControlBar.localized("clip.undo_unavailable", "Nothing to undo (⌘Z)")
    redoButton.toolTip = session.canRedo
      ? ClipControlBar.localized("clip.redo_tooltip", "Redo the undone clip edit (⇧⌘Z)")
      : ClipControlBar.localized("clip.redo_unavailable", "Nothing to redo (⇧⌘Z)")
    resetButton.isEnabled = session.hasEdits
    saveButton.isEnabled = session.hasEdits
    refreshHoverTints()
  }

  func setExporting(_ exporting: Bool) {
    isExporting = exporting
    progressIndicator.isHidden = !exporting
    progressIndicator.doubleValue = 0
    saveButton.title = exporting
      ? ClipControlBar.localized("clip.cancel_export", "Cancel Export")
      : ClipControlBar.localized("clip.save", "Save Clip…")
    saveButton.toolTip = exporting
      ? ClipControlBar.localized("clip.cancel_export_tooltip", "Cancel the running export")
      : ClipControlBar.localized("clip.save_tooltip", "Save the clip (⌘E)")
    cancelButton.isEnabled = !exporting
    if !exporting, let session = lastSession {
      update(session: session, playhead: lastPlayhead)
    } else if exporting {
      selectionLabel.alphaValue = 1
      selectionLabel.stringValue = "\(ClipControlBar.localized("clip.exporting", "Exporting…"))  0%"
      [splitButton, deleteButton, keepOnlyButton, previewButton,
       undoButton, redoButton, resetButton].forEach {
        $0.isEnabled = false
      }
      saveButton.isEnabled = true
      refreshHoverTints()
    }
  }

  func setProgress(_ value: Double) {
    guard isExporting else { return }
    progressIndicator.doubleValue = value
    selectionLabel.stringValue = "\(ClipControlBar.localized("clip.exporting", "Exporting…"))  \(Int(value * 100))%"
  }

  /// Reflects that the export is shutting down but the completion handler has not fired yet.
  func setCancelling() {
    guard isExporting else { return }
    saveButton.isEnabled = false
    selectionLabel.stringValue = ClipControlBar.localized("clip.cancelling", "Cancelling…")
    refreshHoverTints()
  }

  // MARK: - Actions

  @objc private func splitAction() { onSplit?() }
  @objc private func deleteAction() { onDelete?() }
  @objc private func keepOnlyAction() { onKeepOnly?() }
  @objc private func previewAction() { onPreview?() }
  @objc private func undoAction() { onUndo?() }
  @objc private func redoAction() { onRedo?() }
  @objc private func resetAction() { onReset?() }
  @objc private func cancelAction() { onCancel?() }
  @objc private func saveAction() {
    if isExporting {
      onCancelExport?()
    } else {
      onSave?()
    }
  }

  // MARK: - Helpers

  /// A disabled button should not keep the accent tint it picked up while the pointer was over it.
  private func refreshHoverTints() {
    [splitButton, deleteButton, keepOnlyButton, previewButton,
     undoButton, redoButton, resetButton, saveButton].forEach {
      ($0 as? ClipBarButton)?.refreshHoverTint()
    }
  }

  private static func localized(_ key: String, _ value: String) -> String {
    NSLocalizedString(key, tableName: nil, bundle: .main, value: value, comment: "Clip editor")
  }

  private static func makeButton(symbol: String, fallbackTitle: String) -> NSButton {
    let image = NSImage(systemSymbolName: symbol, accessibilityDescription: fallbackTitle)
    let button: ClipBarButton
    if let image {
      button = ClipBarButton(image: image, target: nil, action: nil)
      button.imagePosition = .imageOnly
    } else {
      button = ClipBarButton(title: fallbackTitle, target: nil, action: nil)
    }
    button.bezelStyle = .rounded
    button.controlSize = .small
    button.font = .systemFont(ofSize: 11)
    button.translatesAutoresizingMaskIntoConstraints = false
    return button
  }

  private static func makeTextButton(title: String) -> NSButton {
    let button = ClipBarButton(title: title, target: nil, action: nil)
    button.bezelStyle = .rounded
    button.controlSize = .small
    button.font = .systemFont(ofSize: 11)
    button.translatesAutoresizingMaskIntoConstraints = false
    return button
  }

  private static func makeSeparator() -> NSView {
    let separator = NSBox()
    separator.boxType = .separator
    separator.translatesAutoresizingMaskIntoConstraints = false
    separator.widthAnchor.constraint(equalToConstant: 1).isActive = true
    separator.heightAnchor.constraint(equalToConstant: 20).isActive = true
    return separator
  }
}

/// Button used in the clip bar that tints its icon while the pointer is above it.
private final class ClipBarButton: NSButton {

  private var hoverTrackingArea: NSTrackingArea?

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let hoverTrackingArea {
      removeTrackingArea(hoverTrackingArea)
    }
    let area = NSTrackingArea(rect: bounds,
                              options: [.mouseEnteredAndExited, .activeInKeyWindow],
                              owner: self, userInfo: nil)
    addTrackingArea(area)
    hoverTrackingArea = area
  }

  override func mouseEntered(with event: NSEvent) {
    super.mouseEntered(with: event)
    guard isEnabled, image != nil else { return }
    contentTintColor = .controlAccentColor
  }

  override func mouseExited(with event: NSEvent) {
    super.mouseExited(with: event)
    contentTintColor = nil
  }

  func refreshHoverTint() {
    if !isEnabled {
      contentTintColor = nil
    }
  }
}
