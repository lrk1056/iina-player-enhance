//
//  PlaySliderCell.swift
//  iina
//
//  Created by lhc on 25/7/16.
//  Copyright © 2016 lhc. All rights reserved.
//

import Cocoa

class PlaySliderCell: NSSliderCell {
  unowned var _playerCore: PlayerCore!
  var playerCore: PlayerCore {
    if let player = _playerCore { return player }

    let windowController = self.controlView!.window!.windowController
    let player = (windowController as! PlayerWindowController).player
    _playerCore = player
    return player
  }

  override var knobThickness: CGFloat {
    return knobWidth
  }

  let knobWidth: CGFloat = 3
  let knobHeight: CGFloat = 15
  let knobRadius: CGFloat = 1
  let barRadius: CGFloat = 1.5

  private var knobColor = NSColor.mainSliderKnob
  private var knobActiveColor = NSColor.mainSliderKnobActive
  private var barColorLeft = NSColor.mainSliderBarLeft
  private var barColorRight = NSColor.mainSliderBarRight

  var drawChapters = Preference.bool(for: .showChapterPos)

  var isPausedBeforeSeeking = false

  /// Whether the clip editor is active.
  var clipMode = false {
    didSet {
      controlView?.needsDisplay = true
    }
  }

  /// Ranges of the slider (in percent) that will be kept in the exported clip.
  var clipSegments: [ClosedRange<Double>] = [] {
    didSet {
      controlView?.needsDisplay = true
    }
  }

  /// Range of the slider (in percent) of the segment currently selected by the trim handles.
  var clipActiveSegment: ClosedRange<Double>? {
    didSet {
      controlView?.needsDisplay = true
    }
  }

  /// Positions (in percent) of the boundaries created by splitting the selection.
  ///
  /// Split points are drawn as their own marker so they can be told apart from the trim handles,
  /// and so several of them can be counted at a glance.
  var clipSplitPoints: [Double] = [] {
    didSet {
      controlView?.needsDisplay = true
    }
  }

  override func awakeFromNib() {
    minValue = 0
    maxValue = 100
  }

  // MARK:- Displaying the Cell

  override func drawKnob(_ knobRect: NSRect) {
    let isLightTheme = !controlView!.window!.effectiveAppearance.isDark
    if isLightTheme {
      drawKnobWithShadow(knobRect: knobRect)
    } else {
      drawKnobOnly(knobRect: knobRect)
    }
  }

  @discardableResult
  private func drawKnobOnly(knobRect: NSRect) -> NSBezierPath {
    // Round the X position for cleaner drawing
    let rect = NSMakeRect(round(knobRect.origin.x),
                          knobRect.origin.y + 0.5 * (knobRect.height - knobHeight),
                          knobRect.width,
                          knobHeight)

    let path = NSBezierPath(roundedRect: rect, xRadius: knobRadius, yRadius: knobRadius)
    (isHighlighted ? knobActiveColor : knobColor).setFill()
    path.fill()
    return path
  }

  private func drawKnobWithShadow(knobRect: NSRect) {
    NSGraphicsContext.saveGraphicsState()

    let shadow = NSShadow()
    shadow.shadowBlurRadius = 1
    shadow.shadowOffset = NSSize(width: 0, height: -0.5)
    shadow.set()

    let path = drawKnobOnly(knobRect: knobRect)

    /// According to Apple's docs for `NSShadow`: `The default shadow color is black with an alpha of 1/3`
    if let shadowColor = shadow.shadowColor {
      path.lineWidth = 0.4
      shadowColor.setStroke()
      path.stroke()
    }
    NSGraphicsContext.restoreGraphicsState()
  }

  override func knobRect(flipped: Bool) -> NSRect {
    let slider = self.controlView as! NSSlider
    let barRect = barRect(flipped: flipped)
    let percentage = slider.doubleValue / (slider.maxValue - slider.minValue)
    // The usable width of the bar is reduced by the width of the knob.
    let effectiveBarWidth = barRect.width - knobWidth
    let pos = barRect.origin.x + CGFloat(percentage) * effectiveBarWidth
    let rect = super.knobRect(flipped: flipped)

    let height: CGFloat = (barRect.origin.y - rect.origin.y) * 2 + barRect.height
    return NSMakeRect(pos, rect.origin.y, knobWidth, height)
  }

