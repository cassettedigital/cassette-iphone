//
//  ResumeSource.swift
//  AmperfyKit
//
//  Cassette (BUG-1382, the founder 2026-12-13): Resume names what the queue was started from.
//  A made-for-you mix played from Home put the playing song's album on the Resume card, and the
//  card's tap opened that album, not the mix. One rule now, used by both of Home's Resume paths
//  (the cloud's Home and the phone's own):
//
//   1. a made-for-you mix whose title is the queue's name and whose songs hold the song on now
//      (the test the mix's own page uses to know it is playing);
//   2. else one of the person's playlists with that name holding the song (the test a
//      playlist's page uses);
//   3. else the song's album when the queue carries the album's name, the song's artist (its
//      own, or its album's) when it carries the artist's;
//   4. else, when the queue has no honest name (Saved songs, All music, Siri, songs from all
//      over), the song's album, as Resume always did.
//
//  Songs added to Up Next while the queue plays join it (`Additions`, the window's rule): the
//  queue is named by the started song they joined through.
//
//  A station is not asked: the card stays on the last record (the founder, 2026-10-31).
//  Pure, so it is tested without Core Data or the player. `card` then decides what the card shows
//  against what the row already holds; the car's Resume tile asks it too.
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

/// What the queue playing now was started from, as Resume names it.
public enum ResumeSource: Equatable, Sendable {
  /// A made-for-you mix, by its id.
  case mix(id: String)
  /// One of the person's playlists, by its id.
  case playlist(id: String)
  /// The song's own album, by the queue's name.
  case album
  /// The song's artist (its own or its album's), by its id.
  case artist(id: String)
  /// Nothing names the queue: the song's album, as Resume always did.
  case songAlbum

  /// The song on now, as far as the rule needs it.
  public struct Song: Equatable, Sendable {
    public let id: String
    public let albumName: String?
    public let artistID: String?
    public let artistName: String?
    public let albumArtistID: String?
    public let albumArtistName: String?

    public init(
      id: String,
      albumName: String?,
      artistID: String? = nil,
      artistName: String? = nil,
      albumArtistID: String? = nil,
      albumArtistName: String? = nil
    ) {
      self.id = id
      self.albumName = albumName
      self.artistID = artistID
      self.artistName = artistName
      self.albumArtistID = albumArtistID
      self.albumArtistName = albumArtistName
    }
  }

  /// A made-for-you mix: its id, its title (the name its play gives the queue) and its songs.
  public struct Mix: Equatable, Sendable {
    public let id: String
    public let title: String
    public let songIDs: [String]

    public init(id: String, title: String, songIDs: [String]) {
      self.id = id
      self.title = title
      self.songIDs = songIDs
    }
  }

  /// The queue's source, by the rule above. `contextName` is the player's name for the queue;
  /// `playlist` answers the id of one of the person's playlists named `name` that holds the
  /// song `songID` (never the player's own queues), or nil.
  public static func of(
    contextName: String,
    song: Song,
    mixes: [Mix],
    playlist: (_ name: String, _ songID: String) -> String?
  )
    -> ResumeSource {
    let name = contextName
    guard !name.isEmpty, !song.id.isEmpty else { return .songAlbum }
    if let mix = mixes.first(where: { $0.title == name && $0.songIDs.contains(song.id) }) {
      return .mix(id: mix.id)
    }
    if let id = playlist(name, song.id) {
      return .playlist(id: id)
    }
    if let album = song.albumName, !album.isEmpty, album == name {
      return .album
    }
    if let id = song.artistID, !id.isEmpty, song.artistName == name {
      return .artist(id: id)
    }
    if let id = song.albumArtistID, !id.isEmpty, song.albumArtistName == name {
      return .artist(id: id)
    }
    return .songAlbum
  }

  // MARK: Songs added to Up Next

  /// Songs added to Up Next (Play Next, Add to queue) since the queue was started, by the window's
  /// rule (desk/queue-source.ts, `afterAdding`): songs added while the song on is one of the queue's
  /// join that queue, and its name holds while they play; songs added with nothing on, or with a
  /// song on that isn't the queue's, leave the queue with no name until the next start. A Play Next
  /// song added while a mix plays used to name its own record on Resume while it played, then the
  /// mix again (the hostile read, 2026-12-14). The player keeps one, in memory, as the window does,
  /// and starts it afresh with every queue it starts.
  public struct Additions: Equatable, Sendable {
    /// Each song that joined the queue, by the started song it joined through (a song added while
    /// a joined song played joins through that song's own).
    public private(set) var joined: [String: String] = [:]
    /// Songs were added with nothing on, or with a song on that wasn't the queue's.
    public private(set) var isNameless = false

    public init() {}

