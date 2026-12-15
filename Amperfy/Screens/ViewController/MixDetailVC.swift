//
//  MixDetailVC.swift
//  Amperfy
//
//  Cassette (founder, 2026-10-21): a made-for-you playlist's page. A tap on a Lately or mood
//  tile on Home opens it ("I'd love to see what's inside!"); the tile's disc still plays at
//  once.
//
//  The record pages' frame (DetailScreenChrome: the transparent bar, the sticky title, the
//  collapsed play button) around a hero like the album page's room: the playlist's picture,
//  240pt, up top between the back and more buttons, lit by its first record (a mood mix by
//  its own art), the name in capitals, its moods in the answer voice when it has them, the
//  song count and length, then Play and Shuffle. The songs follow, each with its record.
//  Everything here is on the phone: the page keeps the songs it was opened with, and checks
//  them against the phone again whenever it plays.
//

import AmperfyKit
import SwiftUI
import UIKit

// MARK: - MixDetailVC

@MainActor
final class MixDetailVC: MultiSourceTableViewController {
  private let mix: HomeManager.MadeForYouMix
  private let songs: [AbstractPlayable]
  private let hero: MixHeroView
  private let lighter = DetailCoverLighter()
  private lazy var chrome = DetailScreenChrome(
    host: self,
    placement: .underBar,
    menu: { [weak self] in self?.menuElements() ?? [] },
    playContext: { [weak self] in self?.playContext(startingAt: nil) }
  )
  /// The width and top inset the hero was last laid out for.
  private var heroLayoutKey: (width: CGFloat, top: CGFloat)?

