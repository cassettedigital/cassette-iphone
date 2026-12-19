//
//  ResumeCardCell.swift
//  Amperfy
//
//  cassette redesign (Surface 4): full-width "Resume" card that leads the
//  Home screen. Sourced from the lastPlayedDate FRCs via HomeManager (live
//  queue first, then most recently played).
//
//  The now-playing card (nowplaying/spec.md, the founder's 11-29 round): one card, the same
//  anatomy as the windows' CardFrame at the phone's density. The iPhone player's wash behind the
//  whole card (RecordWashView, the kit's `Wash`); the record's name in the card title, as written,
//  up to three lines (four with no artist under it), then cut at a whole word; the artist in the
// italic answer, in the record's ink; under them, a quiet progress line while the position is
// known, its room held so the words never move. The words' block is centred on the card, on the
// play disc's line; the disc sits on
//  the card's right side, as today's card has it. No RESUME label (the section already says it)
//  and no shadow from the wash. The cover at the card's start, the words beside it: layout A,
//  `beside`, the founder's pick of 2026-11-29.
//

import AmperfyKit
import SwiftUI
import UIKit

// MARK: - ResumeCardCell

class ResumeCardCell: BasicCollectionCell {
  /// Lately's first tile (card #1822, the phones' pick A): a square cover the size of the row's
  /// other tiles with the play key on it, the name under it, the artist in the record's colour and
  /// the progress line. The wide card (false) is drawn while the cloud's Home doesn't join rows.
  class var isTile: Bool { false }
  private var isTile: Bool { type(of: self).isTile }
  /// The cover's side: the card's, or the row's tile width.
  private var coverSide: CGFloat { isTile ? AlbumCarousel.mockItemWidth : Self.cover }

  /// The cover and its padding.
  static let cardHeight: CGFloat = 136
  /// The card's padding round the cover, and the gap to the words.
  private static let padding: CGFloat = 12
  private static let gap: CGFloat = 16
  private static let cover: CGFloat = cardHeight - 2 * padding
  /// The empty room between the name's line top and its letters (the cap height): the words'
  /// block is centred on what shows (the letters down to the progress line), not on the air above
  /// the first line.
  private static let nameCapInset: CGFloat = {
    let font = UIFont.cassette(.cardTitle)
    return max(font.ascender - font.capHeight, 0)
  }()

  private static let progressHeight: CGFloat = 3
  /// The progress line's track: the paper's ink at this strength (the kit's track).
  private static let progressTrack: CGFloat = 0.14
  private static let artworkCorner: CornerRadius = .verySmall

  /// Plays (or pauses, while this record plays) from the disc. Home resumes the record.
  var onPlayTapped: (() -> ())?
  /// Whether the player's current song belongs to this card's record (Home knows how to ask).
  var isCurrentRecord: (() -> Bool)?

  /// The card: the lit-card corner, clipped, its hairline the glass's rim.
  private let cardView: UIView = {
    let view = UIView()
    view.translatesAutoresizingMaskIntoConstraints = false
    view.backgroundColor = UIColor.cassette(.surfaceElevated)
    view.layer.cornerRadius = CassetteRadius.litCard
    view.layer.cornerCurve = .continuous
    view.clipsToBounds = true
    return view
  }()

  /// The wash behind the whole card.
  private let washView: RecordWashView = {
    let view = RecordWashView()
    view.translatesAutoresizingMaskIntoConstraints = false
    return view
  }()

  private let artworkView: EntityImageView = {
    let view = EntityImageView(
      frame: CGRect(x: 0, y: 0, width: ResumeCardCell.cardHeight, height: ResumeCardCell.cardHeight)
    )
    view.translatesAutoresizingMaskIntoConstraints = false
    return view
  }()

  /// A made-for-you mix's picture in the cover's place (BUG-1382): the art its Home tile draws
  /// (`MadeForYouArt`, four of its covers or the mood's drawing), made the first time a mix shows.
  private var mixArtView: (UIView & UIContentView)?

  /// The record's name in the card title, as the artist writes it (C-names-as-written, card
  /// 1267), growing up to three lines (the founder,
  /// 2026-11-29), four with no artist under it (BUG-1387, `ResumeCardName`), then cut at a whole
  /// word.
  private let nameLabel: WholeWordNameLabel = {
    let label = WholeWordNameLabel()
    label.numberOfLines = ResumeCardName.lines
    label.lineBreakMode = .byTruncatingTail
    return label
  }()

