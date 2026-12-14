//
//  DeviceOwnershipManager.swift
//  AmperfyKit
//
//  Cassette fork — Layer 3 Phase 3.1 (Transfer Mechanism).
//
//  CRUD over DeviceOwnershipMO — the authoritative record of which owned
//  files live on this phone. Standalone from Amperfy's cache and from the
//  library views (Phase 3.2 wires visibility/playback).
//
//  All work is wrapped in `context.performAndWait` so the manager is safe
//  to call from the background URLSession delegate queue as well as the
//  main actor. Pass the context captured on the main actor
//  (AmperKit.shared.storage.main.context).
//
//  This program is free software: you can redistribute it and/or modify
//  it under the terms of the GNU General Public License as published by
//  the Free Software Foundation, either version 3 of the License, or
//  (at your option) any later version.
//
//  This program is distributed in the hope that it will be useful,
//  but WITHOUT ANY WARRANTY; without even the implied warranty of
//  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
//  GNU General Public License for more details.
//
//  You should have received a copy of the GNU General Public License
//  along with this program.  If not, see <http://www.gnu.org/licenses/>.
//

import CoreData
import Foundation
import os.log

public final class DeviceOwnershipManager {
  private let log = OSLog(subsystem: "Amperfy", category: "DeviceOwnershipManager")
  private let context: NSManagedObjectContext
  private let fileStorage: CassetteFileStorage

  public init(
    context: NSManagedObjectContext,
    fileStorage: CassetteFileStorage = .shared
  ) {
    self.context = context
    self.fileStorage = fileStorage
  }

  /// Insert or update the ownership record for a downloaded track. The file
  /// is expected to already be in place (CassetteFileStorage.moveTempFile).
  @discardableResult
  public func record(
    cassetteLocalId: String,
    mbid: String?,
    subsonicTrackId: String?,
    fileExtension: String,
    downloadedAt: Date = Date()
  ) throws
    -> NSManagedObjectID {
    var resultID: NSManagedObjectID!
    var caught: Error?
    context.performAndWait {
      do {
        let existing = try fetchOneInternal(cassetteLocalId: cassetteLocalId)
        let ownership = existing ?? DeviceOwnershipMO(context: context)
        ownership.cassetteLocalId = cassetteLocalId
        ownership.mbid = mbid
        ownership.subsonicTrackId = subsonicTrackId
        ownership.filePath = "\(cassetteLocalId).\(fileExtension)"
        ownership.downloadedAt = downloadedAt
        ownership.fileSizeBytes = fileStorage.fileSize(
          for: cassetteLocalId,
          extension: fileExtension
        )
        try context.save()
        resultID = ownership.objectID
      } catch {
        caught = error
      }
    }
    if let caught { throw caught }
    return resultID
  }

  /// A single ownership row for `recordBatch`.
  public struct BatchEntry: Sendable {
    public let cassetteLocalId: String
    public let mbid: String?
    public let subsonicTrackId: String?
    public let fileExtension: String
    public let downloadedAt: Date
    /// The hub version this copy was made from, when the download knew it (a replacement for a
    /// changed song); nil for an add, whose source the next sweep vouches for (BUG-897).
    public let contentFingerprint: String?
    public init(
      cassetteLocalId: String,
      mbid: String?,
      subsonicTrackId: String?,
      fileExtension: String,
      downloadedAt: Date,
      contentFingerprint: String? = nil
    ) {
      self.cassetteLocalId = cassetteLocalId
      self.mbid = mbid
      self.subsonicTrackId = subsonicTrackId
      self.fileExtension = fileExtension
      self.downloadedAt = downloadedAt
      self.contentFingerprint = contentFingerprint
    }
  }