  init(account: Account, mix: HomeManager.MadeForYouMix) {
    self.mix = mix
    songs = OneTapPlay.playables(mix.songs)
    hero = MixHeroView(mix: mix, songs: OneTapPlay.playables(mix.songs))
    super.init(style: .grouped, account: account)
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func viewDidLoad() {
    chrome.prepareBeforeLoad()
    super.viewDidLoad()

    tableView.register(cellClass: TrackRowCell.self)
    tableView.rowHeight = TrackRowCell.rowHeight
    tableView.estimatedRowHeight = TrackRowCell.rowHeight
    tableView.sectionHeaderHeight = 0
    tableView.estimatedSectionHeaderHeight = 0
    tableView.sectionFooterHeight = 0
    tableView.estimatedSectionFooterHeight = 0
    tableView.sectionHeaderTopPadding = 0
    tableView.backgroundColor = .backgroundColor
    // No row separators (the album page's clean block).
    tableView.separatorStyle = .none

    // Play pauses (and resumes) once the player is on this playlist.
    hero.onPlay = { [weak self] in
      guard let self else { return }
      if isThisMixCurrent {
        appDelegate.player.togglePlayPause()
      } else {
        play(shuffled: false)
      }
    }
    hero.onShuffle = { [weak self] in self?.play(shuffled: true) }
    tableView.tableHeaderView = hero
    chrome.install(header: nil, title: mix.title)

    lighter.apply = { [weak self] tint, glow, key in
      self?.hero.applyLight(tint: tint, glow: glow, key: key)
    }
    for name in [Notification.Name.playerPlay, .playerPause, .playerStop] {
      appDelegate.notificationHandler.register(
        self,
        selector: #selector(Self.playerStateChanged),
        name: name,
        object: nil
      )
    }

    containableAtIndexPathCallback = { [weak self] indexPath in
      self?.songs.element(at: indexPath.row)?.asSong
    }
    playContextAtIndexPathCallback = { [weak self] indexPath in
      self?.playContext(startingAt: indexPath.row)
    }
    swipeCallback = { [weak self] indexPath, completionHandler in
      guard let self, let song = songs.element(at: indexPath.row)?.asSong else {
        completionHandler(nil)
        return
      }
      completionHandler(SwipeActionContext(
        containable: song,
        playContext: playContext(startingAt: indexPath.row)
      ))
    }
  }

  override func viewIsAppearing(_ animated: Bool) {
    super.viewIsAppearing(animated)
    extendSafeAreaToAccountForMiniPlayer()
    chrome.viewIsAppearing()
    // board #1574: the cover decoding from the phone since the page was made goes in first, so the
    // page is lit by it and slides in with it.
    hero.takeFirstArt()
    lightUp()
    playerStateChanged()
  }

  /// The player is on this playlist: its context carries the playlist's title, and the
  /// song is one of the page's (two mixes can share a title across days).
  private var isThisMixCurrent: Bool {
    let player = appDelegate.player
    guard let current = player.currentlyPlaying, player.contextName == mix.title else { return false }
    return songs.contains { $0.id == current.id }
  }

  @objc
  private func playerStateChanged() {
    hero.setPlayState(.record(current: isThisMixCurrent, playing: appDelegate.player.isPlaying))
  }

  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    chrome.viewDidLayoutSubviews()
    layoutHeroIfNeeded()
  }

  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    chrome.viewWillDisappear(isMovingFromParent: isMovingFromParent)
  }

  override func viewDidDisappear(_ animated: Bool) {
    super.viewDidDisappear(animated)
    chrome.viewDidDisappear()
  }

  override func scrollViewDidScroll(_ scrollView: UIScrollView) {
    chrome.scrollViewDidScroll()
  }

  // No super in these two: unlike the album and playlist pages' parent, nothing above this
  // class implements them, and UIKit's table controller doesn't either, so the call crashes.
  override func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
    chrome.scrollDidSettle()
  }

  override func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
    if !decelerate {
      chrome.scrollDidSettle()
    }
  }

  // MARK: Table

  override func numberOfSections(in tableView: UITableView) -> Int {
    1
  }

  override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    songs.count
  }

  override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
    let cell: TrackRowCell = dequeueCell(for: tableView, at: indexPath)
    if let song = songs.element(at: indexPath.row) {
      // The kit's song row; each row shows its own record.
      cell.display(
        playable: song,
        playContextCb: { [weak self] cell in self?.playContext(for: cell) },
        rootView: self
      )
    }
    return cell
  }

  // MARK: Hero

  /// The hero is laid out by hand for the table's width and the status bar's height (the
  /// picture starts just under the status bar, between the back and more buttons, as the
  /// album page's cover does), and handed back to the table when either changes.
  private func layoutHeroIfNeeded() {
    guard !isHeaderTransitionFrozen else { return }
    let width = tableView.bounds.width
    let navBarMinY = navigationController?.navigationBar.frame.minY ?? 0
    let statusBar = navBarMinY > 0 ? navBarMinY : view.safeAreaInsets.top
    guard width > 0, statusBar > 0 else { return }
    let top = statusBar + CassetteTheme.Spacing.sm
    if let key = heroLayoutKey, key.width == width, key.top == top { return }
    heroLayoutKey = (width, top)
    let height = hero.layout(width: width, topInset: top)
    hero.frame = CGRect(x: 0, y: 0, width: width, height: height)
    tableView.tableHeaderView = hero
  }

  /// Lit by the playlist's first record with a cover on disk; a mood mix by its own art.
  private func lightUp() {
    if case .mood = mix.kind {
      // Lit by its drawn cover once that lands (the mood's own art until then).
      hero.onMoodArtChange = { [weak self] in self?.lightUp() }
      lighter.lightUp(image: hero.moodArtImage, key: hero.moodArtKey)
    } else {
      let path = MoodDoorRow.coverPaths(of: mix).first
      lighter.lightUp(coverPath: path, key: path ?? "made-for-you:\(mix.id)")
    }
  }

  // MARK: Playing

  /// What a play from here plays: the page's songs that are still on the phone, from
  /// `index` (a row) or from the top.
  private func playContext(startingAt index: Int?) -> PlayContext? {
    let playable = OneTapPlay.playables(songs)
    guard !playable.isEmpty else { return nil }
    var start = 0
    if let index, let song = songs.element(at: index) {
      guard let at = playable.firstIndex(where: { $0.id == song.id }) else { return nil }
      start = at
    }
    return PlayContext(name: mix.title, index: start, playables: playable)
  }

  private func playContext(for cell: UITableViewCell) -> PlayContext? {
    guard let indexPath = tableView.indexPath(for: cell) else { return nil }
    return playContext(startingAt: indexPath.row)
  }

  private func play(shuffled: Bool) {
    guard let context = playContext(startingAt: nil) else { return }
    if shuffled {
      appDelegate.player.playShuffled(context: context)
    } else {
      appDelegate.player.play(context: context)
    }
    Haptics.light.vibrate(isHapticsEnabled: appDelegate.storage.settings.user.isHapticsEnabled)
  }

  private func menuElements() -> [UIMenuElement] {
    [
      UIAction(title: "Play Next", image: .userQueueInsert) { [weak self] _ in
        MainActor.assumeIsolated {
          guard let self else { return }
          self.appDelegate.player.insertUserQueue(playables: OneTapPlay.playables(self.songs))
        }
      },
      UIAction(title: "Add to Queue", image: .userQueueAppend) { [weak self] _ in
        MainActor.assumeIsolated {
          guard let self else { return }
          self.appDelegate.player.appendUserQueue(playables: OneTapPlay.playables(self.songs))
        }
      },
    ]
  }
}

