//
//  IntentManager.swift
//  Amperfy
//
//  Created by Maximilian Bauer on 06.06.22.
//  Copyright (c) 2022 Maximilian Bauer. All rights reserved.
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
import Foundation
import Ifrit
import Intents
import OSLog

extension RepeatMode {
  static func fromIntent(type: RepeatTypeAppEnum) -> RepeatMode {
    switch type {
    case .single:
      return .single
    case .all:
      return .all
    case .off:
      return .off
    }
  }
}

extension PlayerMode {
  static func fromIntent(type: PlaybackModeAppEnum) -> PlayerMode {
    switch type {
    case .music:
      return .music
    case .podcast:
      return .podcast
    }
  }
}

extension PlayableContainerTypeAppEnum {
  public static func from(string: String) -> PlayableContainerTypeAppEnum? {
    switch string {
    case "artist":
      return .artist
    case "song":
      return .song
    case "podcastEpisode":
      return .podcastEpisode
    case "playlist":
      return .playlist
    case "album":
      return .album
    case "genre":
      return .genre
    case "podcast":
      return .podcast
    default:
      return nil
    }
  }

  public static var allCasesDescription: String {
    "artist, song, podcastEpisode, playlist, album, genre, podcast"
  }
}

// MARK: - AmperfyAppIntentError

enum AmperfyAppIntentError: Error, LocalizedError {
  case notFound
  case accountNotValid
  case changesOnlyInOnlineMode
  case noItemIsPlaying
  case serverSyncFailed

  var errorDescription: String? {
    switch self {
    case .notFound:
      return "I couldn’t find an element with the provided information."
    case .accountNotValid:
      return "The provided account is not valid."
    case .changesOnlyInOnlineMode:
      return "Can only be changed in online mode."
    case .noItemIsPlaying:
      return "There is currently no item playing."
    case .serverSyncFailed:
      return "Changes could not be send to server."
    }
  }

  var failureReason: String? {
    errorDescription
  }
}

// MARK: - IntentManager

@MainActor
public class IntentManager {
  private let storage: PersistentStorage
  private let getLibrarySyncerCB: GetLibrarySyncerCallback
  private let getPlayableDownloadManagerCB: GetPlayableDownloadManagerCallback
  private let library: LibraryStorage
  private let getActiveAccountCallback: GetActiveAccountCallback
  private let player: PlayerFacade
  private let networkMonitor: NetworkMonitorFacade
  private let eventLogger: EventLogger
  private var lastResult: AmperfyMediaIntentItemResult?

  init(
    storage: PersistentStorage,
    getLibrarySyncerCB: @escaping GetLibrarySyncerCallback,
    getPlayableDownloadManagerCB: @escaping GetPlayableDownloadManagerCallback,
    library: LibraryStorage,
    getActiveAccountCallback: @escaping GetActiveAccountCallback,
    player: PlayerFacade,
    networkMonitor: NetworkMonitorFacade,
    eventLogger: EventLogger
  ) {
    self.storage = storage
    self.getLibrarySyncerCB = getLibrarySyncerCB
    self.getPlayableDownloadManagerCB = getPlayableDownloadManagerCB
    self.library = library
    self.getActiveAccountCallback = getActiveAccountCallback
    self.player = player
    self.networkMonitor = networkMonitor
    self.eventLogger = eventLogger
  }

  public lazy var log = {
    OSLog(subsystem: "Amperfy", category: "IntentManager")
  }()

  @MainActor
  public struct AmperfyMediaIntentItemResult {
    var playableContainer: PlayableContainable?
    var playableElements: [AbstractPlayable]?
    var item: INMediaItem
  }

