//
//  CassetteWidgetFeed.swift
//  Cassette Player iOS fork: the Playing now widget
//
//  Keeps the widget's card (CassetteNowCard) in step with the player: the song on now, or the last
//  one heard, whether it plays, and its cover. The cover is decoded once per record, from the file
//  the hub sent, at the two ladder rungs a small widget can ask for (480 for most phones and cars,
//  800 for the largest), through the same CoverImageStore path the lock screen uses; the widget
//  picks between them by its own drawn size (docs/reference/CASSETTE_IMAGES.md: the screen picks).
//
//  It asks WidgetKit to reload only when the card changes. Apple's daily budget for a widget is
//  "typically ... from 40 to 70 refreshes", but reloads don't count while "the widget's containing
//  app has an active audio ... session" (WidgetKit, Keeping a widget up to date), so a song change
//  during play costs nothing.
//

import AmperfyKit
import Foundation
import os
import UIKit
import WidgetKit

// MARK: - CassetteWidgetFeed

@MainActor
final class CassetteWidgetFeed {
  static let shared = CassetteWidgetFeed()

  /// The rungs written beside each card: a 158 to 170 point widget at 3x needs 480 or 800; a car
  /// draws it bigger at 2x, usually inside 480.
  static let coverRungs = [480, 800]

  private let log = OSLog(subsystem: "Cassette", category: "Widget")
  private var isStarted = false
  /// The app's player and storage, reached only when used (a key tap can arrive before either is
  /// set up, in a launch the tap caused).
  private var app: AppDelegate? { UIApplication.shared.delegate as? AppDelegate }
  private var player: PlayerFacade? { app?.player }
  private var storage: PersistentStorage? { app?.storage }
  private var lastCard: CassetteNowCard?
  /// What the cover files on the shelf were made from (a cover's path and its date, or a station's
  /// picture address), so a track change within one record writes no new files.
  private var coverSource: String?
  /// Whose cover is on the shelf, so a stopped stream keeps its picture and a new one doesn't inherit it.
  private var coverOwner: String?
  private var coverVersion = ""
  private var coverRungsOnShelf = [Int]()
  private var pending: Task<(), Never>?
  private var lastMissingCoverCheck = Date.distantPast

  /// Wires the widget's key. Call once at launch, before anything can run the intent.
  func installKey() {
    PlayingNowKey.toggle = { [weak self] in
      guard let self, let player = player else { return }
      let wasPlaying = player.isPlaying
      player.togglePlayPause()
      // The intent's return reloads the widget, so the card must already say what happened.
      await write(isPlaying: !wasPlaying)
    }
  }

  /// Starts listening to the player. Safe to call more than once.
  func start() {
    guard !isStarted else { return }
    isStarted = true
    player?.addNotifier(notifier: self)
    schedule()
  }

  private func schedule(delay: Duration = .milliseconds(300)) {
    pending?.cancel()
    pending = Task { @MainActor [weak self] in
      try? await Task.sleep(for: delay)
      guard !Task.isCancelled else { return }
      await self?.write(isPlaying: nil)
    }
  }

  /// Writes the card for what's on now; `isPlaying` overrides the player's own word when the caller
  /// knows better (the key, which reloads before the player has caught up).
  private func write(isPlaying: Bool?) async {
    guard let player, let folder = CassetteWidgetShelf.folder else { return }
    guard let playable = player.currentlyPlaying else {
      // Stopped with nothing loaded: keep the last song, paused, so the key picks it up.
      if var card = CassetteWidgetShelf.readCard() ?? lastCard, card.isPlaying {
        card.isPlaying = false
        save(card)
      }
      return
    }

    var title = playable.title
    var artist = playable.creatorName
    if playable.isRadio, let live = player.currentRadioNowPlaying, !live.isEmpty {
      title = live.title
      artist = live.artist
    }

    await refreshCover(for: playable, folder: folder)

    let card = CassetteNowCard(
      title: title,
      artist: artist,
      isPlaying: isPlaying ?? player.isPlaying,
      isLive: playable.isRadio,
      coverRungs: coverRungsOnShelf,
      coverVersion: coverVersion
    )
    save(card)
  }

  private func save(_ card: CassetteNowCard) {
    guard card != lastCard, let url = CassetteWidgetShelf.cardURL else { return }
    do {
      let data = try JSONEncoder().encode(card)
      try data.write(
        to: url,
        options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
      )
      lastCard = card
      WidgetCenter.shared.reloadTimelines(ofKind: CassetteWidgetShelf.playingNowKind)
    } catch {
      os_log(
        "Widget card not written: %{public}@",
        log: log,
        type: .error,
        error.localizedDescription
      )
    }
  }

  // MARK: Cover

