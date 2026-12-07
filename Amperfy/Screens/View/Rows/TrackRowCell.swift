//
//  TrackRowCell.swift
//  Amperfy
//
//  Cassette fork, design wave 7 (round 7a, the rows): the song row, the phone twin of the kit's TrackRow
//  (SongList's row). One part for every list of songs: an album's tracklist, a playlist, a made-for-you
//  playlist, an artist's MOST PLAYED, a genre, Search, Up Next, Library > Songs and the playlist editor's
//  Add songs. It replaces Amperfy's PlayableTableCell and its xib.
//
//  Built in code on the kit's sizes (`CassetteRows`, read from `CassetteKitTokens.Component.TrackRow`):
//  76 tall (a record's own tracklist, with the track number in the picture's place, the kit's short 52),
//  the 48 picture from the row gutter, the title in the rowTitle role (one line, then an ellipsis), one
//  line in the metadata role, and the length at the end in the same mono figures (the playlist editor
//  leaves it out). The playing song shows the kit's waveform where the website's TrackRow draws it: in the
//  number's place on a record's own tracklist (and on MOST PLAYED's rank), else centred over the picture on
//  a scrim; the length stays, and its title takes the playing record's colour, as the waveform does. A
//  song that is not on the phone dims. The row's menu is the platform's long-press (D20: no ...
//  on a row at phone width), and every behaviour of the old row stays: the tap that plays, the swipe
//  actions its list offers, reordering and picking in the editor and the pickers, the queue's grip and
//  the download marks.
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
import UIKit

typealias GetPlayContextFromTableCellCallback = (UITableViewCell) -> PlayContext?
typealias GetPlayerIndexFromTableCellCallback = (TrackRowCell) -> PlayerIndex?

// MARK: - DisplayMode

enum DisplayMode {
  case normal
  case selection
  case reorder
  case add
}

// MARK: - TrackRowOptions

/// How one surface wants its song rows drawn, set per bind through `TrackRowCell.display(..., options:)`.
/// The sizes are the kit's for every surface; these are what a surface says about its songs.
struct TrackRowOptions: Equatable {
  /// The track number's colour; nil is `.textTertiary`. Lit pages pass `CoverTint.text`.
  var trackNumberColor: UIColor? = nil
  /// Shown in the line under the title, always; wins over the contextual artist line and
  /// `hideArtistSubtitle`.
  var subtitleOverride: String? = nil
  /// Leaves the trailing length out.
  var hidesDuration = false
  /// A clear row, for lists drawn over a lit page or the player.
  var clearsBackground = false
  /// MOST PLAYED: the rank in the number box, then the picture. nil is a plain row.
  var rank: Int? = nil
  /// The rank's colour; nil is `.textTertiary`. Lit pages pass `CoverTint.text`.
  var rankColor: UIColor? = nil

  static let standard = TrackRowOptions()
}

// MARK: - TrackRowCell

@MainActor
final class TrackRowCell: BasicTableCell {
  /// Every song row's height: the kit's TrackRow (76).
  static let rowHeight: CGFloat = CassetteRows.height
  /// A record's own tracklist (the number form): the kit's short row (52).
  static let tracklistRowHeight: CGFloat = CassetteRows.height(for: .number)
  private static let touchAnimation = 0.4

  let titleLabel = UILabel()
  let artistLabel = UILabel()
  let durationLabel = UILabel()
  let trackNumberLabel = UILabel()
  let entityImage = EntityImageView(frame: CGRect(
    x: 0,
    y: 0,
    width: CassetteRows.art,
    height: CassetteRows.art
  ))

  /// The playing song's mark: the kit's waveform, in the playing record's colour, in the number's place
  /// or over the picture (`CassetteRows.waveform`).
  private let playingSymbolView = WaveformAnimatedView(frame: .zero)