    /// After `songs` (song ids) were added to Up Next with `playing` on. `playingIsStarted`: the
    /// song on is one of the songs the queue was started with (it plays from the started queue,
    /// not from what was added).
    public mutating func add(_ songs: [String], playing: String?, playingIsStarted: Bool) {
      guard !songs.isEmpty, !isNameless else { return }
      guard let playing, !playing.isEmpty else {
        isNameless = true
        return
      }
      let through: String
      if let joinedThrough = joined[playing] {
        through = joinedThrough
      } else if playingIsStarted {
        through = playing
      } else {
        isNameless = true
        return
      }
      for id in songs where !id.isEmpty && id != through && joined[id] == nil {
        joined[id] = through
      }
    }

    /// The song whose place in the queue names it while `songID` plays: the song itself, the
    /// started song it joined through, or nil when the queue has no name.
    public func namingSong(for songID: String) -> String? {
      if isNameless { return nil }
      return joined[songID] ?? songID
    }
  }

  // MARK: The card

  /// What a Resume card or tile shows: a made-for-you mix by its id, or a record, playlist or
  /// artist by its Home id.
  public enum Card: Equatable, Sendable {
    case mix(id: String)
    case container(id: String)
  }

  /// The card for the song on now, or nil to keep the one the row already holds (`shown`). The
  /// phone's Home and the car's Resume tile ask this one rule, so neither names the song's album
  /// while a mix or a playlist plays.
  ///
  /// - `named`: the queue's source when something names it and the phone holds it (a mix, or a
  ///   playlist, the record or the artist), else nil.
  /// - `songAlbum`: the song's album when the phone holds it, else nil.
  /// - `shownHoldsSong`: whether the row's record, playlist or artist holds the song on now (asked
  ///   only when needed).
  public static func card(
    shown: Card,
    named: Card?,
    songAlbum: Card?,
    shownHoldsSong: @autoclosure () -> Bool
  )
    -> Card? {
    if let named {
      return named == shown ? nil : named
    }
    // Nothing names the queue: the song's album, unless the row's own card already holds the song.
    guard let songAlbum else { return nil }
    if case .mix = shown { return songAlbum }
    return shownHoldsSong() ? nil : songAlbum
  }

  // MARK: Resume's play (ResumePlay)

  /// What a Resume card holds, for its play: a mix by its title (its queue's name) and its songs,
  /// or a record, a playlist or an artist by asking whether a song is one of its songs.
  public enum CardSongs {
    case mix(title: String, songIDs: [String])
    case container(holds: (_ songID: String) -> Bool)
  }

  /// Whether the card holds the song on (`songOn`): one of the mix's songs while the mix's queue
  /// plays, a song of the record, the playlist or the artist, or a song added to Up Next that joined
  /// the card's queue (`additions`), which counts as the started song it joined through. A queue
  /// that lost its name holds nothing added to it.
  public static func holdsSongOn(
    _ songOn: String,
    card: CardSongs,
    queueName: String,
    additions: Additions
  )
    -> Bool {
    let naming = additions.namingSong(for: songOn)
    switch card {
    case let .mix(title, songIDs):
      guard queueName == title, let naming else { return false }
      return songIDs.contains(naming)
    case let .container(holds):
      if holds(songOn) { return true }
      guard let naming, naming != songOn else { return false }
      return holds(naming)
    }
  }

  /// What Resume's play does.
  public enum Play: Equatable, Sendable {
    /// The card holds the song on and it is playing: it carries on where it is.
    case carryOn
    /// The card holds the song on, paused: it plays on, from `fromSecond` when it had begun.
    case playOn(fromSecond: Double?)
    /// The card doesn't hold the song on: the card starts.
    case start
  }

  /// Resume's play: the song on picks up at its place when the card holds it, anything else starts
  /// the card (`progressSeconds`: how far into the song on the player is).
  public static func play(holdsSongOn: Bool, isPlaying: Bool, progressSeconds: Int) -> Play {
    guard holdsSongOn else { return .start }
    if isPlaying { return .carryOn }
    return .playOn(fromSecond: progressSeconds > 0 ? Double(progressSeconds) : nil)
  }

  /// The last thing looked up, kept while it is asked for again by the same key: Resume's card asks
  /// about once a second whether it holds the song on, and a song added to Up Next is answered by
  /// the started song it joined through, which is looked up in the library once per song, not on
  /// every ask. A lookup that finds nothing is asked again next time.
  @MainActor
  public final class LastLookup<Value> {
    private var last: (key: String, value: Value)?

    public init() {}

    /// The value for `key`: the one kept when the key is the same and `isValid` still says yes,
    /// else `lookUp`'s.
    public func value(
      for key: String,
      isValid: (Value) -> Bool = { _ in true },
      lookUp: () -> Value?
    )
      -> Value? {
      if let last, last.key == key, isValid(last.value) { return last.value }
      guard let value = lookUp() else {
        last = nil
        return nil
      }
      last = (key, value)
      return value
    }
  }
}