  public func handleIncomingPlayMediaIntent(playMediaIntent: INPlayMediaIntent)
    -> AmperfyMediaIntentItemResult? {
    guard let account = getActiveAccountCallback() else {
      eventLogger.info(topic: "Siri Play Media Intent", message: "Error: not yet logged in")
      return nil
    }
    // intent interpretion is only working if media search is provided
    guard let mediaSearch = playMediaIntent.mediaSearch else {
      eventLogger.debug(topic: "Siri Play Media Intent", message: "Error: No media search provided")
      return nil
    }

    eventLogger.debug(
      topic: "Siri Play Media Intent",
      message: "Request details:\n \(playMediaIntent.description)\n\(mediaSearch.description)"
    )

    var result: AmperfyMediaIntentItemResult?
    let playableContainerType = PlayableContainerTypeAppEnum
      .fromINMediaItemType(type: mediaSearch.mediaType)
    if playableContainerType != nil ||
      mediaSearch.mediaType == .music {
      // media type is provided by user
      // "play music" => mediaType: 18
      // "play podcasts" => mediaType: 6
      // "play song <blub> by <artist>" => mediaType: 1; mediaName: blub; artistNames: artist
      // "play song <blub>" => mediaType: 1; mediaName: blub; artistNames: -
      // "play album <blub>" => mediaType: 2; mediaName: blub; artistNames: -
      // "play artist <blub>" => mediaType: 3; mediaName: blub; artistNames: -
      // "play <Rock>" => mediaType: 4; mediaName: -; artistNames: -; genreNames: Rock
      // "play playlist <blub>" => mediaType: 5; mediaName: blub; artistNames: -
      // "play podcast <blub>" => mediaType: 6; mediaName: blub; artistNames: -
      // "play radio <blub>" => mediaType: 16; mediaName: blub; artistNames: -
      if mediaSearch.mediaType == .music {
        os_log("Play Music", log: self.log, type: .info)
        // cassette (CarPlay, 2026-12-19): only songs on this phone (OneTapPlay's rule); the
        // random pick is made among them, so "play music" never queues a song that isn't here.
        let playableElements: [AbstractPlayable] = Array(OneTapPlay.playables(library.getRandomSongs(
          for: account,
          count: Int.max,
          onlyCached: storage.settings.user.isOfflineMode
        ))[randomPick: Self.randomSongCount])
        result = AmperfyMediaIntentItemResult(
          playableElements: playableElements,
          item: INMediaItem(
            identifier: nil,
            title: "Random Songs",
            type: INMediaItemType.music,
            artwork: nil
          )
        )
      } else if mediaSearch.mediaType == .podcastShow ||
        mediaSearch.mediaType == .podcastEpisode ||
        mediaSearch.mediaType == .podcastStation ||
        mediaSearch.mediaType == .podcastPlaylist {
        os_log("Play Podcasts", log: self.log, type: .info)
        let playableElements = library.getNewestPodcastEpisode(for: account, count: 1)
        if !playableElements.isEmpty {
          result = AmperfyMediaIntentItemResult(
            playableElements: playableElements,
            item: INMediaItem(
              identifier: nil,
              title: playableElements[0].title,
              type: INMediaItemType.podcastEpisode,
              artwork: nil,
              artist: playableElements[0].creatorName
            )
          )
        }
      } else if mediaSearch.mediaName == nil,
                mediaSearch.mediaType == .musicStation || mediaSearch.mediaType == .radioStation ||
                mediaSearch.mediaType == .station {
        os_log("Play random Radio", log: self.log, type: .info)
        let randomRadio = library.getRadios(for: account).randomElement()
        if let randomRadio {
          result = AmperfyMediaIntentItemResult(
            playableElements: [randomRadio],
            item: INMediaItem(
              identifier: nil,
              title: "Random radio \(randomRadio.title)",
              type: INMediaItemType.radioStation,
              artwork: nil,
              artist: nil
            )
          )
        }
      } else if let mediaName = mediaSearch.mediaName {
        os_log(
          "Search explicitly in %ss: <%s>",
          log: self.log,
          type: .info,
          playableContainerType?.description ?? "unknown",
          mediaName
        )
        if let playableContainer = getPlayableContainer(
          searchTerm: mediaName,
          searchCategory: playableContainerType,
          account: account
        ) {
          result = AmperfyMediaIntentItemResult(
            playableContainer: playableContainer,
            item: INMediaItem(
              identifier: nil,
              title: playableContainer.name,
              type: mediaSearch.mediaType,
              artwork: nil,
              artist: playableContainer.subsubtitle
            )
          )
        }
      } else if let genres = mediaSearch.genreNames {
        os_log(
          "Search explicitly in genres: <%s>",
          log: self.log,
          type: .info,
          genres.joined(separator: ", ")
        )
        for genre in genres {
          guard result == nil else { break }
          os_log("Search explicitly in genre: <%s>", log: self.log, type: .info, genre)
          if let playableContainer = getPlayableContainer(
            searchTerm: genre,
            searchCategory: .genre,
            account: account
          ) {
            result = AmperfyMediaIntentItemResult(
              playableContainer: playableContainer,
              item: INMediaItem(
                identifier: nil,
                title: genre,
                type: INMediaItemType.genre,
                artwork: nil
              )
            )
          }
        }
      }
    } else {
      // Do a full search due to missing media type
      if let mediaName = mediaSearch.mediaName {
        // "play <title>" => mediaType: 0; mediaName: title; artistNames: -
        // "play <title> by <artist>" => mediaType: 0; mediaName: title; artistNames: artist
        if let artistName = mediaSearch.artistName {
          os_log(
            "Search implicitly in songs: <%s> - <%s>",
            log: self.log,
            type: .info,
            artistName,
            mediaName
          )
          if let playableContainer = getSong(
            account: account,
            songName: mediaName,
            artistName: artistName
          ) {
            result = AmperfyMediaIntentItemResult(
              playableContainer: playableContainer,
              item: INMediaItem(
                identifier: nil,
                title: playableContainer.name,
                type: INMediaItemType.song,
                artwork: nil,
                artist: playableContainer.subtitle
              )
            )
          }
        }
        if result == nil {
          // cassette (CarPlay, 2026-12-19): the best match across every kind, the open
          // CarPlay tab's kind first, only among what is on this phone.
          result = implicitMatch(mediaName, account: account)
        }
      } else if let genres = mediaSearch.genreNames {
        os_log(
          "Search implicitly in genres: <%s>",
          log: self.log,
          type: .info,
          genres.joined(separator: ", ")
        )
        for genre in genres {
          guard result == nil else { break }
          os_log("Search implicitly in genre: <%s>", log: self.log, type: .info, genre)
          if let playableContainer = getPlayableContainer(
            searchTerm: genre,
            searchCategory: .genre,
            account: account
          ) {
            result = AmperfyMediaIntentItemResult(
              playableContainer: playableContainer,
              item: INMediaItem(
                identifier: nil,
                title: playableContainer.name,
                type: INMediaItemType.genre,
                artwork: nil
              )
            )
          }
        }
      }
    }
    if let result = result {
      var playableDetailString = "-"
      if let playableContainer = result.playableContainer {
        playableDetailString = String(describing: playableContainer)
        playableDetailString += ": " + playableContainer.name
        if let subtitle = playableContainer.subtitle {
          playableDetailString += " - " + subtitle
        }
        if let subsubtitle = playableContainer.subsubtitle {
          playableDetailString += " - " + subsubtitle
        }
      }
      eventLogger.debug(
        topic: "Siri Play Media Intent",
        message: "Response:\n\(result.item.description)\nLibrary Element: \(playableDetailString)\nShuffle/Random Items Count: \(result.playableElements?.count ?? 0)"
      )
    } else {
      os_log("No playable container found", log: self.log, type: .info)
      eventLogger.debug(topic: "Siri Play Media Intent", message: "Response: No media found")
    }
    lastResult = result
    return result
  }

