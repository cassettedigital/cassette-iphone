//
//  Home.swift
//  AmperfyKit
//
//  Cassette: One Home (founder, 2026-10-28). The cloud makes Home once, for every device:
//  which rows, in what order, under what names and with what in them, from every device's
//  plays (GET /api/sync/home, shape in apps/cassette/src/lib/home/types.ts). The iPhone, the
//  Mac app and CarPlay all draw it, each showing only what it holds. A copy is kept on the
//  phone, so Home opens at once and offline, and the car reads the same copy. The phone's own
//  Home recipe only stands in while no answer has ever been held (a first launch offline).
//
//  Everything arrives in ids every device shares: a record as its songs' cassette_local_ids,
//  a playlist by its cloud id, a station by its slug on the dial, an artist by a few songs.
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

import Foundation

/// Home as the cloud makes it (`HomeAnswer` in lib/home/types.ts).
public struct HomeAnswer: Codable, Sendable, Equatable {
  /// The answer shape this phone reads (the cloud's HOME_VERSION). A newer one is not drawn.
  public static let readableVersion = 1

  /// A record, found on the phone by any of its songs. `key` is made for you's album key.
  public struct Record: Codable, Sendable, Equatable {
    public let key: String
    public let title: String
    public let artist: String
    public let year: Int?
    /// cassette_local_ids
    public let songs: [String]
  }

  /// An artist, found on the phone by any of the songs listed.
  public struct Artist: Codable, Sendable, Equatable {
    public let key: String
    public let name: String
    public let songs: [String]
  }

  /// A record from the catalog, not the person's own: one of their followed artists' new records
  /// (`HomeNewRecord`, the `new` row). It opens the record's page; nothing of it plays.
  public struct NewRecord: Codable, Sendable, Equatable {
    public let id: Int
    public let slug: String
    public let title: String
    public let artist: String
    public let artistSlug: String?
    /// The stored cover's plain address; the phone draws `coverRef`, the image ladder's.
    public let cover: String?
    public let coverRef: CassetteImageRef?
    public let released: String?
  }

  /// A made-for-you playlist (or Nostalgia's mix of songs from its years), in the made-for-you
  /// route's own shape.
  public typealias Mix = MadeForYouFeed.Mix

  public struct Playlist: Codable, Sendable, Equatable {
    /// The cloud id, the phone's PlaylistMO id.
    public let id: String
    public let name: String
    public let songs: Int
    public let cover: String?
    public let lastPlayedAt: String?
  }

  /// A reaching shelf: one sits on Home at a time, every one made today on All shelves.
  public struct Shelf: Codable, Sendable, Equatable {
    /// Stable for the day: "loud", "corner:pop punk", "nostalgia:1997-2003".
    public let id: String
    /// "loud", "quiet", "bops", "deep-dive", "nostalgia", "corner", "more-like", "rekindle"
    public let kind: String
    public let shout: String
    public let answer: String
    /// In the order drawn; Deep dive shows the first as its one big card.
    public let records: [Record]
    /// Nostalgia's mix, drawn before its records; else nil.
    public let mix: Mix?
    /// The shelf in Home's reaching row right now.
    public let onHome: Bool

    public var isDeepDive: Bool { kind == "deep-dive" }
  }

  /// What a row holds. A kind this phone does not know is kept as `.unknown` and not drawn.
  public enum Content: Sendable, Equatable {
    /// What you played last, on any device: a record (and the song), or a playlist.
    case resume(record: Record?, song: String?, playlist: String?)
    case records([Record])
    /// New from artists you follow: catalog records, newest first.
    case newRecords([NewRecord])
    case mixes([Mix])
    case playlists([Playlist])
    /// Station slugs, in order.
    case stations([String])
    case reach(Shelf)
    case artists([Artist])
    /// The way to every shelf made today.
    case allShelves(count: Int)
    case unknown(kind: String)
  }

  /// One row: its id ("on-repeat"), its name in two voices (the shout and its answer, drawn
  /// as is: no row carries a reason line), and what it holds.
  public struct Row: Codable, Sendable, Equatable {
    public let id: String
    public let shout: String
    public let answer: String
    public let content: Content
    /// The id of the row this one is drawn with, as its second half, under that row's name (card
    /// #1822: one Lately row, Resume then On repeat; one Playlists row, yours then made for you).
    /// Optional, so a build that doesn't read it draws two rows as before.
    public let joins: String?