  override func drawBar(inside rect: NSRect, flipped: Bool) {
    let info = playerCore.info

    let slider = self.controlView as! NSSlider

    /// The position of the knob, rounded for cleaner drawing
    let knobPos : CGFloat = round(knobRect(flipped: flipped).origin.x);

    /// How far progressed the current video is, used for drawing the bar background
    var progress : CGFloat = 0;

    if info.isNetworkResource,
      info.cacheTime != 0,
      let duration = info.videoDuration,
      duration.second != 0 {
      let pos = Double(info.cacheTime) / Double(duration.second) * 100
      progress = round(rect.width * CGFloat(pos / (slider.maxValue - slider.minValue))) + 2;
    } else {
      progress = knobPos;
    }

    NSGraphicsContext.saveGraphicsState()
    let barRect: NSRect = rect
    let path = NSBezierPath(roundedRect: barRect, xRadius: barRadius, yRadius: barRadius)

    // draw chapters
    // add a rect for each chapter indicator line
    let chapterClip = NSBezierPath()
    if drawChapters {
      // When streaming if the audio stream is changed mpv will momentarily reset the video duration
      // to zero. Not useful to draw the chapter marks when the duration is unknown.
      if let totalSec = info.videoDuration?.second, totalSec != 0 {
        let chapters = info.chapters
        if chapters.count > 1 {
          for chapt in chapters[1...] {
            let chapPos = CGFloat(chapt.time.second) / CGFloat(totalSec) * barRect.width
            let rect = NSRect(x: chapPos - 0.5, y: barRect.origin.y, width: 1, height: barRect.height)
            chapterClip.append(NSBezierPath(rect: rect))
          }
        }
      }
    }

    // draw left
    let pathLeftRect : NSRect = NSMakeRect(barRect.origin.x, barRect.origin.y, progress, barRect.height)
    let clipL = NSBezierPath(rect: pathLeftRect)
    clipL.append(chapterClip.reversed)
    clipL.addClip()

    if controlView!.window!.effectiveAppearance.isDark {
      // Clip 1px around the knob
      path.append(NSBezierPath(rect: NSRect(x: knobPos - 1, y: barRect.origin.y, width: knobWidth + 2, height: barRect.height)).reversed);
    }

    barColorLeft.setFill()
    path.fill()
    NSGraphicsContext.restoreGraphicsState()

    // draw right
    NSGraphicsContext.saveGraphicsState()

    let pathRight = NSMakeRect(barRect.origin.x + progress, barRect.origin.y, barRect.width - progress, barRect.height)
    let clipR = NSBezierPath(rect: pathRight)
    clipR.append(chapterClip.reversed)
    clipR.addClip()

    barColorRight.setFill()
    path.fill()
    NSGraphicsContext.restoreGraphicsState()

    // draw the ranges kept by the clip editor
    if clipMode && !clipSegments.isEmpty {
      drawClipSegments(in: barRect, flipped: flipped)
    }
  }

