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
//  whole card (RecordWashView, the kit's `Wash`); the record's name in the card title's capitals,
//  growing up a line; the artist in the italic answer, in the record's ink; the song in the mini
//  player's title role (never mono); a quiet progress line while the position is known; one play
//  disc, on the cover's corner. No RESUME label (the section already says it) and no shadow from
//  the wash. Two layouts while the founder picks: A `beside`, B `ground` (ResumeCardLayout).
//

import AmperfyKit
import UIKit

// MARK: - ResumeCardLayout

/// The two shapes the founder is choosing between (nowplaying/spec.md section 3, as wave 5 built
/// them in the windows). A `beside`: the cover at the card's start, words beside it. B `ground`:
/// the cover at the card's end, the card's whole height, its near edge melting into the wash.
/// Picked with the launch argument `-cassette.resumeLayout ground`; `beside` otherwise, until the
/// founder chooses and the other goes.
enum ResumeCardLayout {
  case beside
  case ground

  static var current: ResumeCardLayout {
    UserDefaults.standard.string(forKey: "cassette.resumeLayout") == "ground" ? .ground : .beside
  }
}

// MARK: - ResumeCardCell

final class ResumeCardCell: BasicCollectionCell {
  /// One height for both layouts: A's cover and its padding; B's cover is the whole height.
  static let cardHeight: CGFloat = 136
  /// A: the card's padding round the cover, and the gap to the words.
  private static let padding: CGFloat = 12
  private static let gap: CGFloat = 16
  private static let besideCover: CGFloat = cardHeight - 2 * padding
  /// B: the words' room from the card's edges, and from the cover's side.
  private static let groundPadding: CGFloat = 12
  private static let groundCoverGap: CGFloat = 8
  /// B: how much of the cover, from its near edge, melts into the wash.
  private static let groundMelt: CGFloat = 0.45
  /// The play disc ending a wide card: the kit's card step (C-play-sizes).
  private static let playDiameter: CGFloat = CassetteKitTokens.Control.card
  /// The disc sits on the cover's corner, this far in from its trailing edge and its foot.
  private static let discInset: CGFloat = 12
  private static let progressHeight: CGFloat = 3
  /// The progress line's track: the paper's ink at this strength (the kit's track).
  private static let progressTrack: CGFloat = 0.14
  private static let artworkCorner: CornerRadius = .verySmall

  private let layout = ResumeCardLayout.current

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