  /// cassette: batch insert/update ownership rows in a SINGLE `save()` — one
  /// SQLite write for a whole download burst instead of N per-track saves. Meant
  /// to be called OFF the main thread (e.g. inside `storage.async.perform`); the
  /// `performAndWait` is re-entrant-safe when already on the context's queue.
  public func recordBatch(_ entries: [BatchEntry]) throws {
    guard !entries.isEmpty else { return }
    var caught: Error?
    context.performAndWait {
      do {
        for entry in entries {
          let existing = try fetchOneInternal(cassetteLocalId: entry.cassetteLocalId)
          let ownership = existing ?? DeviceOwnershipMO(context: context)
          ownership.cassetteLocalId = entry.cassetteLocalId
          ownership.mbid = entry.mbid
          ownership.subsonicTrackId = entry.subsonicTrackId
          ownership.filePath = "\(entry.cassetteLocalId).\(entry.fileExtension)"
          ownership.downloadedAt = entry.downloadedAt
          ownership.fileSizeBytes = fileStorage.fileSize(
            for: entry.cassetteLocalId,
            extension: entry.fileExtension
          )
          // a new copy is made from what this download fetched, never from a value heard before it
          ownership.contentFingerprint = entry.contentFingerprint
        }
        try context.save() // one save for the whole batch
      } catch {
        caught = error
      }
    }
    if let caught { throw caught }
  }

  /// Record the content fingerprint last confirmed for an owned track — the
  /// content-freshness sweep's "adopt" path. Does NOT touch the file; this is
  /// purely bookkeeping so the NEXT sweep can tell whether the hub's fingerprint
  /// has moved since. No-op if the track isn't owned (nothing to stamp).
  public func stampContentFingerprint(cassetteLocalId: String, fingerprint: String) throws {
    var caught: Error?
    context.performAndWait {
      do {
        guard let existing = try fetchOneInternal(cassetteLocalId: cassetteLocalId)
        else { return }
        existing.contentFingerprint = fingerprint
        try context.save()
      } catch {
        caught = error
      }
    }
    if let caught { throw caught }
  }

  /// Stamp many copies' made-from versions in one save (the sweep vouching for copies, BUG-897).
  public func stampContentFingerprints(_ stamps: [(cassetteLocalId: String, fingerprint: String)]) throws {
    guard !stamps.isEmpty else { return }
    var caught: Error?
    context.performAndWait {
      do {
        for stamp in stamps {
          try fetchOneInternal(cassetteLocalId: stamp.cassetteLocalId)?.contentFingerprint = stamp.fingerprint
        }
        try context.save()
      } catch {
        caught = error
      }
    }
    if let caught { throw caught }
  }

  /// Forget every copy's made-from version: the one-time start of BUG-897, when the values the
  /// phone had were the first ones it heard, not the ones its copies were made from.
  @discardableResult
  public func clearContentFingerprints() throws -> Int {
    var cleared = 0
    var caught: Error?
    context.performAndWait {
      do {
        let request: NSFetchRequest<DeviceOwnershipMO> = DeviceOwnershipMO.fetchRequest()
        request.predicate = NSPredicate(format: "contentFingerprint != nil")
        for row in try context.fetch(request) {
          row.contentFingerprint = nil
          cleared += 1
        }
        if cleared > 0 { try context.save() }
      } catch {
        caught = error
      }
    }
    if let caught { throw caught }
    return cleared
  }

  /// Delete the ownership record and its backing file. Idempotent.
  public func remove(cassetteLocalId: String) throws {
    var caught: Error?
    context.performAndWait {
      do {
        guard let existing = try fetchOneInternal(cassetteLocalId: cassetteLocalId)
        else { return }
        let ext = (existing.filePath as NSString).pathExtension
        try fileStorage.delete(cassetteLocalId: cassetteLocalId, extension: ext)
        context.delete(existing)
        try context.save()
      } catch {
        caught = error
      }
    }
    if let caught { throw caught }
  }

  /// Delete every ownership record and its file: the "remove music from this phone" choice
  /// at logout. Returns how many tracks were removed. Library data only (the hub's music);
  /// playlists, likes and listens live in the cloud and are untouched.
  @discardableResult
  public func removeAll() throws -> Int {
    let ids = try fetchAll().map(\.cassetteLocalId)
    for id in ids {
      try remove(cassetteLocalId: id)
    }
    return ids.count
  }