  /// Overlay the clip editor state on the progress bar.
  ///
  /// The timeline is divided into two visual layers:
  /// - kept material: translucent accent (yellow) fill, brighter for the segment controlled by the
  ///   trim handles, with 1px edges so the selection stays readable over bright video;
  /// - dropped material: desaturated gray veil with thin diagonal hatching and 1px edges, so it
  ///   reads as "crossed out" at a glance without competing with the accent color.
  /// Split boundaries are drawn afterwards as a bright 1px line plus a small diamond node.
  ///
  /// Nothing is drawn when there are no edits; the caller passes an empty range list in that case
  /// so the progress bar keeps its stock appearance. The playhead knob and the trim handles are
  /// drawn by `NSSlider`/the knob subviews after this method, which keeps the required layering:
  /// playhead > handles > split points > segment fills.
  private func drawClipSegments(in barRect: NSRect, flipped: Bool) {
    guard let slider = controlView as? NSSlider else { return }
    let totalPercent = slider.maxValue - slider.minValue
    guard totalPercent > 0 else { return }

    let isDark = controlView!.window!.effectiveAppearance.isDark

    // Normalize, clip and sort the kept ranges.
    let kept: [ClosedRange<Double>] = clipSegments.compactMap { range in
      let lower = max(0, min(totalPercent, range.lowerBound))
      let upper = max(0, min(totalPercent, range.upperBound))
      return upper > lower ? lower...upper : nil
    }.sorted { $0.lowerBound < $1.lowerBound }
    guard !kept.isEmpty else { return }

    func pixelX(_ percent: Double) -> CGFloat {
      barRect.origin.x + CGFloat(percent / totalPercent) * barRect.width
    }

    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(roundedRect: barRect, xRadius: barRadius, yRadius: barRadius).addClip()

    // 1. Dropped material: gray veil, diagonal hatch, 1px edges.
    var coveredUpTo: Double = 0
    for range in kept {
      if range.lowerBound > coveredUpTo {
        drawDroppedRange(coveredUpTo...range.lowerBound, in: barRect,
                         pixelX: pixelX, isDark: isDark)
      }
      coveredUpTo = max(coveredUpTo, range.upperBound)
    }
    if coveredUpTo < totalPercent {
      drawDroppedRange(coveredUpTo...totalPercent, in: barRect,
                       pixelX: pixelX, isDark: isDark)
    }

    // 2. Kept material: accent fill, brighter for the selected segment.
    for range in kept {
      let isActive = isActiveClipRange(range)
      let x1 = pixelX(range.lowerBound)
      let x2 = max(x1 + 1, pixelX(range.upperBound))
      let rangeRect = NSRect(x: x1, y: barRect.origin.y, width: x2 - x1, height: barRect.height)
      NSColor.systemYellow.withAlphaComponent(isActive ? 0.58 : 0.26).setFill()
      NSBezierPath(rect: rangeRect).fill()

      // A 1px edge at both ends keeps the selection from blending into a bright picture.
      NSColor.systemYellow.withAlphaComponent(isActive ? 0.92 : 0.55).setFill()
      NSBezierPath(rect: NSRect(x: rangeRect.minX, y: rangeRect.minY,
                                width: 1, height: rangeRect.height)).fill()
      NSBezierPath(rect: NSRect(x: rangeRect.maxX - 1, y: rangeRect.minY,
                                width: 1, height: rangeRect.height)).fill()
    }

    NSGraphicsContext.restoreGraphicsState()

    drawClipSplitMarkers(in: barRect, flipped: flipped)
  }

  /// Draw one range of material that will not be exported.
  ///
  /// The veil is deliberately low contrast and low alpha so the video underneath stays readable.
  private func drawDroppedRange(_ range: ClosedRange<Double>, in barRect: NSRect,
                                pixelX: (Double) -> CGFloat, isDark: Bool) {
    let x1 = pixelX(range.lowerBound)
    let x2 = pixelX(range.upperBound)
    guard x2 > x1 else { return }
    let rect = NSRect(x: x1, y: barRect.origin.y, width: x2 - x1, height: barRect.height)

    let veil = isDark
      ? NSColor(calibratedWhite: 0.10, alpha: 0.62)
      : NSColor(calibratedWhite: 0.28, alpha: 0.50)
    veil.setFill()
    NSBezierPath(rect: rect).fill()

    // Thin 45° hatch. Clipping keeps the stripes inside the rounded bar.
    let hatch = isDark
      ? NSColor(calibratedWhite: 1.0, alpha: 0.26)
      : NSColor(calibratedWhite: 1.0, alpha: 0.16)
    hatch.setStroke()
    let path = NSBezierPath()
    path.lineWidth = 1
    let spacing: CGFloat = 4
    var x = rect.minX - rect.height
    while x < rect.maxX {
      path.move(to: NSPoint(x: x, y: rect.maxY))
      path.line(to: NSPoint(x: x + rect.height, y: rect.minY))
      x += spacing
    }
    path.stroke()

    // A very low-contrast horizontal strike adds the "crossed out" reading on top of the hatch.
    let strike = isDark
      ? NSColor(calibratedWhite: 1.0, alpha: 0.18)
      : NSColor(calibratedWhite: 0.0, alpha: 0.22)
    strike.setFill()
    NSBezierPath(rect: NSRect(x: rect.minX, y: rect.midY,
                              width: rect.width, height: 1)).fill()

    let edge = isDark
      ? NSColor(calibratedWhite: 1.0, alpha: 0.30)
      : NSColor(calibratedWhite: 0.0, alpha: 0.35)
    edge.setFill()
    NSBezierPath(rect: NSRect(x: rect.minX, y: rect.minY,
                              width: 1, height: rect.height)).fill()
    NSBezierPath(rect: NSRect(x: rect.maxX - 1, y: rect.minY,
                              width: 1, height: rect.height)).fill()
  }

