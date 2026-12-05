//
//  CassetteSaves.swift
//  AmperfyKit (Cassette fork)
//
//  Round Save (the founder, 2026-12-05): one act, the bookmark, saves whatever is in front of you:
//  the song you're hearing (on a station, the song on air), a record, an artist, owned or not. It
//  never asks which list. Saves are the cloud's; the phone keeps a copy of what's saved, newest
//  first, so a key answers at once and the lock screen and the car know too. A save never stars
//  the music server.
//

import Foundation

// MARK: - CassetteSave

/// One thing a person saves, in the shape of the cloud's one write (POST / DELETE /api/saves
/// {kind, id, source}, round-save/api-contract.md).
public struct CassetteSave: Sendable, Equatable {
  public enum Kind: String, Sendable, CaseIterable {
    case song
    case record
    case artist
    /// A song heard on a station that we can't name yet: the song as the station gave it, artist
    /// and title (the website's `air_song`, lib/radio/air-songs.ts). Saved names it later.
    case airSong = "air_song"
  }

  /// Where the save came from: a station and the time (how you find the song from the car), or
  /// the page it was saved on.
  public struct Source: Sendable, Equatable {
    public enum Kind: String, Sendable {
      case station
      case player
      case record
      case artist
      case menu
      case lockScreen = "lock_screen"
      case car
    }

    public var kind: Kind
    /// The station's slug, when the song was on a station.
    public var stationId: String?
    /// The station's own name ("The Current"), for "The Current, Tue 6:40 pm".
    public var label: String?
    public var at: Date

    public init(kind: Kind, stationId: String? = nil, label: String? = nil, at: Date = Date()) {
      self.kind = kind
      self.stationId = stationId
      self.label = label
      self.at = at
    }
  }

  public var kind: Kind
  public var id: String
  public var source: Source
  /// What today's owned-song store keeps beside the id (a snapshot, so a song that isn't in the
  /// library index still reads right). The /api/saves write needs none of it.
  public var title: String?
  public var artist: String?
  public var album: String?
  public var mbid: String?

  public init(
    kind: Kind,
    id: String,
    source: Source,
    title: String? = nil,
    artist: String? = nil,
    album: String? = nil,
    mbid: String? = nil
  ) {
    self.kind = kind
    self.id = id
    self.source = source
    self.title = title
    self.artist = artist
    self.album = album
    self.mbid = mbid
  }

  /// The save's identity on the phone: the same thing saved twice is one save.
  public var key: String { "\(kind.rawValue):\(id)" }

  /// A song on the air, as the website keys it (lib/radio/air-songs.ts `airSongId`): the JSON of
  /// `[artist, title]`, trimmed, exactly as JavaScript writes it, so a save on the phone and one on
  /// the station's page are the same save.
  public static func airSongId(artist: String, title: String) -> String {
    let pair = [
      artist.trimmingCharacters(in: .whitespacesAndNewlines),
      title.trimmingCharacters(in: .whitespacesAndNewlines),
    ]
    guard let data = try? JSONSerialization.data(withJSONObject: pair, options: [.withoutEscapingSlashes]),
          let json = String(data: data, encoding: .utf8)
    else { return "" }
    return json
  }

  /// The song on a station: what the station names, never a guess. Nil when it names no song.
  public static func onAir(
    artist: String?,
    title: String?,
    stationId: String?,
    stationName: String?,
    at: Date = Date()
  )
    -> CassetteSave? {
    let artist = artist?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let title = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    guard !artist.isEmpty, !title.isEmpty else { return nil }
    return CassetteSave(
      kind: .airSong,
      id: airSongId(artist: artist, title: title),
      source: Source(kind: .station, stationId: stationId, label: stationName, at: at),
      title: title,
      artist: artist
    )
  }

  /// The body of the cloud's one write (round-save/api-contract.md).
  public var contractBody: [String: Any] {
    var source: [String: Any] = [
      "kind": self.source.kind.rawValue,
      "at": ISO8601DateFormatter().string(from: self.source.at),
    ]
    if let stationId = self.source.stationId { source["stationId"] = stationId }
    if let label = self.source.label { source["label"] = label }
    return ["kind": kind.rawValue, "id": id, "source": source]
  }

  public static func == (lhs: CassetteSave, rhs: CassetteSave) -> Bool { lhs.key == rhs.key }
}

// MARK: - From the library

extension CassetteSave {
  /// A song from the library, by the id every device computes alike (the owned-song store's).
  @MainActor
  public static func song(_ song: Song, from source: Source.Kind, at: Date = Date()) -> CassetteSave {
    CassetteSave(
      kind: .song,
      id: CassetteCloudPlaylistBridge.cassetteLocalId(for: song),
      source: Source(kind: source, at: at),
      title: song.title,
      artist: song.creatorName,
      album: song.album?.name,
      mbid: song.musicBrainzId
    )
  }

  /// A record from the library. Until /api/saves names records, the phone keeps it by the
  /// library's own id.
  @MainActor
  public static func record(_ album: Album, from source: Source.Kind = .record) -> CassetteSave {
    CassetteSave(
      kind: .record,
      id: album.id,
      source: Source(kind: source),
      title: album.name,
      artist: album.artist?.name
    )
  }

  /// An artist from the library, by the library's own id until /api/saves names artists.
  @MainActor
  public static func artist(_ artist: Artist, from source: Source.Kind = .artist) -> CassetteSave {
    CassetteSave(kind: .artist, id: artist.id, source: Source(kind: source), artist: artist.name)
  }
}

