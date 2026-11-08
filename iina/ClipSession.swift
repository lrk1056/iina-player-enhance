//
//  ClipSession.swift
//  iina
//
//  Created by IINA contributors.
//  Copyright © 2025 IINA. All rights reserved.
//

import Cocoa

/// A contiguous range of the source timeline, measured in seconds.
struct ClipSegment: Equatable {
  var start: Double
  var end: Double

  var duration: Double { max(0, end - start) }

  func contains(_ time: Double) -> Bool {
    time >= start && time <= end
  }
}

/// A complete snapshot of the clip edit state.
///
/// Undo history stores full snapshots rather than incremental diffs: the edit state is tiny
/// (a handful of ranges plus two integers) so copying it is cheaper than replaying an inverse
/// operation, and restoring a snapshot cannot drift out of sync even when an operation is
/// rejected or clamped by `minimumDuration`.
///
/// Only the state owned by the clip editor is captured. Playback state (mpv position, pause
/// state, speed, volume, mute, A-B loop points, subtitles, full screen, …) is deliberately
/// excluded: undo/redo must never reconfigure the player, it only rewrites the edit model.
/// The playhead is the one playback-related value that is captured, because it is part of the
/// visual edit state and determines where the user lands after restoring a step.
struct ClipSnapshot: Equatable {
  var segments: [ClipSegment]
  var activeIndex: Int
  var playhead: Double
}

/// Holds the non-destructive edit state for the clip editor.
///
/// The source file is never modified. `segments` is an ordered list of ranges of the source
/// timeline that will be kept and concatenated when the clip is exported. Deleted material is
/// simply left out of this list.
final class ClipSession {
  /// A segment shorter than this cannot be created by trimming or splitting.
  static let minimumDuration: Double = 0.1

  /// Maximum number of undo (and redo) steps kept in memory.
  ///
  /// The newest step is kept; when the limit is exceeded the oldest step is discarded. Five
  /// steps is enough to recover from a mistaken sequence of edits while keeping memory use
  /// bounded and the history easy to reason about. The Reset button remains available as the
  /// escape hatch back to the original, unedited range.
  static let historyLimit = 5

  let sourceURL: URL
  let duration: Double

  private(set) var segments: [ClipSegment]

  /// Index of the segment selected in the clip control bar.
  ///
  /// The trim handles always reflect the start and end of the selected segment.
  private(set) var activeIndex: Int = 0

  /// Snapshots of the state that existed *before* each recorded edit, oldest first.
  private(set) var undoStack: [ClipSnapshot] = []

  /// Snapshots popped by undo, newest last. Cleared as soon as a new edit is recorded.
  private(set) var redoStack: [ClipSnapshot] = []

  var canUndo: Bool { !undoStack.isEmpty }

  var canRedo: Bool { !redoStack.isEmpty }

  private let ffmpegController = FFmpegController()

  init?(sourceURL: URL, duration: Double) {
    guard duration > ClipSession.minimumDuration, sourceURL.isFileURL else { return nil }
    self.sourceURL = sourceURL
    self.duration = duration
    self.segments = [ClipSegment(start: 0, end: duration)]
  }

  var fullRange: ClipSegment { ClipSegment(start: 0, end: duration) }

  var activeSegment: ClipSegment {
    guard segments.indices.contains(activeIndex) else { return fullRange }
    return segments[activeIndex]
  }

  var hasEdits: Bool {
    segments.count != 1 || segments[0].start > 0.001 || segments[0].end < duration - 0.001
  }

  var totalDuration: Double {
    segments.reduce(0) { $0 + $1.duration }
  }

  // MARK: - Editing

  /// Move the start of the selected segment.
  ///
  /// The value is constrained to stay within the previous segment and to keep the minimum
  /// segment duration.
  func setActiveStart(_ value: Double) {
    guard segments.indices.contains(activeIndex) else { return }
    let minimum = activeIndex > 0 ? segments[activeIndex - 1].end : 0
    let maximum = segments[activeIndex].end - ClipSession.minimumDuration
    let start = min(max(value, minimum), maximum)
    segments[activeIndex].start = start
    if start >= segments[activeIndex].end {
      segments[activeIndex].start = segments[activeIndex].end - ClipSession.minimumDuration
    }
  }

  /// Move the end of the selected segment.
  func setActiveEnd(_ value: Double) {
    guard segments.indices.contains(activeIndex) else { return }
    let minimum = segments[activeIndex].start + ClipSession.minimumDuration
    let maximum = activeIndex + 1 < segments.count ? segments[activeIndex + 1].start : duration
    let end = max(min(value, maximum), minimum)
    segments[activeIndex].end = end
    if end <= segments[activeIndex].start {
      segments[activeIndex].end = segments[activeIndex].start + ClipSession.minimumDuration
    }
  }

  /// Select the segment containing the given time.
  /// - Returns: `true` if the selection changed.
  @discardableResult
  func selectSegment(containing time: Double) -> Bool {
    guard let index = segments.firstIndex(where: { $0.contains(time) }) else { return false }
    guard index != activeIndex else { return false }
    activeIndex = index
    return true
  }

  /// Split the selected segment at the given time.
  ///
  /// Both halves are kept. The second half becomes the selected segment, which matches the
  /// behavior of splitting a clip in QuickTime Player.
  /// - Returns: `true` if the segment was split.
  @discardableResult
  func split(at time: Double) -> Bool {
    guard segments.indices.contains(activeIndex) else { return false }
    let segment = segments[activeIndex]
    guard time > segment.start + ClipSession.minimumDuration,
          time < segment.end - ClipSession.minimumDuration else { return false }
    let left = ClipSegment(start: segment.start, end: time)
    let right = ClipSegment(start: time, end: segment.end)
    segments.replaceSubrange(activeIndex..<activeIndex + 1, with: [left, right])
    activeIndex += 1
    return true
  }