  /// Holds the cover, so the cover settles in and (B) melts as one.
  private let coverHost: CoverHostView = {
    let view = CoverHostView()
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

  /// The record's name, the card title's capitals, growing up a line, then cut at a whole word.
  private let nameLabel: WholeWordNameLabel = {
    let label = WholeWordNameLabel()
    label.numberOfLines = 2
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

  /// The song, the mini player's title role in the quiet ink (never mono).
  private let songLabel: UILabel = {
    let label = UILabel()
    label.numberOfLines = 1
    label.lineBreakMode = .byTruncatingTail
    return label
  }()

  /// While the position is known: the track in the paper's ink, the played part in the record's.
  private let progressTrack: UIView = {
    let view = UIView()
    view.translatesAutoresizingMaskIntoConstraints = false
    view.layer.cornerRadius = ResumeCardCell.progressHeight / 2
    view.clipsToBounds = true
    view.isHidden = true
    return view
  }()

  private let progressFill = UIView()
  /// The played share, 0 to 1; nil while the card doesn't know where the song is.
  private var progress: Double?

  private lazy var textStack: UIStackView = {
    let stack = UIStackView(arrangedSubviews: [nameLabel, artistLabel, songLabel, progressTrack])
    stack.translatesAutoresizingMaskIntoConstraints = false
    stack.axis = .vertical
    stack.alignment = .fill
    stack.spacing = 2
    stack.setCustomSpacing(4, after: nameLabel)
    stack.setCustomSpacing(10, after: songLabel)
    return stack
  }()

  private lazy var playButton: UIButton = {
    let button = LibraryElementDetailTableHeaderView.makeDetailPlayCTA(
      diameter: Self.playDiameter,
      glyphScale: 0.43
    )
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

  private func observeCoverLanding() {
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(playlistCoverLanded(_:)),
      name: CassetteCloudPlaylistBridge.coverDidLand,
      object: nil
    )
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
    coverHost.isHidden = checking
    textStack.isHidden = checking
    playButton.isHidden = checking
    isUserInteractionEnabled = !checking
  }

  private func setupSubviews() {
    contentView.backgroundColor = .clear
    contentView.addSubview(cardView)
    cardView.addSubview(washView)
    cardView.addSubview(coverHost)
    coverHost.addSubview(artworkView)
    cardView.addSubview(textStack)
    cardView.addSubview(playButton)
    cardView.addSubview(checkingStack)
    progressTrack.addSubview(progressFill)

    var constraints: [NSLayoutConstraint] = [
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

      artworkView.topAnchor.constraint(equalTo: coverHost.topAnchor),
      artworkView.bottomAnchor.constraint(equalTo: coverHost.bottomAnchor),
      artworkView.leadingAnchor.constraint(equalTo: coverHost.leadingAnchor),
      artworkView.trailingAnchor.constraint(equalTo: coverHost.trailingAnchor),

      progressTrack.heightAnchor.constraint(equalToConstant: Self.progressHeight),

      playButton.widthAnchor.constraint(equalToConstant: Self.playDiameter),
      playButton.heightAnchor.constraint(equalToConstant: Self.playDiameter),
      playButton.trailingAnchor.constraint(
        equalTo: coverHost.trailingAnchor,
        constant: -Self.discInset
      ),
      playButton.bottomAnchor.constraint(
        equalTo: coverHost.bottomAnchor,
        constant: -Self.discInset
      ),
    ]
    switch layout {
    case .beside:
      washView.coverEnd = .leading
      constraints += [
        coverHost.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: Self.padding),
        coverHost.centerYAnchor.constraint(equalTo: cardView.centerYAnchor),
        coverHost.widthAnchor.constraint(equalToConstant: Self.besideCover),
        coverHost.heightAnchor.constraint(equalToConstant: Self.besideCover),
        textStack.leadingAnchor.constraint(equalTo: coverHost.trailingAnchor, constant: Self.gap),
        textStack.trailingAnchor.constraint(
          equalTo: cardView.trailingAnchor,
          constant: -Self.padding
        ),
        textStack.bottomAnchor.constraint(equalTo: coverHost.bottomAnchor),
        roomAbove(textStack.topAnchor.constraint(greaterThanOrEqualTo: coverHost.topAnchor)),
      ]
    case .ground:
      washView.coverEnd = .trailing
      artworkView.showsRing = false
      coverHost.melts(over: Self.groundMelt)
      constraints += [
        coverHost.trailingAnchor.constraint(equalTo: cardView.trailingAnchor),
        coverHost.topAnchor.constraint(equalTo: cardView.topAnchor),
        coverHost.bottomAnchor.constraint(equalTo: cardView.bottomAnchor),
        coverHost.widthAnchor.constraint(equalTo: coverHost.heightAnchor),
        textStack.leadingAnchor.constraint(
          equalTo: cardView.leadingAnchor,
          constant: Self.groundPadding
        ),
        textStack.trailingAnchor.constraint(
          equalTo: coverHost.leadingAnchor,
          constant: -Self.groundCoverGap
        ),
        textStack.bottomAnchor.constraint(
          equalTo: cardView.bottomAnchor,
          constant: -Self.groundPadding
        ),
        roomAbove(textStack.topAnchor.constraint(
          greaterThanOrEqualTo: cardView.topAnchor,
          constant: Self.groundPadding
        )),
      ]
    }
    NSLayoutConstraint.activate(constraints)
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

  override func layoutSubviews() {
    super.layoutSubviews()
    // the card lays the progress line out in its own pass, after this one: size it first
    contentView.layoutIfNeeded()
    layoutProgress()
  }

  /// The words' room above them gives way a point or two before a two-line name loses a line:
  /// below the labels' hold on their own height (750), so the solver never squeezes a label.
  private func roomAbove(_ constraint: NSLayoutConstraint) -> NSLayoutConstraint {
    constraint.priority = UILayoutPriority(700)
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

  /// `resumeLine` is the song (HomeVC works it out); nil hides it.
  func display(container: PlayableContainable, resumeLine: String?) {
    // HomeVC sets the card again on every apply: the label cuts again only when the name changes
    nameLabel.name = container.name
    artistLabel.isHidden = Self.artistName(of: container) == nil
    songLabel.attributedText = NSAttributedString.cassette(
      resumeLine ?? "",
      .miniTitle,
      color: UIColor.cassette(.textSecondary)
    )
    songLabel.isHidden = (resumeLine ?? "").isEmpty
    let setting = appDelegate.storage.settings.accounts.getSetting(container.account?.info).read
    // HomeVC redraws the card on every apply (so the song follows the track); the artwork
    // only reloads when the record changes, so it never blinks.
    let containerID = HomeManager.stableID(for: container)
    if containerID != displayedContainerID {
      displayedContainerID = containerID
      artworkView.display(
        theme: setting.themePreference,
        container: container,
        // B's cover has no corner that shows: its near corners melt and the card clips the rest
        cornerRadius: Self.artworkCorner
      )
      settleCover()
    }
    shownArtist = Self.artistName(of: container)
    applyTint(tint)
    accessibilityLabel = ["Resume \(container.name)", shownArtist, resumeLine]
      .compactMap { $0 }
      .joined(separator: ", ")
    shownPlaylist = (container as? Playlist).map { ($0, setting.artworkDisplayPreference) }
    light(from: Self.coverSource(
      of: container,
      artworkPreference: setting.artworkDisplayPreference
    ))
    readPlayer()
  }

  private var shownArtist: String?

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
    coverHost.transform = CGAffineTransform(translationX: 0, y: 8).scaledBy(x: 0.985, y: 0.985)
    UIView.animate(
      withDuration: CassetteKitTokens.Motion.cover,
      delay: 0,
      usingSpringWithDamping: 0.78,
      initialSpringVelocity: 0
    ) {
      self.coverHost.transform = .identity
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
      var config = playButton.configuration
      config?.image = playing ? CassetteIcon.pause.symbolImage : CassetteIcon.play.symbolImage
      playButton.configuration = config
      playButton.accessibilityLabel = playing ? "Pause" : "Play"
    }
    washView.isPlaying = playing
    let wasShown = !progressTrack.isHidden
    progressTrack.isHidden = progress == nil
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
    case none

    var key: String {
      switch self {
      // The foundation's cover key (the path plus the file's date): a cover replaced at the
      // same path lights the card again, in the colour every other surface reads.
      case let .file(path): return CoverTint.cacheKey(forCoverPath: path)
      case let .playlist(_, key): return key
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
    case .none:
      washView.clear()
    }
  }

  /// The record's ink: the artist line and the played part; the wash's room.
  private func applyTint(_ tint: CoverTint) {
    self.tint = tint
    if let shownArtist {
      artistLabel.attributedText = NSAttributedString.cassette(
        shownArtist,
        .answerCompact,
        color: tint.text
      )
    }
    progressFill.backgroundColor = tint.text
    washView.setTint(tint)
  }
}

// MARK: - CoverHostView

/// The cover's holder. In B its near edge melts into the wash: a mask, transparent to opaque over
/// the first `share` of its width, sized in the holder's own layout pass so it always matches the
/// cover (sized in the cell's pass, it could take a zero frame and hide the whole cover).
private final class CoverHostView: UIView {
  private var melt: CAGradientLayer?

  func melts(over share: CGFloat) {
    let mask = CAGradientLayer()
    mask.colors = [UIColor.clear.cgColor, UIColor.black.cgColor]
    mask.locations = [0, NSNumber(value: Double(share))]
    mask.startPoint = CGPoint(x: 0, y: 0.5)
    mask.endPoint = CGPoint(x: 1, y: 0.5)
    mask.frame = bounds
    layer.mask = mask
    melt = mask
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard let melt else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    melt.frame = bounds
    CATransaction.commit()
  }
}

// MARK: - WholeWordNameLabel

/// The Resume card's record name. A name too long for its lines ends on the last whole word that
/// fits, the ellipsis right after it ("THE…", never "THE DRIVE…"), as on Android. It cuts in its own
/// layout pass, so it follows its own width (B's narrows once the cover takes its room, after the
/// cell's pass). UIKit's own cut stays as the fallback for one word longer than a whole line.
private final class WholeWordNameLabel: UILabel {
  /// The name in full; the label shows it, or its cut.
  var name = "" {
    didSet {
      guard name != oldValue else { return }
      fittedWidth = nil
      attributedText = Self.nameText(name)
      setNeedsLayout()
    }
  }

  /// The width the text was last cut for, so a pass that would cut the same sets nothing.
  private var fittedWidth: CGFloat?

  override func layoutSubviews() {
    super.layoutSubviews()
    let width = bounds.width
    guard width > 0, width != fittedWidth else { return }
    fittedWidth = width
    attributedText = Self.cut(name, width: width, lines: numberOfLines)
  }

  private static func nameText(_ name: String) -> NSAttributedString {
    NSAttributedString.cassette(name, .cardTitle, color: UIColor.cassette(.textPrimary))
  }

  private static func cut(_ name: String, width: CGFloat, lines: Int) -> NSAttributedString {
    let full = nameText(name)
    guard lines > 0, lineCount(full, width: width) > lines else { return full }
    let words = name.split(separator: " ").map(String.init)
    // no stray mark before the ellipsis either: "THE DRIVER:" ends "THE DRIVER…"
    let strays = CharacterSet(charactersIn: ",;:-/&\u{2013}\u{2014}")
    for count in stride(from: words.count - 1, through: 1, by: -1) {
      var kept = words.prefix(count).joined(separator: " ")
      while let last = kept.unicodeScalars.last, strays.contains(last) {
        kept.removeLast()
      }
      guard !kept.isEmpty else { continue }
      let candidate = nameText(kept + "\u{2026}")
      if lineCount(candidate, width: width) <= lines { return candidate }
    }
    return full
  }

  private static func lineCount(_ text: NSAttributedString, width: CGFloat) -> Int {
    let height = text.boundingRect(
      with: CGSize(width: width, height: .greatestFiniteMagnitude),
      options: [.usesLineFragmentOrigin, .usesFontLeading],
      context: nil
    ).height
    return Int((height / UIFont.cassette(.cardTitle).lineHeight).rounded())
  }
}