  func getAccount(fromIntent accountIntent: AccountAppEntity?) -> Account? {
    if let accountIntentId = accountIntent?.id,
       let account = library.getAccount(ident: accountIntentId) {
      return account
    }
    return getActiveAccountCallback()
  }

  func getPlayableContainer(
    searchTerm: String,
    searchCategory: PlayableContainerTypeAppEnum?,
    account: Account
  )
    -> PlayableContainable? {
    guard let searchCategory else { return nil }
    return bestMatch(searchTerm, in: searchCategory, account: account)?.item
  }

  /// Songs "play music" queues.
  static let randomSongCount = 100

  /// The kinds a bare name ("play Kid A") is looked for in, in the order a tie goes.
  static let implicitCategories: [PlayableContainerTypeAppEnum] = [
    .playlist, .artist, .podcast, .album, .song, .radio, .podcastEpisode,
  ]

  /// How much closer another kind's match has to be before it wins over the open CarPlay
  /// tab's kind (Fuse scores run from 0, exact, to 1).
  static let focusAllowance = 0.1

  /// cassette (CarPlay, 2026-12-19): a bare name goes to the best match among every kind, not
  /// to the first kind with any match at all (a loose playlist match used to beat the album
  /// that was asked for). The open CarPlay tab's kind (`CarPlaySiriFocus`) is looked at first
  /// and wins unless another kind matches clearly better.
  private func implicitMatch(_ mediaName: String, account: Account) -> AmperfyMediaIntentItemResult? {
    let focus = CarPlaySiriFocus.category
    var order = Self.implicitCategories
    if let focus, let index = order.firstIndex(of: focus) {
      order.remove(at: index)
      order.insert(focus, at: 0)
    }
    var best: (item: PlayableContainable, score: Double, category: PlayableContainerTypeAppEnum)?
    var focused: (item: PlayableContainable, score: Double)?
    for category in order {
      guard let match = bestMatch(mediaName, in: category, account: account) else { continue }
      if category == focus { focused = match }
      if best == nil || match.score < best!.score {
        best = (match.item, match.score, category)
      }
    }
    os_log(
      "Search implicitly: <%s> best %s, focus %s",
      log: self.log,
      type: .info,
      mediaName,
      best?.category.description ?? "none",
      focus?.description ?? "none"
    )
    let pick: (item: PlayableContainable, category: PlayableContainerTypeAppEnum)
    if let focused, let focus, focused.score <= (best?.score ?? 1) + Self.focusAllowance {
      pick = (focused.item, focus)
    } else if let best {
      pick = (best.item, best.category)
    } else {
      return nil
    }
    return AmperfyMediaIntentItemResult(
      playableContainer: pick.item,
      item: INMediaItem(
        identifier: nil,
        title: pick.item.name,
        type: pick.category.mediaItemType,
        artwork: nil,
        artist: pick.category == .song || pick.category == .podcastEpisode ? pick.item.subtitle : nil
      )
    )
  }

