//
//  PictureCaches.swift
//  AmperfyKit (Cassette fork)
//
//  Board #1499 (2026-12-14): every picture the app keeps in memory, with a byte cap, emptied together
//  on a memory warning. Before, only the cover cache emptied and several had no cap at all, so they
//  kept their pictures while the phone ran short; the iPhone has been killed for memory before.
//  A picture cache is made here, never with NSCache directly (CassetteCloudAddressTest's source
//  scan holds that), so the next one can't forget either.
//
//  Going to the background empties nothing: the next return would draw Home's pictures again from
//  disk, the pop-in board #1496 removed. iOS sends a memory warning when it needs the room.
//

import UIKit

public enum PictureCaches {
  private struct Box: @unchecked Sendable { let cache: NSCache<NSString, UIImage> }

  private static let lock = NSLock()
  nonisolated(unsafe) private static var purgers = [String: @Sendable () -> ()]()
  nonisolated(unsafe) private static var observer: NSObjectProtocol?

  /// A picture cache holding at most `megabytes` of bitmaps (and `countLimit` pictures, when set),
  /// emptied on a memory warning. Keep pictures in it with `keep`, so the cap counts their bytes.
  public static func make(_ name: String, megabytes: Int, countLimit: Int = 0) -> NSCache<NSString, UIImage> {
    let cache = NSCache<NSString, UIImage>()
    cache.name = name
    cache.totalCostLimit = megabytes * 1024 * 1024
    cache.countLimit = countLimit
    let box = Box(cache: cache)
    register(name) { box.cache.removeAllObjects() }
    return cache
  }

  /// Anything else holding pictures (decoded ahead, kept by address) empties with the caches.
  /// `purge` runs on the main thread.
  public static func register(_ name: String, purge: @escaping @Sendable () -> ()) {
    lock.withLock {
      purgers[name] = purge
      guard observer == nil else { return }
      observer = NotificationCenter.default.addObserver(
        forName: UIApplication.didReceiveMemoryWarningNotification,
        object: nil,
        queue: .main
      ) { _ in
        PictureCaches.purgeAll()
      }
    }
  }

  /// The caches registered so far (a cache registers when it is first used).
  public static var names: [String] {
    lock.withLock { purgers.keys.sorted() }
  }

  /// Empty every picture cache. On the main thread.
  public static func purgeAll() {
    let all = lock.withLock { Array(purgers.values) }
    for purge in all { purge() }
  }

  /// What a picture costs a cache: its bitmap's bytes.
  public static func cost(_ image: UIImage) -> Int {
    if let cg = image.cgImage { return cg.bytesPerRow * cg.height }
    return Int(image.size.width * image.scale * image.size.height * image.scale * 4)
  }
}

extension NSCache where KeyType == NSString, ObjectType == UIImage {
  /// Keep `image` at its bitmap's cost, so the cache's byte cap holds.
  public func keep(_ image: UIImage, forKey key: String) {
    setObject(image, forKey: key as NSString, cost: PictureCaches.cost(image))
  }
}
