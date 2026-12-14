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
}
