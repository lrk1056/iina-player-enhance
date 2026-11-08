//
//  PlaySliderLoopKnob.swift
//  iina
//
//  Created by low-batt on 10/14/21.
//  Copyright © 2021 lhc. All rights reserved.
//

import Cocoa

/// This class adds an additional thumb (knob) to a slider.
///
/// This class is used to add thumbs representing the A and B loop points of the [mpv](https://mpv.io/manual/stable/) A-B
/// loop feature when that feature is in use. When the feature is not being used the thumbs are hidden.
/// - Requires: The custom slider provided by `PlaySlider` must be used with this class.
/// - Note: This class is derived from `NSView` in part to gain support for help tags (tool tips).
final class PlaySliderLoopKnob: NSView {

  /// The location of this knob as a slider value.
  ///
  /// The value is always greater than or equal to the slider's `minValue` and less than or equal to the slider's `maxValue`.
  var doubleValue: Double = 0 {
    didSet {
      doubleValue = doubleValue.clamped(to: slider.range)
      slider.needsDisplay = true
      if isDragging { updateDragBubble() }
    }
  }

  /// Fill color of the knob.
  ///
  /// Used to visually distinguish clip trim handles from the A-B loop handles.
  var color: NSColor = NSColor.mainSliderLoopKnob {
    didSet {
      needsDisplay = true
    }
  }

  /// Extra horizontal room on each side of the drawn knob that still reacts to the mouse.
  ///
  /// The knob stays slim visually while offering a wider hit area, matching the trim handles in
  /// QuickTime Player. This is zero by default so the A-B loop knobs are unchanged.
  var hitAreaExpansion: CGFloat = 0 {
    didSet {
      guard hitAreaExpansion != oldValue else { return }
      resizeFrame()
      updateTrackingAreas()
      window?.invalidateCursorRects(for: self)
      needsDisplay = true
    }
  }

  /// Whether the knob brightens while the pointer is above it.
  var highlightsOnHover = false {
    didSet {
      updateTrackingAreas()
      needsDisplay = true
    }
  }

  /// Whether dragging the knob shows a time bubble above the slider.
  var showsDragValue = false {
    didSet {
      updateTrackingAreas()
      if !showsDragValue { hideDragBubble() }
    }
  }

  /// Whether the knob draws a subtle drop shadow.
  var drawsShadow = false {
    didSet { needsDisplay = true }
  }

  /// Cursor shown while the pointer is above an editable knob.
  var hoverCursor: NSCursor? {
    didSet {
      window?.invalidateCursorRects(for: self)
      updateTrackingAreas()
    }
  }

  /// A Boolean value indicating whether the view uses a flipped coordinate system.
  ///
  /// Knobs match the behavior of the slider.
  override var isFlipped: Bool { slider.isFlipped }

  // MARK:- Private Properties

  private var cell: PlaySliderCell!

  private let knobHeight: CGFloat

  /// Percentage of the height of the primary knob to use for the loop knobs when drawing.
  ///
  /// The height of loop knobs is reduced in order to give prominence to the slider's knob that controls the playback position.
  private static let knobHeightAdjustment: CGFloat = 0.75

  // The x coordinate of the last mouse location when dragging.
  private var lastDragLocation: CGFloat = 0

  private var slider: PlaySlider!

  private var isHovered = false

  private var isDragging = false

  private var isSnapFlashing = false

  private var snapResetWorkItem: DispatchWorkItem?

  private var hoverTrackingArea: NSTrackingArea?

  private var dragBubble: KnobDragBubble?

