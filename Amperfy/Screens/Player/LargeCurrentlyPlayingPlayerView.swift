//
//  LargeCurrentlyPlayingPlayerView.swift
//  Amperfy
//
//  Created by Maximilian Bauer on 07.02.24.
//  Copyright (c) 2024 Maximilian Bauer. All rights reserved.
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
import MarqueeLabel
import MediaPlayer
import UIKit

import SwiftUI

// MARK: - LargeDisplayElement

enum LargeDisplayElement {
  case artwork
  case lyrics
  case visualizer
}

// MARK: - AudioAnalyzerView

struct AudioAnalyzerView: View {
  @EnvironmentObject
  var audioAnalyzer: AudioAnalyzer
  let visualizerType: VisualizerType

  var body: some View {
    Group {
      switch visualizerType {
      case .waveform:
        WaveformView(
          magnitudes: audioAnalyzer.magnitudes,
          rms: audioAnalyzer.rms
        )
      case .spectrumBars:
        SpectrumBarsView(
          magnitudes: audioAnalyzer.magnitudes,
          barCount: 32
        )
      case .generativeArt:
        GenerativeArtView(
          magnitudes: audioAnalyzer.magnitudes,
          rms: audioAnalyzer.rms
        )
      case .ring:
        AmplitudeSpectrumView(
          shapeType: .ring,
          magnitudes: audioAnalyzer.magnitudes,
          range: 0 ..< 75,
          rms: audioAnalyzer.rms
        )
      }
    }
    .padding()
  }
}

// MARK: - AudioAnalyzerWrapperView

struct AudioAnalyzerWrapperView: View {
  let visualizerType: VisualizerType

  var body: some View {
    VStack {
      AudioAnalyzerView(visualizerType: visualizerType)
        .environmentObject(appDelegate.player.audioAnalyzer)
    }
  }
}

// MARK: - SwiftUIContentView

class SwiftUIContentView: UIView {
  var hostingController: UIHostingController<AudioAnalyzerWrapperView>?

  public func setupSwiftUIView(
    parentVC: UIViewController,
    parentView: UIView,
    visualizerType: VisualizerType
  ) {
    let swiftUIView = AudioAnalyzerWrapperView(visualizerType: visualizerType)
    let hostingController = UIHostingController(rootView: swiftUIView)
    self.hostingController = hostingController

    parentVC.addChild(hostingController)
    parentView.addSubview(hostingController.view)

    hostingController.view.frame = parentView.frame
    hostingController.view.backgroundColor = .clear

    hostingController.view.translatesAutoresizingMaskIntoConstraints = false
    hostingController.didMove(toParent: parentVC)
  }

  public func updateVisualizerType(_ visualizerType: VisualizerType) {
    hostingController?.rootView = AudioAnalyzerWrapperView(visualizerType: visualizerType)
  }
}

// MARK: - LargeCurrentlyPlayingPlayerView

class LargeCurrentlyPlayingPlayerView: UIView, UIGestureRecognizerDelegate {
  static let rowHeight: CGFloat = 94.0
  static private let margin = UIEdgeInsets(
    top: 0,
    left: UIView.defaultMarginX,
    bottom: 20,
    right: UIView.defaultMarginX
  )

  private var rootView: PopupPlayerVC?
  private var lyricsView: LyricsView?
  private var visualizerHostingView: SwiftUIContentView?
  private var displayElement: LargeDisplayElement = .artwork
  // cassette Patch 054 (Phase I): popup rating view removed. The rating
  // data model is preserved (SongMO.rating + isShowRating user setting);
  // EntityPreviewVC retains the context-menu rating action as the
  // read/write surface.