    private enum Keys: String, CodingKey {
      case id, kind, shout, answer, record, song, playlist, records, mixes, playlists, stations,
           shelf, artists, count, joins
    }

    /// Lenient: a part of a row that does not read leaves that part empty instead of losing
    /// the whole answer.
    public init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: Keys.self)
      id = (try? c.decode(String.self, forKey: .id)) ?? ""
      shout = (try? c.decode(String.self, forKey: .shout)) ?? ""
      answer = (try? c.decode(String.self, forKey: .answer)) ?? ""
      joins = (try? c.decodeIfPresent(String.self, forKey: .joins)).flatMap { $0?.isEmpty == false ? $0 : nil }
      let kind = (try? c.decode(String.self, forKey: .kind)) ?? ""
      switch kind {
      case "resume":
        content = .resume(
          record: try? c.decodeIfPresent(Record.self, forKey: .record),
          song: try? c.decodeIfPresent(String.self, forKey: .song),
          playlist: try? c.decodeIfPresent(String.self, forKey: .playlist)
        )
      case "records":
        content = .records((try? c.decode([Record].self, forKey: .records)) ?? [])
      case "new":
        // one record that doesn't read leaves that record out, not the row
        let lenient = (try? c.decode([Lenient<NewRecord>].self, forKey: .records)) ?? []
        content = .newRecords(lenient.compactMap(\.value))
      case "mixes":
        content = .mixes((try? c.decode([Mix].self, forKey: .mixes)) ?? [])
      case "playlists":
        content = .playlists((try? c.decode([Playlist].self, forKey: .playlists)) ?? [])
      case "stations":
        content = .stations((try? c.decode([String].self, forKey: .stations)) ?? [])
      case "reach":
        if let shelf = try? c.decode(Shelf.self, forKey: .shelf) {
          content = .reach(shelf)
        } else {
          content = .unknown(kind: kind)
        }
      case "artists":
        content = .artists((try? c.decode([Artist].self, forKey: .artists)) ?? [])
      case "all-shelves":
        content = .allShelves(count: (try? c.decode(Int.self, forKey: .count)) ?? 0)
      default:
        content = .unknown(kind: kind)
      }
    }

    public func encode(to encoder: Encoder) throws {
      var c = encoder.container(keyedBy: Keys.self)
      try c.encode(id, forKey: .id)
      try c.encode(shout, forKey: .shout)
      try c.encode(answer, forKey: .answer)
      try c.encodeIfPresent(joins, forKey: .joins)
      switch content {
      case let .resume(record, song, playlist):
        try c.encode("resume", forKey: .kind)
        try c.encodeIfPresent(record, forKey: .record)
        try c.encodeIfPresent(song, forKey: .song)
        try c.encodeIfPresent(playlist, forKey: .playlist)
      case let .records(records):
        try c.encode("records", forKey: .kind)
        try c.encode(records, forKey: .records)
      case let .newRecords(records):
        try c.encode("new", forKey: .kind)
        try c.encode(records, forKey: .records)
      case let .mixes(mixes):
        try c.encode("mixes", forKey: .kind)
        try c.encode(mixes, forKey: .mixes)
      case let .playlists(playlists):
        try c.encode("playlists", forKey: .kind)
        try c.encode(playlists, forKey: .playlists)
      case let .stations(stations):
        try c.encode("stations", forKey: .kind)
        try c.encode(stations, forKey: .stations)
      case let .reach(shelf):
        try c.encode("reach", forKey: .kind)
        try c.encode(shelf, forKey: .shelf)
      case let .artists(artists):
        try c.encode("artists", forKey: .kind)
        try c.encode(artists, forKey: .artists)
      case let .allShelves(count):
        try c.encode("all-shelves", forKey: .kind)
        try c.encode(count, forKey: .count)
      case let .unknown(kind):
        try c.encode(kind, forKey: .kind)
      }
    }
  }

  public let version: Int
  /// When the cloud made this answer (ISO).
  public let madeAt: String
  /// The listener's day and part of the day it was made for ("2026-10-28", "weekday-evening").
  public let day: String
  public let slot: String
  /// The day the day's playlists and shelves belong to (it turns at 4 am).
  public let madeOn: String
  /// Home, top to bottom. A row the phone can't fill from what it holds, it hides.
  public let rows: [Row]
  /// Every reaching shelf made today, for All shelves.
  public let shelves: [Shelf]

  private enum Keys: String, CodingKey {
    case version, madeAt, day, slot, madeOn, rows, shelves
  }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: Keys.self)
    version = try c.decode(Int.self, forKey: .version)
    madeAt = (try? c.decode(String.self, forKey: .madeAt)) ?? ""
    day = (try? c.decode(String.self, forKey: .day)) ?? ""
    slot = (try? c.decode(String.self, forKey: .slot)) ?? ""
    madeOn = (try? c.decode(String.self, forKey: .madeOn)) ?? ""
    rows = try c.decode([Row].self, forKey: .rows)
    shelves = (try? c.decode([Shelf].self, forKey: .shelves)) ?? []
  }

  public func encode(to encoder: Encoder) throws {
    var c = encoder.container(keyedBy: Keys.self)
    try c.encode(version, forKey: .version)
    try c.encode(madeAt, forKey: .madeAt)
    try c.encode(day, forKey: .day)
    try c.encode(slot, forKey: .slot)
    try c.encode(madeOn, forKey: .madeOn)
    try c.encode(rows, forKey: .rows)
    try c.encode(shelves, forKey: .shelves)
  }
}