  /// The artist, the italic answer in the record's ink.
  private let artistLabel: UILabel = {
    let label = UILabel()
    label.numberOfLines = 1
    label.lineBreakMode = .byTruncatingTail
    return label
  }()

  /// While the position is known: the track in the paper's ink, the played part in the record's.
  /// Hidden by its alpha, never taken out of the stack, so the name and the artist hold their place
  /// whether it shows or not.
  private let progressTrack: UIView = {
    let view = UIView()
    view.translatesAutoresizingMaskIntoConstraints = false
    view.layer.cornerRadius = ResumeCardCell.progressHeight / 2
    view.clipsToBounds = true
    view.alpha = 0
    return view
  }()

  private let progressFill = UIView()
  /// The played share, 0 to 1; nil while the card doesn't know where the song is.
  private var progress: Double?

  /// The tile's name: one line, in the type the row's album tiles draw theirs.
  private let tileNameLabel: UILabel = {
    let label = UILabel()
    label.numberOfLines = 1
    label.lineBreakMode = .byTruncatingTail
    label.font = UIFont.cassette(.rowTitle)
    label.textColor = UIColor.cassette(.textPrimary)
    return label
  }()

  private lazy var textStack: UIStackView = {
    let stack = UIStackView(arrangedSubviews: [isTile ? tileNameLabel : nameLabel, artistLabel, progressTrack])
    stack.translatesAutoresizingMaskIntoConstraints = false
    stack.axis = .vertical
    stack.alignment = .fill
    stack.spacing = 2
    stack.setCustomSpacing(4, after: nameLabel)
    stack.setCustomSpacing(8, after: artistLabel)
    return stack
  }()

  /// The card's play key (the kit's PlayKey, card job, alone on the card's wash): play, pause while the record plays.
  private lazy var playButton: CassettePlayKey = {
    // the tile's key sits on its cover, as the row's album tiles carry theirs
    let button = isTile ? CassettePlayKey(job: .row, on: .picture) : CassettePlayKey(job: .card, on: .calm)
    button.translatesAutoresizingMaskIntoConstraints = false
    button.addAction(UIAction { [weak self] _ in self?.discTapped() }, for: .touchUpInside)
    return button
  }()

  // cassette: "Checking for updates" state. On a pull-to-refresh the card swaps its
  // resume content for this centered spinner + label at the SAME height, instead of
  // a pull spinner that opens and closes a gap at the top - the Home never changes
  // height. See HomeVC.setCheckingForUpdates.
  private let checkingSpinner: UIActivityIndicatorView = {
    let view = UIActivityIndicatorView(style: .medium)
    view.color = UIColor.cassette(.textSecondary)
    view.hidesWhenStopped = false
    return view
  }()

  private let checkingLabel: UILabel = {
    let label = UILabel()
    label.font = UIFont.cassette(.miniTitle)
    label.textColor = UIColor.cassette(.textSecondary)
    label.text = "Checking for updates"
    return label
  }()

  private lazy var checkingStack: UIStackView = {
    let stack = UIStackView(arrangedSubviews: [checkingSpinner, checkingLabel])
    stack.translatesAutoresizingMaskIntoConstraints = false
    stack.axis = .horizontal
    stack.spacing = 10
    stack.alignment = .center
    stack.isHidden = true
    return stack
  }()

  /// The record whose artwork is up (HomeManager's stable id).
  private var displayedContainerID: String?
  /// Which record's light the card shows (a cover path, a playlist's cover, or none).
  /// HomeVC redraws the card on every apply, so an unchanged key skips the work.
  private var coverKey: String?
  /// Replaced on every new record and on reuse: a tint read for an earlier record is
  /// dropped when it lands (the PopupPlayer staleness guard).
  private var tintToken = UUID()
  /// The record's ink for the artist line and the played part.
  private var tint: CoverTint = .neutral
  private var isPlaying = false
  /// Reads the player once a second while the card is on screen.
  private var playbackTimer: Timer?

  override init(frame: CGRect) {
    super.init(frame: frame)
    setupSubviews()
    observeCoverLanding()
  }

  required init?(coder: NSCoder) {
    super.init(coder: coder)
    setupSubviews()
    observeCoverLanding()
  }