  @IBOutlet
  weak var upperContainerView: UIView!
  @IBOutlet
  weak var artworkImage: LibraryEntityImage!
  @IBOutlet
  weak var detailsContainer: UIView!
  @IBOutlet
  weak var titleLabel: MarqueeLabel!
  @IBOutlet
  weak var albumLabel: MarqueeLabel!
  @IBOutlet
  weak var albumButton: UIButton!
  @IBOutlet
  weak var albumContainerView: UIView!
  @IBOutlet
  weak var artistLabel: MarqueeLabel!
  @IBOutlet
  weak var favoriteButton: UIButton!
  @IBOutlet
  weak var optionsButton: UIButton!
  /// Round Save: the bookmark in the title row.
  private var saveKey: NowPlayingSaveKey?
  /// cassette (board #1840, round 2): the kit's picture-busy look over the cover while the computer
  /// finds this song's lyrics, the key that brings the words back to the song, and a few words said in
  /// the artist's line when none came.
  private let coverBusy = CassettePictureBusyView()
  private let followKey = UIButton(type: .system)
  private var lyricsWorkingFor: String?
  private var saying: (songId: String, words: String)?

  required init?(coder aDecoder: NSCoder) {
    super.init(coder: aDecoder)
    self.layoutMargins = Self.margin
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    // Force a layout to prevent wrong size on first appearance on macOS
    upperContainerView.layoutIfNeeded()

    lyricsView?.frame = upperContainerView.bounds
    visualizerHostingView?.hostingController?.view.frame = upperContainerView.bounds
  }

  func prepare(toWorkOnRootView: PopupPlayerVC?) {
    rootView = toWorkOnRootView
    // cassette round Save (2026-12-05): the old heart slot, left of the ···, is the bookmark. It
    // saves the song you're hearing, or on a station the song on air. The per-track overflow
    // (optionsButton) stays in this row, and Share Song… lives inside it (CASSETTE_SHARING.md).
    saveKey = NowPlayingSaveKey(adopting: favoriteButton, player: appDelegate.player)
    saveKey?.onOpenSaved = { [weak self] in self?.rootView?.openSaved() }
    titleLabel.applyAmperfyStyle()
    albumLabel.applyAmperfyStyle()
    artistLabel.applyAmperfyStyle()
    // cassette polish: now-playing metadata is song + artist only — the album
    // line is dropped. The album container is an arranged subview of the
    // vertical metadata stack, so hiding it collapses the row with no gap.
    // refresh() also stops feeding the album outlets so nothing un-hides it.
    albumContainerView.isHidden = true
    // phone-taste (np-title-type, np-artist-voice): the song in the player's big condensed
    // voice (Barlow ExtraBold 34), as the artist writes it (C-names-as-written, card 1267), and
    // the artist in the answer voice (New York italic 23) in the record's colour. (Album style
    // retained for completeness though the album row is hidden above.)
    titleLabel.font = UIFont.cassette(.playerTitle)
    titleLabel.textColor = UIColor.cassette(.textPrimary)
    albumLabel.font = UIFont.cassette(.metadata)
    albumLabel.textColor = UIColor.cassette(.textSecondary)
    artistLabel.font = UIFont.cassette(.answerPlayer)
    applyCoverTint(rootView?.coverTint ?? .neutral)
    // phone-taste (np-cover-size): the Now Playing cover's own, rounder corner.
    artworkImage.layer.cornerRadius = CassetteRadius.playerArtwork

    lyricsView = LyricsView()
    lyricsView!.frame = upperContainerView.bounds
    lyricsView!.onLyricSelected = { [weak self] lyric in
      self?.appDelegate.player.seek(toSecond: lyric.startTime.seconds)
    }
    // the key comes out once the person scrolls the words away from the song, and goes when it brings
    // them back (the founder, 2026-12-18, round 2: the follow key never sits on the words)
    lyricsView!.onFollowingChanged = { [weak self] following in
      self?.followKey.isHidden = following
    }
    upperContainerView.addSubview(lyricsView!)
    prepareFollowKey()

    coverBusy.frame = artworkImage.bounds
    coverBusy.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    coverBusy.layer.cornerRadius = CassetteRadius.playerArtwork
    coverBusy.isHidden = true
    artworkImage.addSubview(coverBusy)

    visualizerHostingView = SwiftUIContentView()
    visualizerHostingView!.hostingController?.view.frame = upperContainerView.bounds
    if let toWorkOnRootView {
      visualizerHostingView!.setupSwiftUIView(
        parentVC: toWorkOnRootView,
        parentView: self,
        visualizerType: appDelegate.storage.settings.user.selectedVisualizerType
      )
    }

    addSwipeGesturesToArtwork()
    // cassette (board #1840): Find lyrics working, its words landing on the phone, or none coming
    NotificationCenter.default.addObserver(
      self, selector: #selector(lyricsLanded(_:)), name: CassetteFindLyrics.landed, object: nil
    )
    NotificationCenter.default.addObserver(
      self, selector: #selector(lyricsWorking(_:)), name: CassetteFindLyrics.working, object: nil
    )
    NotificationCenter.default.addObserver(
      self, selector: #selector(lyricsSaid(_:)), name: CassetteFindLyrics.said, object: nil
    )

    // cassette Patch 054 (Phase I): offline-mode observer removed; it only
    // toggled the popup rating view's interactive state, and the view
    // itself has been deleted.

    displayElement = getDisplayElementBasedOnConfig()
    refresh()
  }