// MARK: - MixHeroView

/// The mix page's hero: the record page's stacked head for a made-for-you playlist. Laid out by
/// hand (`layout(width:topInset:)` returns its height); lit by `applyLight`.
@MainActor
final class MixHeroView: UIView {
  static let artSide: CGFloat = 240
  static let gutter: CGFloat = CassetteHeading.sideInset

  var onPlay: (() -> ())?
  var onShuffle: (() -> ())?

  /// The mood mix's picture (nil for the other playlists), which also lights the page: its
  /// drawn cover (`MixCoverCache`), or the mood's own art until that lands.
  private(set) var moodArtImage: UIImage?
  /// What `moodArtImage` is, for the page's light: the cover's address, or the mood's art.
  private(set) var moodArtKey = ""
  /// Called when the drawn cover replaces the mood's art.
  var onMoodArtChange: (() -> ())?

  private let mix: HomeManager.MadeForYouMix
  private let glowClip = UIView()
  private let glow = CoverGlowView(recipe: .page)
  /// The cover's one shadow (`CoverShadow`), behind the picture.
  private let coverShadow = UIView()
  private let art = UIView()
  private var coverViews: [UIImageView] = []
  private let titleLabel = StackedNameLabel()
  private let answerLabel = UILabel()
  private let metaLabel = UILabel()
  private let playPill = LibraryElementDetailTableHeaderView.makePlayPill()
  private let shufflePill = LibraryElementDetailTableHeaderView.makeShufflePill()
  /// The head's keys, the website's (design wave 6), under the centred name: on a phone they
  /// share the column as equal parts (the founder, 2026-12-04); on an iPad they sit centred at
  /// their own widths, and Shuffle gives up its word first.
  private let keyRow = CassetteKeyRow(alignment: .stretch)
  private var tint: CoverTint = .neutral

  init(mix: HomeManager.MadeForYouMix, songs: [AbstractPlayable]) {
    self.mix = mix
    super.init(frame: CGRect(x: 0, y: 0, width: 320, height: 520))
    backgroundColor = .clear
    clipsToBounds = false

    // The glow, backmost, rising past the top for overscroll (as on the album page).
    glowClip.isUserInteractionEnabled = false
    glowClip.clipsToBounds = true
    glowClip.backgroundColor = .clear
    glowClip.addSubview(glow)
    addSubview(glowClip)

    // the one cover shadow (round 1202), in place of the October pair (the record's colour at
    // full strength, radius 30 down 30, with black 0.5, radius 9 down 8)
    coverShadow.isUserInteractionEnabled = false
    coverShadow.backgroundColor = .clear
    addSubview(coverShadow)
    registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (
      self: Self,
      _: UITraitCollection
    ) in
      self.layCoverShadow()
    }