  /// The knob's x coordinate associated with the current value.
  ///
  /// The x coordinate is calculated based on the current knob value and the current usable width of the slider's bar. When the OSC's
  /// layout is set to `Bottom` or `Top` the width of the slider's bar will change with the width of the window. The width will also
  /// change if the user changes the OSC layout from either of those layouts to `Floating`. Thus the x coordinate can change even
  /// though the value has remained constant.
  private var x: CGFloat {
    get {
      let bar = cell.barRect(flipped: isFlipped)
      // The usable width of the bar is reduced by the width of the knob.
      let effectiveWidth = bar.width - cell.knobWidth
      let percentage = CGFloat(doubleValue / slider.span)
      let calculatedX = constrainX(bar.origin.x + percentage * effectiveWidth)
      // The frame is widened by the hit area, so shift its origin to keep the drawn knob in place.
      setFrameOrigin(NSPoint(x: calculatedX - hitAreaExpansion, y: frame.origin.y))
      return calculatedX
    }
    set {
      let constrainedX = constrainX(newValue)
      // Calculate the value selected by the new location.
      let bar = cell.barRect(flipped: isFlipped)
      // The usable width of the bar is reduced by the width of the knob.
      let effectiveWidth = bar.width - cell.knobWidth
      let percentage = Double((constrainedX - bar.origin.x) / effectiveWidth)
      doubleValue = percentage * slider.span
    }
  }

  // MARK:- Initialization

  /// Creates an additional thumb for the given
  /// [slider](https://developer.apple.com/design/human-interface-guidelines/macos/selectors/sliders/)
  /// - Parameters:
  ///   - slider: The slider this thumb belongs to.
  ///   - toolTip: The help tag to display for this thumb.
  init(slider: PlaySlider, toolTip: String) {
    self.slider = slider
    self.cell = slider.customCell
    // We want loop knobs to be shorter than the primary knob.
    knobHeight = round(cell.knobHeight * PlaySliderLoopKnob.knobHeightAdjustment)
    // The frame is calculated and set once the superclass is initialized.
    super.init(frame: NSZeroRect)
    self.toolTip = toolTip
    // This knob is hidden unless the mpv A-B loop feature is activated.
    isHidden = true
    // Set the size of the frame to match the size of the slider's knob. The frame origin will be
    // adjusted when the knob is unhidden.
    let rect = cell.knobRect(flipped: isFlipped)
    setFrameSize(NSSize(width: rect.width, height: rect.height))
    slider.addSubview(self)
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  /// Resize the frame so the hit area surrounds the drawn knob.
  private func resizeFrame() {
    let rect = cell.knobRect(flipped: isFlipped)
    setFrameSize(NSSize(width: rect.width + hitAreaExpansion * 2, height: rect.height))
    _ = x
  }

  /// Constrain the x coordinate to insure the knob stays within the bar.
  /// - Parameter x: The proposed x coordinate.
  /// - Returns: The given x coordinate constrained to keep the knob within the bar.
  private func constrainX(_ x: CGFloat) -> CGFloat {
    let bar = cell.barRect(flipped: isFlipped)
    // The coordinate must be short of the end of the bar to keep the knob within the bar.
    let maxX = bar.maxX - cell.knobWidth
    return x.clamped(to: bar.minX...maxX)
  }

  // MARK:- Drawing

  private func knobColor() -> NSColor {
    return color
  }

  /// Draw the knob.
  ///
  /// If IINA is running under macOS Ventura or earlier this method is called directly by `PlaySlider.draw`. This workaround
  /// requires this method to use the knob position within the slider as the x-coordinate when drawing. In macOS Sonoma
  /// [NSSlider](https://developer.apple.com/documentation/appkit/nsslider) changed and the workaround is no
  /// longer required and the drawing origin is relative to this view's frame. See `PlaySlider.draw` for more details.
  override func draw(_ dirtyRect: NSRect) {
    guard !isHiddenOrHasHiddenAncestor else { return }
    let rect = knobRect()
    // The frame is taller than the drawn knob. Adjust the y coordinate accordingly.
    let adjustedY = rect.origin.y + (rect.height - knobHeight) / 2
    let drawing: NSRect
    if #available(macOS 14, *) {
      // The drawn knob is centered inside the widened hit area.
      drawing = NSMakeRect(hitAreaExpansion, adjustedY, cell.knobWidth, knobHeight)
    } else {
      // Round the X position for cleaner drawing
      drawing = NSMakeRect(round(rect.origin.x), adjustedY, cell.knobWidth, knobHeight)
    }

    let emphasized = (highlightsOnHover && (isHovered || isDragging)) || isSnapFlashing
    var fill = knobColor()
    if emphasized {
      fill = fill.blended(withFraction: 0.3, of: .white) ?? fill
    }

    let path = NSBezierPath(roundedRect: drawing, xRadius: cell.knobRadius, yRadius: cell.knobRadius)
    if drawsShadow {
      NSGraphicsContext.saveGraphicsState()
      let shadow = NSShadow()
      shadow.shadowBlurRadius = 2.5
      shadow.shadowOffset = NSSize(width: 0, height: -1)
      shadow.shadowColor = NSColor.black.withAlphaComponent(0.4)
      shadow.set()
      fill.setFill()
      path.fill()
      NSGraphicsContext.restoreGraphicsState()
    } else {
      fill.setFill()
      path.fill()
    }
    // A brief white outline gives snap-to-boundary a subtle visual confirmation.
    if isSnapFlashing {
      NSColor.white.withAlphaComponent(0.9).setStroke()
      path.lineWidth = 1
      path.stroke()
    }
  }

