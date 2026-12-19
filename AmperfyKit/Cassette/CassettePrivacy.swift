//
//  CassettePrivacy.swift
//  AmperfyKit
//
//  Cassette: the privacy ladder on the phone (the founder, 2026-12-18, card #1825). A person picks
//  how much listening Cassette keeps (Every play, Monthly totals) and can Clear their history, on the
//  website or the window. Changing it deletes what we hold that no longer fits, and that includes
//  the copies this phone made from cloud listening. The phone reads GET /api/account/privacy on its
//  usual check-in, and when the newest change (`last.id`) is one it has not acted on, it drops those
//  copies and asks the cloud again:
//
//  - Clear (and the later Just my library and Sync only): every play time from before the moment goes
//    (each song's and playlist's last-played time), with Home, the made-for-you playlists and the
//    lately profile the phone kept.
//  - Monthly totals: the same kept files, and every song's last-played time older than 60 days.
//  - Every play (a move up): nothing goes; the id is kept.
//
//  Anything the phone can't read (no route yet, offline, an error, `ready: false`, a change still
//  running) is nothing to do. The id is kept only once the wipe has gone through, so a wipe that
//  fails is tried again on the next check-in.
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

/// GET /api/account/privacy, the parts the phone reads (route.ts on claude/privacy-ladder-1218).
public struct CassettePrivacyAnswer: Decodable, Sendable, Equatable {
  /// The newest Clear or move on the ladder.
  public struct Change: Decodable, Sendable, Equatable {
    public let id: Int
    public let from: String
    /// "clear" | "totals" | "everything" (later "library" and "off"): the keys, unchanged since the
    /// settings were renamed Every play, Monthly totals, Just my library and Sync only (2026-12-19)
    public let to: String
    /// When it was done (or asked, while it still runs), ISO.
    public let at: String
    /// The cloud writes the receipt when the change is done; none yet means it is still running.
    public let isDone: Bool

    private enum Keys: String, CodingKey { case id, from, to, at, receipt }

    public init(id: Int, from: String, to: String, at: String, isDone: Bool) {
      self.id = id
      self.from = from
      self.to = to
      self.at = at
      self.isDone = isDone
    }

    public init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: Keys.self)
      id = try c.decode(Int.self, forKey: .id)
      from = (try? c.decode(String.self, forKey: .from)) ?? ""
      to = try c.decode(String.self, forKey: .to)
      at = (try? c.decode(String.self, forKey: .at)) ?? ""
      isDone = c.contains(.receipt) && !((try? c.decodeNil(forKey: .receipt)) ?? true)
    }
  }

  public let level: String
  public let ready: Bool
  public let last: Change?

  private enum Keys: String, CodingKey { case level, ready, last }

  public init(level: String, ready: Bool, last: Change?) {
    self.level = level
    self.ready = ready
    self.last = last
  }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: Keys.self)
    level = (try? c.decode(String.self, forKey: .level)) ?? "everything"
    ready = (try? c.decode(Bool.self, forKey: .ready)) ?? false
    last = try? c.decodeIfPresent(Change.self, forKey: .last)
  }
}

/// What the phone does about the newest change. Pure, so the rule is tested on its own.
public enum PrivacyWipe {
  public enum Action: Equatable, Sendable {
    /// Nothing to do: nothing read, not ready, nothing changed, already done, or not done yet.
    case nothing
    /// A move up (to Every play): nothing goes, the id is kept.
    case remember(id: Int)
    /// Clear (or Just my library, or Sync only): every play time up to `before`, and the kept copies, go.
    case clear(id: Int, before: Date)
    /// Monthly totals: the kept copies, and every song's play time older than `olderThan`, go.
    case totals(id: Int, olderThan: Date)
  }

  /// Monthly totals keeps 60 days of timed plays (lib/privacy/forget.ts trimUntil).
  public static let totalsKeeps: TimeInterval = 60 * 24 * 3600