    art.clipsToBounds = true
    art.layer.cornerRadius = CassetteRadius.small
    art.layer.cornerCurve = .continuous
    art.backgroundColor = .cassette(.surfaceElevated)
    art.isAccessibilityElement = false
    addSubview(art)
    buildArt()

    titleLabel.accessibilityLabel = mix.title
    titleLabel.accessibilityTraits = .header
    addSubview(titleLabel)

    answerLabel.numberOfLines = 1
    answerLabel.isHidden = mix.subtitle == nil
    addSubview(answerLabel)
    applyAnswerColor()

    metaLabel.numberOfLines = 1
    metaLabel.attributedText = NSAttributedString.cassette(
      Self.metaText(songs: songs).uppercased(),
      .meta,
      color: .cassette(.textSecondary),
      alignment: .center
    )
    addSubview(metaLabel)

    playPill.addAction(UIAction { [weak self] _ in self?.onPlay?() }, for: .primaryActionTriggered)
    shufflePill.addAction(UIAction { [weak self] _ in self?.onShuffle?() }, for: .primaryActionTriggered)
    keyRow.setKeys([playPill, shufflePill], givesWay: [shufflePill])
    keyRow.translatesAutoresizingMaskIntoConstraints = true
    addSubview(keyRow)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func setPlayState(_ state: LibraryElementDetailTableHeaderView.PlayPillState) {
    LibraryElementDetailTableHeaderView.setPlayPill(playPill, state: state)
  }

  /// "30 songs · 1 hr 52 min"
  static func metaText(songs: [AbstractPlayable]) -> String {
    let seconds = songs.reduce(0) { $0 + $1.duration }
    let minutes = Int((Double(seconds) / 60).rounded())
    let length = minutes >= 60 ? "\(minutes / 60) hr \(minutes % 60) min" : "\(minutes) min"
    return "\(songs.count) song\(songs.count == 1 ? "" : "s") · \(length)"
  }

  /// Lays the hero out for `width`, the picture starting `topInset` from the top, and
  /// returns its height.
  func layout(width: CGFloat, topInset: CGFloat) -> CGFloat {
    let side = Self.artSide
    let artFrame = CGRect(x: (width - side) / 2, y: topInset, width: side, height: side)
    art.frame = artFrame
    layoutCovers()
    coverShadow.frame = artFrame
    layCoverShadow()

    let textWidth = max(0, width - 2 * Self.gutter)
    var y = artFrame.maxY + 24
    func place(_ label: UILabel) {
      let height = label.sizeThatFits(CGSize(width: textWidth, height: .greatestFiniteMagnitude)).height
      label.frame = CGRect(x: Self.gutter, y: y, width: textWidth, height: ceil(height))
      y = label.frame.maxY
    }
    // E-record-head (`RecordName.stacked`): the website's stacked title, fitted big, centred and
    // balanced, its box exactly its lines (no room held); past three lines it steps down to the
    // section heading's voice and wraps for every line it needs. Never cut. The label stands a
    // drop taller than its box and hangs it over the gap below, as the website's line box does.
    let name = RecordName.stacked(mix.title, width: textWidth, color: .cassette(.textPrimary))
    RecordName.show(name, in: titleLabel)
    titleLabel.frame = CGRect(
      x: (width - name.width) / 2,
      y: y,
      width: name.width,
      height: ceil(name.height + name.drop)
    )
    y += name.height
    if !answerLabel.isHidden {
      y += 6
      place(answerLabel)
    }
    y += 10
    place(metaLabel)
    y += 18
    let keyHeight = LibraryElementDetailTableHeaderView.pillHeight
    let alignment: CassetteKeyRow.Alignment = traitCollection
      .horizontalSizeClass == .regular ? .center : .stretch
    if keyRow.alignment != alignment { keyRow.alignment = alignment }
    keyRow.frame = CGRect(x: Self.gutter, y: y, width: textWidth, height: keyHeight)
    y += keyHeight + 16
    let height = ceil(y)

    let overscroll: CGFloat = 300
    glowClip.frame = CGRect(x: 0, y: -overscroll, width: width, height: height + overscroll)
    glow.frame = CGRect(x: 0, y: overscroll, width: width, height: height)
    return height
  }

