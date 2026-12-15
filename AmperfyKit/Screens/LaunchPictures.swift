//
//  LaunchPictures.swift
//  AmperfyKit
//
//  cassette (board #1496, 2026-12-14).
//

import Foundation
import UIKit

// MARK: - LaunchPictures

/// The pictures a launch draws first, decoded before its first frame.
///
/// On the 12-10 audit 11 pictures on Home changed after Home was on screen, 40-130 ms after the first
/// frame, though every one was already on the phone: each loader starts decoding when a screen asks,
/// and at launch nothing is in memory yet. So each launch notes the pictures it draws first (its
/// first few seconds, a screenful) and keeps that list, and the next launch starts decoding the list
/// on background threads from its first line (AppDelegate), into a store any thread can read. Home's
/// first layout finds each picture there and draws it in the same frame as the words around it.
/// Nothing is decoded on the main thread and nothing is drawn smaller: the pictures are the same ones
/// at the same sizes, only earlier.
///
/// A loader joins in three steps: `register` a decoder for its kind before `warm`, `take` on a memory
/// miss, and `note` each picture it draws. The speed check (BuildTools/ios-speed) fails when a Home
/// picture changes after a relaunch.
public final class LaunchPictures: @unchecked Sendable {
  public static let shared = LaunchPictures()

  /// One picture as a loader knows it: which loader (`kind`), at what size, which picture (`id`, the
  /// loader's own name for it) and where its bytes are (`source`: a file, or an address).
  public struct Entry: Hashable, Sendable {
    public let kind: String
    public let maxPixel: Int
    public let id: String
    public let source: String

    public init(kind: String, maxPixel: Int, id: String, source: String) {
      self.kind = kind
      self.maxPixel = maxPixel
      self.id = id
      self.source = source
    }

    /// What `take` is asked with: the picture and its size, not where it came from.
    public var key: String { Self.key(kind: kind, maxPixel: maxPixel, id: id) }

    public static func key(kind: String, maxPixel: Int, id: String) -> String {
      "\(kind)|\(maxPixel)|\(id)"
    }

    var line: String { [kind, String(maxPixel), id, source].joined(separator: "\t") }

    init?(line: String) {
      let parts = line.components(separatedBy: "\t")
      guard parts.count == 4, let pixels = Int(parts[1]) else { return nil }
      self.init(kind: parts[0], maxPixel: pixels, id: parts[2], source: parts[3])
    }
  }

  public typealias Decoder = @Sendable (Entry) -> UIImage?

  /// How long after its first note a launch keeps noting: its first screen, not what came after.
  static let noteWindow: TimeInterval = 3
  /// A screenful at most: decoded at 480 a picture is about 0.9 MB.
  static let maxEntries = 24
  /// Pictures warmed and never asked for are let go after this.
  static let holdReady: TimeInterval = 10

  private let defaults: UserDefaults
  private let defaultsKey: String
  private let lock = NSLock()
  private var decoders = [String: Decoder]()
  private var ready = [String: (image: UIImage, source: String)]()
  private var readyOpen = true
  private var notes = [Entry]()
  private var notedKeys = Set<String>()
  private var noteUntil: Date?
  private var noteOpen = true
  private let queue: OperationQueue = {
    let queue = OperationQueue()
    queue.name = "LaunchPictures"
    queue.qualityOfService = .userInteractive
    queue.maxConcurrentOperationCount = 4
    return queue
  }()

  init(defaults: UserDefaults = .standard, defaultsKey: String = "cassette.launchPictures") {
    self.defaults = defaults
    self.defaultsKey = defaultsKey
    // The person's own covers, from their files (LibraryEntityImage, through CoverBitmapCache).
    decoders[Self.coverKind] = { entry in
      CoverImageStore.downsampledImage(atPath: Self.resolve(entry.source), maxPixel: entry.maxPixel)
    }
  }

  // MARK: Loaders

  /// The decoder for one kind of picture. Called before `warm`, on any thread.
  public func register(kind: String, decode: @escaping Decoder) {
    lock.withLock { decoders[kind] = decode }
  }

  /// The picture `key` names and where it was read from, when it was decoded ahead and not taken yet.
  /// Once: the loader keeps it from then on.
  public func take(_ key: String) -> (image: UIImage, source: String)? {
    lock.withLock { ready.removeValue(forKey: key) }
  }

  /// Whether a note would still be kept: the launch is on its first screen (before the first note,
  /// or within the window after it). A caller with work to do to make a note (a file name to work
  /// out) asks this first, so a picture drawn after the launch costs nothing.
  public var isNoting: Bool {
    lock.withLock {
      guard noteOpen else { return false }
      guard let until = noteUntil else { return true }
      return Date() <= until && notes.count < Self.maxEntries
    }
  }