  public func fetchOne(cassetteLocalId: String) throws -> DeviceOwnershipMO? {
    var result: DeviceOwnershipMO?
    var caught: Error?
    context.performAndWait {
      do { result = try fetchOneInternal(cassetteLocalId: cassetteLocalId) }
      catch { caught = error }
    }
    if let caught { throw caught }
    return result
  }

  public func fetchAll() throws -> [DeviceOwnershipMO] {
    var result: [DeviceOwnershipMO] = []
    var caught: Error?
    context.performAndWait {
      let request: NSFetchRequest<DeviceOwnershipMO> = DeviceOwnershipMO.fetchRequest()
      request.sortDescriptors = [
        NSSortDescriptor(key: "downloadedAt", ascending: false),
      ]
      do { result = try context.fetch(request) }
      catch { caught = error }
    }
    if let caught { throw caught }
    return result
  }

  /// Plain-value snapshot of every owned item — safe to hand to the sync layer
  /// off the Core Data queue (no managed objects escape the context). This is
  /// the device's COMPLETE owned-set, the basis of the full-state inventory
  /// report. `downloadedAt` is carried so a full report preserves the real
  /// download time instead of letting the server default it to "now".
  /// `cassetteLocalId` is coerced through String? so this compiles whatever
  /// nullability Core Data codegen gives the (model-non-optional) attribute.
  public func fetchAllInventory() throws
    -> [(cassetteLocalId: String, mbid: String?, downloadedAt: Date)] {
    var result: [(cassetteLocalId: String, mbid: String?, downloadedAt: Date)] = []
    var caught: Error?
    context.performAndWait {
      let request: NSFetchRequest<DeviceOwnershipMO> = DeviceOwnershipMO.fetchRequest()
      do {
        result = try context.fetch(request).compactMap {
          mo -> (cassetteLocalId: String, mbid: String?, downloadedAt: Date)? in
          let lid: String? = mo.cassetteLocalId
          guard let lid, !lid.isEmpty else { return nil }
          let mbid: String? = mo.mbid
          let downloadedAt: Date? = mo.downloadedAt
          return (cassetteLocalId: lid, mbid: mbid, downloadedAt: downloadedAt ?? Date())
        }
      } catch { caught = error }
    }
    if let caught { throw caught }
    return result
  }

  public func exists(cassetteLocalId: String) -> Bool {
    ((try? fetchOne(cassetteLocalId: cassetteLocalId)) ?? nil) != nil
  }

  /// Whether the song is on the phone as a copy that can play: its row, and a file with something
  /// in it. An empty file is the app's own broken copy (BUG-1255: an error answer from the
  /// computer saved as a song), not the person's music, so it counts as not on the phone and the
  /// sync fetches it again.
  public func hasGoodCopy(cassetteLocalId: String) -> Bool {
    guard let row = (try? fetchOne(cassetteLocalId: cassetteLocalId)) ?? nil else { return false }
    return hasGoodCopy(row)
  }

  /// Whether an owned row's file is there and holds something (`hasGoodCopy(cassetteLocalId:)`).
  public func hasGoodCopy(_ row: DeviceOwnershipMO) -> Bool {
    let url = fileStorage.musicDirectory().appendingPathComponent(row.filePath)
    let bytes = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0
    return bytes > 0
  }

  /// Fast, tight-predicate lookup by Subsonic track id. The `subsonicTrackId`
  /// attribute is fetch-indexed (v51), so this is cheap enough for the
  /// playback-dispatch hot path. Returns nil if no row matches.
  public func fetchOne(subsonicTrackId: String) throws -> DeviceOwnershipMO? {
    var result: DeviceOwnershipMO?
    var caught: Error?
    context.performAndWait {
      let request: NSFetchRequest<DeviceOwnershipMO> = DeviceOwnershipMO.fetchRequest()
      request.predicate = NSPredicate(format: "subsonicTrackId == %@", subsonicTrackId)
      request.fetchLimit = 1
      do { result = try context.fetch(request).first }
      catch { caught = error }
    }
    if let caught { throw caught }
    return result
  }