  /// The record's colour and glow (`DetailCoverLighter`). The shadow is the one cover shadow,
  /// never the record's colour.
  func applyLight(tint: CoverTint, glow image: UIImage?, key: String) {
    self.tint = tint
    glow.show(image: image, key: key)
    applyAnswerColor()
  }

  /// Lays the cover's one shadow for its frame and the paper (`CoverShadow`).
  private func layCoverShadow() {
    CoverShadow.apply(
      to: coverShadow.layer,
      bounds: coverShadow.bounds,
      cornerRadius: CassetteRadius.small,
      traits: traitCollection
    )
  }

  private func applyAnswerColor() {
    guard let subtitle = mix.subtitle else { return }
    answerLabel.attributedText = NSAttributedString.cassette(
      subtitle,
      .answer,
      color: tint.text,
      alignment: .center
    )
  }

  // MARK: Art

  private func buildArt() {
    if case let .mood(key, hexColor) = mix.kind {
      // The page's own rung when it is in memory; else the Home tile's copy in memory; else
      // whichever of the two is on the phone, decoded off the main thread while the page is built
      // and put in before it slides in (board #1574); else the mood's own art. The page's rung
      // crossfades in over the tile's copy or the art when it is fetched.
      let address = MixCoverCache.address(for: mix, side: Self.artSide)
      let tile = MixCoverCache.address(for: mix)
      let view = UIImageView()
      view.contentMode = .scaleAspectFill
      view.clipsToBounds = true
      art.addSubview(view)
      coverViews = [view]
      if let address, let cover = MixCoverCache.cached(address) {
        showMoodArt(cover, key: "made-for-you-cover:\(address.absoluteString)")
        return
      }
      if let tile, let cover = MixCoverCache.cached(tile) {
        showMoodArt(cover, key: "made-for-you-cover:\(tile.absoluteString)")
      } else if let from = [address, tile].compactMap({ $0 }).first(where: { MixCoverCache.aheadEntry($0) != nil }),
                let entry = MixCoverCache.aheadEntry(from) {
        firstArt = FirstArt(batch: LaunchPictures.shared.ahead([entry], screen: "mix"), address: from, entry: entry)
        // The page's own rung is on the phone: nothing to fetch (`putFirstArt` refreshes a stale copy).
        if from == address { return }
      } else {
        showMoodArt(Self.moodArt(key: key, hexColor: hexColor), key: "made-for-you-art:\(key)")
      }
      if let address { landPageCover(address) }
      return
    }
    let paths = MoodDoorRow.coverPaths(of: mix)
    guard !paths.isEmpty else {
      let renderer = ImageRenderer(
        content: MoodMixArt(key: "lately", hexColor: "#B07AA1")
          .frame(width: Self.artSide, height: Self.artSide)
      )
      renderer.scale = 3
      let view = UIImageView(image: renderer.uiImage)
      view.contentMode = .scaleAspectFill
      view.clipsToBounds = true
      art.addSubview(view)
      coverViews = [view]
      return
    }
    // Four slots, filled in mix order and repeated to make four (the tile's mosaic).
    for slot in 0 ..< 4 {
      let path = paths[slot % paths.count]
      let view = UIImageView()
      view.contentMode = .scaleAspectFill
      view.clipsToBounds = true
      view.backgroundColor = .cassette(.surfaceElevated)
      view.image = LatelyCoverCache.cached(path)
      art.addSubview(view)
      coverViews.append(view)
      if view.image == nil {
        Task { [weak view] in
          let image = await LatelyCoverCache.load(path)
          view?.image = image
        }
      }
    }
  }

