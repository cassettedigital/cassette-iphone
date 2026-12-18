//
//  PlayerControlView.swift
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

// MARK: - PlayerControlView

class PlayerControlView: UIView {
  // cassette Patch 104: +12pt so the added breathing room between the
  // transport row and the airplay/queue row isn't squeezed out.
  // phone-taste (play-disc): +8pt (slider-to-transport gap 22 -> 30 in the XIB) so the
  // 78pt disc, which overhangs the 50pt transport row, clears the time labels.
  static let frameHeight: CGFloat = CassetteKitTokens.Component.PlayerDisc.height
  /// phone-taste: the AirPlay and queue glyphs sit this far in from each edge (the mock's
  /// 26pt sheet padding plus the foot row's own 6pt).
  static private let footRowInset: CGFloat = 32
  static private let margin = UIEdgeInsets(
    top: 0,
    left: UIView.defaultMarginX,
    bottom: 20,
    right: UIView.defaultMarginX
  )

  private var player: PlayerFacade!
  private var rootView: PopupPlayerVC?
  private var playerHandler: PlayerUIHandler?
  #if targetEnvironment(macCatalyst) // ok
    var airplayVolume: MPVolumeView?
  #endif

  @IBOutlet
  weak var playButton: UIButton!
  @IBOutlet
  weak var previousButton: UIButton!
  @IBOutlet
  weak var nextButton: UIButton!
  @IBOutlet
  weak var skipBackwardButton: UIButton!
  @IBOutlet
  weak var skipForwardButton: UIButton!

  @IBOutlet
  weak var timeSlider: UISlider!
  @IBOutlet
  weak var elapsedTimeLabel: UILabel!
  @IBOutlet
  weak var remainingTimeLabel: UILabel!
  @IBOutlet
  weak var liveLabel: UILabel!
  @IBOutlet
  weak var audioInfoLabel: UILabel!
  @IBOutlet
  weak var playTypeIcon: UIImageView!

  @IBOutlet
  weak var optionsStackView: UIStackView!
  @IBOutlet
  weak var playerModeButton: UIButton!
  @IBOutlet
  weak var airplayButton: UIButton!
  @IBOutlet
  weak var displayPlaylistButton: UIButton!
  @IBOutlet
  weak var volumeButton: UIButton!
  @IBOutlet
  weak var optionsButton: UIButton!

  /// The transport (round 7b): the kit's PlayerTransport through the key row's transport form. Its
  /// keys sit in fixed slots spread evenly across the row, Play always in the middle; a key hidden
  /// for a moment (Previous and Next on a station) leaves its slot empty, and the 10-second keys'
  /// slots come and go only with their setting. Three keys spread across the scrubber's width; with
  /// the 10-second keys, five spread across the sheet's whole width, as the transport did before
  /// round 7b, so Previous and Next keep their room from Play on a small phone. The nib's own keys
  /// leave the view; its transport stack stays as the row's vertical anchor. Set once.
  private var didSetupCassetteTransportLayout = false
  private let transportRow = CassetteKeyRow(form: .transport)
  /// The row's two spans: the scrubber's width (the view's margins), or the sheet's whole width.
  private var transportScrubberSpan = [NSLayoutConstraint]()
  private var transportSheetSpan = [NSLayoutConstraint]()
  /// Play, Pause or Stop: the kit's PlayKey at the player's job, the transport's lead key (board card 1804): a disc in
  /// the record's colour, the colour of its artist name above, with the glyph in the paper's own colour.
  private let playKey = CassettePlayKey(job: .player, on: .lead)
  private let previousKey = CassetteTransportKey()
  private let nextKey = CassetteTransportKey()
  private let skipBackwardKey = CassetteTransportKey(job: .skip)
  private let skipForwardKey = CassetteTransportKey(job: .skip)
  /// The 10-second keys' setting the slots were laid out for.
  private var transportHasSkipSlots: Bool?

  /// A station's key right of Stop, in Next's slot: the record the song on air matched, dimmed
  /// when it matched none. Round Save (2026-12-05): the station's own Save left this row for its
  /// page and its long-press; the title row's bookmark saves the song on air, so Stop stands alone
  /// at the centre.
  private let stationAlbumKey = CassetteTransportKey()