  /// The closest match for `searchTerm` among one kind, with its score. In on-device mode only
  /// what is on this phone is looked at (OneTapPlay's rule), so Siri never picks a record that
  /// has nothing here to play.
  private func bestMatch(
    _ searchTerm: String,
    in searchCategory: PlayableContainerTypeAppEnum,
    account: Account
  )
    -> (item: PlayableContainable, score: Double)? {
    let onPhone = HomeManager.makeOnPhoneCheck(storage: storage)
    let candidates: [PlayableContainable]
    switch searchCategory {
    case .song:
      candidates = library.getSongs(for: account).filter { onPhone.contains($0) }
    case .artist:
      candidates = library.getArtists(for: account).filter { onPhone($0) }
    case .podcastEpisode:
      candidates = library.getPodcastEpisodes(for: account)
    case .playlist:
      candidates = library.getPlaylists(for: account).filter { onPhone($0) }
    case .album:
      candidates = library.getAlbums(for: account).filter { onPhone($0) }
    case .genre:
      candidates = library.getGenres(for: account)
    case .podcast:
      candidates = library.getPodcasts(for: account)
    case .radio:
      candidates = library.getRadios(for: account)
    }
    return FuzzySearcher.findBestMatchWithScore(in: candidates, search: searchTerm)
  }

  private func getSong(
    account: Account,
    songName: String,
    artistName: String
  )
    -> PlayableContainable? {
    let onPhone = HomeManager.makeOnPhoneCheck(storage: storage)
    let foundPlayables = FuzzySearcher.findBestMatch(
      in: library.getSongs(for: account).filter { onPhone.contains($0) },
      search: songName
    )
    let foundSongs = foundPlayables.compactMap { $0 as? Song }
    let artists = foundSongs.compactMap { $0.artist }
    let matchingArtistsRaw = FuzzySearcher.findBestMatch(in: artists, search: artistName)
    let matchingArtists = matchingArtistsRaw.compactMap { $0 as? Artist }
    let foundSong = foundSongs.lazy
      .filter { song in matchingArtists.contains(where: { artist in song.artist == artist }) }.first
    return foundSong
  }

