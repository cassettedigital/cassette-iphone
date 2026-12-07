//
//  CassetteSaves.swift
//  AmperfyKit (Cassette fork)
//
//  Round Save (the founder, 2026-12-05): one act, the bookmark, saves whatever is in front of you:
//  the song you're hearing (on a station, the song on air), a record, an artist, owned or not. It
//  never asks which list. One place, Saved: one list, newest first, seen through two switches,
//  Yours | Not yours and Songs | Records (the founder, 12-05, later: no piles, no guessed intents).
//  Saves are the cloud's (round-save/api-contract.md): one read, GET /api/saves?v=2, and one write,
//  POST / DELETE /api/saves. The phone keeps the read in memory, so a key answers at
//  once and the lock screen and the car know too. A save never stars the music server.
//

import Foundation

// MARK: - The read

/// Everything saved, one list, newest first (the founder's filters, 12-05: no piles).
public struct CassetteSavedRead: Sendable, Equatable {
  public var version: Int
  public var total: Int
  public var saves: [CassetteSavedItem]

  public init(version: Int = 2, total: Int? = nil, saves: [CassetteSavedItem]) {
    self.version = version
    self.total = total ?? saves.count
    self.saves = saves
  }

  public static let empty = CassetteSavedRead(saves: [])

  /// The saves a view shows, newest first.
  public func saves(in view: CassetteSavedView) -> [CassetteSavedItem] {
    saves.filter { $0.view == view }
  }

  /// Your saved songs, newest first: Saved › Yours › Songs, and the "Saved songs" playlist.
  public var yourSongs: [CassetteSavedItem] { saves(in: .yoursSongs) }

  /// Artists is a choice only when one is saved.
  public var hasArtists: Bool { saves.contains { $0.kind == "artist" } }

  /// The fewest songs "Saved songs" holds before Playlists shows it (on the phone and in the car): the
  /// bar a made-for-you playlist must clear to be shown, the website's `MIX_MIN_SONGS`
  /// (apps/cassette/src/lib/taste/made-for-you.ts:302). A product rule, not a kit size. Below it, your
  /// saved songs play from Library's Saved place (Yours, Songs).
  public static let savedSongsPlaylistMinimum = 15

  /// Whether "Saved songs" shows in Playlists while it holds `count` songs.
  public static func showsSavedSongsPlaylist(holding count: Int) -> Bool {
    count >= savedSongsPlaylistMinimum
  }
}

extension CassetteSavedRead: Codable {
  private enum CodingKeys: String, CodingKey { case version, total, saves, piles }
  private struct OldPile: Decodable { var saves: [CassetteSavedItem] }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    let version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 2
    var saves = try c.decodeIfPresent([CassetteSavedItem].self, forKey: .saves)
    if saves == nil, let piles = try c.decodeIfPresent([OldPile].self, forKey: .piles) {
      // an answer from before the founder's filters: the same saves, in one list
      saves = piles.flatMap(\.saves).sorted { $0.savedAt > $1.savedAt }
    }
    let list = saves ?? []
    self.init(version: version, total: try c.decodeIfPresent(Int.self, forKey: .total) ?? list.count, saves: list)
  }

  public func encode(to encoder: Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encode(version, forKey: .version)
    try c.encode(total, forKey: .total)
    try c.encode(saves, forKey: .saves)
  }
}

/// Saved's views: the founder's two switches, exactly one choice on in each, never blended.
/// Yours | Not yours by `owned` (a radio song and an artist are always Not yours); then Songs |
/// Records by kind (a radio song is a song), with Artists under Not yours.
public enum CassetteSavedView: String, CaseIterable, Sendable {
  case yoursSongs, yoursRecords, notYoursSongs, notYoursRecords, notYoursArtists

  public enum What: Sendable { case songs, records, artists }

  public var yours: Bool { self == .yoursSongs || self == .yoursRecords }

  public var what: What {
    switch self {
    case .yoursSongs, .notYoursSongs: .songs
    case .yoursRecords, .notYoursRecords: .records
    case .notYoursArtists: .artists
    }
  }

  public init(yours: Bool, what: What) {
    switch (yours, what) {
    case (true, .songs): self = .yoursSongs
    case (true, _): self = .yoursRecords
    case (false, .songs): self = .notYoursSongs
    case (false, .records): self = .notYoursRecords
    case (false, .artists): self = .notYoursArtists
    }
  }