  /// The rule. `answer` is nil when the read failed (no route yet, offline, any error), which is
  /// never a reason to wipe. `actedOn` is the id this phone last acted on for this account.
  public static func decide(answer: CassettePrivacyAnswer?, actedOn: Int?, now: Date = Date()) -> Action {
    guard let answer, answer.ready, let last = answer.last, last.isDone, last.id != actedOn
    else { return .nothing }
    switch last.to {
    case "everything":
      return .remember(id: last.id)
    case "totals":
      return .totals(id: last.id, olderThan: now.addingTimeInterval(-totalsKeeps))
    case "clear", "library", "off":
      // the moment it was done: plays after it are new listening the cloud keeps too
      guard let at = parseDate(last.at) else { return .nothing }
      return .clear(id: last.id, before: at)
    default:
      // a rung this build doesn't know: leave it for a build that does
      return .nothing
    }
  }

  /// While the level is Monthly totals, every check-in trims the play times older than 60 days, as the
  /// cloud trims its own each night: acted on once at the change, the phone grew an old history
  /// again. Nil when there is nothing to trim: no answer, not ready, another level, or a change still
  /// running (it may be leaving Monthly totals; the next check-in sees where it landed).
  public static func standingTrim(answer: CassettePrivacyAnswer?, now: Date = Date()) -> Date? {
    guard let answer, answer.ready, answer.level == "totals" else { return nil }
    if let last = answer.last, !last.isDone { return nil }
    return now.addingTimeInterval(-totalsKeeps)
  }

  static func parseDate(_ s: String) -> Date? {
    let withFrac = ISO8601DateFormatter()
    withFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let d = withFrac.date(from: s) { return d }
    let plain = ISO8601DateFormatter()
    plain.formatOptions = [.withInternetDateTime]
    return plain.date(from: s)
  }
}

/// Acts on PrivacyWipe's rule, on the cloud check-in (IntentExecutor's account refresh).
@MainActor
public enum CassettePrivacyCheck {
  /// The id acted on, per account: `cassette.privacy.actedOn.<email>`.
  nonisolated static let actedOnPrefix = "cassette.privacy.actedOn."
  /// The newest Clear moment acted on, per account: a cloud play from before it is never folded
  /// back into recency (a reconcile already out when the Clear landed).
  nonisolated static let clearedBeforePrefix = "cassette.privacy.clearedBefore."

  private static var running = false

  nonisolated private static var accountKey: String {
    (CassetteSyncAPI.accountEmail ?? "signed-in").lowercased()
  }

  nonisolated public static var actedOn: Int? {
    let key = actedOnPrefix + accountKey
    return UserDefaults.standard.object(forKey: key) == nil ? nil : UserDefaults.standard.integer(forKey: key)
  }

  /// No cloud play from at or before this moment comes back into recency (the last Clear acted on).
  nonisolated public static var clearedBefore: Date? {
    UserDefaults.standard.object(forKey: clearedBeforePrefix + accountKey) as? Date
  }

  /// The check-in: read the ladder, and act on a change this phone has not acted on. Every failure
  /// is quiet and leaves everything as it was.
  public static func checkIn(storage: PersistentStorage) async {
    guard !running, CassetteSyncAPI.bearerToken != nil else { return }
    running = true
    defer { running = false }
    let answer = try? await CassetteSyncAPI.shared.getPrivacy()
    let action = PrivacyWipe.decide(answer: answer, actedOn: actedOn)
    if case .totals = action {} else if let cutoff = PrivacyWipe.standingTrim(answer: answer) {
      // Monthly totals, between changes: the play times that have aged past 60 days since the last check-in
      do {
        try forgetPlayTimes(before: cutoff, context: storage.main.context)
      } catch {
        print("Cassette privacy: trim failed, tried again on the next check-in - \(error.localizedDescription)")
      }
    }
    guard action != .nothing else { return }
    do {
      try apply(action, storage: storage)
    } catch {
      print("Cassette privacy: wipe failed, tried again on the next check-in - \(error.localizedDescription)")
      return
    }
    let id: Int
    switch action {
    case .nothing: return
    case let .remember(found): id = found
    case let .clear(found, before):
      id = found
      UserDefaults.standard.set(before, forKey: clearedBeforePrefix + accountKey)
    case let .totals(found, _): id = found
    }
    UserDefaults.standard.set(id, forKey: actedOnPrefix + accountKey)
    print("Cassette privacy: acted on change \(id) (\(action))")
    if case .remember = action { return }
    await refetch()
  }