  func getPlayableContainer(
    account: Account,
    id: String,
    libraryElementType: PlayableContainerTypeAppEnum
  )
    -> PlayableContainable? {
    var playableContainer: PlayableContainable?

    switch libraryElementType {
    case .song:
      playableContainer = library.getSong(for: account, id: id)
    case .artist:
      switch account.apiType.asServerApiType {
      case .ampache:
        playableContainer = library.getArtist(for: account, id: id)
      case .subsonic:
        playableContainer = library.getArtist(for: account, id: id)
        if playableContainer == nil {
          playableContainer = library.getArtistLocal(for: account, name: id)
        }
      case .none:
        break // do nothing
      }
    case .podcastEpisode:
      playableContainer = library.getPodcastEpisode(for: account, id: id)
    case .playlist:
      playableContainer = library.getPlaylist(for: account, id: id)
    case .album:
      playableContainer = library.getAlbum(for: account, id: id, isDetailFaultResolution: false)
    case .genre:
      switch account.apiType.asServerApiType {
      case .ampache:
        playableContainer = library.getGenre(for: account, id: id)
      case .subsonic:
        playableContainer = library.getGenre(for: account, name: id)
      case .none:
        break // do nothing
      }
    case .podcast:
      playableContainer = library.getPodcast(for: account, id: id)
    case .radio:
      playableContainer = library.getRadio(for: account, id: id)
    }
    return playableContainer
  }

  @MainActor
  public func playLastResult(
    shuffleOption: Bool,
    repeatOption: RepeatMode
  ) async
    -> Bool {
    guard let lastResult = lastResult else { return false }
    self.lastResult = nil

    if let playableContainer = lastResult.playableContainer {
      os_log(
        "Play container <%s> (shuffle: %s, repeat: %s)",
        log: self.log,
        type: .info,
        playableContainer.name,
        shuffleOption.description,
        repeatOption.description
      )
      return await play(
        container: playableContainer,
        shuffleOption: shuffleOption,
        repeatOption: repeatOption
      )
    } else if let playableElements = lastResult.playableElements {
      os_log(
        "Play Music (shuffle: %s, repeat: %s)",
        log: self.log,
        type: .info,
        shuffleOption.description,
        repeatOption.description
      )
      return play(
        context: PlayContext(name: "Siri Intent", playables: playableElements),
        shuffleOption: shuffleOption,
        repeatOption: repeatOption
      )
    } else {
      return false
    }
  }

  @MainActor
  func play(
    container: PlayableContainable?,
    shuffleOption: Bool,
    repeatOption: RepeatMode
  ) async
    -> Bool {
    guard let container = container else { return false }
    do {
      if let containerPlaylist = container as? Playlist,
         let accountInfo = containerPlaylist.account?.info {
        if storage.settings.user.isOnlineMode, networkMonitor.isWifiOrEthernet {
          os_log(
            "Fetch playlist start: %s",
            log: self.log,
            type: .info,
            container.name
          )
          let librarySyncer = getLibrarySyncerCB(accountInfo)
          let playableDownloadManager = getPlayableDownloadManagerCB(accountInfo)
          try await container.fetch(
            storage: storage,
            librarySyncer: librarySyncer,
            playableDownloadManager: playableDownloadManager
          )
          os_log(
            "Fetch playlist done: %s",
            log: self.log,
            type: .info,
            container.name
          )
        } else {
          os_log(
            "No fetch for playlist needed: %s",
            log: self.log,
            type: .info,
            container.name
          )
        }
      } else {
        os_log(
          "No fetch required for: %s",
          log: self.log,
          type: .info,
          container.name
        )
      }
    } catch {
      // do nothing
    }
    // cassette (CarPlay, 2026-12-19): only the songs of it on this phone (OneTapPlay's rule),
    // as every other tap-to-play does; nothing here means nothing plays.
    let playables = OneTapPlay.playables(of: container)
    guard !playables.isEmpty else { return false }
    return play(
      context: PlayContext(containable: container, playables: playables),
      shuffleOption: shuffleOption,
      repeatOption: repeatOption
    )
  }