/// Decodes one element of a list, or nil in its place when it doesn't read.
struct Lenient<T: Decodable>: Decodable {
  let value: T?
  init(from decoder: Decoder) throws {
    value = try? T(from: decoder)
  }
}

// MARK: - HomeLineUp

/// Where each of the cloud's rows is drawn on this phone (and in the car): its Home section, and
/// whether it is drawn inside another row as that row's second half (`joins`). Pure, so the
/// mapping is tested on its own (HomeLineUpTest).
public enum HomeLineUp {
  public struct Placed: Equatable, Sendable {
    /// The cloud's row id ("on-repeat").
    public let id: String
    public let section: HomeSection
    /// The section of the row this one is drawn inside, after that row's own; nil on its own.
    public let joins: HomeSection?
  }

  /// The records rows this build has a row of its own for. Any other records row takes the next
  /// free `HomeSection.cloudRecordsSlots` place, under the cloud's name (BUG card #1826).
  public static let ownRecordsRows: [String: HomeSection] = [
    "on-repeat": .onRepeat,
    "around-now": .aroundNow,
    "from-your-mixes": .fromYourMixes,
    "recently-added": .recentlyAdded,
  ]

  /// Every row this build draws, in the cloud's order. A kind it doesn't know, a second row for a
  /// section already taken, and a records row past the last free place are left out. A row that
  /// `joins` another is drawn inside it when the pair is one this build draws as one (records
  /// inside Resume: Lately; made for you inside your playlists: Playlists) and the row it joins is
  /// in the answer; otherwise it is drawn on its own, as older builds draw it.
  public static func place(_ rows: [HomeAnswer.Row]) -> [Placed] {
    var placed = [Placed]()
    var taken = Set<HomeSection>()
    var freeSlots = HomeSection.cloudRecordsSlots[...]
    var sectionByID = [String: HomeSection]()
    for row in rows {
      var section: HomeSection?
      switch row.content {
      case .resume: section = .resume
      case .mixes: section = .moodDoors
      case .playlists: section = .yourPlaylists
      case .stations: section = .radios
      case .reach: section = .reach
      case .artists: section = .recentlyPlayedArtists
      case .allShelves: section = .allShelves
      case .newRecords: section = .newFromArtists
      case .records:
        if let own = ownRecordsRows[row.id] {
          section = own
        } else if let slot = freeSlots.first {
          freeSlots = freeSlots.dropFirst()
          section = slot
        }
      case .unknown: section = nil
      }
      guard let section, taken.insert(section).inserted else { continue }
      sectionByID[row.id] = section
      placed.append(Placed(id: row.id, section: section, joins: nil))
    }
    // the joins, once every row has its place (a row may name one further down)
    return placed.map { item in
      guard let row = rows.first(where: { $0.id == item.id }), let target = row.joins,
            target != row.id, let into = sectionByID[target], drawsJoined(row.content, into: into)
      else { return item }
      return Placed(id: item.id, section: item.section, joins: into)
    }
  }

  /// The two pairs this build draws as one row.
  static func drawsJoined(_ content: HomeAnswer.Content, into: HomeSection) -> Bool {
    switch (content, into) {
    case (.records, .resume), (.mixes, .yourPlaylists): return true
    default: return false
    }
  }