  private func refreshCover(for playable: AbstractPlayable, folder: URL) async {
    let source: CoverSource
    if playable.isRadio {
      guard let picture = player?.currentRadioArtwork,
            let address = player?.currentRadioLive?.artworkURL
      else {
        // A stopped stream, or a gap between songs, lets go of the live picture: keep the last one
        // while it is the same station.
        if coverOwner != playable.id { clearCover() }
        return
      }
      source = .picture(picture, key: "radio|\(address)")
    } else {
      guard let account = playable.account?.info, let storage else { return clearCover() }
      let setting = storage.settings.accounts.getSetting(account).read
      guard let full = playable.imagePath(setting: setting.artworkDisplayPreference) else {
        return clearCover()
      }
      let date = (
        try? FileManager.default
          .attributesOfItem(atPath: full)[.modificationDate] as? Date
      )?
        .timeIntervalSince1970 ?? 0
      source = .file(full, key: "\(full)|\(Int(date))")
    }
    guard source.key != coverSource else { return }

    let version = Self.shortHash(source.key)
    let rungs = Self.coverRungs
    let written: [Int] = await Task.detached(priority: .utility) {
      try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      var done = [Int]()
      for rung in rungs {
        guard let url = CassetteWidgetShelf.coverURL(rung: rung, version: version) else { continue }
        let image: UIImage?
        switch source {
        case let .file(full, _):
          let key = CoverImageStore.decodeKey(forFullPath: full, rung: rung)
          image = CoverImageStore.downsampledImage(atPath: key.path, maxPixel: key.maxPixel)
        case let .picture(picture, _):
          image = Self.fitted(picture, maxPixel: rung)
        }
        guard let data = image?.jpegData(compressionQuality: 0.9) else { continue }
        do {
          try data.write(
            to: url,
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
          )
          done.append(rung)
        } catch {}
      }
      // Only the current record's covers stay on the shelf.
      let keep = Set(
        rungs
          .compactMap { CassetteWidgetShelf.coverURL(rung: $0, version: version)?.lastPathComponent
          }
      )
      let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
      for name in names where name.hasPrefix("cover-") && !keep.contains(name) {
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
      }
      return done
    }.value

    coverSource = written.isEmpty ? nil : source.key
    coverOwner = written.isEmpty ? nil : playable.id
    coverVersion = version
    coverRungsOnShelf = written
  }

  private func clearCover() {
    coverSource = nil
    coverOwner = nil
    coverRungsOnShelf = []
  }

  private enum CoverSource: @unchecked Sendable {
    case file(String, key: String)
    case picture(UIImage, key: String)

    var key: String {
      switch self {
      case let .file(_, key), let .picture(_, key): key
      }
    }
  }

  /// A station's picture, at most `maxPixel` on its longest side (it arrives at whatever size the
  /// station serves; nothing is ever enlarged).
  nonisolated private static func fitted(_ image: UIImage, maxPixel: Int) -> UIImage {
    let longest = max(image.size.width * image.scale, image.size.height * image.scale)
    guard longest > CGFloat(maxPixel) else { return image }
    let ratio = CGFloat(maxPixel) / longest
    let size = CGSize(
      width: (image.size.width * image.scale * ratio).rounded(),
      height: (image.size.height * image.scale * ratio).rounded()
    )
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    return UIGraphicsImageRenderer(size: size, format: format).image { _ in
      image.draw(in: CGRect(origin: .zero, size: size))
    }
  }

  /// FNV-1a, stable across launches (String.hashValue is not).
  private static func shortHash(_ text: String) -> String {
    var hash: UInt64 = 0xCBF2_9CE4_8422_2325
    for byte in text.utf8 {
      hash ^= UInt64(byte)
      hash = hash &* 0x0000_0100_0000_01B3
    }
    return String(hash, radix: 36)
  }
}

// MARK: MusicPlayable

extension CassetteWidgetFeed: MusicPlayable {
  func didStartPlayingFromBeginning() {}
  func didStartPlaying() { schedule() }
  func didPause() { schedule() }
  func didStopPlaying() { schedule() }

  func didElapsedTimeChange() {
    // A cover that was still on its way when the song started: look again every few seconds.
    guard coverRungsOnShelf.isEmpty, player?.currentlyPlaying != nil,
          Date().timeIntervalSince(lastMissingCoverCheck) > 5
    else { return }
    lastMissingCoverCheck = Date()
    schedule(delay: .zero)
  }

  func didPlaylistChange() { schedule() }
  func didArtworkChange() { schedule() }
  func didNowPlayingInfoChange() { schedule() }
  func didShuffleChange() {}
  func didRepeatChange() {}
  func didPlaybackRateChange() {}
}