  /// Delete the selected segment.
  /// - Returns: `true` if the segment was deleted. The last remaining segment cannot be deleted.
  @discardableResult
  func deleteActiveSegment() -> Bool {
    guard segments.count > 1, segments.indices.contains(activeIndex) else { return false }
    segments.remove(at: activeIndex)
    if activeIndex >= segments.count {
      activeIndex = segments.count - 1
    }
    return true
  }

  /// Discard everything except the selected segment.
  /// - Returns: `true` if any material was removed.
  @discardableResult
  func keepOnlyActiveSegment() -> Bool {
    guard segments.count > 1 else { return false }
    let segment = activeSegment
    segments = [segment]
    activeIndex = 0
    return true
  }

  /// Restore the full, unedited source range.
  func reset() {
    segments = [fullRange]
    activeIndex = 0
  }

  // MARK: - Undo history

  /// Capture the current edit state together with the playhead to store in the history.
  func snapshot(playhead: Double) -> ClipSnapshot {
    ClipSnapshot(segments: segments, activeIndex: activeIndex, playhead: playhead)
  }

  /// Record a snapshot of the state that existed *before* an edit.
  ///
  /// The caller captures the snapshot, performs the edit, then calls this method. Recording a
  /// new step always clears the redo stack, which is the standard behavior: once the user
  /// branches away from the undone sequence the forward history is no longer reachable.
  func recordHistory(_ snapshot: ClipSnapshot) {
    if undoStack.count >= ClipSession.historyLimit {
      undoStack.removeFirst()
    }
    undoStack.append(snapshot)
    redoStack.removeAll()
  }

  /// Step back one edit.
  ///
  /// The state being left behind is pushed onto the redo stack so the same step can be
  /// re-applied. Both stacks are capped at `historyLimit`; the oldest entry is discarded first.
  /// - Parameter playhead: The current playback position, stored with the redo snapshot.
  /// - Returns: The snapshot that was restored, or `nil` when there is nothing to undo.
  @discardableResult
  func undo(playhead: Double) -> ClipSnapshot? {
    guard let target = undoStack.popLast() else { return nil }
    if redoStack.count >= ClipSession.historyLimit {
      redoStack.removeFirst()
    }
    redoStack.append(snapshot(playhead: playhead))
    restore(target)
    return target
  }

  /// Step forward one undone edit.
  ///
  /// The state being left behind is pushed back onto the undo stack, but the redo stack is not
  /// cleared here because redo walks an existing sequence rather than creating a new branch.
  /// - Parameter playhead: The current playback position, stored with the undo snapshot.
  /// - Returns: The snapshot that was restored, or `nil` when there is nothing to redo.
  @discardableResult
  func redo(playhead: Double) -> ClipSnapshot? {
    guard let target = redoStack.popLast() else { return nil }
    if undoStack.count >= ClipSession.historyLimit {
      undoStack.removeFirst()
    }
    undoStack.append(snapshot(playhead: playhead))
    restore(target)
    return target
  }

  /// Apply a snapshot to the edit model.
  ///
  /// The selected index is clamped into the restored range so a stale index can never crash the
  /// handle layouts. The playhead is not restored here: seeking is the window controller's job.
  private func restore(_ snapshot: ClipSnapshot) {
    segments = snapshot.segments.isEmpty ? [fullRange] : snapshot.segments
    activeIndex = min(max(0, snapshot.activeIndex), segments.count - 1)
  }

  // MARK: - Export

  /// File extension to use for the exported clip.
  ///
  /// The same container as the source is preferred. Unknown containers fall back to Matroska,
  /// which is the container most tolerant of copied codecs.
  var preferredOutputExtension: String {
    let ext = sourceURL.pathExtension.lowercased()
    switch ext {
    case "mp4", "mov", "m4v", "mkv", "webm":
      return ext
    default:
      return "mkv"
    }
  }

  /// A suggested file name for the exported clip, e.g. `Movie-clip.mp4`.
  var suggestedOutputURL: URL {
    let base = sourceURL.deletingPathExtension().lastPathComponent
    let ext = preferredOutputExtension
    return sourceURL.deletingLastPathComponent()
      .appendingPathComponent("\(base)-clip.\(ext)")
  }

  /// Export the kept segments into a new file using stream copy.
  ///
  /// - Parameters:
  ///   - url: Destination file. Must not be the same as the source file.
  ///   - progress: Called on the main queue with values between 0 and 1.
  ///   - completion: Called on the main queue with the result and an error message on failure.
  func export(to url: URL,
              progress: @escaping (Double) -> Void,
              completion: @escaping (Bool, String?) -> Void) {
    let exportSegments: [IINAClipSegment] = segments.filter { $0.duration > 0 }
      .compactMap { IINAClipSegment(start: $0.start, end: $0.end) }
    guard !exportSegments.isEmpty else {
      completion(false, "Nothing to export")
      return
    }
    ffmpegController.export(exportSegments,
                            fromFile: sourceURL.path,
                            toFile: url.path,
                            progress: progress,
                            completion: completion)
  }

  func cancelExport() {
    ffmpegController.cancelExport()
  }
}
