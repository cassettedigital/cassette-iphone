//
//  CassetteImageLoader.swift
//  Amperfy
//
//  cassette 2026-11-16 (image ladder Phase 4, BUG-827): the one loader for every picture the
//  phone shows from the cloud: station marks, show pictures, song and record covers on the
//  radio, Search's catalog rows, the account photo, the cover of an album no longer on the phone.
//  It began as RadioArtLoader (BUG-818) and keeps its shape.
//
//  The rules (docs/reference/CASSETTE_IMAGES.md, packages/cassette-kit/IMAGES.md):
//  - A picture is asked at the ladder rung its frame needs (CassetteKitTokens.Images.pickRung),
//    from the reference the cloud sent beside its plain address. The phone never builds a ladder
//    address itself: a picture with no reference is loaded from its plain address, as before,
//    and decoded no larger than the same rung.
//  - A ladder size that fails falls back to the plain address once.
//  - One decode per picture and rung, off the main thread, in a byte-capped memory cache.
//  - `keep` pictures (the person's own: their account photo, the albums on their devices) are
//    also written to Application Support, so they show the same offline as online.
//  The person's own covers from their computer are not here: LibraryEntityImage draws those.
//  Mix covers are drawn by the site (MixCoverCache) and asked at a rung there.
//

import AmperfyKit
import CryptoKit
import ImageIO
import UIKit

/// The old name, still used by work in progress elsewhere (PutSomethingOnRow). Same loader.
typealias RadioArtLoader = CassetteImageLoader

// MARK: - CassetteImageLoader

@MainActor
final class CassetteImageLoader {
  static let shared = CassetteImageLoader()

  // BUG-818: by bytes too. Three searches of full-size covers once added about 90 MB.
  private let cache = PictureCaches.make("cloud pictures", megabytes: 24, countLimit: 200)
  private var inFlight = [String: Task<Loaded?, Never>]()
  /// Where each picture in memory was read from (an address, or a kept file), so a launch can note
  /// it and the next one decode it ahead (board #1496). By memory key.
  private var sourceOf = [String: String]()
  /// The ladder reference the cloud sent beside each plain address, by that address: `refCap` at most,
  /// the oldest forgotten first (a picture whose reference is forgotten loads from its plain address).
  private var refs = [String: CassetteImageRef]()
  /// The addresses in `refs`, oldest first.
  private var refOrder = [String]()
  static let refCap = 2000
  /// Addresses never forgotten for the cap: the radio catalog's station marks. The catalog is read once a
  /// launch, so a mark forgotten in a long session would load from its plain address (fresh for no time) on
  /// every card and Home tile until the next launch, and the marks fetched ahead would be the wrong copies.
  private var kept = Set<String>()
  /// The rungs of each picture now in memory, so a frame can show a size it already has.
  private var rungsInMemory = [String: Set<Int>]()

  private init() {
    // A memory warning empties the pictures and what was kept beside them (where each was read
    // from, which rungs are held), so neither names a picture that is gone nor grows on its own.
    // Registered under the cache's own name, so it replaces the purge that emptied the cache alone.
    PictureCaches.register("cloud pictures") {
      MainActor.assumeIsolated { CassetteImageLoader.shared.purge() }
    }
  }

  private func purge() {
    cache.removeAllObjects()
    sourceOf.removeAll()
    rungsInMemory.removeAll()
  }

  // MARK: Sizes

  nonisolated private static var rungs: [Int] { CassetteKitTokens.Images.rungs }

  /// The station page's 240pt picture at 3x (720 pixels), as a rung: Home's 150pt tiles and
  /// CarPlay draw the same bitmap smaller.
  static let maxPixel = rung(forPixels: 720)
  /// Search's 48pt rows at 3x.
  static let rowPixel = rung(forPixels: 144)
  /// board #1498: the full player's picture (a station's mark, the song on the air), about the
  /// screen's width: the ladder's top rung at 3x. It was asked at 800 and drawn soft.
  static let playerSide: CGFloat = 300

  /// The smallest rung holding `pixels`, else the top one.
  nonisolated static func rung(forPixels pixels: Int) -> Int {
    rungs.first { $0 >= pixels } ?? rungs[rungs.count - 1]
  }