  private func knobRect() -> NSRect {
    let rect = cell.knobRect(flipped: isFlipped)
    return NSMakeRect(x, rect.origin.y, rect.width, rect.height)
  }

  // MARK:- Hover feedback

  private var needsHoverTracking: Bool { highlightsOnHover || hoverCursor != nil || showsDragValue }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let hoverTrackingArea {
      removeTrackingArea(hoverTrackingArea)
      self.hoverTrackingArea = nil
    }
    guard needsHoverTracking, !isHidden else { return }
    let area = NSTrackingArea(rect: bounds,
                              options: [.mouseEnteredAndExited, .activeInKeyWindow, .enabledDuringMouseDrag],
                              owner: self, userInfo: nil)
    addTrackingArea(area)
    hoverTrackingArea = area
  }

  override func resetCursorRects() {
    super.resetCursorRects()
    guard let hoverCursor, !isHidden else { return }
    addCursorRect(bounds, cursor: hoverCursor)
  }

  override func mouseEntered(with event: NSEvent) {
    super.mouseEntered(with: event)
    guard needsHoverTracking else { return }
    isHovered = true
    if highlightsOnHover { needsDisplay = true }
    hoverCursor?.set()
  }

  override func mouseExited(with event: NSEvent) {
    super.mouseExited(with: event)
    isHovered = false
    if highlightsOnHover { needsDisplay = true }
  }

  override func viewDidHide() {
    super.viewDidHide()
    isDragging = false
    isHovered = false
    hideDragBubble()
  }

  /// Briefly brighten the knob to confirm the handle snapped to a boundary.
  func flashSnap() {
    guard highlightsOnHover else { return }
    snapResetWorkItem?.cancel()
    isSnapFlashing = true
    needsDisplay = true
    let item = DispatchWorkItem { [weak self] in
      self?.isSnapFlashing = false
      self?.needsDisplay = true
    }
    snapResetWorkItem = item
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: item)
    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
  }

  // MARK:- Drag time bubble

  private func dragBubbleContainer() -> NSView? {
    slider.window?.contentView ?? slider.superview ?? slider
  }

  private func dragValueText() -> String {
    let duration = slider.clipSourceDuration
    guard duration > 0 else { return String(format: "%.1f%%", doubleValue) }
    return VideoTime(duration * doubleValue / 100).stringRepresentationWithPrecision(3)
  }

  private func showDragBubble() {
    guard showsDragValue, let container = dragBubbleContainer() else { return }
    if dragBubble == nil {
      dragBubble = KnobDragBubble()
    }
    guard let bubble = dragBubble else { return }
    if bubble.superview !== container {
      bubble.removeFromSuperview()
      container.addSubview(bubble)
    }
    bubble.isHidden = false
    updateDragBubble()
  }

  private func hideDragBubble() {
    dragBubble?.isHidden = true
  }

  private func updateDragBubble() {
    guard showsDragValue, isDragging, let bubble = dragBubble, !bubble.isHidden,
          let container = dragBubbleContainer() else { return }
    bubble.text = dragValueText()
    let textSize = bubble.textSize
    let width = ceil(textSize.width) + 12
    let height = ceil(textSize.height) + 6
    let rect = slider.convert(knobRect(), to: container)
    let x = min(max(4, rect.midX - width / 2), max(4, container.bounds.width - width - 4))
    let y: CGFloat
    if container.isFlipped {
      y = max(4, rect.minY - height - 4)
    } else {
      y = max(4, rect.maxY + 4)
    }
    bubble.frame = NSRect(x: x, y: y, width: width, height: height)
  }

  // MARK:- Mouse Events

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
    // Match the behavior of the slider and respond to click-throughs.
    slider.acceptsFirstMouse(for: event)
  }

  /// Begin dragging the knob.
  /// - Parameter event: An object encapsulating information about the mouse-down event initiating the drag.
  func beginDragging(with event: NSEvent) {
    let clickLocation = slider.convert(event.locationInWindow, from: nil)
    lastDragLocation = constrainX(clickLocation.x)
    isDragging = true
    if showsDragValue {
      showDragBubble()
    }
    needsDisplay = true
    // Bracketing a drag lets the clip editor treat one continuous drag as a single undo step.
    NotificationCenter.default.post(Notification(name: .iinaPlaySliderLoopKnobDragBegin, object: self))
  }

  /// The user has pressed the left mouse button within the frame of this knob.
  ///
  /// When the slider knobs are overlapping we assume the user is trying to move the play knob rather than one of the loop knobs in
  /// order to avoid the user accidentally changing the loop points. The desired priority order for which knob is selected when they are
  /// overlapping is:
  /// - Play knob
  /// - B loop knob
  /// - A loop knob
  ///
  /// The order of slider subviews controls the order of the responder chain. That order is:
  /// - B loop knob
  /// - A loop knob
  /// - Play knob
  ///
  /// Thus the B loop knob is naturally given preference over the A loop knob, however to give priority to the play knob this method
  /// must specifically test to see if the click falls within the play knob and if so, pass the event up the responder chain.
  override func mouseDown(with event: NSEvent) {
    let clickLocation = slider.convert(event.locationInWindow, from: nil)
    // If this click lands on the play knob then pass the event up the responder chain.
    if isMousePoint(clickLocation, in: slider.customCell.knobRect(flipped: slider.isFlipped)) {
      super.mouseDown(with: event)
      return
    }
    // This loop knob will be hidden when this loop point is not active.
    if !isHidden && isMousePoint(clickLocation, in: frame) {
      beginDragging(with: event)
      return
    }
    super.mouseDown(with: event)
  }

  override func mouseDragged(with event: NSEvent) {
    let newDragLocation = slider.convert(event.locationInWindow, from: nil)
    x += newDragLocation.x - lastDragLocation
    lastDragLocation = constrainX(newDragLocation.x)
    // Keep the resize cursor visible even when the pointer leaves the slim knob while dragging.
    if let hoverCursor { hoverCursor.set() }
    updateDragBubble()
    NotificationCenter.default.post(Notification(name: .iinaPlaySliderLoopKnobChanged, object: self))
  }

  override func mouseUp(with event: NSEvent) {
    if isDragging {
      isDragging = false
      hideDragBubble()
      needsDisplay = true
      NotificationCenter.default.post(Notification(name: .iinaPlaySliderLoopKnobDragEnd, object: self))
    }
    super.mouseUp(with: event)
  }
}

/// Small floating label showing the time under a trim handle while it is being dragged.
private final class KnobDragBubble: NSView {

  private static let font = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium)

  private static let textAttributes: [NSAttributedString.Key: Any] = [
    .font: font,
    .foregroundColor: NSColor.white
  ]

  var text = "" {
    didSet { needsDisplay = true }
  }

  var textSize: NSSize {
    (text as NSString).size(withAttributes: [.font: Self.font])
  }

  /// The bubble is purely informational and must never swallow mouse events.
  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  override var isFlipped: Bool { true }

  override func draw(_ dirtyRect: NSRect) {
    let background = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5),
                                  xRadius: 4, yRadius: 4)
    NSColor.black.withAlphaComponent(0.78).setFill()
    background.fill()
    NSColor.white.withAlphaComponent(0.25).setStroke()
    background.lineWidth = 1
    background.stroke()
    let size = textSize
    let origin = NSPoint(x: (bounds.width - size.width) / 2,
                         y: (bounds.height - size.height) / 2)
    (text as NSString).draw(at: origin, withAttributes: Self.textAttributes)
  }
}