  /// The view Saved opens on: the last one used; the first time, Yours › Songs if there's any,
  /// else Not yours. Artists only while one is saved.
  public static func opening(last: CassetteSavedView?, read: CassetteSavedRead) -> CassetteSavedView {
    if let last, last != .notYoursArtists || read.hasArtists { return last }
    if last == .notYoursArtists { return .notYoursSongs }
    return read.yourSongs.isEmpty ? .notYoursSongs : .yoursSongs
  }
}

/// A row's keys at a phone's width, by fact (the contract's table, as drawn): the rest of what a
/// save can do goes in the long-press.
public enum CassetteSavedKey: Sendable, Equatable {
  case addToPlaylist, preview, buy, lookForIt, open
}

/// The page's time headers, from savedAt in the person's own clock.
public enum CassetteSavedWhen: String, CaseIterable, Sendable {
  case today = "Today"
  case thisWeek = "This week"
  case earlier = "Earlier"
}

/// One save, as the read draws it.
public struct CassetteSavedItem: Codable, Sendable, Equatable, Identifiable {
  public struct Source: Codable, Sendable, Equatable {
    public var kind: String
    public var stationId: String?
    public var mark: String?
    public var label: String?
    public var at: String?
  }

  public struct Record: Codable, Sendable, Equatable {
    public var slug: String?
    public var title: String?
  }

  public struct Fresh: Codable, Sendable, Equatable {
    public var slug: String?
    public var title: String?
    public var released: String?
    public var imageRef: CassetteImageRef?
  }

  public var kind: String
  public var id: String
  public var owned: Bool
  public var savedAt: String
  public var source: Source?
  public var title: String?
  public var artist: String?
  public var imageRef: CassetteImageRef?
  public var trackId: Int?
  public var localId: String?
  public var mbid: String?
  public var record: Record?
  public var slug: String?
  public var fresh: Fresh?
  public var page: String?
  /// Where the row opens, as a path (W5, build review 1): opened exactly as given, never built.
  public var href: String?

  public var isAirSong: Bool { kind == CassetteSave.Kind.airSong.rawValue }

  /// Yours: your own song or record. A radio song and an artist are always Not yours.
  public var isYours: Bool { owned && kind != "air_song" && kind != "artist" }

  /// The view it's seen in.
  public var view: CassetteSavedView {
    switch kind {
    case "artist": .notYoursArtists
    case "record": isYours ? .yoursRecords : .notYoursRecords
    default: isYours ? .yoursSongs : .notYoursSongs
    }
  }

  /// Its keys: your song, Add to playlist; a song or record you don't own, Preview and Buy; a radio
  /// song, Look for it; an artist, the chevron; your record, none (the tap plays it).
  public var keys: [CassetteSavedKey] {
    switch kind {
    case "air_song": [.lookForIt]
    case "artist": [.open]
    case "record": isYours ? [] : [.preview, .buy]
    default: isYours ? [.addToPlaylist] : [.preview, .buy]
    }
  }

  /// Its time header: Today, This week (the last six days), Earlier.
  public func when(now: Date = Date(), calendar: Calendar = .current) -> CassetteSavedWhen {
    guard let at = ISO8601DateFormatter().date(from: savedAt) else { return .earlier }
    if calendar.isDate(at, inSameDayAs: now) { return .today }
    let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: at), to: calendar.startOfDay(for: now)).day ?? 99
    return days < 7 ? .thisWeek : .earlier
  }

  /// The page a row's tap opens: the read's `href` (a song you don't own lands on the song, its
  /// preview one press away); `page` only from a read older than `href`.
  public var rowPage: String? { href ?? page }

  /// The line under the title: a song's artist; "Artist · Record" for a record; "Artist · heard on
  /// KEXP" for a radio song we can't name yet. An artist's new record is drawn apart (NEW). The dot
  /// holds to the word before it, so a narrow row wraps after the dot, never before it.
  public var artistLine: String? {
    let dot = "\u{00A0}· "
    switch kind {
    case "record": return [artist, "Record"].compactMap { $0 }.joined(separator: dot)
    case "air_song":
      let heard = source?.label.map { "heard on \($0)" }
      return [artist, heard].compactMap { $0 }.joined(separator: dot)
    case "artist": return nil
    default: return artist
    }
  }

  /// Where it came from, in the person's own clock (the contract's words): "The Current, 4:19 pm"
  /// today; "The Current, Fri 9:56 pm" or "Discover, Thu" within six days (the time only for the
  /// radio); "Discover, Nov 27" before that. No label, no line. A radio song we can't name says
  /// its station in its artist line instead.
  public func sourceLine(now: Date = Date(), calendar: Calendar = .current, locale: Locale = .current) -> String? {
    guard !isAirSong, let source, let label = source.label, !label.isEmpty else { return nil }
    let iso = ISO8601DateFormatter()
    guard let at = source.at.flatMap(iso.date(from:)) ?? iso.date(from: savedAt) else { return label }
    func format(_ template: String) -> String {
      let f = DateFormatter()
      f.calendar = calendar
      f.timeZone = calendar.timeZone
      f.locale = locale
      f.setLocalizedDateFormatFromTemplate(template)
      return f.string(from: at)
    }
    let time = format("jmm").lowercased()
    if calendar.isDate(at, inSameDayAs: now) { return "\(label), \(time)" }
    let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: at), to: calendar.startOfDay(for: now)).day ?? 99
    if days < 7 {
      let day = format("EEE")
      // the day and its time hold together, so a narrow row moves them under the label, never cuts them
      return source.kind == "radio" ? "\(label), \(day)\u{00A0}\(time)" : "\(label), \(day)"
    }
    return "\(label), \(format("MMMd"))"
  }
}