  /// Resolve an owned track by its MusicBrainz recording id — the stable
  /// cross-device key that survives the fingerprint drift between this phone and
  /// the hub. Small predicate fetch over the ownership table (mbid is unindexed,
  /// but the table is bounded to owned tracks).
  public func fetchOne(mbid: String) throws -> DeviceOwnershipMO? {
    var result: DeviceOwnershipMO?
    var caught: Error?
    context.performAndWait {
      let request: NSFetchRequest<DeviceOwnershipMO> = DeviceOwnershipMO.fetchRequest()
      request.predicate = NSPredicate(format: "mbid == %@", mbid)
      request.fetchLimit = 1
      do { result = try context.fetch(request).first }
      catch { caught = error }
    }
    if let caught { throw caught }
    return result
  }

  /// Resolve the on-disk owned-file URL for a Subsonic track id, or nil if the
  /// track isn't owned (or the row is stale). Fully defensive — never throws —
  /// so it is safe to call inline at playback dispatch: any failure simply
  /// falls back to Amperfy's existing cache/stream behavior.
  public func localFileURL(forSubsonicTrackId id: String) -> URL? {
    guard !id.isEmpty, let row = try? fetchOne(subsonicTrackId: id) else { return nil }
    let url = fileStorage.musicDirectory().appendingPathComponent(row.filePath)
    guard hasGoodCopy(row) else {
      // Stale ownership row: recorded but the backing file is gone or empty (BUG-1255). Fall
      // back to streaming rather than handing the player a missing or empty file.
      os_log(
        "owned row for %{public}@ has no file on disk (%{public}@) — falling back",
        log: self.log,
        type: .error,
        id,
        row.filePath
      )
      return nil
    }
    return url
  }

  // MARK: - Library-filter id sets (Phase 3.2)

  /// All owned Subsonic track ids — the predicate set for on-device-only Song
  /// surfaces. `SongMO.id` equals `DeviceOwnership.subsonicTrackId`.
  public func fetchAllSubsonicTrackIds() -> Set<String> {
    var result = Set<String>()
    context.performAndWait { result = ownedSubsonicTrackIdsInternal() }
    return result
  }

  /// The owned track ids and the albums and artists they're on, in one read of two ids per song
  /// (board #1494). Home's on-phone check used to load every owned song twice, each with its
  /// album, artist and genre, to learn the album and artist ids, before its first frame; the cost
  /// grew with the library.
  public func fetchOwnedIdSets() -> (trackIds: Set<String>, albumIds: Set<String>, artistIds: Set<String>) {
    var trackIds = Set<String>()
    var related = [Set<String>]()
    context.performAndWait {
      trackIds = ownedSubsonicTrackIdsInternal()
      related = relatedIdsInternal(["album.id", "artist.id"], ofTracks: trackIds)
    }
    return (trackIds, related[0], related[1])
  }

  /// Ids of albums that have at least one owned track (for the Albums list /
  /// Artist-detail album list filter).
  public func fetchOwnedAlbumIds() -> Set<String> {
    ownedRelatedIds("album.id")
  }

  /// Ids of artists that have at least one owned track (for the Artists list).
  public func fetchOwnedArtistIds() -> Set<String> {
    ownedRelatedIds("artist.id")
  }

  /// Ids of genres that have at least one owned track (for the Genres list).
  public func fetchOwnedGenreIds() -> Set<String> {
    ownedRelatedIds("genre.id")
  }

  private func ownedRelatedIds(_ keyPath: String) -> Set<String> {
    var result = Set<String>()
    context.performAndWait {
      result = relatedIdsInternal([keyPath], ofTracks: ownedSubsonicTrackIdsInternal())[0]
    }
    return result
  }