  // cassette Patch 054 (Phase I): setupRatingView + the gap between artwork
  // bottom and details top now reads as breathing room rather than a
  // rating-stars hosting region.

  /// cassette (the founder, 2026-12-19, after round 2, boards #1839 #1840): sideways on the cover
  /// goes between songs, as it always did. A swipe up turns the cover to the song's words, which take
  /// its place; a pull down past the first line turns them back (LyricsView). A song with no words
  /// doesn't turn. A swipe down on the cover, and the sheet's handle, still close the player.
  private func addSwipeGesturesToArtwork() {
    func swipe(_ direction: UISwipeGestureRecognizer.Direction) -> UISwipeGestureRecognizer {
      let recognizer = UISwipeGestureRecognizer(target: self, action: #selector(handleSwipe(_:)))
      recognizer.direction = direction
      // the sheet's own drag takes upward moves first; the cover's swipe is heard alongside it
      recognizer.delegate = self
      return recognizer
    }

    artworkImage.isUserInteractionEnabled = true
    visualizerHostingView?.hostingController?.view.isUserInteractionEnabled = true
    for view in [artworkImage, visualizerHostingView?.hostingController?.view].compactMap({ $0 }) {
      view.addGestureRecognizer(swipe(.left))
      view.addGestureRecognizer(swipe(.right))
      view.addGestureRecognizer(swipe(.up))
    }
    lyricsView?.onPulledPastTop = { [weak self] in
      guard let self, self.displayElement == .lyrics else { return }
      self.display(element: .artwork)
    }
  }

  /// Whether the song playing has words on this phone: the lyrics screen is there only then.
  private var songHasWords: Bool {
    Cassette.lyricsEnabled &&
      appDelegate.player.playerMode == .music &&
      rootView?.player.currentlyPlaying?.asSong?.lyricsRelFilePath != nil
  }

  @objc
  private func handleSwipe(_ gesture: UISwipeGestureRecognizer) {
    switch gesture.direction {
    case .left:
      rootView?.controlView?.nextButtonPushed(self)
    case .right:
      rootView?.controlView?.previousButtonPushed(self)
    case .up where displayElement != .lyrics && songHasWords:
      display(element: .lyrics)
    default:
      break
    }
  }

  @objc
  private func lyricsLanded(_ note: Notification) {
    guard let songId = note.object as? String,
          songId == rootView?.player.currentlyPlaying?.asSong?.id
    else { return }
    // the player turns to the words on its own (round 2: no notice)
    display(element: .lyrics)
  }

  @objc
  private func lyricsWorking(_ note: Notification) {
    lyricsWorkingFor = note.object as? String
    refreshCoverBusy()
  }

  private func refreshCoverBusy() {
    let current = rootView?.player.currentlyPlaying?.asSong?.id
    coverBusy.isHidden = lyricsWorkingFor == nil || lyricsWorkingFor != current
  }

  /// No words came: a few words in the artist's line under the title for four seconds, then the artist.
  @objc
  private func lyricsSaid(_ note: Notification) {
    guard let songId = note.object as? String,
          songId == rootView?.player.currentlyPlaying?.asSong?.id,
          let words = note.userInfo?["words"] as? String
    else { return }
    saying = (songId, words)
    artistLabel.text = words
    DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
      guard let self, self.saying?.songId == songId, self.saying?.words == words else { return }
      self.saying = nil
      self.refresh()
    }
  }