  /// The rung for a square frame of `side` points on this screen (the kit's one pick rule).
  static func rung(side: CGFloat, scale: CGFloat = 0) -> Int {
    let screen = scale > 0 ? scale : UITraitCollection.current.displayScale
    return CassetteKitTokens.Images.pickRung(
      w: Double(side), h: Double(side), scale: Double(screen > 0 ? screen : 3),
      aspect: CassetteKitTokens.Images.assumedCoverAspect
    )
  }

  /// A station mark's rung for a frame of `side` points, never below 240: `isSharp` asks whether
  /// the station's own art is good enough, and a smaller rung would fail it for the rung's sake.
  static func markPixel(side: CGFloat) -> Int {
    max(rung(side: side), 240)
  }

  /// Big enough to stand for a station on a Home tile (150pt): at least 150 pixels on its short
  /// side. A smaller logo stretched up is a blur, so the station keeps its word art (I-V13).
  static func isSharp(_ image: UIImage) -> Bool {
    min(image.size.width, image.size.height) * image.scale >= 150
  }

  // MARK: References

  /// Remembers `ref` as the ladder copy of the picture at `address`; with `keep`, for the whole launch.
  func register(_ address: String?, _ ref: CassetteImageRef?, keep: Bool = false) {
    guard let address, !address.isEmpty, let ref, ref.url(rung: Self.rungs[0]) != nil else { return }
    if keep { kept.insert(address) }
    guard refs.updateValue(ref, forKey: address) == nil else { return }
    refOrder.append(address)
    // A quarter of the oldest at once, so a long session's answers never grow the list without end; the
    // kept ones stay where they are.
    guard refOrder.count > Self.refCap else { return }
    var drop = refOrder.count - Self.refCap * 3 / 4
    var left = [String]()
    left.reserveCapacity(Self.refCap)
    for old in refOrder {
      if drop > 0, !kept.contains(old) {
        refs[old] = nil
        drop -= 1
      } else {
        left.append(old)
      }
    }
    refOrder = left
  }

  /// The plain-address field and the reference field the cloud sends beside it
  /// (apps/cassette/src/lib/radio/picture-refs.ts and the account route).
  private static let refFields = ["image": "imageRef", "coverUrl": "coverRef", "coverFullUrl": "coverFullRef"]

  /// Remembers every reference in a cloud answer, at any depth. Radio answers carry their
  /// pictures in many places; reading them here keeps every screen that shows one on the
  /// ladder without each one decoding the reference itself.
  func registerRefs(inJSON data: Data, keep: Bool = false) {
    guard let root = try? JSONSerialization.jsonObject(with: data) else { return }
    var pending: [Any] = [root]
    while let node = pending.popLast() {
      if let list = node as? [Any] {
        pending.append(contentsOf: list)
      } else if let object = node as? [String: Any] {
        for (field, refField) in Self.refFields {
          guard let address = object[field] as? String,
                let raw = object[refField] as? [String: Any],
                let src = raw["src"] as? String
          else { continue }
          register(address, CassetteImageRef(
            src: src, w: raw["w"] as? Int, h: raw["h"] as? Int, kind: raw["kind"] as? String
          ), keep: keep)
        }
        pending.append(contentsOf: object.values)
      }
    }
  }

  /// Where the picture is fetched from at `rung`: the ladder when the cloud sent a reference
  /// (never above the picture's own size), else its plain address.
  private func sources(for address: String, rung: Int) -> [URL] {
    var urls = [URL]()
    if let ref = refs[address] {
      let natural = [ref.w, ref.h].compactMap { $0 }.max()
      let capped = natural.map { min(rung, Self.rung(forPixels: $0)) } ?? rung
      if let ladder = ref.url(rung: capped).flatMap(URL.init(string:)) { urls.append(ladder) }
    }
    if let plain = URL(string: address), !urls.contains(plain) { urls.append(plain) }
    return urls
  }

  // MARK: Memory

  private static func key(_ address: String, _ rung: Int) -> NSString {
    "\(rung)|\(address)" as NSString
  }