// MARK: - CassetteSave

/// The thing in front of you that the bookmark saves: what the phone knows about it, enough to
/// write the contract's body for its kind and to find it in the read.
public struct CassetteSave: Sendable, Equatable {
  public enum Kind: String, Sendable, CaseIterable {
    case song
    case record
    case artist
    /// A song heard on a station that we can't name yet: the song as the station gave it.
    case airSong = "air_song"
  }

  /// Where it was saved. The contract's own kinds come from it (`contractKind`).
  public struct Source: Sendable, Equatable {
    public enum Kind: String, Sendable {
      case station
      case player
      case record
      case artist
      case menu
      case lockScreen = "lock_screen"
      case car

      /// The contract's source kind: a station is `radio`; your own music, wherever it was
      /// saved from, is `library`; a page is its own.
      public var contractKind: String {
        switch self {
        case .station: return "radio"
        case .record: return "record"
        case .artist: return "artist"
        case .player, .menu, .lockScreen, .car: return "library"
        }
      }
    }

    public var kind: Kind
    /// The station's slug, when the song was on a station.
    public var stationId: String?
    /// The station's own name, for the phone's own lines (the cloud fills the label in).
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
  public var source: Source
  /// A song of ours (a catalog song).
  public var trackId: Int?
  /// A song from the library: the id every device computes alike, and its MusicBrainz id.
  public var localId: String?
  public var mbid: String?
  public var title: String?
  public var artist: String?
  public var album: String?
  /// A record's or an artist's page, when the phone knows it.
  public var slug: String?

  public init(
    kind: Kind,
    source: Source,
    trackId: Int? = nil,
    localId: String? = nil,
    mbid: String? = nil,
    title: String? = nil,
    artist: String? = nil,
    album: String? = nil,
    slug: String? = nil
  ) {
    self.kind = kind
    self.source = source
    self.trackId = trackId
    self.localId = localId
    self.mbid = mbid
    self.title = title
    self.artist = artist
    self.album = album
    self.slug = slug
  }

