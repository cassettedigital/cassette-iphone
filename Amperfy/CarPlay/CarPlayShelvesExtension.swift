//
//  CarPlayShelvesExtension.swift
//  Amperfy
//
//  Copyright (c) 2026 Cassette. All rights reserved.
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

import AmperfyKit
import CarPlay
import CoreData
import Foundation

// MARK: - Driving shelves (founder, 2026-12-19)

/// The shelf tiles waiting on each picture, by the picture's download id.
typealias CarShelfTiles = [String: [(
  element: CPListImageRowItemRowElement,
  entity: AbstractLibraryEntity
)]]

/// While the car limits lists, Albums and Artists are shelves that get you to the record you
/// want in a glance or two: Lately, Most played, Just added, then (Albums) the artists you play
/// most, each with their albums, then the genres you play most (`CarShelves`, AmperfyKit).
/// CarPlay's own Siri row sits above them for everything else. A cover plays; a shelf's name
/// opens it as a list. When the car stops limiting lists the tab turns into the whole library
/// A to Z (`renderBrowseList`, `carListLimitChanged`).
extension CarPlaySceneDelegate {
  /// Songs read from each of the three samples (newest play, most plays, newest arrival). The
  /// phone's Home reads 100; the shelves reach a little deeper, as they are the way in.
  private static let shelfSongSample = 300

  /// Renders `template` as shelves. False when there is nothing to put on a shelf (nothing
  /// played, nothing dated), so the caller shows the list instead.
  @discardableResult
  func renderDrivingShelves(
    _ template: CPListTemplate,
    kind: CarPlayBrowseKind,
    sections: [NSFetchedResultsSectionInfo]
  )
    -> Bool {
    guard let account = activeAccount, kind != .playlists else { return false }
    // Each shelf is one row against the car's driving limit; one row is left for CarPlay's
    // own Siri row in case the car counts it.
    let maxShelves = max(1, carPlayBrowseItemBudget - 1)
    let onPhone = HomeManager.makeOnPhoneCheck(storage: appDelegate.storage)
    let scores = shelfScores(account: account, onPhone: onPhone)

    var albums = [String: Album]()
    var artists = [String: Artist]()
    var entries = [CarShelfEntry]()
    for section in sections {
      for object in section.objects ?? [] {
        if kind == .albums, let mo = object as? AlbumMO {
          let album = Album(managedObject: mo)
          guard !album.id.isEmpty, albums[album.id] == nil else { continue }
          albums[album.id] = album
          let score = scores.albums[album.id]
          entries.append(CarShelfEntry(
            id: album.id,
            name: album.name,
            lastPlayed: score?.lastPlayed,
            playCount: score?.playCount ?? 0,
            added: score?.newestAdded,
            genre: album.genre?.name,
            artistKey: album.artist.map { ListeningShelves.normalizedArtistName($0.name) },
            artistName: album.artist?.name,
            year: album.year
          ))
        } else if kind == .artists, let mo = object as? ArtistMO {
          let artist = Artist(managedObject: mo)
          guard !artist.id.isEmpty, artists[artist.id] == nil else { continue }
          artists[artist.id] = artist
          let score = scores.artists[artist.id]
          entries.append(CarShelfEntry(
            id: artist.id,
            name: artist.name,
            lastPlayed: score?.lastPlayed,
            playCount: score?.playCount ?? 0,
            added: score?.newestAdded,
            genre: artist.genre?.name
          ))
        }
      }
    }

    let shelves = CarShelves.plan(entries, maxShelves: maxShelves)
    guard !shelves.isEmpty else { return false }
    let signature = shelves.map { "\($0.title):\($0.ids.joined(separator: ","))" }
      .joined(separator: "|")
    if session.shownShelves[kind] == signature { return true }

    var artwork = CarShelfTiles()
    let rows: [CPListImageRowItem] = shelves.compactMap { shelf in
      switch kind {
      case .albums:
        return makeAlbumShelf(shelf, items: shelf.ids.compactMap { albums[$0] }, artwork: &artwork)
      case .artists:
        return makeArtistShelf(
          shelf,
          items: shelf.ids.compactMap { artists[$0] },
          artwork: &artwork
        )
      case .playlists:
        return nil
      }
    }
    guard !rows.isEmpty else { return false }
    session.shelfArtwork[kind] = artwork
    session.shownShelves[kind] = signature
    template.updateSections([CPListSection(items: rows, header: nil, sectionIndexTitle: nil)])
    DiagnosticLog.shared.log(.carplay, "CarPlay shelves render", context: [
      "kind": kind.tabTitle,
      "shelves": String(rows.count),
      "budget": String(maxShelves),
      "maxItems": String(CPListTemplate.maximumItemCount),
      "shown": String(template.itemCount),
    ])
    return true
  }

  // MARK: The play history

  private struct ShelfScores {
    var albums = [String: ShelfScore]()
    var artists = [String: ShelfScore]()
  }