  /// The playlist the card shows and its artwork setting, so a picked cover that lands
  /// after the card lit from the preset lights it again at once (BUG-461), rather than at
  /// Home's next redraw.
  private var shownPlaylist: (playlist: Playlist, preference: ArtworkDisplayPreference)?
  /// The record the card shows, so its cover landing redraws the card (round 1202).
  private var shownRecord: PlayableContainable?
  /// Hears every account's cover downloads.
  private var accountNotificationHandler: AccountNotificationHandler?

  private func observeCoverLanding() {
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(playlistCoverLanded(_:)),
      name: CassetteCloudPlaylistBridge.coverDidLand,
      object: nil
    )
    let handler = AccountNotificationHandler(
      storage: appDelegate.storage,
      notificationHandler: appDelegate.notificationHandler
    )
    handler.registerCallbackForAllAccounts { [weak self] accountInfo in
      guard let self else { return }
      appDelegate.notificationHandler.register(
        self,
        selector: #selector(coverLanded(_:)),
        name: .downloadFinishedSuccess,
        object: appDelegate.getMeta(accountInfo).artworkDownloadManager
      )
    }
    accountNotificationHandler = handler
  }

  /// The cover this card's record shows, when it has one to download (an album's, or an
  /// artist's own photo).
  private static func coverArtwork(of container: PlayableContainable) -> Artwork? {
    if let album = container as? Album { return album.artwork }
    if let artist = container as? Artist { return artist.artwork }
    return nil
  }

  /// The record's cover landed after the card drew (the founder's build 9 picture: a letter on
  /// the card while On Repeat showed the same record's cover). Draw it, with its light, in
  /// place: the record hasn't changed, so the cover doesn't settle in again. The card doesn't ask
  /// for the cover itself: the page or shelf that showed the record asked, and a second ask for a
  /// cover already on its way fetches it twice.
  @objc
  private func coverLanded(_ notification: Notification) {
    guard let record = shownRecord,
          let landed = DownloadNotification.fromNotification(notification),
          Self.coverArtwork(of: record)?.uniqueID == landed.id
    else { return }
    Task { @MainActor [weak self] in
      guard let self, let record = shownRecord else { return }
      let setting = appDelegate.storage.settings.accounts.getSetting(record.account?.info).read
      artworkView.display(
        theme: setting.themePreference,
        container: record,
        cornerRadius: Self.artworkCorner
      )
      light(from: Self.coverSource(of: record, artworkPreference: setting.artworkDisplayPreference))
    }
  }

  @objc
  private func playlistCoverLanded(_ notification: Notification) {
    guard let shown = shownPlaylist, notification.object as? String == shown.playlist.id
    else { return }
    light(from: Self.coverSource(of: shown.playlist, artworkPreference: shown.preference))
  }

  override func prepareForReuse() {
    super.prepareForReuse()
    onPlayTapped = nil
    isCurrentRecord = nil
    setChecking(false)
    displayedContainerID = nil
    shownPlaylist = nil
    shownRecord = nil
    showMixArt(false)
    coverKey = nil
    tintToken = UUID()
    washView.clear()
    applyTint(.neutral)
    setPlayback(playing: false, progress: nil)
  }

  /// Swap between the resume content and the "Checking for updates" state, in
  /// place, at the same card height. The caller (HomeVC) turns it on for the
  /// duration of a pull-to-refresh and off when the refresh settles.
  func setChecking(_ checking: Bool) {
    checkingStack.isHidden = !checking
    if checking { checkingSpinner.startAnimating() } else { checkingSpinner.stopAnimating() }
    artworkView.isHidden = checking || mixArtView?.isHidden == false
    if checking { mixArtView?.alpha = 0 } else { mixArtView?.alpha = 1 }
    textStack.isHidden = checking
    playButton.isHidden = checking
    isUserInteractionEnabled = !checking
  }

  private func setupSubviews() {
    if isTile {
      setupTile()
      return
    }
    contentView.backgroundColor = .clear
    contentView.addSubview(cardView)
    cardView.addSubview(washView)
    cardView.addSubview(artworkView)
    cardView.addSubview(textStack)
    cardView.addSubview(playButton)
    cardView.addSubview(checkingStack)
    progressTrack.addSubview(progressFill)

    NSLayoutConstraint.activate([
      cardView.topAnchor.constraint(equalTo: contentView.topAnchor),
      cardView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
      cardView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      cardView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),

      washView.topAnchor.constraint(equalTo: cardView.topAnchor),
      washView.bottomAnchor.constraint(equalTo: cardView.bottomAnchor),
      washView.leadingAnchor.constraint(equalTo: cardView.leadingAnchor),
      washView.trailingAnchor.constraint(equalTo: cardView.trailingAnchor),

      checkingStack.centerXAnchor.constraint(equalTo: cardView.centerXAnchor),
      checkingStack.centerYAnchor.constraint(equalTo: cardView.centerYAnchor),

      artworkView.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: Self.padding),
      artworkView.centerYAnchor.constraint(equalTo: cardView.centerYAnchor),
      artworkView.widthAnchor.constraint(equalToConstant: Self.cover),
      artworkView.heightAnchor.constraint(equalToConstant: Self.cover),

      textStack.leadingAnchor.constraint(equalTo: artworkView.trailingAnchor, constant: Self.gap),
      // the words, and the progress line under them, stop a gap before the disc's column
      textStack.trailingAnchor.constraint(equalTo: playButton.leadingAnchor, constant: -Self.gap),
      // the words' block (the name, the artist, the progress line's held room) centred on the card,
      // on the disc's line; a long name grows it both ways, never past the cover's top or foot
      centred(textStack.centerYAnchor.constraint(
        equalTo: artworkView.centerYAnchor,
        constant: -Self.nameCapInset / 2
      )),
      roomAbove(textStack.topAnchor.constraint(
        greaterThanOrEqualTo: artworkView.topAnchor,
        constant: -Self.nameCapInset
      )),
      textStack.bottomAnchor.constraint(lessThanOrEqualTo: artworkView.bottomAnchor),

      progressTrack.heightAnchor.constraint(equalToConstant: Self.progressHeight),

      // the disc on the card's right side, centred: nothing sits on the cover
      playButton.trailingAnchor.constraint(
        equalTo: cardView.trailingAnchor,
        constant: -Self.padding
      ),
      playButton.centerYAnchor.constraint(equalTo: cardView.centerYAnchor),
    ])
    // the card's hairline: the glass's rim, ink at 6%
    cardView.cassetteOnAppearanceChange {
      $0.layer.borderWidth = 1.0 / max($0.traitCollection.displayScale, 1.0)
      $0.layer.borderColor = UIColor.cassette(.textPrimary).withAlphaComponent(0.06).cgColor
    }
    progressTrack.cassetteOnAppearanceChange {
      $0.backgroundColor = UIColor.cassette(.textPrimary)
        .withAlphaComponent(ResumeCardCell.progressTrack)
    }
    applyTint(.neutral)
  }

  /// The tile: the cover on top, square, with the key on it; the words under it, as an album
  /// tile's; no card and no wash, the record's colour is in the artist line and the progress line.
  private func setupTile() {
    contentView.backgroundColor = .clear
    contentView.addSubview(cardView)
    cardView.backgroundColor = .clear
    cardView.layer.cornerRadius = 0
    cardView.clipsToBounds = false
    washView.isHidden = true
    cardView.addSubview(artworkView)
    cardView.addSubview(textStack)
    cardView.addSubview(playButton)
    cardView.addSubview(checkingStack)
    progressTrack.addSubview(progressFill)
    // As AlbumCollectionCell.xib lays a Home row's album tile: the cover centred in the space over a 41pt words
    // block (title 22, gap 4, artist 16), so the Resume tile's cover and words line up with the tiles beside it.
    // The progress line hangs under the artist line, below the block.
    textStack.setCustomSpacing(4, after: tileNameLabel)
    textStack.setCustomSpacing(4, after: artistLabel)
    let coverBox = UILayoutGuide()
    cardView.addLayoutGuide(coverBox)
    let inset = CassetteKitTokens.Component.PlayDisc.inset
    NSLayoutConstraint.activate([
      coverBox.topAnchor.constraint(equalTo: cardView.topAnchor),
      coverBox.bottomAnchor.constraint(equalTo: cardView.bottomAnchor, constant: -41),
      coverBox.leadingAnchor.constraint(equalTo: cardView.leadingAnchor),
      coverBox.trailingAnchor.constraint(equalTo: cardView.trailingAnchor),
      tileNameLabel.heightAnchor.constraint(equalToConstant: 22),
      artistLabel.heightAnchor.constraint(equalToConstant: 16),

      cardView.topAnchor.constraint(equalTo: contentView.topAnchor),
      cardView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
      cardView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      cardView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),

      artworkView.centerYAnchor.constraint(equalTo: coverBox.centerYAnchor),
      artworkView.leadingAnchor.constraint(equalTo: cardView.leadingAnchor),
      artworkView.widthAnchor.constraint(equalToConstant: coverSide),
      artworkView.heightAnchor.constraint(equalToConstant: coverSide),
      artworkView.trailingAnchor.constraint(lessThanOrEqualTo: cardView.trailingAnchor),

      checkingStack.centerXAnchor.constraint(equalTo: artworkView.centerXAnchor),
      checkingStack.centerYAnchor.constraint(equalTo: artworkView.centerYAnchor),

      textStack.topAnchor.constraint(equalTo: coverBox.bottomAnchor),
      textStack.leadingAnchor.constraint(equalTo: artworkView.leadingAnchor),
      textStack.trailingAnchor.constraint(equalTo: artworkView.trailingAnchor),

      progressTrack.heightAnchor.constraint(equalToConstant: Self.progressHeight),

      playButton.trailingAnchor.constraint(equalTo: artworkView.trailingAnchor, constant: -inset),
      playButton.bottomAnchor.constraint(equalTo: artworkView.bottomAnchor, constant: -inset),
    ])
    progressTrack.cassetteOnAppearanceChange {
      $0.backgroundColor = UIColor.cassette(.textPrimary)
        .withAlphaComponent(ResumeCardCell.progressTrack)
    }
    applyTint(.neutral)
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    // the card lays the progress line out in its own pass, after this one: size it first
    contentView.layoutIfNeeded()
    layoutProgress()
  }

  /// The letters' limit at the cover's top gives way a point or two before a three-line name
  /// loses a line: below the labels' hold on their own height (750), so the solver never squeezes a
  /// label. The foot never gives: the progress line never drops below the cover.
  private func roomAbove(_ constraint: NSLayoutConstraint) -> NSLayoutConstraint {
    constraint.priority = UILayoutPriority(700)
    return constraint
  }

  /// The block's centre gives way first, to the cover's top and foot.
  private func centred(_ constraint: NSLayoutConstraint) -> NSLayoutConstraint {
    constraint.priority = UILayoutPriority(650)
    return constraint
  }

  private func layoutProgress() {
    let share = CGFloat(min(max(progress ?? 0, 0), 1))
    progressFill.frame = CGRect(
      x: 0,
      y: 0,
      width: progressTrack.bounds.width * share,
      height: Self.progressHeight
    )
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    playbackTimer?.invalidate()
    playbackTimer = nil
    guard window != nil else { return }
    readPlayer()
    let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.readPlayer() }
    }
    RunLoop.main.add(timer, forMode: .common)
    playbackTimer = timer
  }

  /// The record: its name and its artist (HomeVC redraws the card on every apply).
  func display(container: PlayableContainable) {
    showMixArt(false)
    // HomeVC sets the card again on every apply: the label cuts again only when the name changes
    nameLabel.name = container.name
    tileNameLabel.text = container.name
    artistLabel.isHidden = Self.artistName(of: container) == nil
    nameLabel.numberOfLines = ResumeCardName.lines(withArtist: !artistLabel.isHidden)
    let setting = appDelegate.storage.settings.accounts.getSetting(container.account?.info).read
    // HomeVC redraws the card on every apply; the artwork only reloads when the record changes,
    // so it never blinks.
    let containerID = HomeManager.stableID(for: container)
    if containerID != displayedContainerID {
      displayedContainerID = containerID
      artworkView.display(
        theme: setting.themePreference,
        container: container,
        cornerRadius: Self.artworkCorner
      )
      settleCover()
    }
    shownArtist = Self.artistName(of: container)
    applyTint(tint)
    accessibilityLabel = ["Resume \(container.name)", shownArtist]
      .compactMap { $0 }
      .joined(separator: ", ")
    shownPlaylist = (container as? Playlist).map { ($0, setting.artworkDisplayPreference) }
    shownRecord = container
    light(from: Self.coverSource(
      of: container,
      artworkPreference: setting.artworkDisplayPreference
    ))
    readPlayer()
  }

  private var shownArtist: String?

  // MARK: - A mix (BUG-1382)

  /// A made-for-you mix the queue was started from: its name, no artist line (as a playlist
  /// shows none), its own picture, and the wash lit from that picture. HomeVC redraws the card
  /// on every apply, so the picture changes only when the mix or its covers do.
  func display(mix: HomeManager.MadeForYouMix, coverPaths: [String]) {
    nameLabel.name = mix.title
    tileNameLabel.text = mix.title
    shownArtist = nil
    artistLabel.isHidden = true
    nameLabel.numberOfLines = ResumeCardName.lines(withArtist: false)
    shownPlaylist = nil
    shownRecord = nil
    let containerID = "mix-\(mix.id)|\(coverPaths.joined(separator: "|"))|\(mix.coverVariant ?? "")"
    if containerID != displayedContainerID {
      let isNewMix = displayedContainerID?.hasPrefix("mix-\(mix.id)|") != true
      displayedContainerID = containerID
      let side = coverSide
      let art = UIHostingConfiguration {
        MadeForYouArt(mix: mix, coverPaths: coverPaths, side: side)
          .clipShape(RoundedRectangle(cornerRadius: Self.artworkCorner.asCGFloat))
      }
      .margins(.all, 0)
      if let mixArtView, mixArtView.supports(art) {
        mixArtView.configuration = art
      } else {
        mixArtView?.removeFromSuperview()
        let view = art.makeContentView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        cardView.insertSubview(view, aboveSubview: artworkView)
        NSLayoutConstraint.activate([
          view.leadingAnchor.constraint(equalTo: artworkView.leadingAnchor),
          view.trailingAnchor.constraint(equalTo: artworkView.trailingAnchor),
          view.topAnchor.constraint(equalTo: artworkView.topAnchor),
          view.bottomAnchor.constraint(equalTo: artworkView.bottomAnchor),
        ])
        mixArtView = view
      }
      if isNewMix { settleCover() }
    }
    showMixArt(true)
    applyTint(tint)
    accessibilityLabel = "Resume \(mix.title)"
    light(from: Self.mixSource(of: mix, coverPaths: coverPaths))
    readPlayer()
  }

  /// The mix's picture shows in the cover's place, or the record's cover does.
  private func showMixArt(_ shows: Bool) {
    mixArtView?.isHidden = !shows
    artworkView.isHidden = shows || !checkingStack.isHidden
    if !shows, displayedContainerID?.hasPrefix("mix-") == true { displayedContainerID = nil }
  }

  /// Where a mix's light comes from: the composite of the four covers its picture shows, a
  /// mood mix's drawn cover once it is in hand, else the first of its covers on disk.
  private static func mixSource(of mix: HomeManager.MadeForYouMix, coverPaths: [String]) -> CoverSource {
    if case .mood = mix.kind {
      if let address = MixCoverCache.address(for: mix), let drawn = MixCoverCache.cached(address) {
        return .image(drawn, key: "mix-cover:\(address.absoluteString)")
      }
      return coverPaths.first.map { .file($0) } ?? .none
    }
    guard !coverPaths.isEmpty else { return .none }
    return .mosaic(coverPaths)
  }

  /// The artist line: an album's artist; a playlist or an artist has none of its own.
  private static func artistName(of container: PlayableContainable) -> String? {
    guard let album = container as? Album, let name = album.artist?.name,
          !name.isEmpty else { return nil }
    return name
  }

  /// The cover settles in once when a new record arrives: up 8 from 0.985, on the kit's spring.
  /// Never a fade; with Reduce Motion it simply appears.
  private func settleCover() {
    guard window != nil, !UIAccessibility.isReduceMotionEnabled else { return }
    let pictures: [UIView] = [artworkView] + (mixArtView.map { [$0] } ?? [])
    for picture in pictures {
      picture.transform = CGAffineTransform(translationX: 0, y: 8).scaledBy(x: 0.985, y: 0.985)
    }
    UIView.animate(
      withDuration: CassetteKitTokens.Motion.cover,
      delay: 0,
      usingSpringWithDamping: 0.78,
      initialSpringVelocity: 0
    ) {
      for picture in pictures { picture.transform = .identity }
    }
  }

  // MARK: - Playback

  /// The disc pauses while this record plays; otherwise Home resumes it.
  private func discTapped() {
    if isPlaying {
      appDelegate.player.pause()
      readPlayer()
    } else {
      onPlayTapped?()
    }
  }

  /// Whether this record plays, and where its song is, from the player.
  private func readPlayer() {
    let player = appDelegate.player
    guard isCurrentRecord?() == true else {
      setPlayback(playing: false, progress: nil)
      return
    }
    // after a relaunch the player hasn't loaded the song until it plays: the song's saved place
    // and length stand in, so a paused card still shows where it stopped
    let song = player.currentlyPlaying
    let loaded = player.duration > 0
    let duration = loaded ? player.duration : Double(song?.duration ?? 0)
    let elapsed = loaded ? player.elapsedTime : Double(song?.playProgress ?? 0)
    let known = duration > 0 ? elapsed / duration : nil
    setPlayback(playing: player.isPlaying, progress: known)
  }

  private func setPlayback(playing: Bool, progress: Double?) {
    if playing != isPlaying {
      isPlaying = playing
      playButton.glyph = playing ? .pause : .play
      playButton.accessibilityLabel = playing ? "Pause" : "Play"
    }
    washView.isPlaying = playing
    let wasShown = progressTrack.alpha > 0
    progressTrack.alpha = progress == nil ? 0 : 1
    let previous = self.progress
    self.progress = progress
    guard let progress else { return }
    // the played part moves on a 1s linear step while it plays; a jump back (a new song) doesn't
    // animate, and nothing moves with Reduce Motion
    let moves = playing && wasShown && (previous ?? 0) <= progress && !UIAccessibility
      .isReduceMotionEnabled
    if moves {
      UIView.animate(withDuration: 1, delay: 0, options: [.curveLinear, .beginFromCurrentState]) {
        self.layoutProgress()
      }
    } else {
      layoutProgress()
    }
  }

  // MARK: - The record's light

  private enum CoverSource {
    /// A cover file on disk (an album's cover, or an artist's own photo).
    case file(String)
    /// A playlist's own cover: the person's pick, else its preset (never album art).
    case playlist(id: String, key: String)
    /// A mix's picture of four covers (BUG-1382): the composite, made small off the main thread.
    case mosaic([String])
    /// A picture already in hand (a mood mix's drawn cover).
    case image(UIImage, key: String)
    case none

    @MainActor
    var key: String {
      switch self {
      // The foundation's cover key (the path plus the file's date): a cover replaced at the
      // same path lights the card again, in the colour every other surface reads. Read once per
      // cover until a picture lands (CoverFileMemo), not on every configure.
      case let .file(path): return CoverFileMemo.tintKey(forCoverPath: path)
      case let .playlist(_, key): return key
      case let .mosaic(paths):
        return "mosaic:" + paths.map { CoverFileMemo.tintKey(forCoverPath: $0) }
          .joined(separator: "|")
      case let .image(_, key): return key
      case .none: return "none"
      }
    }
  }

  private static func coverSource(
    of container: PlayableContainable,
    artworkPreference: ArtworkDisplayPreference
  )
    -> CoverSource {
    if let playlist = container as? Playlist {
      guard !playlist.id.isEmpty else { return .none }
      let pick = CassetteCloudPlaylistBridge.storedCoverUrl(for: playlist.id) ?? "preset"
      // A pick not downloaded yet lights from the preset under its own key, so the pick's
      // colour is read fresh (not the preset's, cached) once it lands.
      let state = CassetteCloudPlaylistBridge.hasLocalCover(for: playlist.id) ? "own" : "pending"
      return .playlist(id: playlist.id, key: "playlist-cover:\(playlist.id):\(pick):\(state)")
    }
    let entity: AbstractLibraryEntity?
    if let artist = container as? Artist {
      // Only the artist's OWN photo: a shared artwork row can carry someone else's face.
      entity = artist.hasOwnPhotoOnDisk ? artist : nil
    } else {
      entity = container as? Album
    }
    guard let path = entity?.imagePath(setting: artworkPreference),
          FileManager.default.fileExists(atPath: path)
    else { return .none }
    return .file(path)
  }

  /// Light the card from `source`: the neutral tint at once, then the record's own glow
  /// and tint as they are read off the main thread. Nothing changes when the card already
  /// shows this record.
  private func light(from source: CoverSource) {
    guard source.key != coverKey else { return }
    coverKey = source.key
    let token = UUID()
    tintToken = token
    applyTint(.neutral)
    switch source {
    case let .file(path):
      washView.show(coverPath: path)
      if let hit = CoverTint.cached(coverPath: path) {
        applyTint(hit)
        return
      }
      Task { @MainActor [weak self] in
        guard let tint = await CoverTint.resolve(coverPath: path) else { return }
        guard let self, tintToken == token else { return }
        applyTint(tint)
      }
    case let .playlist(id, key):
      Task { @MainActor [weak self] in
        let image = await Task.detached(priority: .utility) {
          CassetteCloudPlaylistBridge.displayCoverImage(for: id)
        }.value
        guard let self, tintToken == token else { return }
        guard let image else {
          washView.clear()
          return
        }
        washView.show(image: image, key: key)
        let tint = await CoverTint.resolve(image: image, key: key)
        guard tintToken == token else { return }
        applyTint(tint)
      }
    case let .mosaic(paths):
      let key = source.key
      Task { @MainActor [weak self] in
        let image = await Task.detached(priority: .utility) { Self.mosaic(of: paths) }.value
        guard let self, tintToken == token else { return }
        guard let image else {
          washView.clear()
          return
        }
        washView.show(image: image, key: key)
        let tint = await CoverTint.resolve(image: image, key: key)
        guard tintToken == token else { return }
        applyTint(tint)
      }
    case let .image(image, key):
      washView.show(image: image, key: key)
      Task { @MainActor [weak self] in
        let tint = await CoverTint.resolve(image: image, key: key)
        guard let self, tintToken == token else { return }
        applyTint(tint)
      }
    case .none:
      washView.clear()
    }
  }

  /// A mix's four covers in one small picture, laid out as its tile lays them (in mix order,
  /// repeated to make four), for the wash's light and the card's ink.
  private nonisolated static func mosaic(of paths: [String]) -> UIImage? {
    let side: CGFloat = 64
    let half = side / 2
    let covers = paths.compactMap { AmbientSourceDecoder.thumbnail(contentsOfFile: $0, maxPixelSize: Int(half)) }
    guard !covers.isEmpty else { return nil }
    let format = UIGraphicsImageRendererFormat.default()
    format.scale = 1
    return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
      for slot in 0 ..< 4 {
        let origin = CGPoint(x: CGFloat(slot % 2) * half, y: CGFloat(slot / 2) * half)
        covers[slot % covers.count].draw(in: CGRect(origin: origin, size: CGSize(width: half, height: half)))
      }
    }
  }

  /// The record's ink: the artist line and the played part; the wash's room.
  private func applyTint(_ tint: CoverTint) {
    self.tint = tint
    if let shownArtist {
      if isTile {
        // the row's album tiles' second line, in the record's colour
        artistLabel.attributedText = NSAttributedString(
          string: shownArtist,
          attributes: [.font: UIFont.cassette(.cardSubtitle), .foregroundColor: tint.text]
        )
      } else {
        artistLabel.attributedText = NSAttributedString.cassette(
          shownArtist,
          .answerCompact,
          color: tint.text
        )
      }
    }
    progressFill.backgroundColor = tint.text
    washView.setTint(tint)
  }
}