  /// board #1494: the ids at `keyPaths` (album.id, artist.id, genre.id) of the songs `trackIds`,
  /// one set per key path, read as plain values. These used to load every owned song with its
  /// album, artist and genre (each list's filter, Home's on-phone check, Search), before a
  /// screen's first frame.
  private func relatedIdsInternal(_ keyPaths: [String], ofTracks trackIds: Set<String>) -> [Set<String>] {
    var sets = Array(repeating: Set<String>(), count: keyPaths.count)
    guard !trackIds.isEmpty else { return sets }
    // A plain-value read sees only what is saved; with changes pending (a regroup, a sync in
    // progress) read the songs themselves, as before, so the answer is the same either way.
    if context.hasChanges {
      for song in ownedSongsInternal() {
        for (index, keyPath) in keyPaths.enumerated() {
          if let id = song.value(forKeyPath: keyPath) as? String, !id.isEmpty { sets[index].insert(id) }
        }
      }
      return sets
    }
    let request = NSFetchRequest<NSDictionary>(entityName: "Song")
    request.resultType = .dictionaryResultType
    request.predicate = NSPredicate(format: "id IN %@", trackIds)
    request.propertiesToFetch = keyPaths
    for row in (try? context.fetch(request)) ?? [] {
      for (index, keyPath) in keyPaths.enumerated() {
        if let id = row[keyPath] as? String, !id.isEmpty { sets[index].insert(id) }
      }
    }
    return sets
  }

  // MARK: - On this phone (Settings > Storage)

  /// One album's worth of music on this phone.
  public struct OnPhoneAlbum: Sendable, Identifiable {
    public var id: String { albumId }
    public let albumId: String
    public let name: String
    public let artist: String
    public let tracks: Int
    public let bytes: Int64
    /// When the album's newest song landed on this phone (the latest download time of its
    /// owned tracks); `.distantPast` when none is recorded.
    public let arrivedAt: Date
  }

  /// What the hub has synced to this phone: total size and track count, and the albums,
  /// largest first. Read from the ownership records (the music in CassetteMusic), not
  /// Amperfy's per-account cache, which Cassette music does not live in.
  public func onPhoneSummary() -> (bytes: Int64, tracks: Int, albums: [OnPhoneAlbum]) {
    var result: (bytes: Int64, tracks: Int, albums: [OnPhoneAlbum]) = (0, 0, [])
    context.performAndWait {
      let request: NSFetchRequest<DeviceOwnershipMO> = DeviceOwnershipMO.fetchRequest()
      guard let rows = try? context.fetch(request) else { return }
      var bytesByTrack: [String: Int64] = [:]
      var arrivedByTrack: [String: Date] = [:]
      for row in rows {
        result.bytes += row.fileSizeBytes
        result.tracks += 1
        if let sid = row.subsonicTrackId, !sid.isEmpty {
          bytesByTrack[sid] = row.fileSizeBytes
          let downloadedAt: Date? = row.downloadedAt
          if let downloadedAt { arrivedByTrack[sid] = downloadedAt }
        }
      }
      var albums: [String: (name: String, artist: String, tracks: Int, bytes: Int64, arrivedAt: Date)] =
        [:]
      for song in ownedSongsInternal() {
        guard let album = song.album, !album.id.isEmpty else { continue }
        let albumId = album.id
        let bytes = bytesByTrack[song.id] ?? 0
        var entry = albums[albumId] ?? (
          album.name ?? "Unknown album",
          album.artist?.name ?? song.artist?.name ?? "",
          0,
          0,
          Date.distantPast
        )
        entry.tracks += 1
        entry.bytes += bytes
        entry.arrivedAt = max(entry.arrivedAt, arrivedByTrack[song.id] ?? .distantPast)
        albums[albumId] = entry
      }
      result.albums = albums.map {
        OnPhoneAlbum(
          albumId: $0.key,
          name: $0.value.name,
          artist: $0.value.artist,
          tracks: $0.value.tracks,
          bytes: $0.value.bytes,
          arrivedAt: $0.value.arrivedAt
        )
      }.sorted { $0.bytes > $1.bytes }
    }
    return result
  }

  // MARK: - Genres on this phone (Search start page)