  /// Whether the answer is the line-up of card #1822 (it joins rows): Resume is then drawn as
  /// Lately's first tile instead of the wide card.
  public static func joinsRows(_ answer: HomeAnswer) -> Bool {
    answer.rows.contains { $0.joins != nil }
  }
}

// MARK: - Home's choices (card #1822)

/// Editing what the person chose about their Home, the phone's way (long-press a row's name, or
/// an album). The choices are kept in the cloud (GET/PUT /api/sync/home/prefs) and the composer
/// holds the locks (lib/home/prefs.ts); the phone sends the whole set back with its one change,
/// and every part it doesn't know untouched. Pure, so the rules are tested on their own.
public enum HomePrefsEdit {
  /// Lately's rows: first on every Home, never moved or hidden.
  public static let latelyRows: Set<String> = ["resume", "on-repeat"]
  /// Rows no choice can hide.
  public static let unhideable: Set<String> = ["resume", "on-repeat", "playlists"]
  /// Below every music row, wherever it is put.
  public static let radio = "radio"
  /// The rows "Less like this" reaches (compose.ts `finding`).
  public static let findingRows: Set<String> = [
    "deeper-near", "deeper-far", "a-while", "from-your-mixes", "never-played",
  ]

  /// The rows the person can order, in the answer's order: everything but Lately's, Radio and a
  /// row drawn inside another (it goes where that row goes).
  public static func orderable(_ rows: [(id: String, joins: String?)]) -> [String] {
    rows.filter { !latelyRows.contains($0.id) && $0.id != radio && $0.joins == nil }.map(\.id)
  }

  /// The order with `id` one drawn row up (`step` -1) or down (+1), past any row the phone isn't
  /// drawing, or nil when it can't go that way. `drawn` holds the rows the phone shows.
  public static func moved(
    _ id: String,
    by step: Int,
    rows: [(id: String, joins: String?)],
    drawn: Set<String>
  )
    -> [String]? {
    var order = orderable(rows)
    guard step == 1 || step == -1, let from = order.firstIndex(of: id) else { return nil }
    var to = from + step
    while order.indices.contains(to), !drawn.contains(order[to]) { to += step }
    guard order.indices.contains(to) else { return nil }
    order.remove(at: from)
    order.insert(id, at: to)
    return order
  }

  public static func canHide(_ id: String) -> Bool {
    !unhideable.contains(id)
  }

  /// `prefs` with its order replaced.
  public static func ordering(_ order: [String], in prefs: [String: Any]) -> [String: Any] {
    var out = prefs
    out["order"] = order
    return out
  }

  /// `prefs` with the row left off Home.
  public static func hiding(_ id: String, in prefs: [String: Any]) -> [String: Any] {
    adding(id, to: "hidden", in: prefs)
  }

  /// `prefs` with a record left out of Lately's records (Resume still shows it).
  public static func notInLately(_ key: String, in prefs: [String: Any]) -> [String: Any] {
    adding(key, to: "notInLately", in: prefs)
  }

  /// `prefs` with a record the finding rows leave out from now on.
  public static func lessLike(record key: String, at: Date, in prefs: [String: Any]) -> [String: Any] {
    var out = prefs
    var less = (prefs["less"] as? [[String: Any]]) ?? []
    less.removeAll { ($0["kind"] as? String) == "record" && ($0["key"] as? String) == key }
    let stamp = ISO8601DateFormatter()
    stamp.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    less.append(["kind": "record", "key": key, "at": stamp.string(from: at)])
    out["less"] = less
    return out
  }

  private static func adding(_ value: String, to list: String, in prefs: [String: Any]) -> [String: Any] {
    var out = prefs
    var values = (prefs[list] as? [String]) ?? []
    if !values.contains(value) { values.append(value) }
    out[list] = values
    return out
  }
}

/// Saves one of Home's choices: reads the whole set from the cloud, changes the one part, sends it
/// back, then asks for Home again so the change shows. Any failure (the route not there yet, its
/// table not applied: 503, offline) changes nothing, here or in the cloud, and says nothing.
@MainActor
public enum HomePrefsSave {
  @discardableResult
  public static func save(_ change: @escaping @Sendable ([String: Any]) -> [String: Any]) async -> Bool {
    guard CassetteSyncAPI.bearerToken != nil else { return false }
    do {
      let held = try await CassetteSyncAPI.shared.getHomePrefs()
      try await CassetteSyncAPI.shared.putHomePrefs(change(held))
    } catch {
      print("Cassette home prefs: not saved - \(error.localizedDescription)")
      return false
    }
    await HomeStore.shared.refresh(force: true)
    return true
  }
}