/// Lately's first tile (card #1822, pick A): ResumeCardCell's tile form.
final class ResumeTileCell: ResumeCardCell {
  override class var isTile: Bool { true }
}

// MARK: - WholeWordNameLabel

/// The Resume card's record name. A name too long for its lines ends on the last whole word that
/// fits and isn't a joining word, the ellipsis right after it ("BACK…", never "BACK OF THE…" or
/// "THE DRIVE…"; `ResumeCardName.cut`). It cuts in its own layout pass, so it follows the width it
/// is finally given, not the one the cell's pass first saw. UIKit's own cut stays as the fallback
/// for one word longer than a whole line.
private final class WholeWordNameLabel: UILabel {
  /// The name in full; the label shows it, or its cut.
  var name = "" {
    didSet {
      guard name != oldValue else { return }
      fitAgain()
    }
  }

  /// A name with no artist under it may take a line more: cut again for it.
  override var numberOfLines: Int {
    didSet {
      guard numberOfLines != oldValue else { return }
      fitAgain()
    }
  }

  private func fitAgain() {
    fittedWidth = nil
    attributedText = ResumeCardName.text(name)
    setNeedsLayout()
  }

  /// The width the text was last cut for, so a pass that would cut the same sets nothing.
  private var fittedWidth: CGFloat?

  override func layoutSubviews() {
    super.layoutSubviews()
    let width = bounds.width
    guard width > 0, width != fittedWidth else { return }
    fittedWidth = width
    attributedText = ResumeCardName.cut(name, width: width, lines: numberOfLines)
  }
}