  /// The wipe itself. Throws when something could not go, so the id is not kept.
  static func apply(_ action: PrivacyWipe.Action, storage: PersistentStorage) throws {
    switch action {
    case .nothing, .remember:
      return
    case let .clear(_, before):
      try forgetKeptCopies()
      try forgetPlayTimes(upTo: before, playlists: true, context: storage.main.context)
      // the phone's own Home stands in until the cloud's comes back: it reads the play times just cleared
    case let .totals(_, olderThan):
      try forgetKeptCopies()
      try forgetPlayTimes(before: olderThan, context: storage.main.context)
    }
  }

  /// Home, the made-for-you playlists and the lately profile the phone kept, on disk and in hand.
  static func forgetKeptCopies() throws {
    try HomeStore.shared.forgetHeld()
    try MadeForYouStore.shared.forgetHeld()
    try LibraryMoods.shared.forgetProfile()
    NotificationCenter.default.post(name: .cassetteHomeChanged, object: nil)
    NotificationCenter.default.post(name: .cassetteLibraryMoodsChanged, object: nil)
  }

  /// Every song's last-played time at or before `upTo` (and each playlist's, with `playlists`).
  /// `nil` takes every one (sign-out).
  public static func forgetPlayTimes(upTo: Date?, playlists: Bool, context: NSManagedObjectContext) throws {
    let songs = NSFetchRequest<SongMO>(entityName: "Song")
    songs.predicate = upTo.map { NSPredicate(format: "lastPlayedDate != nil AND lastPlayedDate <= %@", $0 as NSDate) }
      ?? NSPredicate(format: "lastPlayedDate != nil")
    for song in try context.fetch(songs) { song.lastPlayedDate = nil }
    if playlists {
      let lists = NSFetchRequest<PlaylistMO>(entityName: "Playlist")
      lists.predicate = upTo.map { NSPredicate(format: "lastPlayedDate != nil AND lastPlayedDate <= %@", $0 as NSDate) }
        ?? NSPredicate(format: "lastPlayedDate != nil")
      for list in try context.fetch(lists) { list.lastPlayedDate = nil }
    }
    if context.hasChanges { try context.save() }
  }

  /// Every song's last-played time before `before` (Monthly totals's 60 days).
  static func forgetPlayTimes(before: Date, context: NSManagedObjectContext) throws {
    let songs = NSFetchRequest<SongMO>(entityName: "Song")
    songs.predicate = NSPredicate(format: "lastPlayedDate != nil AND lastPlayedDate < %@", before as NSDate)
    for song in try context.fetch(songs) { song.lastPlayedDate = nil }
    if context.hasChanges { try context.save() }
  }

  /// Ask the cloud again for what it now makes from the listening it keeps.
  private static func refetch() async {
    await HomeStore.shared.refresh(force: true)
    await MadeForYouStore.shared.refreshIfDue(force: true)
    await LibraryMoods.shared.refreshIfDue(force: true)
  }

  /// Sign-out: the ladder's notes for every account go with the rest (CassetteSyncAPI.forgetAccount).
  nonisolated static func forgetNotes() {
    let defaults = UserDefaults.standard
    for key in defaults.dictionaryRepresentation().keys
      where key.hasPrefix(actedOnPrefix) || key.hasPrefix(clearedBeforePrefix) {
      defaults.removeObject(forKey: key)
    }
  }
}