  /// The phone's own play history, folded per album and per artist from three samples of the
  /// songs on this phone, as the phone's Home folds it (`HomeManager.scoreContainers`).
  private func shelfScores(account: Account, onPhone: HomeManager.OnPhoneCheck) -> ShelfScores {
    var seen = Set<NSManagedObjectID>()
    var scores = ShelfScores()
    func fold(_ score: inout ShelfScore?, _ song: Song) {
      var entry = score ?? ShelfScore(lastPlayed: nil, playCount: 0, newestAdded: nil)
      if let played = song.lastTimePlayed, entry.lastPlayed.map({ played > $0 }) ?? true {
        entry.lastPlayed = played
      }
      entry.playCount += song.playCount
      if let added = song.addedDate, entry.newestAdded.map({ added > $0 }) ?? true {
        entry.newestAdded = added
      }
      score = entry
    }
    for sortType in [SongElementSortType.lastPlayedDate, .playCount, .addedDate] {
      let fetch = SongsFetchedResultsController(
        coreDataCompanion: appDelegate.storage.main,
        account: account,
        sortType: sortType,
        isGroupedInAlphabeticSections: false,
        fetchLimit: Self.shelfSongSample
      )
      fetch.search(searchText: "", onlyCachedSongs: isOfflineMode, displayFilter: .all)
      for mo in fetch.fetchedObjects ?? [] where seen.insert(mo.objectID).inserted {
        let song = Song(managedObject: mo)
        guard onPhone.contains(song) else { continue }
        if let id = song.album?.id, !id.isEmpty { fold(&scores.albums[id], song) }
        if let id = song.artist?.id, !id.isEmpty { fold(&scores.artists[id], song) }
      }
    }
    return scores
  }

  // MARK: Shelves

  private func makeAlbumShelf(
    _ shelf: CarShelf,
    items: [Album],
    artwork: inout CarShelfTiles
  )
    -> CPListImageRowItem? {
    guard !items.isEmpty else { return nil }
    let isArtistShelf: Bool
    if case .artist = shelf.kind { isArtistShelf = true } else { isArtistShelf = false }
    let elements = items.map { album in
      // an artist's own shelf names the year; the others name the artist
      let year = album.year > 0 ? String(album.year) : nil
      let subtitle = isArtistShelf ? year : album.artist?.name
      return shelfElement(for: album, title: album.name, subtitle: subtitle, artwork: &artwork)
    }
    let row = CPListImageRowItem(text: shelf.title, elements: elements, allowsMultipleLines: false)
    row.listImageRowHandler = { [weak self] _, index, completion in
      guard let self, index >= 0, index < items.count else { completion(); return }
      let album = items[index]
      let playables = onPhonePlayables(of: album, onlyCached: isOfflineMode)
      guard !playables.isEmpty else { completion(); return }
      appDelegate.player.play(context: PlayContext(containable: album, playables: playables))
      displayNowPlaying { completion() }
    }
    row.handler = { [weak self] _, completion in
      guard let self else { completion(); return }
      // an artist's shelf opens their page (Most Played, their albums, Shuffle); the others
      // open the shelf as a list of its albums
      if isArtistShelf, let artist = items.first?.artist,
         let page = makeArtistDetailTemplate(for: artist, onlyCached: isOfflineMode) {
        pushTemplateIfAllowed(page, animated: true)
      } else {
        let rows = items.map { createDetailTemplate(for: $0, onlyCached: isOfflineMode) }
        pushTemplateIfAllowed(
          CPListTemplate(title: shelf.title, sections: [CPListSection(items: rows)]),
          animated: true
        )
      }
      completion()
    }
    return row
  }

  private func makeArtistShelf(
    _ shelf: CarShelf,
    items: [Artist],
    artwork: inout CarShelfTiles
  )
    -> CPListImageRowItem? {
    guard !items.isEmpty else { return nil }
    let elements = items.map { shelfElement(
      for: $0,
      title: $0.name,
      subtitle: nil,
      artwork: &artwork
    ) }
    let row = CPListImageRowItem(text: shelf.title, elements: elements, allowsMultipleLines: false)
    // A circle plays the artist shuffled, as Home's artist circles do.
    row.listImageRowHandler = { [weak self] _, index, completion in
      guard let self, index >= 0, index < items.count else { completion(); return }
      let artist = items[index]
      let playables = onPhonePlayables(of: artist, onlyCached: isOfflineMode)
      guard !playables.isEmpty else { completion(); return }
      appDelegate.player.playShuffled(context: PlayContext(
        containable: artist,
        playables: playables
      ))
      displayNowPlaying { completion() }
    }
    row.handler = { [weak self] _, completion in
      guard let self else { completion(); return }
      let rows = items.map { createDetailTemplate(for: $0, onlyCached: isOfflineMode) }
      pushTemplateIfAllowed(
        CPListTemplate(title: shelf.title, sections: [CPListSection(items: rows)]),
        animated: true
      )
      completion()
    }
    return row
  }

  /// One tile: the entity's picture at the shelf's size (an artist's own photo, else one of
  /// their records, `CarPlayStyle.pictureSource`), its download asked for once, and the tile
  /// noted so the picture is drawn again when the download lands.
  private func shelfElement(
    for entity: AbstractLibraryEntity,
    title: String,
    subtitle: String?,
    artwork: inout CarShelfTiles
  )
    -> CPListImageRowItemRowElement {
    let preference = getPreference(activeAccountInfo).artworkDisplayPreference
    let element = CPListImageRowItemRowElement(
      image: style.artwork(for: entity, artworkDisplayPreference: preference, slot: .shelf),
      title: title,
      subtitle: subtitle
    )
    let source = CarPlayStyle.pictureSource(of: entity)
    if let picture = source.artwork, let accountInfo = picture.account?.info {
      if artwork[picture.uniqueID] == nil {
        appDelegate.getMeta(accountInfo).artworkDownloadManager.download(object: picture)
      }
      artwork[picture.uniqueID, default: []].append((element, entity))
    }
    return element
  }

  /// A cover a shelf tile was waiting for landed: draw those tiles again.
  func refreshShelfArtwork(downloadID: String) {
    let preference = getPreference(activeAccountInfo).artworkDisplayPreference
    for kind in [CarPlayBrowseKind.albums, .artists] {
      for tile in session.shelfArtwork[kind]?[downloadID] ?? [] {
        tile.element.image = style.artwork(
          for: tile.entity,
          artworkDisplayPreference: preference,
          slot: .shelf
        )
      }
    }
  }
}