  /// Over the playing song's picture, under its waveform: the kit's sunken paper at the kit's scrim
  /// alpha (`TrackRow.scrimAlpha`) over a light blur, as the website's `.rowArtScrim` (a 3px blur; the
  /// phone's lightest blur is the system's ultra-thin material). It sits inside the picture, so it takes
  /// the picture's corners.
  private lazy var playingArtworkScrim: UIVisualEffectView = {
    let view = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterial))
    view.contentView.backgroundColor = UIColor.cassette(.surfaceSunken)
      .withAlphaComponent(CassetteRows.scrimAlpha)
    view.isUserInteractionEnabled = false
    view.isHidden = true
    return view
  }()

  private var didInstallArtworkScrim = false

  private var style = CassetteRows.Lead.art
  private var options = TrackRowOptions.standard
  private var playerIndexCb: GetPlayerIndexFromTableCellCallback?
  private var playContextCb: GetPlayContextFromTableCellCallback?
  /// What a tap does instead of playing a context or a queue index, for rows that are not in the
  /// queue yet (the queue's THEN songs).
  var cassetteTapAction: (() -> ())?
  private var playable: AbstractPlayable?
  private var download: Download?
  /// Weak: a cell lives in its page, so a strong page here kept it in memory (BUG-447).
  private weak var rootView: UIViewController?
  private var isDislayAlbumTrackNumberStyle = false
  private var hideArtistSubtitle = false
  /// An album's or artist's own page: the line under the title names only guests, not the page's artist.
  private var contextArtistName: String?
  private var displayMode: DisplayMode = .normal
  /// Library filtering: pages that show every song pass whether this one is on the phone; one that is
  /// not dims. nil is a list with no such filter (no dimming).
  private var cassetteIsOwned: Bool?
  private var isPlayingRow = false
  private var isPlayingSymbolNotificationRegistered = false
  #if targetEnvironment(macCatalyst) // ok
    private var hoverGestureRecognizer: UIHoverGestureRecognizer!
    private var doubleTapGestureRecognizer: UITapGestureRecognizer!
    private var isHovered = false
    private var isNotificationRegistered = false
    /// Mac: a hovered row's play key over its picture or its number, and the queue's remove key.
    private let playOverArtworkButton = UIButton(type: .custom)
    private let playOverNumberButton = UIButton(type: .custom)
    private let deleteButton = UIButton(type: .custom)
  #else
    private var singleTapGestureRecognizer: UITapGestureRecognizer!
  #endif

  public var isMarked = false
  private var isDeleteButtonAllowedToBeVisible: Bool {
    (traitCollection.userInterfaceIdiom == .mac) && (playerIndexCb != nil)
  }

  override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
    super.init(style: style, reuseIdentifier: reuseIdentifier)
    build()
  }

  required init?(coder: NSCoder) {
    super.init(coder: coder)
    build()
  }

  /// The platform's accessory (a tick, a grip, a download mark) ends at the row gutter.
  override var layoutMargins: UIEdgeInsets {
    get { UIEdgeInsets(top: 0, left: CassetteRows.gutter, bottom: 0, right: CassetteRows.gutter) }
    set {}
  }

  private func build() {
    selectionStyle = .none
    titleLabel.font = UIFont.cassette(.rowTitle)
    titleLabel.textColor = UIColor.cassette(.textPrimary)
    titleLabel.numberOfLines = 1
    titleLabel.lineBreakMode = .byTruncatingTail
    artistLabel.font = UIFont.cassette(.metadata)
    artistLabel.textColor = UIColor.cassette(.textSecondary)
    artistLabel.numberOfLines = 1
    artistLabel.lineBreakMode = .byTruncatingTail
    durationLabel.font = UIFont.cassette(.metadata)
    durationLabel.textColor = UIColor.cassette(.textSecondary)
    durationLabel.textAlignment = .right
    trackNumberLabel.font = UIFont.cassette(.metadata)
    trackNumberLabel.textColor = UIColor.cassette(.textTertiary)
    trackNumberLabel.textAlignment = .right
    for label in [titleLabel, artistLabel, durationLabel, trackNumberLabel] {
      label.adjustsFontForContentSizeCategory = false
      contentView.addSubview(label)
    }
    entityImage.isUserInteractionEnabled = false
    contentView.addSubview(entityImage)
    playingSymbolView.isHidden = true
    contentView.addSubview(playingSymbolView)

    #if targetEnvironment(macCatalyst) // ok
      hoverGestureRecognizer = UIHoverGestureRecognizer(
        target: self,
        action: #selector(hovering(_:))
      )
      addGestureRecognizer(hoverGestureRecognizer)
      doubleTapGestureRecognizer = UITapGestureRecognizer(
        target: self,
        action: #selector(doubleTap)
      )
      doubleTapGestureRecognizer.numberOfTapsRequired = 2
      addGestureRecognizer(doubleTapGestureRecognizer)
      for button in [playOverArtworkButton, playOverNumberButton, deleteButton] {
        button.isHidden = true
        contentView.addSubview(button)
      }
      playOverArtworkButton.layer.backgroundColor = UIColor.imageOverlayBackground.cgColor
      playOverArtworkButton.layer.cornerRadius = CornerRadius.small.asCGFloat
      playOverArtworkButton.addTarget(
        self,
        action: #selector(playButtonPressed),
        for: .touchUpInside
      )
      playOverNumberButton.addTarget(
        self,
        action: #selector(playButtonPressed),
        for: .touchUpInside
      )
      deleteButton.setImage(UIImage(systemName: "minus.circle.fill"), for: .normal)
      deleteButton.tintColor = .red
      deleteButton.addTarget(self, action: #selector(deleteButtonPressed), for: .touchUpInside)
    #else
      singleTapGestureRecognizer = UITapGestureRecognizer(
        target: self,
        action: #selector(singleTap)
      )
      singleTapGestureRecognizer.numberOfTapsRequired = 1
      addGestureRecognizer(singleTapGestureRecognizer)
    #endif
    // The row's menu is the platform's long-press.
    addInteraction(UIContextMenuInteraction(delegate: self))
    registerPlayingSymbolNotificationsIfNeeded()
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(nowPlayingTintChanged),
      name: .cassetteNowPlayingTintChanged,
      object: nil
    )
    applyBackground()
  }

  // MARK: Layout

  override func layoutSubviews() {
    super.layoutSubviews()
    let size = contentView.bounds.size
    let trailing = trailingWidth()
    let frames = CassetteRows.frames(
      size: size,
      lead: style,
      trailingWidth: trailing,
      trailingInset: accessoryView == nil ? CassetteRows.gutter : CassetteRows.artGap
    )
    entityImage.frame = frames.art
    entityImage.isHidden = frames.art == .zero
    trackNumberLabel.frame = frames.number
    durationLabel.frame = frames.trailing
    playingSymbolView.frame = CassetteRows.waveform(in: frames, lead: style)
    if didInstallArtworkScrim {
      playingArtworkScrim.frame = entityImage.bounds
    }
    let words = CassetteRows.words(
      in: frames.words,
      titleLineHeight: titleLabel.font.lineHeight,
      lineHeight: artistLabel.isHidden ? nil : artistLabel.font.lineHeight
    )
    titleLabel.frame = words.title
    artistLabel.frame = words.line
    #if targetEnvironment(macCatalyst) // ok
      playOverArtworkButton.frame = frames.art
      playOverNumberButton.frame = frames.number
      let side: CGFloat = 24
      deleteButton.frame = CGRect(
        x: frames.art.minX - 4,
        y: frames.art.minY - 4,
        width: side,
        height: side
      )
    #endif
  }

  /// The trailing slot: the length; nothing when it does not show. The waveform never takes it.
  private func trailingWidth() -> CGFloat {
    durationLabel.isHidden ? 0 : durationLabel.intrinsicContentSize.width.rounded(.up)
  }

  // MARK: Reuse

  func resetForReuse() {
    hidePlayingSymbol()
    #if targetEnvironment(macCatalyst) // ok
      deleteButton.isHidden = true
      playOverArtworkButton.isHidden = true
      playOverNumberButton.isHidden = true
    #endif
  }

  override func prepareForReuse() {
    super.prepareForReuse()
    cassetteTapAction = nil
    playingSymbolView.stopAnimating()
    resetForReuse()
    options = .standard
    trackNumberLabel.textColor = UIColor.cassette(.textTertiary)
    applyBackground()
  }

  #if targetEnvironment(macCatalyst) // ok
    private func register() {
      guard !isNotificationRegistered else { return }
      for name in [Notification.Name.playerPlay, .playerPause, .playerStop] {
        appDelegate.notificationHandler.register(
          self,
          selector: #selector(playerStateChangedForHover(notification:)),
          name: name,
          object: nil
        )
      }
      isNotificationRegistered = true
    }
  #endif

  // MARK: Bind

  func display(
    playable: AbstractPlayable,
    displayMode: DisplayMode = .normal,
    playContextCb: GetPlayContextFromTableCellCallback?,
    rootView: UIViewController,
    playerIndexCb: GetPlayerIndexFromTableCellCallback? = nil,
    isDislayAlbumTrackNumberStyle: Bool = false,
    hideArtistSubtitle: Bool = false,
    contextArtistName: String? = nil,
    download: Download? = nil,
    isMarked: Bool = false,
    cassetteIsOwned: Bool? = nil,
    options: TrackRowOptions = .standard
  ) {
    self.options = options
    self.playable = playable
    self.displayMode = displayMode
    self.playContextCb = playContextCb
    self.playerIndexCb = playerIndexCb
    self.rootView = rootView
    self.isDislayAlbumTrackNumberStyle = isDislayAlbumTrackNumberStyle
    self.hideArtistSubtitle = hideArtistSubtitle
    self.contextArtistName = contextArtistName
    self.download = download
    self.isMarked = isMarked
    self.cassetteIsOwned = cassetteIsOwned

    #if targetEnvironment(macCatalyst) // ok
      hoverGestureRecognizer.isEnabled = (displayMode == .normal)
      isHovered = false
      doubleTapGestureRecognizer.isEnabled = (displayMode == .normal)
      register()
    #else
      singleTapGestureRecognizer.isEnabled = (displayMode == .normal)
    #endif
    applyBackground()
    refresh()
  }

  /// The row's own background: the page, or clear over a lit page.
  private func applyBackground() {
    let background = options.clearsBackground ? UIColor.clear : UIColor.cassette(.surfaceBase)
    backgroundColor = background
    contentView.backgroundColor = background
  }

  /// Recolour the track number (or the rank) in place, e.g. when a page's cover tint arrives after
  /// the rows were bound. nil restores `.textTertiary`.
  func setTrackNumberColor(_ color: UIColor?) {
    options.trackNumberColor = color
    if options.rank != nil {
      options.rankColor = color
    }
    trackNumberLabel.textColor = color ?? UIColor.cassette(.textTertiary)
  }

  func refresh() {
    guard let playable = playable else { return }
    titleLabel.text = playable.title
    if let subtitleOverride = options.subtitleOverride {
      artistLabel.text = subtitleOverride
      artistLabel.isHidden = false
    } else if let context = contextArtistName {
      if let sub = CassetteTrackSubtitle.contextual(
        trackArtist: playable.creatorName,
        contextArtist: context
      ) {
        artistLabel.text = sub
        artistLabel.isHidden = false
      } else {
        artistLabel.isHidden = true
      }
    } else {
      artistLabel.text = playable.creatorName
      artistLabel.isHidden = hideArtistSubtitle || (playable.creatorName.isEmpty)
    }

    if let rank = options.rank {
      style = .rank
      trackNumberLabel.text = "\(rank)"
      trackNumberLabel.textColor = options.rankColor ?? UIColor.cassette(.textTertiary)
    } else if isDislayAlbumTrackNumberStyle {
      style = .number
      trackNumberLabel.text = playable.track > 0 ? "\(playable.track)" : ""
      trackNumberLabel.textColor = options.trackNumberColor ?? UIColor.cassette(.textTertiary)
    } else {
      style = .art
      trackNumberLabel.text = nil
    }
    trackNumberLabel.isHidden = (style == .art)

    if style != .number {
      // A station in a list: its own mark, never an empty square (BUG-751). Only the mark: the
      // generic artwork load finishes later and painted its empty placeholder over it.
      if let radio = playable.asRadio {
        entityImage.display(image: RadioMark.image(for: radio, side: 96).image)
      } else {
        entityImage.display(
          theme: appDelegate.storage.settings.accounts.getSetting(playable.account?.info).read
            .themePreference,
          container: playable
        )
      }
    }

    refreshAccessory()
    refreshCacheAndDuration()
    configurePlayIndicator(playable: playable)
    applyCassetteOwnershipDimming()
    setNeedsLayout()
  }

  private func refreshAccessory() {
    if displayMode == .selection {
      let img = UIImageView(image: isMarked ? .checkmark : .circle)
      img.tintColor = isMarked ? UIColor.cassette(.textPrimary) : UIColor.cassette(.textTertiary)
      accessoryView = img
    } else if displayMode == .add {
      let img = UIImageView(image: isMarked ? .checkmark : .plusCircle)
      img.tintColor = isMarked ? UIColor.cassette(.textPrimary) : UIColor.cassette(.textTertiary)
      accessoryView = img
    } else if displayMode == .reorder || playerIndexCb != nil {
      let img = UIImageView(image: .bars)
      // Queue rows: the grip is quieter than the row. The playlist editor (.reorder) keeps the
      // full-ink grip.
      img.tintColor = (playerIndexCb != nil && displayMode != .reorder)
        ? UIColor.cassette(.textTertiary)
        : UIColor.cassette(.textPrimary)
      accessoryView = img
    } else if let download = download {
      if download.error != nil {
        let img = UIImageView(image: .exclamation)
        img.tintColor = UIColor.cassette(.textPrimary)
        accessoryView = img
      } else if download.isFinishedSuccessfully {
        let img = UIImageView(image: .check)
        img.tintColor = UIColor.cassette(.textPrimary)
        accessoryView = img
      } else if download.isDownloading {
        let spinner = UIActivityIndicatorView(style: .medium)
        spinner.startAnimating()
        spinner.tintColor = UIColor.cassette(.textPrimary)
        accessoryView = spinner
      } else {
        accessoryView = nil
      }
    } else {
      accessoryView = nil
    }
  }

  /// The length stands at the end, unless the surface leaves it out, the row is a station, or the row
  /// is the playlist editor's (reordering or picking songs to remove), where it says nothing.
  func refreshCacheAndDuration() {
    guard let playable = playable else { return }
    let isEditing = displayMode == .reorder || displayMode == .selection
    let isDurationVisible = !playable.isRadio && !options.hidesDuration && !isEditing
    durationLabel.isHidden = !isDurationVisible
    durationLabel.text = isDurationVisible ? playable.duration.asColonDurationString : nil
    setNeedsLayout()
  }

  /// Not on the phone: the words, the number and the picture dim (ink alphas only, no new colour).
  /// On-device mode dims harder (the song will not play) than Server Mode (it streams).
  private func applyCassetteOwnershipDimming() {
    let alpha: CGFloat
    switch cassetteIsOwned {
    case .none, .some(true):
      alpha = 1.0
    case .some(false):
      alpha = CassetteLibraryFilterProvider.shared.currentFilter == .everything ? 0.6 : 0.4
    }
    titleLabel.alpha = alpha
    artistLabel.alpha = alpha
    durationLabel.alpha = alpha
    trackNumberLabel.alpha = alpha
    entityImage.alpha = alpha
  }

  // MARK: The playing song

  private func configurePlayIndicator(playable: AbstractPlayable?) {
    guard let playable, appDelegate.player.currentlyPlaying == playable else {
      hidePlayingSymbol()
      return
    }
    showPlayingSymbol()
  }

  /// As the website's TrackRow: on a counted row (a tracklist, a rank) the waveform takes the number's
  /// place and the number hides; on every other row it stands over the picture on the scrim. The length
  /// stays where it is. The title takes the playing record's colour, the waveform's (the website's
  /// `.row[data-on] .rowTitle`, `--pk-tint-text`).
  private func showPlayingSymbol() {
    isPlayingRow = true
    playingSymbolView.isHidden = false
    titleLabel.textColor = CoverTint.nowPlaying.text
    switch style {
    case .number, .rank:
      trackNumberLabel.isHidden = true
      hideArtworkScrim()
    case .art:
      showArtworkScrim()
    case .none:
      hideArtworkScrim()
    }
    contentView.bringSubviewToFront(playingSymbolView)
    updatePlayingSymbolAnimation()
    setNeedsLayout()
  }

  private func hidePlayingSymbol() {
    guard isPlayingRow || !playingSymbolView.isHidden else { return }
    isPlayingRow = false
    playingSymbolView.stopAnimating()
    playingSymbolView.isHidden = true
    titleLabel.textColor = UIColor.cassette(.textPrimary)
    trackNumberLabel.isHidden = (style == .art)
    hideArtworkScrim()
    setNeedsLayout()
  }

  private func showArtworkScrim() {
    if !didInstallArtworkScrim {
      didInstallArtworkScrim = true
      entityImage.addSubview(playingArtworkScrim)
    }
    playingArtworkScrim.frame = entityImage.bounds
    entityImage.bringSubviewToFront(playingArtworkScrim)
    playingArtworkScrim.isHidden = false
  }

  private func hideArtworkScrim() {
    guard didInstallArtworkScrim else { return }
    playingArtworkScrim.isHidden = true
  }

  private func registerPlayingSymbolNotificationsIfNeeded() {
    guard !isPlayingSymbolNotificationRegistered else { return }
    isPlayingSymbolNotificationRegistered = true
    for name in [Notification.Name.playerPlay, .playerPause, .playerStop] {
      appDelegate.notificationHandler.register(
        self,
        selector: #selector(playingSymbolPlayerStateChanged),
        name: name,
        object: nil
      )
    }
  }

  /// Which row owns the mark is read against the live song on every change, so a song that plays on
  /// by itself moves the mark and a row that started playback never keeps a stale one.
  @objc
  private func playingSymbolPlayerStateChanged(notification: Notification) {
    configurePlayIndicator(playable: playable)
  }

  /// The playing record's colour arrives after its cover is read, or moves to the next record: the
  /// playing title follows it, as the waveform's bars do.
  @objc
  private func nowPlayingTintChanged() {
    guard isPlayingRow else { return }
    titleLabel.textColor = CoverTint.nowPlaying.text
  }

  private func updatePlayingSymbolAnimation() {
    if appDelegate.player.isPlaying {
      playingSymbolView.startAnimating()
    } else {
      playingSymbolView.stopAnimating()
    }
  }

  // MARK: Playing

  func playThisSong() {
    guard let playable = playable else { return }
    if let cassetteTapAction {
      cassetteTapAction()
    } else if let playerIndex = playerIndexCb?(self) {
      appDelegate.player.play(playerIndex: playerIndex)
    } else if let context = playContextCb?(self),
              playable.isCached || appDelegate.storage.settings.user.isOnlineMode {
      animateActivation()
      hideSearchBarKeyboardInRootView()
      Haptics.success.vibrate(isHapticsEnabled: appDelegate.storage.settings.user.isHapticsEnabled)
      appDelegate.player.play(context: context)
    }
  }

  private func hideSearchBarKeyboardInRootView() {
    if let basicRootView = rootView as? BasicTableViewController {
      basicRootView.searchController.searchBar.endEditing(true)
    }
  }

  #if targetEnvironment(macCatalyst) // ok
    @objc
    func deleteButtonPressed() {
      if let playerIndexCb = playerIndexCb,
         let playerIndex = playerIndexCb(self),
         let queueVC = rootView as? QueueVC,
         let tableView = queueVC.tableView {
        queueVC.tableView(tableView, commit: .delete, forRowAt: playerIndex.asIndexPath)
      }
      if let playerIndexCb = playerIndexCb,
         let playerIndex = playerIndexCb(self),
         let popupPlayerVC = rootView as? PopupPlayerVC,
         let tableView = popupPlayerVC.tableView {
        popupPlayerVC.tableView(tableView, commit: .delete, forRowAt: playerIndex.asIndexPath)
      }
    }

    @objc
    func playButtonPressed() {
      if appDelegate.player.currentlyPlaying == playable,
         appDelegate.player.isPlaying {
        appDelegate.player.pause()
      } else if appDelegate.player.currentlyPlaying == playable {
        appDelegate.player.play()
      } else {
        playThisSong()
      }
      refreshHoverStyle()
    }

    func refreshHoverStyle() {
      if isHovered {
        if isDeleteButtonAllowedToBeVisible {
          deleteButton.isHidden = false
        } else {
          var buttonImg = UIImage()
          if appDelegate.player.currentlyPlaying == playable,
             appDelegate.player.isPlaying {
            buttonImg = appDelegate.player.isStopInsteadOfPause ? UIImage.stop : UIImage.pause
          } else {
            buttonImg = UIImage.play
          }
          if style == .number {
            trackNumberLabel.isHidden = true
            playOverNumberButton.isHidden = false
            playOverNumberButton.tintColor = CassetteTheme.UIColors.ink
            playOverNumberButton.setImage(buttonImg, for: .normal)
            playOverArtworkButton.isHidden = true
          } else {
            playOverArtworkButton.isHidden = false
            playOverArtworkButton.tintColor = .white
            playOverArtworkButton.setImage(buttonImg, for: .normal)
            playOverNumberButton.isHidden = true
          }
        }
        backgroundColor = (rootView is PopupPlayerVC) ?
          CassetteTheme.UIColors.bg2.withAlphaComponent(0.2) :
          CassetteTheme.UIColors.bg2
      } else {
        playOverArtworkButton.isHidden = true
        playOverNumberButton.isHidden = true
        trackNumberLabel.isHidden = (style == .art)
        configurePlayIndicator(playable: playable)
        deleteButton.isHidden = true
        backgroundColor = .clear
      }
    }

    @objc
    func hovering(_ recognizer: UIHoverGestureRecognizer) {
      switch recognizer.state {
      case .began:
        isHovered = true
        refreshHoverStyle()
      case .ended:
        isHovered = false
        refreshHoverStyle()
      default:
        if !isHovered {
          isHovered = true
          refreshHoverStyle()
        }
      }
    }

    @objc
    func doubleTap(sender: UITapGestureRecognizer) {
      if sender.state == .ended, displayMode == .normal {
        playThisSong()
      }
    }

    @objc
    private func playerStateChangedForHover(notification: Notification) {
      guard isHovered else { return }
      refreshHoverStyle()
    }

  #else

    @objc
    func singleTap(sender: UITapGestureRecognizer) {
      if sender.state == .ended, displayMode == .normal {
        playThisSong()
      }
    }
  #endif
}