  /// One genre's worth of albums on this phone, for a Search genre tile.
  public struct OnPhoneGenre: Sendable, Identifiable {
    public var id: String { name }
    public let name: String
    /// Albums on this phone filed under this genre: the albums the on-phone genre page
    /// lists (owned albums whose album genre is this one).
    public let albumCount: Int
    /// The Genre to open (`segueToGenreDetail`); resolve it in the main context.
    public let genreObjectID: NSManagedObjectID?
    /// Albums to take the tile's cover from, the most complete on the phone first (ties
    /// by name). The caller picks the first with a cover on disk.
    public let sampleAlbumObjectIDs: [NSManagedObjectID]
  }

  /// The genres of the music on this phone, by album count (ties by name), with sample
  /// albums for a cover. Read-only. Meant for a background context:
  /// `storage.async.performAndGet { DeviceOwnershipManager(context: $0.context).onPhoneGenreSummary() }`.
  ///
  /// Uses the same predicates as the screens a tile leads to, so a count never disagrees
  /// with the page: a genre has a tile only when the owned Genres list shows it (an owned
  /// song's genre, as `fetchOwnedGenreIds`), and it counts the owned albums whose album
  /// genre is that genre (the genre page's albums: album genre == genre, owned only). A
  /// genre with no such album has no tile.
  public func onPhoneGenreSummary(limit: Int = 6, samplesPerGenre: Int = 3) -> [OnPhoneGenre] {
    var result: [OnPhoneGenre] = []
    context.performAndWait {
      let songs = ownedSongsInternal()
      // Genres the owned Genres list shows, by name (first Genre object seen per name).
      var genreObjectByName: [String: NSManagedObjectID] = [:]
      for song in songs {
        guard let genre = song.genre, let name = genre.name, !name.isEmpty else { continue }
        if genreObjectByName[name] == nil { genreObjectByName[name] = genre.objectID }
      }
      guard !genreObjectByName.isEmpty else { return }

      // Owned albums, with how many of their songs are here and their own genre.
      var ownedSongsByAlbum: [NSManagedObjectID: Int] = [:]
      var albumByObjectID: [NSManagedObjectID: AlbumMO] = [:]
      for song in songs {
        guard let album = song.album, !album.id.isEmpty else { continue }
        ownedSongsByAlbum[album.objectID, default: 0] += 1
        albumByObjectID[album.objectID] = album
      }
      var albumsByGenre: [String: [AlbumMO]] = [:]
      for album in albumByObjectID.values {
        guard let name = album.genre?.name, genreObjectByName[name] != nil else { continue }
        albumsByGenre[name, default: []].append(album)
      }

      result = albumsByGenre
        .map { name, albums -> OnPhoneGenre in
          let samples = albums
            .sorted { lhs, rhs in
              let lc = ownedSongsByAlbum[lhs.objectID] ?? 0
              let rc = ownedSongsByAlbum[rhs.objectID] ?? 0
              if lc != rc { return lc > rc }
              return (lhs.name ?? "") < (rhs.name ?? "")
            }
            .prefix(samplesPerGenre)
            .map(\.objectID)
          return OnPhoneGenre(
            name: name,
            albumCount: albums.count,
            genreObjectID: genreObjectByName[name],
            sampleAlbumObjectIDs: Array(samples)
          )
        }
        .sorted { $0.albumCount != $1.albumCount ? $0.albumCount > $1.albumCount : $0.name < $1.name }
        .prefix(limit)
        .map { $0 }
    }
    return result
  }

  // MARK: - Read-only diagnostics (sync self-check)

  /// A read-only snapshot of the on-device ownership vs visibility state — the
  /// on-device half of the desktop<->phone sync probe. Nothing here mutates.
  public struct SyncSelfCheck: Sendable {
    public let ownedTrackCount: Int // ownership rows with a subsonicTrackId
    public let renderableTrackCount: Int // of those, how many have a matching SongMO
    public let invisibleTrackCount: Int // owned but NO SongMO → renders nowhere
    public let renderedAlbumCount: Int // distinct albums reachable from owned SongMOs
    public let filesOnDisk: Int // ownership rows whose backing file exists
    public let filesMissing: Int // ownership rows whose file is gone (stranding)
    public let invisibleButOnDisk: Int // invisible AND file present → the SongMO-graph gap
    public let serverModeOn: Bool // stale server-mode would show catalog, not owned-only
    public let sampleInvisible: [String] // a few invisible rows for spot-checking
  }