  /// The picture when it is already in memory at `maxPixel`'s rung or larger, with no fetch: a
  /// rebuilt CarPlay row shows it at once instead of flashing the word picture first.
  func cachedImage(for address: String, maxPixel: Int = CassetteImageLoader.maxPixel) -> UIImage? {
    let rung = Self.rung(forPixels: maxPixel)
    for held in (rungsInMemory[address] ?? []).sorted() where held >= rung {
      if let hit = cache.object(forKey: Self.key(address, held)) {
        noteShown(address, held)
        return hit
      }
    }
    // board #1496: decoded ahead at launch, from what the last launch drew first.
    let ahead = LaunchPictures.Entry.key(kind: Self.launchKind, maxPixel: rung, id: address)
    if let ready = LaunchPictures.shared.take(ahead) {
      remember(ready.image, address, rung)
      sourceOf[Self.key(address, rung) as String] = ready.source
      noteShown(address, rung)
      return ready.image
    }
    return nil
  }

  /// Notes a picture drawn while the launch is on its first screen (LaunchPictures).
  private func noteShown(_ address: String, _ rung: Int) {
    guard let source = sourceOf[Self.key(address, rung) as String] else { return }
    LaunchPictures.shared.note(.init(kind: Self.launchKind, maxPixel: rung, id: address, source: source))
  }

  /// Any size of the picture in memory, the largest first: what a bigger frame shows while its
  /// own size arrives, rather than an empty square.
  func anyCachedImage(for address: String) -> UIImage? {
    for held in (rungsInMemory[address] ?? []).sorted(by: >) {
      if let hit = cache.object(forKey: Self.key(address, held)) { return hit }
    }
    return nil
  }

  private func remember(_ image: UIImage, _ address: String, _ rung: Int) {
    let cost = image.cgImage.map { $0.bytesPerRow * $0.height } ?? 0
    cache.setObject(image, forKey: Self.key(address, rung), cost: cost)
    rungsInMemory[address, default: []].insert(rung)
  }

  // MARK: Loading

  /// One picture as it arrived: where it was read from (an address, or a kept file) and whether
  /// the person waited on the network for it. Only a network arrival fades in (board #1496, the
  /// website's #1459 rule): a picture the phone already had draws as soon as it is decoded.
  struct Loaded {
    let image: UIImage
    let source: String
    let fromNetwork: Bool

    /// Puts the picture in: a short cross-fade when the person waited on the network for it, at once
    /// when the phone already had it.
    @MainActor
    func reveal(in view: UIView, duration: TimeInterval = 0.2, _ change: @escaping @MainActor () -> ()) {
      guard fromNetwork else { change(); return }
      UIView.transition(with: view, duration: duration, options: .transitionCrossDissolve) { change() }
    }
  }

  /// The picture at `address` for a frame needing `maxPixel` pixels, at that rung; one fetch
  /// per picture and rung at a time. `keep` writes it to disk and reads it from there first.
  func image(
    for address: String,
    maxPixel: Int = CassetteImageLoader.maxPixel,
    keep: Bool = false
  ) async -> UIImage? {
    await load(address, maxPixel: maxPixel, keep: keep)?.image
  }

  /// As `image(for:)`, saying where the picture came from.
  func load(
    _ address: String,
    maxPixel: Int = CassetteImageLoader.maxPixel,
    keep: Bool = false
  ) async -> Loaded? {
    let rung = Self.rung(forPixels: maxPixel)
    if let hit = cachedImage(for: address, maxPixel: rung) {
      return Loaded(image: hit, source: "", fromNetwork: false)
    }
    let key = Self.key(address, rung) as String
    if let running = inFlight[key] { return await running.value }
    let urls = sources(for: address, rung: rung)
    guard !urls.isEmpty else { return nil }
    let file = keep ? Self.keptFile(address, rung) : nil
    let task = Task<Loaded?, Never> {
      if let file, let kept = await Self.decode(file: file, rung: rung) {
        return Loaded(image: kept, source: LaunchPictures.portable(file.path), fromNetwork: false)
      }
      for url in urls {
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        // The phone's own URL cache first, read off the main thread: a picture kept from an earlier
        // visit (the ladder keeps for 30 days) draws without waiting on the network (board #1496).
        if let kept = await Self.fromURLCache(request, rung: rung, file: file) {
          return Loaded(image: kept, source: url.absoluteString, fromNetwork: false)
        }
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { continue }
        let image = await Task.detached(priority: .userInitiated) { () -> UIImage? in
          guard let image = Self.downsampled(data, maxPixel: rung) else { return nil }
          if let file { try? data.write(to: file, options: .atomic) }
          return image
        }.value
        if let image { return Loaded(image: image, source: url.absoluteString, fromNetwork: true) }
      }
      // Offline with no copy of this size: any size kept earlier is better than nothing.
      if keep, let other = Self.anyKeptFile(address),
         let image = await Self.decode(file: other, rung: rung) {
        return Loaded(image: image, source: LaunchPictures.portable(other.path), fromNetwork: false)
      }
      return nil
    }
    inFlight[key] = task
    let loaded = await task.value
    inFlight[key] = nil
    if let loaded {
      remember(loaded.image, address, rung)
      sourceOf[key] = loaded.source
      noteShown(address, rung)
    }
    return loaded
  }