  private func prepareFollowKey() {
    var config = UIButton.Configuration.filled()
    config.image = UIImage(systemName: "arrow.triangle.2.circlepath")
    config.cornerStyle = .capsule
    config.baseBackgroundColor = UIColor.cassette(.surfaceRaised)
    config.baseForegroundColor = UIColor.cassette(.textPrimary)
    followKey.configuration = config
    followKey.accessibilityLabel = "Follow the song"
    followKey.isHidden = true
    followKey.translatesAutoresizingMaskIntoConstraints = false
    followKey.addAction(UIAction { [weak self] _ in self?.lyricsView?.follow() }, for: .touchUpInside)
    upperContainerView.addSubview(followKey)
    NSLayoutConstraint.activate([
      followKey.widthAnchor.constraint(equalToConstant: 48),
      followKey.heightAnchor.constraint(equalToConstant: 48),
      followKey.trailingAnchor.constraint(equalTo: upperContainerView.trailingAnchor, constant: -8),
      followKey.bottomAnchor.constraint(equalTo: upperContainerView.bottomAnchor, constant: -8),
    ])
  }

  func refreshLyricsTime(time: CMTime) {
    lyricsView?.scroll(toTime: time)
  }

  func initializeLyrics() {
    guard isLyricsViewAllowedToDisplay else {
      hideLyrics()
      return
    }

    guard let playable = rootView?.player.currentlyPlaying,
          let song = playable.asSong,
          let account = song.account,
          let lyricsRelFilePath = song.lyricsRelFilePath
    else {
      showLyricsAreNotAvailable()
      return
    }

    artworkImage.alpha = 0
    Task { @MainActor in do {
      let lyricsList = try await appDelegate.getMeta(account.info).librarySyncer
        .parseLyrics(relFilePath: lyricsRelFilePath)
      guard self.isLyricsViewAllowedToDisplay else {
        self.hideLyrics()
        return
      }

      if song == self.appDelegate.player.currentlyPlaying?.asSong,
         let structuredLyrics = lyricsList.getFirstSyncedLyricsOrUnsyncedAsDefault() {
        self.showLyrics(structuredLyrics: structuredLyrics)
      } else {
        self.showLyricsAreNotAvailable()
      }
    } catch {
      guard self.isLyricsViewAllowedToDisplay else {
        self.hideLyrics()
        return
      }
      self.showLyricsAreNotAvailable()
    }}
  }

  var isLyricsViewAllowedToDisplay: Bool {
    displayElement == .lyrics &&
      appDelegate.player.playerMode == .music &&
      appDelegate.storage.settings.accounts.availableApiTypes.contains(.subsonic)
  }

  var isLyricsButtonAllowedToDisplay: Bool {
    // cassette polish Part 2: lyrics scaffolding stays in code but every
    // user-facing entry point is gated behind Cassette.lyricsEnabled.
    Cassette.lyricsEnabled &&
      appDelegate.player.playerMode == .music &&
      appDelegate.storage.settings.accounts.availableApiTypes.contains(.subsonic)
  }

  public func getDisplayElementBasedOnConfig() -> LargeDisplayElement {
    // cassette: lyrics surface is hidden (Cassette.lyricsEnabled == false). Guard
    // here too so a persisted isPlayerLyricsDisplayed can't reopen the player in
    // lyrics mode while the feature is gated off. Feature stays wired in code.
    if Cassette.lyricsEnabled, appDelegate.storage.settings.user.isPlayerLyricsDisplayed {
      return .lyrics
    } else if appDelegate.storage.settings.user.isPlayerVisualizerDisplayed,
              !UIAccessibility.isReduceMotionEnabled {
      // cassette (I-M3): the moving visualizer gives way to the cover under Reduce Motion.
      return .visualizer
    } else {
      return .artwork
    }
  }

  public func display(element: LargeDisplayElement) {
    displayElement = element

    switch element {
    case .artwork:
      hideVisualizer()
      hideLyrics()
      showArtwork()
    case .lyrics:
      hideVisualizer()
      artworkImage.alpha = 0
      initializeLyrics()
    case .visualizer:
      hideLyrics()
      almostHideArtwork()
      showVisualizer()
    }
  }