  /// Compute the sync self-check. Safe to call on the main actor with the main
  /// context (`AmperKit.shared.storage.main.context`).
  public func syncSelfCheck() -> SyncSelfCheck {
    var owned = 0, renderable = 0, albums = 0
    var filesOnDisk = 0, filesMissing = 0, invisibleOnDisk = 0
    var sample: [String] = []
    context.performAndWait {
      let ownedIds = ownedSubsonicTrackIdsInternal()
      owned = ownedIds.count
      let songs = ownedSongsInternal()
      let songIds = Set(songs.compactMap { $0.id })
      renderable = songIds.intersection(ownedIds).count
      albums = Set(songs.compactMap { $0.album?.id }.filter { !$0.isEmpty }).count

      let request: NSFetchRequest<DeviceOwnershipMO> = DeviceOwnershipMO.fetchRequest()
      let rows = (try? context.fetch(request)) ?? []
      let dir = fileStorage.musicDirectory()
      for row in rows {
        let path = row.filePath ?? ""
        let exists = !path.isEmpty &&
          FileManager.default.fileExists(atPath: dir.appendingPathComponent(path).path)
        exists ? (filesOnDisk += 1) : (filesMissing += 1)
        let sid = row.subsonicTrackId ?? ""
        let invisible = sid.isEmpty || !songIds.contains(sid)
        if invisible {
          if exists { invisibleOnDisk += 1 }
          if sample.count < 8 {
            sample.append(
              "sid=\(sid.isEmpty ? "∅" : sid) clid=\(row.cassetteLocalId ?? "∅") file=\(exists ? "yes" : "MISSING")"
            )
          }
        }
      }
    }
    let serverMode = UserDefaults.standard.bool(
      forKey: CassetteLibraryFilterProvider.serverModeDefaultsKey
    )
    return SyncSelfCheck(
      ownedTrackCount: owned,
      renderableTrackCount: renderable,
      invisibleTrackCount: max(0, owned - renderable),
      renderedAlbumCount: albums,
      filesOnDisk: filesOnDisk,
      filesMissing: filesMissing,
      invisibleButOnDisk: invisibleOnDisk,
      serverModeOn: serverMode,
      sampleInvisible: sample
    )
  }

  // MARK: - Internal (must be called inside context.perform*)

  private func ownedSubsonicTrackIdsInternal() -> Set<String> {
    let request: NSFetchRequest<DeviceOwnershipMO> = DeviceOwnershipMO.fetchRequest()
    request.predicate = NSPredicate(format: "subsonicTrackId != nil")
    var ids = Set<String>()
    if let rows = try? context.fetch(request) {
      for row in rows {
        if let sid = row.subsonicTrackId, !sid.isEmpty { ids.insert(sid) }
      }
    }
    return ids
  }

  private func ownedSongsInternal() -> [SongMO] {
    let ids = ownedSubsonicTrackIdsInternal()
    guard !ids.isEmpty else { return [] }
    let request: NSFetchRequest<SongMO> = SongMO.fetchRequest()
    request.predicate = NSPredicate(format: "id IN %@", ids)
    request.relationshipKeyPathsForPrefetching = [
      #keyPath(SongMO.album),
      #keyPath(SongMO.artist),
      #keyPath(SongMO.genre),
      "album.genre",
    ]
    request.returnsObjectsAsFaults = false
    return (try? context.fetch(request)) ?? []
  }

  private func fetchOneInternal(cassetteLocalId: String) throws -> DeviceOwnershipMO? {
    let request: NSFetchRequest<DeviceOwnershipMO> = DeviceOwnershipMO.fetchRequest()
    request.predicate = NSPredicate(format: "cassetteLocalId == %@", cassetteLocalId)
    request.fetchLimit = 1
    return try context.fetch(request).first
  }
}