// MARK: UIContextMenuInteractionDelegate

extension TrackRowCell: UIContextMenuInteractionDelegate {
  func contextMenuInteraction(
    _ interaction: UIContextMenuInteraction,
    configurationForMenuAtLocation location: CGPoint
  )
    -> UIContextMenuConfiguration? {
    guard let playable = playable,
          let rootView = rootView,
          playContextCb != nil,
          playerIndexCb == nil,
          displayMode == .normal,
          !playable.isRadio
    else { return nil }
    let playContext = { [weak self] () -> PlayContext? in
      guard let self else { return nil }
      return playContextCb?(self)
    }
    return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in
      UIMenu(
        children: EntityPreviewActionBuilder(
          container: playable,
          on: rootView,
          playContextCb: playContext,
          playerIndexCb: nil
        ).createMenuActions()
      )
    }
  }
}

// MARK: - CassetteTrackSubtitle

/// Display-time track subtitle for album / artist contexts. Keep aligned with
/// apps/cassette/src/lib/dashboard/track-subtitle.ts.
enum CassetteTrackSubtitle {
  private static let featInfixPattern =
    #"^(.*?)\s+(feat\.|featuring|ft\.|with)\s+(.+)$"#
  private static let featParenPattern =
    #"^(.*?)\s*[\[({]\s*(feat\.|featuring|ft\.|with)\s+(.+?)\s*[\])}]\s*$"#