  public func almostHideArtwork() {
    artworkImage.alpha = 0.1
  }

  public func showArtwork() {
    artworkImage.alpha = 1
  }

  public func hideVisualizer() {
    visualizerHostingView?.hostingController?.view.isHidden = true
    appDelegate.player.audioAnalyzer.isActive = false
  }

  public func showVisualizer() {
    visualizerHostingView?.updateVisualizerType(
      appDelegate.storage.settings.user.selectedVisualizerType
    )
    visualizerHostingView?.hostingController?.view.isHidden = false
    appDelegate.player.audioAnalyzer
      .isActive = (appDelegate.storage.settings.user.playerDisplayStyle == .large)
  }

  private func hideLyrics() {
    lyricsView?.clear()
    lyricsView?.isHidden = true
    followKey.isHidden = true
  }

  /// cassette (the founder, 2026-12-18, board #1840): a song with no words has no lyrics page,
  /// so the cover stays as it is, never a "No Lyrics" line in its place.
  private func showLyricsAreNotAvailable() {
    hideLyrics()
    showArtwork()
    if displayElement == .lyrics { displayElement = .artwork }
  }

  private func showLyrics(structuredLyrics: StructuredLyrics) {
    lyricsView?.display(
      lyrics: structuredLyrics,
      scrollAnimation: appDelegate.storage.settings.user.isLyricsSmoothScrolling
    )
    lyricsView?.isHidden = false
  }

  /// phone-taste: the artist line speaks in the record's colour (`.neutral` until one is
  /// read, never orange).
  func applyCoverTint(_ tint: CoverTint) {
    artistLabel.textColor = tint.text
  }

  /// The shared refresh writes the title here, and only what the sheet shows reaches the
  /// marquee: the song as written, or the empty sheet's own words in capitals. Writing both
  /// into the marquee would restart its scroll on every refresh, since it only skips a text it
  /// already shows.
  private lazy var mixedCaseTitle = UILabel()

  // MARK: Station line