  /// Draw the split boundaries after the fills so they stay countable.
  ///
  /// A dark 1px backing keeps the bright core visible on both dark and bright content. The small
  /// diamond node sits on the top edge of the bar and is intentionally different from the
  /// rounded, tall trim handles.
  private func drawClipSplitMarkers(in barRect: NSRect, flipped: Bool) {
    guard let slider = controlView as? NSSlider else { return }
    let totalPercent = slider.maxValue - slider.minValue
    guard totalPercent > 0, !clipSplitPoints.isEmpty else { return }

    let markerColor = NSColor.systemYellow.blended(withFraction: 0.55, of: .white) ?? NSColor.systemYellow
    let nodeRadius: CGFloat = 2.5
    let nodeCenterY: CGFloat = flipped ? barRect.minY : barRect.maxY

    for point in clipSplitPoints {
      let clamped = max(0, min(totalPercent, point))
      let x = round(barRect.origin.x + CGFloat(clamped / totalPercent) * barRect.width)

      // 1px dark backing + 1px bright core keeps the marker legible over bright video.
      NSColor.black.withAlphaComponent(0.45).setFill()
      NSBezierPath(rect: NSRect(x: x + 1, y: barRect.minY,
                                width: 1, height: barRect.height)).fill()
      markerColor.withAlphaComponent(0.95).setFill()
      NSBezierPath(rect: NSRect(x: x, y: barRect.minY,
                                width: 1, height: barRect.height)).fill()

      let diamond = NSBezierPath()
      diamond.move(to: NSPoint(x: x, y: nodeCenterY - nodeRadius))
      diamond.line(to: NSPoint(x: x + nodeRadius, y: nodeCenterY))
      diamond.line(to: NSPoint(x: x, y: nodeCenterY + nodeRadius))
      diamond.line(to: NSPoint(x: x - nodeRadius, y: nodeCenterY))
      diamond.close()
      markerColor.withAlphaComponent(0.95).setFill()
      diamond.fill()
    }
  }

  private func isActiveClipRange(_ range: ClosedRange<Double>) -> Bool {
    guard let active = clipActiveSegment else { return false }
    return abs(active.lowerBound - range.lowerBound) < 1e-6 &&
      abs(active.upperBound - range.upperBound) < 1e-6
  }

  // MARK:- Tracking the Mouse

  override func startTracking(at startPoint: NSPoint, in controlView: NSView) -> Bool {
    isPausedBeforeSeeking = playerCore.info.state == .paused
    let result = super.startTracking(at: startPoint, in: controlView)
    if result {
      playerCore.pause()
      playerCore.mainWindow.thumbnailPeekView.isHidden = true
    }
    return result
  }

  override func stopTracking(last lastPoint: NSPoint, current stopPoint: NSPoint, in controlView: NSView, mouseIsUp flag: Bool) {
    if !isPausedBeforeSeeking {
      playerCore.resume()
    }
    super.stopTracking(last: lastPoint, current: stopPoint, in: controlView, mouseIsUp: flag)
  }
}