// MARK: - CassetteSaves

/// The phone's copy of what's saved, newest first. A key answers at once; the cloud follows, and a
/// write that fails puts the old state back (as the stations' RadioSaved does).
@MainActor
public final class CassetteSaves {
  public static let shared = CassetteSaves()
  /// Posted on the main thread whenever a save is made or taken away, here or by a refresh.
  public static let didChange = Notification.Name("cassette.saves.didChange")
  private static let storeKey = "cassette.saves.v1"
  /// Don't ask the cloud more than this often (Now Playing and Home both ask on appear).
  private static let refreshEvery: TimeInterval = 30

  /// Saved keys (`CassetteSave.key`), newest first.
  public private(set) var keys: [String]
  /// Keys with a write in flight: a refresh that lands meanwhile keeps their state on the phone.
  private var pending: Set<String> = []
  private var lastRefresh: Date?
  private let defaults: UserDefaults
  /// The one write (CassetteSyncAPI.setSaved); a test hands in its own.
  private let write: @Sendable (CassetteSave, Bool) async throws -> ()

  public convenience init() {
    self.init(defaults: .standard) { save, saved in
      try await CassetteSyncAPI.shared.setSaved(save, saved: saved)
    }
  }

  init(defaults: UserDefaults, write: @escaping @Sendable (CassetteSave, Bool) async throws -> ()) {
    self.defaults = defaults
    self.write = write
    self.keys = defaults.stringArray(forKey: Self.storeKey) ?? []
  }

  /// What's playing, as a save: the song you're hearing, or on a station the song on air. The app
  /// knows the stations, so it hands this in; Now Playing, the lock screen and the car all ask it.
  public var playingSave: (@MainActor (CassetteSave.Source.Kind) -> CassetteSave?)?

  public func playing(from source: CassetteSave.Source.Kind) -> CassetteSave? {
    playingSave?(source)
  }

  public func isSaved(_ save: CassetteSave?) -> Bool {
    guard let save else { return false }
    return keys.contains(save.key)
  }

  /// Save or take away; every key showing it changes at once, the cloud follows.
  public func setSaved(_ save: CassetteSave, _ saved: Bool) {
    let key = save.key
    let before = keys.contains(key)
    guard before != saved else { return }
    set(applying(key, saved: saved, to: keys))
    pending.insert(key)
    Task { @MainActor in
      defer { self.pending.remove(key) }
      do {
        try await self.write(save, saved)
      } catch {
        // Signed out, offline, or the cloud said no: back to how it was.
        if self.keys.contains(key) == saved {
          self.set(self.applying(key, saved: before, to: self.keys))
        }
      }
    }
  }

  /// Flips the save; answers what it is now.
  @discardableResult
  public func toggle(_ save: CassetteSave) -> Bool {
    let next = !isSaved(save)
    setSaved(save, next)
    return next
  }

  /// What the cloud holds, at most every 30 seconds unless `force`. The kinds the cloud answers for
  /// replace the phone's copy of them; the rest stay as the phone has them.
  public func refresh(force: Bool = false) async {
    if !force, let last = lastRefresh, Date().timeIntervalSince(last) < Self.refreshEvery { return }
    guard CassetteSyncAPI.bearerToken != nil else { return }
    lastRefresh = Date()
    guard let remote = try? await CassetteSyncAPI.shared.getSavedKeys() else { return }
    set(Self.merging(remote: remote, into: keys, keeping: pending))
  }

  /// Signed out: these are the account's.
  public func forget() {
    lastRefresh = nil
    pending = []
    set([])
  }

  /// The cloud's answer laid over the phone's: for each kind the cloud spoke for, its keys (the
  /// phone's order first, then the rest); for the others, the phone's; a key with a write in flight
  /// keeps the phone's state.
  nonisolated static func merging(
    remote: CassetteSavedKeys,
    into local: [String],
    keeping pending: Set<String>
  )
    -> [String] {
    func kind(_ key: String) -> String { String(key.prefix { $0 != ":" }) }
    let answered = Set(remote.kinds.map(\.rawValue))
    let theirs = Set(remote.keys)
    let kept = local.filter { !answered.contains(kind($0)) || theirs.contains($0) || pending.contains($0) }
    let have = Set(kept)
    // a key in flight keeps the phone's state: a take-away in flight isn't put back
    return kept + remote.keys.filter { !have.contains($0) && !pending.contains($0) }
  }

  private func applying(_ key: String, saved: Bool, to list: [String]) -> [String] {
    var out = list.filter { $0 != key }
    if saved { out.insert(key, at: 0) }
    return out
  }

  private func set(_ next: [String]) {
    guard next != keys else { return }
    keys = next
    defaults.set(next, forKey: Self.storeKey)
    NotificationCenter.default.post(name: Self.didChange, object: nil)
  }
}

// MARK: - CassetteSavedKeys

/// What the cloud says is saved: the keys, and which kinds it answered for (a kind it said nothing
/// about keeps the phone's copy).
public struct CassetteSavedKeys: Sendable {
  public var kinds: Set<CassetteSave.Kind>
  public var keys: [String]

  public init(kinds: Set<CassetteSave.Kind>, keys: [String]) {
    self.kinds = kinds
    self.keys = keys
  }
}