  /// cassette 2026-10-21 (founder: "it's not uncommon for me to forget I'm on a radio
  /// station"): on the radio, a small line over the song names the station, its mark and
  /// its name in the kicker voice, so Next to another station never leaves you guessing.
  /// It floats in the room under the artwork, pinned just above the title stack rather
  /// than inside it, so the song and artist stay exactly where they sit for a record
  /// (founder: "without pushing the titles down"). Hidden for everything but a station.
  private let stationMark = StationArtView()
  private let stationLabel = UILabel()
  private lazy var stationRow: UIStackView = {
    stationMark.contentMode = .scaleAspectFill
    stationMark.clipsToBounds = true
    stationMark.layer.cornerCurve = .continuous
    stationMark.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      stationMark.widthAnchor.constraint(equalToConstant: 22),
      stationMark.heightAnchor.constraint(equalToConstant: 22),
    ])
    stationLabel.numberOfLines = 1
    stationLabel.lineBreakMode = .byTruncatingTail
    stationLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    let spacer = UIView()
    spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
    let row = UIStackView(arrangedSubviews: [stationMark, stationLabel, spacer])
    row.axis = .horizontal
    row.alignment = .center
    row.spacing = 8
    row.isAccessibilityElement = true
    row.accessibilityTraits = .button
    row.isHidden = true
    // the station's name opens its page (what it just played, what's next, similar stations),
    // the way a record's title opens the record
    row.isUserInteractionEnabled = true
    row.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(stationRowPressed)))
    return row
  }()

  @objc
  private func stationRowPressed() {
    rootView?.openStationPage()
  }

  private func refreshStationRow() {
    guard let titleStack = albumContainerView.superview as? UIStackView else { return }
    if stationRow.superview == nil {
      stationRow.translatesAutoresizingMaskIntoConstraints = false
      // on the sheet itself, not the title's box: the row sits above that box, where its
      // taps never arrived
      addSubview(stationRow)
      NSLayoutConstraint.activate([
        stationRow.leadingAnchor.constraint(equalTo: titleStack.leadingAnchor),
        stationRow.trailingAnchor.constraint(lessThanOrEqualTo: titleStack.trailingAnchor),
        stationRow.bottomAnchor.constraint(equalTo: titleStack.topAnchor, constant: -12),
      ])
    }
    guard let radio = appDelegate.player.currentlyPlaying?.asRadio else {
      stationRow.isHidden = true
      return
    }
    let info = RadioCatalog.shared.station(forStreamUrl: radio.url)
    // the station's name and nothing else (the founder, 2026-10-31: the network and city were
    // fodder for truncation), in ink lit by the cover like the sheet's other small words; a
    // name in the kicker's voice keeps its own spelling (C-names-as-written, card 1267)
    let line = info?.name ?? radio.title
    let ink = (rootView?.coverTint ?? .neutral).kickerInk(inkShare: 0.7)
    stationLabel.attributedText = NSAttributedString.cassette(
      line,
      .kicker,
      color: ink,
      uppercase: false
    )
    stationRow.accessibilityLabel = "Station: \(line)"
    stationMark.image = RadioMark.image(for: radio, side: 44) { [weak self] in
      self?.refreshStationRow()
    }.image
    stationRow.isHidden = false
  }

  func refresh() {
    // cassette polish: the album outlets are intentionally NOT passed so the
    // hidden album row (see prepare()) is never re-shown by the shared refresh
    // (which would otherwise un-hide albumContainerView for songs).
    rootView?.playerHandler?.refreshCurrentlyPlayingInfo(
      artworkImage: artworkImage,
      titleLabel: mixedCaseTitle,
      artistLabel: artistLabel
    )
    // A song, a stream's title or a station is a name and shows as written (C-names-as-written,
    // the founder, 2026-12-16, card 1267); only the empty sheet's own words ("No music
    // playing") are set in capitals. VoiceOver reads the title as written.
    let isPlaying = rootView?.player.currentlyPlaying != nil
    titleLabel.text = isPlaying ? mixedCaseTitle.text : mixedCaseTitle.text?.uppercased()
    titleLabel.accessibilityLabel = mixedCaseTitle.text
    if let saying, saying.songId == rootView?.player.currentlyPlaying?.asSong?.id {
      artistLabel.text = saying.words
    } else {
      saying = nil
    }
    refreshCoverBusy()
    refreshStationRow()
    saveKey?.refresh()
    rootView?.refreshOptionButton(button: optionsButton, rootView: rootView)
    // Share Song… in the ••• menu greys out for a song with no video. Asked as the song comes up
    // (ShareSongAvailability, once per song), so the menu already knows when it opens.
    if let song = rootView?.player.currentlyPlaying?.asSong,
       appDelegate.storage.settings.user.isOnlineMode,
       ShareSongAvailability.shared.known(song.id) == nil {
      Task { @MainActor in _ = await ShareSongAvailability.shared.check(song) }
    }
    // cassette Patch 054 (Phase I): refreshRating call removed; popup
    // rating view deleted.
    display(element: displayElement)
  }

  func refreshArtwork() {
    rootView?.playerHandler?.refreshArtwork(artworkImage: artworkImage)
  }

  @IBAction
  func artworkPressed(_ sender: Any) {
    rootView?.controlView?.displayPlaylistPressed()
  }

  @IBAction
  func titlePressed(_ sender: Any) {
    rootView?.displayAlbumDetail()
    rootView?.displayPodcastDetail()
  }

  @IBAction
  func albumPressed(_ sender: Any) {
    rootView?.displayAlbumDetail()
    rootView?.displayPodcastDetail()
  }

  @IBAction
  func artistNamePressed(_ sender: Any) {
    rootView?.displayArtistDetail()
    rootView?.displayPodcastDetail()
  }
}

// cassette Patch 054 (Phase I): RatingViewDelegate conformance removed
// along with the popup rating view. Rating mutation moved entirely to the
// EntityPreviewVC context-menu rating action; the local-then-server sync
// pattern below is preserved there.

// MARK: - UIGestureRecognizerDelegate

extension LargeCurrentlyPlayingPlayerView {
  func gestureRecognizer(
    _ gestureRecognizer: UIGestureRecognizer,
    shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
  )
    -> Bool {
    gestureRecognizer is UISwipeGestureRecognizer
  }
}