  static func contextual(trackArtist: String?, contextArtist: String?) -> String? {
    let track = trackArtist?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    if track.isEmpty { return nil }
    let ctx = contextArtist?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    if ctx.isEmpty { return track }

    // Exact match only: a normalize that strips "feat." would hide guests.
    if track.lowercased() == ctx.lowercased() { return nil }

    for pattern in [featInfixPattern, featParenPattern] {
      guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
      else { continue }
      let range = NSRange(track.startIndex ..< track.endIndex, in: track)
      guard let match = regex.firstMatch(in: track, options: [], range: range),
            match.numberOfRanges >= 4,
            let primaryRange = Range(match.range(at: 1), in: track),
            let guestsRange = Range(match.range(at: 3), in: track)
      else { continue }
      let primary = String(track[primaryRange]).trimmingCharacters(in: .whitespacesAndNewlines)
      let guests = String(track[guestsRange]).trimmingCharacters(in: .whitespacesAndNewlines)
      if !primary.isEmpty, !guests.isEmpty, sameArtist(primary, ctx) {
        let collapsed = guests.replacingOccurrences(
          of: #"\s+"#,
          with: " ",
          options: .regularExpression
        )
        return "feat. \(collapsed)"
      }
    }
    if sameArtist(track, ctx) { return nil }
    return track
  }

  private static func sameArtist(_ a: String, _ b: String) -> Bool {
    a.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
      == b.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
  }
}