  func play(context: PlayContext, shuffleOption: Bool, repeatOption: RepeatMode) -> Bool {
    if shuffleOption {
      player.playShuffled(context: context)
    } else {
      player.play(context: context)
    }
    player.setRepeatMode(repeatOption)
    return true
  }
}

// MARK: - SiriVocabulary

/// cassette (CarPlay, 2026-12-19): the names Siri is taught so it hears them right, said
/// through CarPlay's Siri row or anywhere else: the artists on this phone and the playlists
/// with a song here, most played first. Apple lets an app teach artist names and playlist
/// titles (`INVocabularyStringType`), not album titles. Replaces what was taught before.
@MainActor
enum SiriVocabulary {
  static let artistLimit = 1000
  static let playlistLimit = 200

  static func teach(library: LibraryStorage, storage: PersistentStorage, account: Account) {
    let onPhone = HomeManager.makeOnPhoneCheck(storage: storage)
    let artists = library.getArtists(for: account)
      .filter { onPhone($0) && !$0.name.isEmpty }
      .sorted { $0.playCount != $1.playCount ? $0.playCount > $1.playCount : $0.name < $1.name }
      .prefix(artistLimit)
      .map(\.name)
    let playlists = library.getPlaylists(for: account)
      .filter { onPhone($0) && !$0.name.isEmpty }
      .prefix(playlistLimit)
      .map(\.name)
    let vocabulary = INVocabulary.shared()
    vocabulary.setVocabularyStrings(NSOrderedSet(array: Array(artists)), of: .mediaMusicArtistName)
    vocabulary.setVocabularyStrings(NSOrderedSet(array: Array(playlists)), of: .mediaPlaylistTitle)
  }
}

// MARK: - CarPlaySiriFocus

/// cassette (CarPlay, 2026-12-19): the kind the open CarPlay tab is about (albums on Albums,
/// artists on Artists, playlists on Playlists; none on Home), so a bare name said through
/// CarPlay's Siri row looks there first. Set by the CarPlay scene as tabs appear, cleared when
/// the car goes.
@MainActor
enum CarPlaySiriFocus {
  static var category: PlayableContainerTypeAppEnum?
}

extension PlayableContainerTypeAppEnum {
  /// What Siri is told it is playing.
  var mediaItemType: INMediaItemType {
    switch self {
    case .artist: return .artist
    case .song: return .song
    case .podcastEpisode: return .podcastEpisode
    case .playlist: return .playlist
    case .album: return .album
    case .genre: return .genre
    case .podcast: return .podcastShow
    case .radio: return .radioStation
    }
  }

  public var description: String {
    switch self {
    case .artist:
      return "artist"
    case .song:
      return "song"
    case .podcastEpisode:
      return "podcastEpisode"
    case .playlist:
      return "playlist"
    case .album:
      return "album"
    case .genre:
      return "genre"
    case .podcast:
      return "podcast"
    case .radio:
      return "radio"
    }
  }
}

extension PlayableContainerTypeAppEnum {
  static public func fromINMediaItemType(type: INMediaItemType) -> PlayableContainerTypeAppEnum? {
    switch type {
    case .unknown:
      return nil
    case .song:
      return .song
    case .album:
      return .album
    case .artist:
      return .artist
    case .genre:
      return .genre
    case .playlist:
      return .playlist
    case .podcastShow:
      return .podcast
    case .podcastEpisode:
      return .podcastEpisode
    case .podcastPlaylist:
      return .podcast
    case .musicStation:
      return .radio
    case .audioBook:
      return nil
    case .movie:
      return nil
    case .tvShow:
      return nil
    case .tvShowEpisode:
      return nil
    case .musicVideo:
      return nil
    case .podcastStation:
      return .podcast
    case .radioStation:
      return .radio
    case .station:
      return .radio
    case .music:
      return nil
    case .algorithmicRadioStation:
      return nil
    case .news:
      return nil
    @unknown default:
      return nil
    }
  }
}