  /// The page's own rung, read from the phone off the main thread or fetched; a fetched one crossfades in.
  private func landPageCover(_ address: URL) {
    guard let view = coverViews.first else { return }
    Task { [weak self, weak view] in
      guard let arrived = await MixCoverCache.arrive(address), let self, let view else { return }
      // board #1496: only a cover fetched over the network fades in.
      if arrived.fromNetwork {
        UIView.transition(with: view, duration: 0.3, options: .transitionCrossDissolve) { view.image = arrived.image }
      }
      showMoodArt(arrived.image, key: "made-for-you-cover:\(address.absoluteString)")
    }
  }

  /// The mood mix's picture in its square, and the page lit by it.
  private func showMoodArt(_ image: UIImage?, key: String) {
    coverViews.first?.image = image
    moodArtImage = image
    moodArtKey = key
    onMoodArtChange?()
  }

  /// The mood's own art, drawn for the page's square.
  private static func moodArt(key: String, hexColor: String) -> UIImage? {
    let renderer = ImageRenderer(
      content: MoodMixArt(key: key, hexColor: hexColor)
        .frame(width: artSide, height: artSide)
    )
    renderer.scale = 3
    return renderer.uiImage
  }

  // MARK: First art (board #1574)

  private struct FirstArt {
    let batch: LaunchPictures.Batch
    let address: URL
    let entry: LaunchPictures.Entry
    var asked = false
  }

  /// The mix's cover decoding from the phone since the page was made, and the address it is for.
  private var firstArt: FirstArt?

  /// How much longer than every screen's two frames the page waits for its cover's decode, already under
  /// way, before decoding it here as build 16 did.
  static let coverWaitMore: TimeInterval = 0.15

  /// Puts in the cover decoded ahead: called just before the page is lit and first laid out, so it slides
  /// in with it as it did when the cover was decoded here. The square is never empty as the page slides in
  /// (it never was): two frames, as every screen waits; then the rest of the decode already under way,
  /// `coverWaitMore` at most; past that, the cover decoded here on the main thread, as build 16 did. One
  /// that can't be read is the mood's own art.
  func takeFirstArt() {
    guard var first = firstArt, !first.asked else { return }
    first.asked = true
    firstArt = first
    if first.batch.wait() || first.batch.wait(upTo: Self.coverWaitMore) {
      putFirstArt(first.address)
      return
    }
    firstArt = nil
    if let cover = MixCoverCache.decodeAhead(first.entry) {
      showMoodArt(cover, key: "made-for-you-cover:\(first.address.absoluteString)")
    } else if case let .mood(key, hexColor) = mix.kind {
      showMoodArt(Self.moodArt(key: key, hexColor: hexColor), key: "made-for-you-art:\(key)")
    }
  }

  private func putFirstArt(_ address: URL) {
    guard firstArt?.address == address else { return }
    firstArt = nil
    // The page's own rung, fetched while this decoded, is in already.
    if moodArtImage != nil { return }
    let page = MixCoverCache.address(for: mix, side: Self.artSide)
    if let cover = MixCoverCache.cached(address) {
      showMoodArt(cover, key: "made-for-you-cover:\(address.absoluteString)")
      // As before, a copy a week old is fetched fresh behind the one shown, for next time.
      if address == page { MixCoverCache.prefetch([address]) {} }
    } else if case let .mood(key, hexColor) = mix.kind {
      showMoodArt(Self.moodArt(key: key, hexColor: hexColor), key: "made-for-you-art:\(key)")
      // The page's own copy couldn't be read: fetched again, as before.
      if address == page { landPageCover(address) }
    }
  }

  private func layoutCovers() {
    let bounds = art.bounds
    if coverViews.count == 1 {
      coverViews[0].frame = bounds
      return
    }
    let half = bounds.width / 2
    for (slot, view) in coverViews.enumerated() {
      view.frame = CGRect(x: CGFloat(slot % 2) * half, y: CGFloat(slot / 2) * half, width: half, height: half)
    }
  }
}
