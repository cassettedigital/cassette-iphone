//
//  MixCoverFiles.swift
//  AmperfyKit (Cassette fork)
//
//  The hostile read (2026-12-14): the mood mixes' drawn covers were saved under a name made from
//  their whole address, host included, so moving the cloud to www (c77b0a86) named every cover
//  afresh: after the update each one was fetched again and build 15's files sat unused. A cover is
//  named by its path and query alone now, so the host can move again without a fetch, in a folder
//  of its own; the folder the old names live in is removed once (it is the app's own cache, never
//  the person's music).
//

import CryptoKit
import Foundation

public enum MixCoverFiles {
  /// The folder under Caches the covers are kept in.
  public static let folderName = "cassette-mix-covers-v2"
  /// The folder build 15 and before kept them in, under names that carried the host.
  public static let legacyFolderName = "cassette-mix-covers"

  /// A cover's file name: its address's path and query, never its host or scheme.
  public static func name(for address: URL) -> String {
    let components = URLComponents(url: address, resolvingAgainstBaseURL: false)
    let path = components?.percentEncodedPath ?? address.path
    let query = components?.percentEncodedQuery.map { "?" + $0 } ?? ""
    let digest = SHA256.hash(data: Data((path + query).utf8))
    return digest.map { String(format: "%02x", $0) }.joined() + ".jpg"
  }

  /// The folder under `caches` the covers are kept in.
  public static func folder(inCaches caches: URL) -> URL {
    caches.appendingPathComponent(folderName, isDirectory: true)
  }

  /// Each address's file in `folder`, its name worked out once: a cover drawn from memory asks for
  /// its file to note it for the next launch, and the name is a hash, so it is kept per address
  /// rather than worked out on every draw (the second hostile read, 2026-12-14). Capped, so a long
  /// session of new covers can't grow it without end.
  @MainActor
  public final class Files {
    public let folder: URL
    /// How many file names were worked out (a check counts them).
    public private(set) var namesWorkedOut = 0
    private var files = [String: URL]()
    private let cap: Int

    public init(folder: URL, cap: Int = 256) {
      self.folder = folder
      self.cap = cap
    }

    /// The cover's file, named by its path and query alone (`MixCoverFiles.name`).
    public func file(for address: URL) -> URL {
      let key = address.absoluteString
      if let known = files[key] { return known }
      let file = folder.appendingPathComponent(MixCoverFiles.name(for: address))
      namesWorkedOut += 1
      if files.count >= cap { files.removeAll() }
      files[key] = file
      return file
    }
  }

  /// Removes the old folder and every cover in it, when it is there. Touches nothing else.
  /// Returns whether it removed one.
  @discardableResult
  public static func removeLegacy(
    inCaches caches: URL,
    fileManager: FileManager = .default
  )
    -> Bool {
    let legacy = caches.appendingPathComponent(legacyFolderName, isDirectory: true)
    guard fileManager.fileExists(atPath: legacy.path) else { return false }
    return (try? fileManager.removeItem(at: legacy)) != nil
  }
}