  /// A picture this launch drew. Kept for the next launch while this one is still on its first screen.
  public func note(_ entry: Entry) {
    lock.lock()
    guard noteOpen else { lock.unlock(); return }
    let now = Date()
    if noteUntil == nil {
      noteUntil = now.addingTimeInterval(Self.noteWindow)
      DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + Self.noteWindow) { [weak self] in
        self?.closeNotes()
      }
    }
    if let until = noteUntil, now <= until, notes.count < Self.maxEntries,
       notedKeys.insert(entry.key).inserted {
      notes.append(entry)
    }
    lock.unlock()
  }

  // MARK: Launch

  /// Starts decoding the pictures the last launch drew first, a few at a time, in the order they were
  /// drawn. Call once, as early in the launch as the decoders are registered.
  public func warm() {
    PictureCaches.register("launch pictures") { LaunchPictures.shared.dropReady() }
    let entries = saved()
    for entry in entries {
      guard let decode = lock.withLock({ decoders[entry.kind] }) else { continue }
      queue.addOperation { [weak self] in
        guard let self, lock.withLock({ self.readyOpen }) else { return }
        guard let image = decode(entry) else { return }
        lock.withLock {
          if readyOpen { ready[entry.key] = (image, entry.source) }
        }
      }
    }
    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + Self.holdReady) { [weak self] in
      self?.dropReady()
    }
  }

  /// The pictures the last launch noted, first drawn first.
  func saved() -> [Entry] {
    (defaults.stringArray(forKey: defaultsKey) ?? []).compactMap(Entry.init(line:))
  }

  func closeNotes() {
    let entries: [Entry] = lock.withLock {
      noteOpen = false
      return notes
    }
    guard !entries.isEmpty else { return }
    defaults.set(entries.map(\.line), forKey: defaultsKey)
  }

  func dropReady() {
    lock.withLock {
      readyOpen = false
      ready.removeAll()
      pendingAhead.removeAll()
    }
  }

  // MARK: Screens

  /// The most a screen waits for its first pictures before its first layout: two frames at 60 Hz.
  /// Past it, a picture still decoding lands as it always has (board #1573).
  public static let screenWait: TimeInterval = 1.0 / 30
  /// A screen's pictures decoded ahead and never asked for are let go after this.
  static let holdAhead: TimeInterval = 5
  /// Set by the speed check's probe (PERF_PROBE builds only): each screen's wait, as a line for its log.
  nonisolated(unsafe) public static var onScreenWait: (@Sendable (String) -> ())?

  /// One screen's first pictures, decoding on this store's threads.
  public final class Batch: @unchecked Sendable {
    public let screen: String
    /// The pictures this batch started (the rest were in memory, or already on their way).
    public let count: Int
    let group: DispatchGroup

    init(screen: String, count: Int, group: DispatchGroup) {
      self.screen = screen
      self.count = count
      self.group = group
    }

    /// Waits until every picture is decoded, `seconds` at most. True when they all are.
    @discardableResult
    public func wait(upTo seconds: TimeInterval = LaunchPictures.screenWait) -> Bool {
      let start = Date()
      let done = group.wait(timeout: .now() + seconds) == .success
      let ms = Date().timeIntervalSince(start) * 1000
      LaunchPictures.onScreenWait?(
        "\(screen): \(count) pictures decoded ahead, \(done ? "all ready" : "not all ready") after \(String(format: "%.1f", ms)) ms"
      )
      return done
    }

    /// Calls `done` on the main thread once every picture is decoded (at once if they all are).
    public func whenDone(_ done: @escaping @MainActor @Sendable () -> ()) {
      group.notify(queue: .main) { MainActor.assumeIsolated { done() } }
    }
  }

  /// Keys decoding for a screen now, so a second ask for the same picture doesn't decode it twice.
  private var pendingAhead = Set<String>()

  /// board #1573: a screen about to slide in decodes its first screenful the way a launch does
  /// (`warm`), so it arrives with its pictures instead of filling them in one at a time as it slides.
  /// The screen names its first pictures as it is made (`entries`, in reading order); they decode here,
  /// off the main thread, while it builds; it `wait`s on the batch just before its first layout, and
  /// each loader finds them through `take`. Nothing is decoded on the main thread, nothing is drawn
  /// smaller and nothing is drawn differently: the same pictures at the same sizes, only in time.
  public func ahead(_ entries: [Entry], screen: String) -> Batch {
    let group = DispatchGroup()
    var started = [Entry]()
    lock.withLock {
      for entry in entries where ready[entry.key] == nil && decoders[entry.kind] != nil {
        if pendingAhead.insert(entry.key).inserted { started.append(entry) }
      }
    }
    for entry in started {
      guard let decode = lock.withLock({ decoders[entry.kind] }) else { continue }
      group.enter()
      queue.addOperation { [weak self] in
        defer { group.leave() }
        let image = decode(entry)
        guard let self else { return }
        lock.withLock {
          // Not if a memory warning dropped the batch while it decoded.
          guard pendingAhead.remove(entry.key) != nil, let image else { return }
          ready[entry.key] = (image, entry.source)
        }
      }
    }
    if !started.isEmpty {
      let keys = started.map(\.key)
      DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + Self.holdAhead) { [weak self] in
        self?.lock.withLock {
          for key in keys { self?.ready.removeValue(forKey: key) }
        }
      }
    }
    return Batch(screen: screen, count: started.count, group: group)
  }

  // MARK: Covers

  public static let coverKind = "cover"

  /// A cover decode as a launch picture.
  static func entry(cover key: CoverDecodeKey) -> Entry {
    let portable = portable(key.path)
    return Entry(kind: coverKind, maxPixel: key.maxPixel, id: portable, source: portable)
  }

  // MARK: Files

  /// A path inside the app's own folder written from that folder (`~/Library/…`). An update can move the
  /// folder; the list must still find its files.
  public static func portable(_ path: String) -> String {
    let home = NSHomeDirectory()
    return path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
  }

  /// A portable path made whole again in this launch's folder.
  public static func resolve(_ path: String) -> String {
    path.hasPrefix("~/") ? NSHomeDirectory() + path.dropFirst(1) : path
  }
}