extension Notification.Name {
  /// Posted on the main actor when the Home answer held on the phone changes.
  public static let cassetteHomeChanged = Notification.Name("cassette.homeChanged")
}

/// The Home answer held on the phone: the last one fetched, kept on disk. Asked for when the
/// app opens, when it comes back to the front, after plays are sent to the cloud, and every
/// half hour while the app is open; never more than once a minute. A failed ask keeps what is
/// held: offline, Home is the last answer.
@MainActor
public final class HomeStore {
  public static let shared = HomeStore()

  /// The answer held, or nil while none has ever been fetched (the phone's own Home stands
  /// in).
  public private(set) var answer: HomeAnswer?
  /// Moves whenever a fetch brings an answer that differs from the one held.
  public private(set) var revision = 0

  private var fetchedAt = Date.distantPast
  private var triedAt = Date.distantPast
  private var fetching = false
  private var timer: Timer?

  private static let askEvery: TimeInterval = 30 * 60
  private static let askAtMostEvery: TimeInterval = 60

  private init() {
    if let data = try? Data(contentsOf: Self.fileURL),
       let held = try? JSONDecoder().decode(HomeAnswer.self, from: data),
       held.version <= HomeAnswer.readableVersion {
      answer = held
    }
  }

  /// Ask when nothing has been fetched since launch, or half an hour after the last fetch.
  public func refreshIfDue(now: Date = Date()) async {
    startTimer()
    guard now.timeIntervalSince(fetchedAt) > Self.askEvery else { return }
    await fetch(now: now)
  }

  /// Ask now (the app came to the front, or plays just reached the cloud), unless an ask went
  /// out in the last minute.
  public func refresh(now: Date = Date(), force: Bool = false) async {
    startTimer()
    if force { triedAt = .distantPast }
    await fetch(now: now)
  }

  /// The privacy ladder (card #1825) and sign-out: the answer held goes, on disk and in hand, so
  /// the phone's own Home stands in until the cloud's next answer. Throws when the file is there
  /// and could not go.
  public func forgetHeld() throws {
    answer = nil
    revision += 1
    fetchedAt = .distantPast
    triedAt = .distantPast
    if FileManager.default.fileExists(atPath: Self.fileURL.path) {
      try FileManager.default.removeItem(at: Self.fileURL)
    }
  }

  /// The half-hour ask while the app is open. A timer on the main run loop only fires while
  /// the app runs, which is when Home can be looked at.
  private func startTimer() {
    guard timer == nil else { return }
    timer = Timer.scheduledTimer(withTimeInterval: Self.askEvery, repeats: true) { _ in
      Task { @MainActor in await HomeStore.shared.refreshIfDue() }
    }
  }

  private func fetch(now: Date) async {
    guard !fetching, now.timeIntervalSince(triedAt) > Self.askAtMostEvery,
          CassetteSyncAPI.bearerToken != nil
    else { return }
    fetching = true
    triedAt = now
    defer { fetching = false }
    do {
      let fresh = try await CassetteSyncAPI.shared.getHome(timeZone: TimeZone.current.identifier)
      fetchedAt = Date()
      guard fresh.version <= HomeAnswer.readableVersion else {
        print("Cassette home: answer version \(fresh.version) is newer than this build reads")
        return
      }
      guard fresh != answer else { return }
      answer = fresh
      revision += 1
      if let data = try? JSONEncoder().encode(fresh) {
        try? FileManager.default.createDirectory(
          at: Self.fileURL.deletingLastPathComponent(),
          withIntermediateDirectories: true
        )
        try? data.write(to: Self.fileURL, options: .atomic)
      }
      NotificationCenter.default.post(name: .cassetteHomeChanged, object: nil)
      print("Cassette home: \(fresh.rows.count) rows, \(fresh.shelves.count) shelves for \(fresh.day) \(fresh.slot)")
    } catch {
      print("Cassette home: fetch failed - \(error.localizedDescription)")
    }
  }

  private static var fileURL: URL {
    let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    return base.appendingPathComponent("CassetteHome/home.json")
  }
}