  static func norm(_ s: String?) -> String {
    (s ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
  }

  /// Its identity on the phone while a write is in flight.
  public var key: String {
    switch kind {
    case .song, .airSong:
      if let trackId { return "track:\(trackId)" }
      if let localId { return "local:\(localId)" }
      return "song:\(Self.norm(artist))|\(Self.norm(title))"
    case .record:
      return slug.map { "record:\($0)" } ?? "record:\(Self.norm(artist))|\(Self.norm(title))"
    case .artist:
      return slug.map { "artist:\($0)" } ?? "artist:\(Self.norm(artist))"
    }
  }

  /// Whether `item` in the read is this thing (the contract's matching). A song matches the first
  /// of these it has: its catalog id, its library id, its MusicBrainz id, then artist and title;
  /// so the song on air, the same song in the library and the catalog's copy light one bookmark.
  /// A record or an artist matches its page, else its names (the library knows only names).
  public func matches(_ item: CassetteSavedItem) -> Bool {
    switch kind {
    case .song, .airSong:
      guard item.kind == "song" || item.kind == "air_song" else { return false }
      if let trackId, let other = item.trackId { return trackId == other }
      if let localId, let other = item.localId { return localId == other }
      if let mbid, let other = item.mbid { return mbid == other }
      return !Self.norm(title).isEmpty && Self.norm(title) == Self.norm(item.title)
        && Self.norm(artist) == Self.norm(item.artist)
    case .record:
      guard item.kind == "record" else { return false }
      if let slug, let other = item.slug { return slug == other }
      return !Self.norm(title).isEmpty && Self.norm(title) == Self.norm(item.title)
        && Self.norm(artist) == Self.norm(item.artist)
    case .artist:
      guard item.kind == "artist" else { return false }
      if let slug, let other = item.slug { return slug == other }
      return !Self.norm(artist).isEmpty && Self.norm(artist) == Self.norm(item.title)
    }
  }

  /// The contract's POST body for this kind.
  public var body: [String: Any] {
    var source: [String: Any] = [
      "kind": self.source.kind.contractKind,
      "at": ISO8601DateFormatter().string(from: self.source.at),
    ]
    if let stationId = self.source.stationId { source["stationId"] = stationId }
    var body: [String: Any] = ["kind": kind.rawValue, "source": source]
    switch kind {
    case .song:
      if let trackId {
        body["id"] = String(trackId)
      } else {
        body["localId"] = localId as Any? ?? NSNull()
        body["mbid"] = mbid as Any? ?? NSNull()
        body["title"] = title
        body["artist"] = artist
        body["album"] = album
      }
    case .airSong:
      body["artist"] = artist
      body["title"] = title
    case .record:
      if let slug { body["slug"] = slug } else {
        body["title"] = title
        body["artist"] = artist
      }
    case .artist:
      if let slug { body["id"] = slug } else { body["name"] = artist }
    }
    return body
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
      source: Source(kind: .station, stationId: stationId, label: stationName, at: at),
      title: title,
      artist: artist
    )
  }

  public static func == (lhs: CassetteSave, rhs: CassetteSave) -> Bool { lhs.key == rhs.key }
}

// MARK: - From the library

extension CassetteSave {
  /// A song from the library, by the id every device computes alike.
  @MainActor
  public static func song(_ song: Song, from source: Source.Kind, at: Date = Date()) -> CassetteSave {
    CassetteSave(
      kind: .song,
      source: Source(kind: source, at: at),
      localId: CassetteCloudPlaylistBridge.cassetteLocalId(for: song),
      mbid: song.musicBrainzId,
      title: song.title,
      artist: song.creatorName,
      album: song.album?.name
    )
  }

  /// A record from the library, by its names (the library doesn't know the record's page).
  @MainActor
  public static func record(_ album: Album, from source: Source.Kind = .record) -> CassetteSave {
    CassetteSave(kind: .record, source: Source(kind: source), title: album.name, artist: album.artist?.name)
  }

  /// An artist from the library, by name.
  @MainActor
  public static func artist(_ artist: Artist, from source: Source.Kind = .artist) -> CassetteSave {
    CassetteSave(kind: .artist, source: Source(kind: source), artist: artist.name)
  }
}

// MARK: - The cloud, as the store sees it

/// The read and the write (CassetteSyncAPI); a test hands in its own.
public protocol CassetteSavesCloud: Sendable {
  func read() async throws -> CassetteSavedRead
  func post(_ body: Data) async throws -> CassetteSavedItem?
  func delete(kind: String, id: String, reason: String) async throws -> Data?
}

struct CassetteSavesSyncCloud: CassetteSavesCloud {
  func read() async throws -> CassetteSavedRead { try await CassetteSyncAPI.shared.getSaved() }
  func post(_ body: Data) async throws -> CassetteSavedItem? { try await CassetteSyncAPI.shared.postSave(body) }
  func delete(kind: String, id: String, reason: String) async throws -> Data? {
    try await CassetteSyncAPI.shared.deleteSave(kind: kind, id: id, reason: reason)
  }
}

// MARK: - CassetteSaves

/// The phone's copy of the read. A key answers at once; the cloud follows, and a write that
/// fails leaves the read as it was. Read again after any write and when the app comes back.
@MainActor
public final class CassetteSaves {
  public static let shared = CassetteSaves()
  /// Posted on the main thread whenever what's saved changes, here or by a read.
  public static let didChange = Notification.Name("cassette.saves.didChange")
  private static let storeKey = "cassette.saved.read.v2"
  /// Don't ask the cloud more than this often unless forced.
  private static let refreshEvery: TimeInterval = 30

  /// The last read, kept on the phone so Saved and every bookmark draw at once, offline too.
  public private(set) var read: CassetteSavedRead
  /// Things with a write in flight, and what the phone says they are meanwhile.
  private var pending: [String: Bool] = [:]
  private var lastRefresh: Date?
  private let defaults: UserDefaults
  private let cloud: CassetteSavesCloud
  private let hasAccount: () -> Bool