  /// The picture for a square frame of `side` points.
  func image(for address: String, side: CGFloat, keep: Bool = false) async -> UIImage? {
    await image(for: address, maxPixel: Self.rung(side: side), keep: keep)
  }

  // MARK: Ahead of the network

  /// The kind the loader's pictures are noted under in LaunchPictures.
  nonisolated static let launchKind = "cloud"

  /// board #1573: the picture at `address` for a frame needing `maxPixel`, as one a screen decodes before
  /// it slides in (LaunchPictures.ahead), from the copy the phone keeps of the address `load` asks first
  /// (decodeAhead: its URL cache). Nil when it is in memory already.
  func aheadEntry(for address: String, maxPixel: Int) -> LaunchPictures.Entry? {
    let rung = Self.rung(forPixels: maxPixel)
    if let held = rungsInMemory[address], held.contains(where: { $0 >= rung }),
       cachedImage(for: address, maxPixel: rung) != nil { return nil }
    guard let url = sources(for: address, rung: rung).first else { return nil }
    return LaunchPictures.Entry(kind: Self.launchKind, maxPixel: rung, id: address, source: url.absoluteString)
  }

  /// board #1573: the picture's bytes put on the phone (its URL cache, where `load` and `decodeAhead`
  /// read first) without decoding it or holding it in memory, for a screen opened later. Ladder copies
  /// only: they keep for 30 days, and a plain address on the website is fresh for no time at all (its
  /// headers say max-age=0), so a copy of it fetched ahead could never be read ahead. Nothing when it is
  /// in memory or on the phone already, offline, or in Low Data Mode.
  func prefetch(_ address: String, maxPixel: Int) {
    let rung = Self.rung(forPixels: maxPixel)
    guard AmperKit.shared.storage.settings.user.isOnlineMode,
          refs[address] != nil,
          (rungsInMemory[address] ?? []).allSatisfy({ $0 < rung }),
          let url = sources(for: address, rung: rung).first else { return }
    Task.detached(priority: .utility) {
      var request = URLRequest(url: url)
      request.timeoutInterval = 12
      request.allowsConstrainedNetworkAccess = false
      guard Self.freshCachedData(request) == nil else { return }
      _ = try? await URLSession.shared.data(for: request)
    }
  }

  /// A launch picture decoded ahead (LaunchPictures, before the first frame, off the main thread):
  /// from the kept file or the URL cache it was read from last launch. Never the network.
  nonisolated static func decodeAhead(_ entry: LaunchPictures.Entry) -> UIImage? {
    if entry.source.hasPrefix("~/") || entry.source.hasPrefix("/") {
      let path = LaunchPictures.resolve(entry.source)
      guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
      return thumbnail(source, maxPixel: entry.maxPixel)
    }
    guard let url = URL(string: entry.source), let data = freshCachedData(URLRequest(url: url)) else { return nil }
    return downsampled(data, maxPixel: entry.maxPixel)
  }

  /// The picture from the phone's URL cache, decoded off the main thread, when the copy there is
  /// whole and still fresh by its own headers. Written to `file` too when the picture is kept.
  nonisolated private static func fromURLCache(_ request: URLRequest, rung: Int, file: URL?) async -> UIImage? {
    await Task.detached(priority: .userInitiated) { () -> UIImage? in
      guard let data = freshCachedData(request), let image = downsampled(data, maxPixel: rung) else { return nil }
      if let file { try? data.write(to: file, options: .atomic) }
      return image
    }.value
  }