  /// The scrubber's played part and thumb in the playing record's colour (founder,
  /// 2026-10-21), the colour of its artist name above, instead of brand orange; the lead play
  /// key's disc in the same colour (card 1804), or the paper's ink where the record has none
  /// (no cover, or one that can't be read: `CoverTint.neutral`). It changes when the song does.
  @objc
  func applyNowPlayingTint() {
    let tint = CoverTint.nowPlaying
    timeSlider.minimumTrackTintColor = tint.text
    timeSlider.thumbTintColor = tint.text
    playKey.leadColour = tint == .neutral ? nil : tint.text
  }

  required init?(coder aDecoder: NSCoder) {
    #if targetEnvironment(macCatalyst) // ok
      self.airplayVolume = MPVolumeView(frame: .zero)
      airplayVolume!.showsVolumeSlider = false
      airplayVolume!.isHidden = true
    #endif

    super.init(coder: aDecoder)
    self.layoutMargins = Self.margin
    self.player = appDelegate.player
    player.addNotifier(notifier: self)
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(applyNowPlayingTint),
      name: .cassetteNowPlayingTintChanged,
      object: nil
    )

    #if targetEnvironment(macCatalyst) // ok
      addSubview(airplayVolume!)
    #endif
  }

  func prepare(toWorkOnRootView: PopupPlayerVC?) {
    rootView = toWorkOnRootView
    // cassette (I-M2): every key on the sheet says what it does (none did).
    previousKey.accessibilityLabel = "Previous"
    nextKey.accessibilityLabel = "Next"
    skipBackwardKey.accessibilityLabel = "Back 10 seconds"
    skipForwardKey.accessibilityLabel = "Forward 10 seconds"
    airplayButton.accessibilityLabel = "AirPlay"
    displayPlaylistButton.accessibilityLabel = "Up Next"
    playerModeButton.accessibilityLabel = "Music or podcasts"
    volumeButton.accessibilityLabel = "Volume"
    optionsButton.accessibilityLabel = "More"

    playerHandler = PlayerUIHandler(player: player, style: .popupPlayer)

    // round 7b: the transport's keys are the kit's parts (the 78 PlayKey, the side keys), built in
    // setupCassetteTransportLayout; refreshPrevNextButtons swaps only the side keys' images.
    // phone-taste (foot-row): the foot row goes quiet in ink2 (the mock's .npFoot), which
    // reverses Polish 2's uniform ink so the transport and the title lead. The queue
    // toggle's unselected glyph follows in refreshDisplayPlaylistButton; selected, it
    // keeps its ink fill.
    airplayButton.tintColor = UIColor.cassette(.textSecondary)
    playerModeButton.tintColor = UIColor.cassette(.textSecondary)
    pinFootRowToEdges()
    elapsedTimeLabel.font = UIFont.cassette(.metadata)
    elapsedTimeLabel.textColor = UIColor.cassette(.textSecondary)
    remainingTimeLabel.font = UIFont.cassette(.metadata)
    remainingTimeLabel.textColor = UIColor.cassette(.textSecondary)
    // round 7b: the line is the kit's Scrubber, the times `Space.sm` under it
    (timeSlider as? SeekableTimeSlider)?.kitTrack = CassetteScrubber.track
    placeTimesUnderTheLine()
    applyNowPlayingTint()
    timeSlider.maximumTrackTintColor = UIColor.cassette(.hairline)
    // Wave 4: the radio LIVE marker took boldSystem 14 from the XIB; round 7b: the metadata role.
    CassetteIBStyle.label(liveLabel, .metadata, .accentProgress)
    // the nib held LIVE to a typed 40: the kit's words take the room they need
    for constraint in liveLabel.constraints where constraint.firstAttribute == .width && constraint.secondItem == nil {
      constraint.isActive = false
    }
    // cassette polish Part 1: drop the "MP3 2658 kbps" bitrate strip beneath the
    // scrubber. Removed from the hierarchy so the time row reads clean; the
    // refresh path keeps these as optionals and no longer un-hides them.
    audioInfoLabel?.removeFromSuperview()
    playTypeIcon?.removeFromSuperview()
    // cassette polish Part 2: kill the on-screen volume control (physical
    // buttons handle volume) and the player-level overflow menu. The bottom row
    // is now just AirPlay + Queue (the favorite heart was removed).
    volumeButton?.removeFromSuperview()
    optionsButton?.removeFromSuperview()
    setupCassetteTransportLayout()
    refreshPlayer()

    registerForTraitChanges(
      [UITraitUserInterfaceStyle.self, UITraitHorizontalSizeClass.self],
      handler: { (self: Self, previousTraitCollection: UITraitCollection) in
        self.playerHandler?.refreshTimeInfo(
          timeSlider: self.timeSlider,
          elapsedTimeLabel: self.elapsedTimeLabel,
          remainingTimeLabel: self.remainingTimeLabel,
          audioInfoLabel: self.audioInfoLabel,
          playTypeIcon: self.playTypeIcon,
          liveLabel: self.liveLabel
        )
      }
    )
  }

  @IBAction
  func swipeHandler(_ gestureRecognizer: UISwipeGestureRecognizer) {
    if gestureRecognizer.state == .ended {
      rootView?.closePopupPlayer()
    }
  }

  @IBAction
  func playButtonPushed(_ sender: Any) {
    playerHandler?.playButtonPushed()
    playerHandler?.refreshPlayKey(playKey)
  }

  @IBAction
  func previousButtonPushed(_ sender: Any) {
    playerHandler?.previousButtonPushed()
    // Patch 113: optimistic now-playing update — refresh the hero
    // (title/artist/cover) from the just-advanced queue item now, not on the
    // trailing didStartPlaying callback. (This control bar refreshes its own
    // transport buttons; the hero lives on the popup VC.)
    rootView?.optimisticallyRefreshNowPlaying()
  }

  @IBAction
  func nextButtonPushed(_ sender: Any) {
    playerHandler?.nextButtonPushed()
    // Patch 113: optimistic now-playing update (see previousButtonPushed).
    rootView?.optimisticallyRefreshNowPlaying()
  }

  @IBAction
  func skipBackwardButtonPushed(_ sender: Any) {
    playerHandler?.skipBackwardButtonPushed()
  }

  @IBAction
  func skipForwardButtonPushed(_ sender: Any) {
    playerHandler?.skipForwardButtonPushed()
  }

  @IBAction
  func timeSliderChanged(_ sender: Any) {
    playerHandler?.timeSliderChanged(timeSlider: timeSlider)
  }

  @IBAction
  func timeSliderIsChanging(_ sender: Any) {
    playerHandler?.timeSliderIsChanging(
      timeSlider: timeSlider,
      elapsedTimeLabel: elapsedTimeLabel,
      remainingTimeLabel: remainingTimeLabel
    )
  }

  @IBAction
  func airplayButtonPushed(_ sender: UIButton) {
    #if targetEnvironment(macCatalyst) // ok
      playerHandler?.airplayButtonPushed(
        rootView: self,
        airplayButton: airplayButton,
        airplayVolume: airplayVolume
      )
    #else
      playerHandler?.airplayButtonPushed(rootView: self, airplayButton: airplayButton)
    #endif
  }

  // cassette polish Part 2: the on-screen volume control is removed (physical
  // buttons own volume). The button is dropped from the bottom row; this stub
  // preserves the XIB action connection and does nothing.
  @IBAction
  func volumeButtonPressed(_ sender: Any) {}

  /// Round 7b: the nib's five keys leave the view for the kit's parts in the key row's transport
  /// form, as wide as the scrubber above it or the whole sheet (refreshTransportSlots). The nib's
  /// now-empty transport stack stays in the hierarchy as the row's vertical anchor, so the time row
  /// above and the AirPlay and queue row below keep their spacing.
  private func setupCassetteTransportLayout() {
    guard !didSetupCassetteTransportLayout else { return }
    guard let transportStack = playButton.superview else { return }
    didSetupCassetteTransportLayout = true

    for button in [skipBackwardButton, previousButton, playButton, nextButton, skipForwardButton] {
      button?.isHidden = true
      button?.removeFromSuperview()
    }

    skipBackwardKey.configuration?.image = UIImage(systemName: "10.arrow.trianglehead.counterclockwise")
    skipForwardKey.configuration?.image = UIImage(systemName: "10.arrow.trianglehead.clockwise")
    playKey.addAction(UIAction { [weak self] _ in self?.playButtonPushed(self as Any) }, for: .touchUpInside)
    previousKey.addAction(UIAction { [weak self] _ in self?.previousButtonPushed(self as Any) }, for: .touchUpInside)
    nextKey.addAction(UIAction { [weak self] _ in self?.nextButtonPushed(self as Any) }, for: .touchUpInside)
    skipBackwardKey.addAction(
      UIAction { [weak self] _ in self?.skipBackwardButtonPushed(self as Any) },
      for: .touchUpInside
    )
    skipForwardKey.addAction(
      UIAction { [weak self] _ in self?.skipForwardButtonPushed(self as Any) },
      for: .touchUpInside
    )
    // A station's album key takes Next's slot (refreshStationKeys shows it).
    stationAlbumKey.addAction(UIAction { [weak self] _ in
      self?.rootView?.openRadioAlbum()
    }, for: .primaryActionTriggered)
    stationAlbumKey.setGlyph(.album)
    stationAlbumKey.accessibilityLabel = "Go to Album"
    stationAlbumKey.isHidden = true

    addSubview(transportRow)
    transportScrubberSpan = [
      transportRow.leadingAnchor.constraint(equalTo: layoutMarginsGuide.leadingAnchor),
      transportRow.trailingAnchor.constraint(equalTo: layoutMarginsGuide.trailingAnchor),
    ]
    transportSheetSpan = [
      transportRow.leadingAnchor.constraint(equalTo: leadingAnchor),
      transportRow.trailingAnchor.constraint(equalTo: trailingAnchor),
    ]
    NSLayoutConstraint.activate([
      transportRow.centerYAnchor.constraint(equalTo: transportStack.centerYAnchor),
      transportRow.heightAnchor.constraint(equalToConstant: CassettePlayKey.Job.player.room),
    ])
    refreshTransportSlots()
  }

  /// The transport's slots: Previous, Play and Next (Next's slot shared with a station's album key),
  /// and the 10-second keys outside them while their setting is on, when the row takes the sheet's
  /// whole width.
  private func refreshTransportSlots() {
    let hasSkipSlots = appDelegate.storage.settings.user.isShowMusicPlayerSkipButtons
    guard hasSkipSlots != transportHasSkipSlots else { return }
    transportHasSkipSlots = hasSkipSlots
    NSLayoutConstraint.deactivate(hasSkipSlots ? transportScrubberSpan : transportSheetSpan)
    NSLayoutConstraint.activate(hasSkipSlots ? transportSheetSpan : transportScrubberSpan)
    let middle: [[UIView]] = [[previousKey], [playKey], [nextKey, stationAlbumKey]]
    transportRow.setSlots(hasSkipSlots ? [[skipBackwardKey]] + middle + [[skipForwardKey]] : middle)
  }

  /// The times `Space.sm` under the line (the kit's `.scrubTimes`), wherever the slider's own box
  /// ends: the nib pinned them to the box's bottom.
  private func placeTimesUnderTheLine() {
    for constraint in constraints
      where constraint.firstItem === remainingTimeLabel && constraint.firstAttribute == .top
      && constraint.secondItem === timeSlider {
      constraint.isActive = false
    }
    remainingTimeLabel.topAnchor.constraint(
      equalTo: timeSlider.centerYAnchor,
      constant: CassetteScrubber.track / 2 + CassetteScrubber.timesGap
    ).isActive = true
  }

  /// phone-taste (foot-row): AirPlay and the queue toggle move out toward the edges (the
  /// mock's space-between foot row) instead of sitting in a centred 300pt row. The nib's
  /// width constraint on the row (dMH-9W-9do) has no outlet, so it is found by its shape.
  private func pinFootRowToEdges() {
    guard let stack = optionsStackView else { return }
    // The stack's own layout constraints carry a "UISV-" identifier; the nib's do not.
    for constraint in stack.constraints
      where constraint.firstItem === stack && constraint.secondItem == nil
      && constraint.firstAttribute == .width
      && !(constraint.identifier?.hasPrefix("UISV") ?? false) {
      constraint.isActive = false
    }
    NSLayoutConstraint.activate([
      stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.footRowInset),
      stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.footRowInset),
    ])
  }

  @IBAction
  func displayPlaylistPressed() {
    rootView?.switchDisplayStyleOptionPersistent()
    playerHandler?.refreshDisplayPlaylistButton(displayPlaylistButton: displayPlaylistButton)
  }

  @IBAction
  func playerModeChangePressed(_ sender: Any) {
    switch player.playerMode {
    case .music:
      appDelegate.player.setPlayerMode(.podcast)
    case .podcast:
      appDelegate.player.setPlayerMode(.music)
    }
    refreshPlayerModeChangeButton()
  }

  func refreshView() {
    refreshPlayer()
  }

  func refreshPlayer() {
    refreshTransportSlots()
    playerHandler?.refreshSkipButtons(
      skipBackwardButton: skipBackwardKey,
      skipForwardButton: skipForwardKey
    )
    playerHandler?.refreshPlayKey(playKey)
    playerHandler?.refreshTimeInfo(
      timeSlider: timeSlider,
      elapsedTimeLabel: elapsedTimeLabel,
      remainingTimeLabel: remainingTimeLabel,
      audioInfoLabel: audioInfoLabel,
      playTypeIcon: playTypeIcon,
      liveLabel: liveLabel
    )
    playerHandler?.refreshPrevNextButtons(previousButton: previousKey, nextButton: nextKey)
    playerHandler?.refreshDisplayPlaylistButton(displayPlaylistButton: displayPlaylistButton)
    // A station: no Previous or Next (they flipped to the next station, easy to hit by
    // accident and hard to read) and no Up Next, since nothing ahead is known (the founder,
    // 2026-10-31). Stop sits alone.
    let isStation = player.currentlyPlaying?.isRadio == true
    previousKey.isHidden = isStation
    nextKey.isHidden = isStation
    displayPlaylistButton.isHidden = isStation
    if isStation {
      skipBackwardKey.isHidden = true
      skipForwardKey.isHidden = true
    }
    refreshStationKeys()
    refreshPlayerModeChangeButton()
  }

  private func refreshStationKeys() {
    let isStation = player.currentlyPlaying?.isRadio == true
    stationAlbumKey.isHidden = !isStation
    // no matched record: the key dims (`Opacity.disabled`, the transport key's own)
    stationAlbumKey.isEnabled = rootView?.radioAlbumSlug != nil
  }

  func refreshPlayerModeChangeButton() {
    playerModeButton.isHidden = appDelegate.player.podcastItemCount == 0 && appDelegate.player
      .playerMode != .podcast
    switch player.playerMode {
    case .music:
      playerModeButton.setImage(UIImage.musicalNotes, for: .normal)
    case .podcast:
      playerModeButton.setImage(UIImage.podcast, for: .normal)
    }
    optionsStackView.layoutIfNeeded()
  }
}

// MARK: MusicPlayable

extension PlayerControlView: MusicPlayable {
  func didStartPlayingFromBeginning() {}

  func didStartPlaying() {
    refreshPlayer()
  }

  func didPause() {
    refreshPlayer()
  }

  func didStopPlaying() {
    refreshPlayer()
    playerHandler?.refreshSkipButtons(
      skipBackwardButton: skipBackwardKey,
      skipForwardButton: skipForwardKey
    )
  }

  func didElapsedTimeChange() {
    playerHandler?.refreshTimeInfo(
      timeSlider: timeSlider,
      elapsedTimeLabel: elapsedTimeLabel,
      remainingTimeLabel: remainingTimeLabel,
      audioInfoLabel: audioInfoLabel,
      playTypeIcon: playTypeIcon,
      liveLabel: liveLabel
    )
  }

  func didPlaylistChange() {
    refreshPlayer()
  }

  func didArtworkChange() {}

  func didShuffleChange() {}

  func didRepeatChange() {}

  func didPlaybackRateChange() {}
}