  public convenience init() {
    self.init(defaults: .standard, cloud: CassetteSavesSyncCloud()) { CassetteSyncAPI.bearerToken != nil }
  }

  init(defaults: UserDefaults, cloud: CassetteSavesCloud, hasAccount: @escaping () -> Bool = { true }) {
    self.defaults = defaults
    self.cloud = cloud
    self.hasAccount = hasAccount
    if let data = defaults.data(forKey: Self.storeKey),
       let kept = try? JSONDecoder().decode(CassetteSavedRead.self, from: data) {
      self.read = kept
    } else {
      self.read = .empty
    }
  }

  /// What's playing, as a save: the song you're hearing, or on a station the song on air. The app
  /// knows the stations, so it hands this in; Now Playing, the lock screen and the car all ask it.
  public var playingSave: (@MainActor (CassetteSave.Source.Kind) -> CassetteSave?)?

  public func playing(from source: CassetteSave.Source.Kind) -> CassetteSave? {
    playingSave?(source)
  }

  /// The save in the read that is this thing, if it's saved.
  public func item(for save: CassetteSave?) -> CassetteSavedItem? {
    guard let save else { return nil }
    return read.saves.first { save.matches($0) }
  }

  public func isSaved(_ save: CassetteSave?) -> Bool {
    guard let save else { return false }
    if let state = pending[save.key] { return state }
    return item(for: save) != nil
  }

  /// Save or take away; every key showing it changes at once, the cloud follows.
  public func setSaved(_ save: CassetteSave, _ saved: Bool) {
    guard isSaved(save) != saved else { return }
    let key = save.key
    let existing = item(for: save)
    pending[key] = saved
    changed()
    let body = try? JSONSerialization.data(withJSONObject: save.body)
    Task { @MainActor in
      do {
        if saved, let body {
          if let item = try await self.cloud.post(body) { self.insert(item) }
        } else if !saved, let existing {
          _ = try await self.cloud.delete(kind: existing.kind, id: existing.id, reason: "removed")
          self.drop(existing.id)
        }
      } catch {
        // Signed out, offline, or the cloud said no: the read still says how it was.
      }
      self.pending[key] = nil
      self.changed()
      await self.refresh(force: true)
    }
  }

  /// Flips the save; answers what it is now.
  @discardableResult
  public func toggle(_ save: CassetteSave) -> Bool {
    let next = !isSaved(save)
    setSaved(save, next)
    return next
  }

  /// Takes a save out from Saved itself (Remove from Saved, a swipe): only the person does, and
  /// nothing settles by itself (the founder, 12-05). It leaves the page at once; the answer is what
  /// Undo posts back.
  @discardableResult
  public func remove(_ item: CassetteSavedItem) async -> Data? {
    drop(item.id)
    let restore = try? await cloud.delete(kind: item.kind, id: item.id, reason: "removed")
    await refresh(force: true)
    return restore ?? nil
  }

  /// Undo: puts a removed save back where it was (its own savedAt, so its own place in the list).
  public func undo(_ restore: Data) async {
    if let item = try? await cloud.post(restore) { insert(item) }
    await refresh(force: true)
  }

  /// The cloud's read, at most every 30 seconds unless `force`.
  public func refresh(force: Bool = false) async {
    if !force, let last = lastRefresh, Date().timeIntervalSince(last) < Self.refreshEvery { return }
    guard hasAccount() else { return }
    lastRefresh = Date()
    guard let fresh = try? await cloud.read() else { return }
    set(fresh)
  }

  /// Signed out: these are the account's.
  public func forget() {
    lastRefresh = nil
    pending = [:]
    set(.empty)
  }

  // MARK: The read on the phone

  private func insert(_ item: CassetteSavedItem) {
    var list = read.saves.filter { $0.id != item.id }
    list.append(item)
    list.sort { $0.savedAt > $1.savedAt }
    set(CassetteSavedRead(version: read.version, saves: list))
  }

  private func drop(_ id: String) {
    set(CassetteSavedRead(version: read.version, saves: read.saves.filter { $0.id != id }))
  }

  private func set(_ next: CassetteSavedRead) {
    guard next != read else { return }
    read = next
    if let data = try? JSONEncoder().encode(next) { defaults.set(data, forKey: Self.storeKey) }
    changed()
  }

  private func changed() {
    NotificationCenter.default.post(name: Self.didChange, object: nil)
  }
}