  /// The URL cache's copy of `request`'s answer, when it was a 200 that its own headers still call fresh.
  /// A stale copy is left to URLSession, which asks again.
  nonisolated static func freshCachedData(_ request: URLRequest, now: Date = Date()) -> Data? {
    guard let cached = URLCache.shared.cachedResponse(for: request),
          let response = cached.response as? HTTPURLResponse, response.statusCode == 200,
          isFresh(response, now: now), !cached.data.isEmpty
    else { return nil }
    return cached.data
  }

  /// Fresh by HTTP's own rule: the answer's age (its Age header plus the time since its Date) is
  /// under its max-age, and nothing told caches not to reuse it.
  nonisolated static func isFresh(_ response: HTTPURLResponse, now: Date = Date()) -> Bool {
    guard let control = response.value(forHTTPHeaderField: "Cache-Control")?.lowercased(),
          !control.contains("no-cache"), !control.contains("no-store"),
          let match = control.range(of: #"(^|[ ,])max-age=\d+"#, options: .regularExpression),
          let maxAge = Double(control[match].split(separator: "=").last ?? ""),
          let dated = response.value(forHTTPHeaderField: "Date").flatMap(httpDate.date(from:))
    else { return false }
    let age = Double(response.value(forHTTPHeaderField: "Age") ?? "") ?? 0
    return age + now.timeIntervalSince(dated) < maxAge
  }

  /// HTTP's date ("Sun, 14 Dec 2026 15:00:00 GMT"). DateFormatter parses safely from any thread.
  nonisolated(unsafe) private static let httpDate: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
    return formatter
  }()

  /// Decoded now, not on the main thread at first draw, and never larger than it shows.
  nonisolated private static func downsampled(_ data: Data, maxPixel: Int) -> UIImage? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    return thumbnail(source, maxPixel: maxPixel)
  }

  nonisolated private static func thumbnail(_ source: CGImageSource, maxPixel: Int) -> UIImage? {
    PictureDecodeGuard.check("cloud picture at \(maxPixel)px")
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceShouldCacheImmediately: true,
      kCGImageSourceThumbnailMaxPixelSize: maxPixel,
    ]
    guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    else { return nil }
    return UIImage(cgImage: cgImage)
  }

  // MARK: Kept on disk

  /// Application Support, not Caches: the system clears Caches when space runs low, and these
  /// are the pictures a person expects to see offline.
  /// Signing out removes the folder (CassetteSyncAPI.forgetAccount), so it is made again here.
  nonisolated private static var keptFolder: URL? {
    guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
    else { return nil }
    var dir = base.appendingPathComponent("cassette-pictures", isDirectory: true)
    if !FileManager.default.fileExists(atPath: dir.path) {
      try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
      var values = URLResourceValues()
      values.isExcludedFromBackup = true
      try? dir.setResourceValues(values)
    }
    return dir
  }

  nonisolated private static func keptName(_ address: String) -> String {
    SHA256.hash(data: Data(address.utf8)).map { String(format: "%02x", $0) }.joined()
  }

  nonisolated private static func keptFile(_ address: String, _ rung: Int) -> URL? {
    keptFolder?.appendingPathComponent("\(keptName(address))-\(rung)")
  }

  /// Any size of the picture kept on disk, the largest first.
  nonisolated private static func anyKeptFile(_ address: String) -> URL? {
    rungs.reversed().lazy.compactMap { keptFile(address, $0) }
      .first { FileManager.default.fileExists(atPath: $0.path) }
  }

  nonisolated private static func decode(file: URL, rung: Int) async -> UIImage? {
    await Task.detached(priority: .userInitiated) { () -> UIImage? in
      guard FileManager.default.fileExists(atPath: file.path),
            let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
      return thumbnail(source, maxPixel: rung)
    }.value
  }
}

// MARK: - The account photo

extension CassetteImageLoader {
  /// The account's photo for a frame of `side` points, from the ladder when the cloud sent its
  /// reference, kept on the phone so the avatar looks the same offline. Nil when there is none.
  func accountPhoto(side: CGFloat) async -> UIImage? {
    guard let address = CassetteSyncAPI.accountImage else { return nil }
    register(address, CassetteSyncAPI.accountImageRef)
    return await image(for: address, side: side, keep: true)
  }
}
