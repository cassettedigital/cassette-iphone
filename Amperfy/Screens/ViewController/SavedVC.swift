//
//  SavedVC.swift
//  Amperfy (Cassette fork)
//
//  Round Save (the founder, 2026-12-05, later): one place to come back to what you saved, one
//  list, newest first, seen through two switches, Yours | Not yours and Songs | Records (Artists
//  under Not yours), never blended. Each row carries the keys its facts allow; nothing settles by
//  itself, only Remove takes a save out (round-save/api-contract.md). Saved is one of Library's
//  places (2026-12-07, the founder: not a shelf on Home), and the player's bookmark, long-pressed,
//  opens it there.
//

import AmperfyKit
import UIKit

// MARK: - SavedWords

/// The words a save draws, from the read.
@MainActor
enum SavedWords {
  static func artistLine(_ item: CassetteSavedItem) -> String? { item.artistLine }

  static func sourceLine(_ item: CassetteSavedItem) -> String? { item.sourceLine() }

  static func date(_ s: String?) -> Date? {
    guard let s else { return nil }
    return ISO8601DateFormatter().date(from: s)
  }

  /// The station a save came from, when the dial knows it.
  static func station(_ item: CassetteSavedItem) -> RadioCatalogStation? {
    guard item.source?.kind == "radio", let slug = item.source?.stationId else { return nil }
    return RadioCatalog.shared.station(slug: slug)
  }

  /// A picture's address: a path on the website gets the website's host.
  static func address(_ s: String?) -> String? {
    guard let s, !s.isEmpty else { return nil }
    return s.hasPrefix("/") ? SavedActions.site + s : s
  }
}

// MARK: - SavedItemView

/// One save, as a row on the Saved page: cover, title, its line, where it came from, and the keys
/// its facts allow. Never a second, local row.
@MainActor
final class SavedItemView: UIView {
  static let rowCover: CGFloat = 46

  private(set) var item: CassetteSavedItem?
  /// One of the row's keys was pressed.
  var onKey: ((CassetteSavedItem, CassetteSavedKey) -> ())?

  private let cover = LibraryEntityImage(frame: .zero)
  private let placeholderGlyph = UIImageView()
  private let titleLabel = UILabel()
  private let artistLabel = UILabel()
  private let newBadge = UILabel()
  private let sourceMark = UIImageView()
  private let sourceLabel = UILabel()
  private let keyHost = UIStackView()
  private var shownKeys: [CassetteSavedKey]?
  private var loading: String?

  init() {
    super.init(frame: .zero)
    build()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  private func build() {
    let side = Self.rowCover
    cover.translatesAutoresizingMaskIntoConstraints = false
    cover.contentMode = .scaleAspectFill
    cover.clipsToBounds = true
    cover.layer.cornerRadius = 6
    cover.layer.cornerCurve = .continuous
    cover.backgroundColor = UIColor.cassette(.surfaceSunken)
    placeholderGlyph.translatesAutoresizingMaskIntoConstraints = false
    placeholderGlyph.tintColor = UIColor.cassette(.textSecondary)
    placeholderGlyph.contentMode = .center
    cover.addSubview(placeholderGlyph)
    NSLayoutConstraint.activate([
      cover.widthAnchor.constraint(equalToConstant: side),
      cover.heightAnchor.constraint(equalToConstant: side),
      placeholderGlyph.centerXAnchor.constraint(equalTo: cover.centerXAnchor),
      placeholderGlyph.centerYAnchor.constraint(equalTo: cover.centerYAnchor),
    ])

    titleLabel.font = UIFont.cassette(.rowTitle)
    titleLabel.textColor = UIColor.cassette(.textPrimary)
    titleLabel.lineBreakMode = .byTruncatingTail
    artistLabel.font = UIFont(descriptor: UIFont.cassette(.answerCompact).fontDescriptor, size: 15)
    artistLabel.textColor = UIColor.cassette(.textSecondary)
    artistLabel.lineBreakMode = .byTruncatingTail
    newBadge.text = "  NEW  "
    newBadge.font = UIFont.cassette(.sectionLabel).withSize(10)
    newBadge.textColor = UIColor.cassette(.textOnFill)
    newBadge.backgroundColor = UIColor.cassette(.accentProgress)
    newBadge.layer.cornerRadius = 3
    newBadge.clipsToBounds = true
    newBadge.setContentHuggingPriority(.required, for: .horizontal)
    sourceLabel.font = UIFont.cassette(.caption).withSize(11)
    sourceLabel.textColor = UIColor.cassette(.textSecondary)
    sourceLabel.lineBreakMode = .byWordWrapping
    sourceMark.contentMode = .scaleAspectFill
    sourceMark.clipsToBounds = true
    sourceMark.layer.cornerRadius = 2
    sourceMark.translatesAutoresizingMaskIntoConstraints = false
    buildRow()
  }

  private func buildRow() {
    let artistRow = UIStackView(arrangedSubviews: [newBadge, artistLabel])
    artistRow.spacing = 6
    artistRow.alignment = .center
    let sourceRow = UIStackView(arrangedSubviews: [sourceMark, sourceLabel])
    sourceRow.spacing = 6
    sourceRow.alignment = .top
    NSLayoutConstraint.activate([
      sourceMark.widthAnchor.constraint(equalToConstant: 12),
      sourceMark.heightAnchor.constraint(equalToConstant: 12),
    ])
    let words = UIStackView(arrangedSubviews: [titleLabel, artistRow, sourceRow])
    words.axis = .vertical
    words.spacing = 1
    words.setCustomSpacing(3, after: artistRow)
    keyHost.axis = .horizontal
    keyHost.spacing = 8
    keyHost.alignment = .center
    keyHost.translatesAutoresizingMaskIntoConstraints = false
    keyHost.setContentHuggingPriority(.required, for: .horizontal)
    keyHost.setContentCompressionResistancePriority(.required, for: .horizontal)
    let line = UIStackView(arrangedSubviews: [cover, words, keyHost])
    line.spacing = 14
    line.alignment = .center
    line.translatesAutoresizingMaskIntoConstraints = false
    addSubview(line)
    NSLayoutConstraint.activate([
      line.leadingAnchor.constraint(equalTo: leadingAnchor),
      line.trailingAnchor.constraint(equalTo: trailingAnchor),
      line.topAnchor.constraint(equalTo: topAnchor, constant: 8),
      line.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
    ])
  }

  func configure(_ item: CassetteSavedItem) {
    self.item = item
    titleLabel.text = item.title
    let isArtist = item.kind == "artist"
    cover.layer.cornerRadius = isArtist ? Self.rowCover / 2 : 6
    if isArtist, let fresh = item.fresh?.title {
      newBadge.isHidden = false
      artistLabel.text = fresh
    } else {
      newBadge.isHidden = true
      artistLabel.text = SavedWords.artistLine(item)
    }
    artistLabel.isHidden = (artistLabel.text ?? "").isEmpty
    // every name whole beside the row's keys (nothing cut at 375): a long one takes a second line
    titleLabel.numberOfLines = 2
    artistLabel.numberOfLines = 2
    sourceLabel.numberOfLines = 2
    // where it came from: the row's third line, with the station's mark
    let line = SavedWords.sourceLine(item)
    sourceLabel.text = line
    sourceLabel.superview?.isHidden = line == nil
    let station = SavedWords.station(item)
    sourceMark.isHidden = station == nil
    if let art = SavedWords.address(station?.image) {
      Task { @MainActor in
        let image = await CassetteImageLoader.shared.image(for: art, side: 24)
        guard self.item?.id == item.id else { return }
        self.sourceMark.image = image
      }
    }
    paintCover(item)
    paintKeys(item.keys)
    isAccessibilityElement = true
    accessibilityLabel = [item.title, artistLabel.text, line].compactMap { $0 }.joined(separator: ", ")
    accessibilityTraits = .button
  }

  private func paintCover(_ item: CassetteSavedItem) {
    loading = item.id
    placeholderGlyph.image = nil
    // a reused row starts from the empty cover, never the last one's colour
    cover.backgroundColor = UIColor.cassette(.surfaceSunken)
    let side = Self.rowCover
    if let ref = item.imageRef {
      // The read sends a ladder template (`{rung}` in its src, as every route does): ask the rung this
      // cover needs. Passed as it was, the phone asked for "{rung}" itself and drew an empty cover.
      // A plain address (an older read) is loaded as it is.
      let scale = UITraitCollection.current.displayScale
      let address = ref.url(side: Double(side), scale: Double(scale > 0 ? scale : 3))
        ?? SavedWords.address(ref.src) ?? ref.src
      // board #1496: a cover already in memory draws in the same frame; a reload used to blank
      // every row and draw them again a moment later.
      if let ready = CassetteImageLoader.shared.cachedImage(for: address, maxPixel: CassetteImageLoader.rung(side: side)) {
        cover.display(image: ready)
        return
      }
      cover.image = nil
      Task { @MainActor in
        let image = await CassetteImageLoader.shared.image(for: address, side: side)
        guard self.loading == item.id else { return }
        if let image { self.cover.display(image: image) }
      }
      return
    }
    if item.owned, let entity = SavedActions.libraryEntity(for: item) {
      cover.display(entity: entity)
      return
    }
    cover.image = nil
    placeholderGlyph.image = (item.isAirSong ? CassetteIcon.radio : CassetteIcon.song).uiImage(size: .row)
  }

  /// The keys its facts allow, as drawn: Add to playlist; Preview and Buy; Look for it; the chevron.
  private func paintKeys(_ keys: [CassetteSavedKey]) {
    guard shownKeys != keys else { return }
    shownKeys = keys
    keyHost.arrangedSubviews.forEach { $0.removeFromSuperview() }
    for key in keys {
      let view: UIView
      switch key {
      case .addToPlaylist: view = roundKey(image: .playlistPlus, label: "Add to playlist")
      case .preview:
        // round play: the row's play key, the triangle alone on the row (no ring)
        let preview = CassettePlayKey(job: .row, on: .calm)
        preview.accessibilityLabel = "Preview"
        view = preview
      case .lookForIt: view = roundKey(image: CassetteIcon.search.uiImage, label: "Look for it")
      case .buy:
        let buy = CassetteKey.make(.line, words: "Buy", icon: nil, height: 34)
        buy.accessibilityLabel = "Buy"
        view = buy
      case .open:
        let chevron = UIImageView(image: CassetteIcon.chevronRight.uiImage(size: .row))
        chevron.tintColor = UIColor.cassette(.textSecondary)
        chevron.contentMode = .scaleAspectFit
        // its own size: a short row's slack goes to the words, never into a stretched chevron
        chevron.setContentHuggingPriority(.required, for: .horizontal)
        chevron.setContentCompressionResistancePriority(.required, for: .horizontal)
        view = chevron
      }
      if let button = view as? UIButton {
        button.addAction(UIAction { [weak self] _ in
          guard let self, let item = self.item else { return }
          self.onKey?(item, key)
        }, for: .primaryActionTriggered)
      }
      keyHost.addArrangedSubview(view)
    }
  }

  /// A row's glyph key (Add to playlist, Look for it): the glyph alone in the paper's ink on the
  /// row's calm ground, no ring (round player sheet: a glyph key earns a circle only on a picture).
  /// The glyph keeps its 14pt; the key is the kit's touch square (`Control.touch`, 44), so a touch
  /// anywhere in it lands. Each shows alone on its row, and the row's cover (46) stays the tallest
  /// thing in it, so the row keeps its height.
  private func roundKey(image: UIImage, label: String) -> UIButton {
    var config = UIButton.Configuration.cassetteBare()
    config.image = image.withConfiguration(UIImage.SymbolConfiguration(pointSize: 14, weight: .medium))
    config.baseForegroundColor = UIColor.cassette(.textPrimary)
    let button = UIButton(configuration: config)
    button.accessibilityLabel = label
    NSLayoutConstraint.activate([
      button.widthAnchor.constraint(equalToConstant: CassetteKitTokens.Control.touch),
      button.heightAnchor.constraint(equalToConstant: CassetteKitTokens.Control.touch),
    ])
    return button
  }
}

// MARK: - SavedActions

/// What a save does when it's tapped, when its key is pressed, and its long-press menu, on the
/// Saved page.
@MainActor
final class SavedActions {
  /// The website, where Buy hands off and a page opens (the in-app page's own base).
  static var site: String { CassetteWebPageVC.base }
  weak var host: UIViewController?
  private let account: Account
  private var appDelegate: AppDelegate { (UIApplication.shared.delegate as? AppDelegate)! }

  init(host: UIViewController, account: Account) {
    self.host = host
    self.account = account
  }

  /// The library's own song or record a save is, when it's the person's own.
  static func libraryEntity(for item: CassetteSavedItem) -> AbstractLibraryEntity? {
    guard let app = UIApplication.shared.delegate as? AppDelegate,
          let info = app.storage.settings.accounts.active else { return nil }
    let account = app.storage.main.library.getAccount(info: info)
    switch item.kind {
    case "song": return librarySong(for: item, account: account)
    case "record": return libraryAlbum(for: item, account: account)
    default: return nil
    }
  }

  static func librarySong(for item: CassetteSavedItem, account: Account) -> Song? {
    guard let app = UIApplication.shared.delegate as? AppDelegate else { return nil }
    if let localId = item.localId,
       let song = CassetteCloudPlaylistBridge.resolveSong(
         cassetteLocalId: localId, mbid: item.mbid, storage: app.storage, account: account
       ) {
      return song
    }
    guard let title = item.title, !title.isEmpty else { return nil }
    return app.storage.main.library
      .searchSongs(for: account, searchText: title, onlyCached: false, displayFilter: .all)
      .first { $0.title.caseInsensitiveCompare(title) == .orderedSame
        && ($0.creatorName.caseInsensitiveCompare(item.artist ?? "") == .orderedSame) }
  }

  static func libraryAlbum(for item: CassetteSavedItem, account: Account) -> Album? {
    guard let app = UIApplication.shared.delegate as? AppDelegate, let title = item.title, !title.isEmpty else { return nil }
    return app.storage.main.library
      .searchAlbums(for: account, searchText: title, onlyCached: false, displayFilter: .all)
      .first { $0.name.caseInsensitiveCompare(title) == .orderedSame
        && ($0.artist?.name ?? "").caseInsensitiveCompare(item.artist ?? "") == .orderedSame }
  }

  /// Your saved songs from your library, newest first: Saved › Yours › Songs, Playlists' "Saved
  /// songs" and CarPlay's. Your own songs only, so the library rule holds.
  static func savedSongs(account: Account) -> [Song] {
    CassetteSaves.shared.read.yourSongs.compactMap { librarySong(for: $0, account: account) }
  }

  /// Play or Shuffle at the top of Yours › Songs: exactly these songs, newest first; a row's tap
  /// plays from that song on.
  func playSavedSongs(shuffled: Bool = false, from item: CassetteSavedItem? = nil) {
    let songs = Self.savedSongs(account: account)
    guard !songs.isEmpty else { return notOnThisPhone() }
    let start = item.flatMap { Self.librarySong(for: $0, account: account) }
      .flatMap { song in songs.firstIndex { $0 == song } } ?? 0
    let context = PlayContext(name: "Saved songs", index: start, playables: songs)
    if shuffled {
      appDelegate.player.playShuffled(context: context)
    } else {
      appDelegate.player.play(context: context)
    }
  }

  /// A row's tap, by fact: your song plays from there on in your saved songs; your record plays; a
  /// song you don't own previews (the read's `href`, its record's page with that song on top); a
  /// radio song we can't name is looked for; a record or an artist opens its page.
  func tap(_ item: CassetteSavedItem) {
    switch item.view {
    case .yoursSongs:
      if Self.librarySong(for: item, account: account) != nil {
        playSavedSongs(from: item)
      } else {
        openPage(item)
      }
    case .yoursRecords:
      if let album = Self.libraryAlbum(for: item, account: account) {
        let playables = album.playables.filter { $0.asSong?.isAvailableToUser() ?? false }
        appDelegate.player.play(context: PlayContext(containable: album, playables: playables))
      } else {
        openPage(item)
      }
    default:
      if item.isAirSong { lookFor(item) } else { openPage(item) }
    }
  }

  /// One of the row's keys. Nothing settles: Add to playlist keeps the song in Saved, and Buy
  /// hands off to the browser (buying moves it to Yours when the fact changes).
  func key(_ item: CassetteSavedItem, _ key: CassetteSavedKey) {
    switch key {
    case .addToPlaylist: addToPlaylist(item)
    case .preview, .open: openPage(item)
    case .buy: buy(item)
    case .lookForIt: lookFor(item)
    }
  }

  /// The long-press: Share, Remove from Saved, Go to Album.
  func menu(_ item: CassetteSavedItem) -> UIMenu {
    var actions = [UIMenuElement]()
    actions.append(UIAction(title: "Share", image: UIImage(systemName: "square.and.arrow.up")) { [weak self] _ in
      MainActor.assumeIsolated { self?.share(item) }
    })
    actions.append(UIAction(
      title: "Remove from Saved",
      image: CassetteIcon.bookmarkFilled.symbolImage,
      attributes: .destructive
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.remove(item) }
    })
    if item.record?.slug != nil || (item.kind == "song" && item.owned) {
      actions.append(UIAction(title: "Go to Album", image: CassetteIcon.album.symbolImage) { [weak self] _ in
        MainActor.assumeIsolated { self?.goToRecord(item) }
      })
    }
    return UIMenu(children: actions)
  }

  /// Remove from Saved and the swipe: the only way a save leaves, with Undo (a swipe is easy to
  /// make by mistake).
  func remove(_ item: CassetteSavedItem) {
    Task { @MainActor in
      let restore = await CassetteSaves.shared.remove(item)
      guard let restore, let view = self.host?.view else { return }
      SavedToast.show("Removed from Saved", in: view) {
        Task { @MainActor in await CassetteSaves.shared.undo(restore) }
      }
    }
  }

  private func push(_ vc: UIViewController) {
    host?.navigationController?.pushViewController(vc, animated: true)
  }

  private func openPage(_ item: CassetteSavedItem) {
    guard let page = item.rowPage ?? item.record?.slug.map({ "/album/\($0)" }) else { return }
    push(CassetteWebPageVC(path: page, title: item.title, placeholder: nil))
  }

  private func lookFor(_ item: CassetteSavedItem) {
    // the read's own search when it gives one (its href), opened as given
    if let href = item.href {
      push(CassetteWebPageVC(path: href, title: "Search", placeholder: nil))
      return
    }
    var parts = URLComponents()
    parts.path = "/search"
    let query = [item.artist, item.title].compactMap { $0 }.joined(separator: " ")
    parts.queryItems = [URLQueryItem(name: "q", value: String(query.prefix(80)))]
    parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
    guard let path = parts.string else { return }
    push(CassetteWebPageVC(path: path, title: "Search", placeholder: nil))
  }

  private func goToRecord(_ item: CassetteSavedItem) {
    if item.owned, let song = Self.librarySong(for: item, account: account), let album = song.album {
      push(AppStoryboard.Main.segueToAlbumDetail(account: account, album: album, songToScrollTo: song))
      return
    }
    guard let slug = item.record?.slug else { return }
    RecordOpener.open(albumSlug: slug, title: item.record?.title, placeholder: nil, account: account) { [weak self] vc in
      self?.push(vc)
    }
  }

  private func share(_ item: CassetteSavedItem) {
    var things: [Any] = [[item.title, item.artist].compactMap { $0 }.joined(separator: " by ")]
    if let page = item.page, let url = URL(string: SavedActions.site + page) { things.append(url) }
    let sheet = UIActivityViewController(activityItems: things, applicationActivities: nil)
    host?.present(sheet, animated: true)
  }

  /// Add to playlist: the picker takes several playlists at once, a tick on each the song is in
  /// already; the song stays in Saved (a keeper list, not a queue to empty).
  private func addToPlaylist(_ item: CassetteSavedItem) {
    guard let song = Self.librarySong(for: item, account: account) else { return notOnThisPhone() }
    let picker = PlaylistSelectorVC(account: account, itemsToAdd: [song])
    picker.picksSeveral = true
    host?.present(CassetteNavigationController(rootViewController: picker), animated: true)
  }

  /// Your song the cloud knows but this phone's library hasn't read yet: a key says so rather than
  /// doing nothing (Android's words for the same case, review 1 P4).
  private func notOnThisPhone() {
    guard let view = host?.view else { return }
    SavedToast.show("Not on this phone yet", in: view)
  }

  /// Buy hands off to the browser (the founder's 11-23 call). The save stays.
  private func buy(_ item: CassetteSavedItem) {
    guard let page = item.page, let url = URL(string: SavedActions.site + page) else { return }
    UIApplication.shared.open(url)
  }
}

// MARK: - SavedToast

/// The kit's toast: what just happened, and Undo when it can be undone. Leaves by itself after a few
/// seconds, except an Undo under VoiceOver, which stays until the next one so it's never lost to a timer.
@MainActor
enum SavedToast {
  static var seconds: Double {
    #if DEBUG
      if let s = ProcessInfo.processInfo.environment["CASSETTE_TOAST_SECONDS"].flatMap(Double.init) { return s }
    #endif
    return 6
  }

  static func show(_ words: String, in view: UIView, undo: (() -> ())? = nil) {
    view.subviews.filter { $0.accessibilityIdentifier == "saved-toast" }.forEach { $0.removeFromSuperview() }
    let toast = UIView()
    toast.accessibilityIdentifier = "saved-toast"
    toast.backgroundColor = UIColor.cassette(.fillSelected)
    toast.layer.cornerRadius = 14
    toast.layer.cornerCurve = .continuous
    toast.translatesAutoresizingMaskIntoConstraints = false
    let label = UILabel()
    label.text = words
    label.font = UIFont.cassette(.rowTitle).withSize(16)
    label.textColor = UIColor.cassette(.textOnFill)
    label.lineBreakMode = .byTruncatingTail
    var config = UIButton.Configuration.plain()
    config.attributedTitle = AttributedString("UNDO", attributes: AttributeContainer([
      .font: UIFont.cassette(.pill).withSize(15), .foregroundColor: UIColor.cassette(.accentProgress),
    ]))
    let line = UIStackView(arrangedSubviews: [label])
    if let undo {
      let button = UIButton(configuration: config)
      button.setContentHuggingPriority(.required, for: .horizontal)
      button.setContentCompressionResistancePriority(.required, for: .horizontal)
      button.addAction(UIAction { [weak toast] _ in
        undo()
        toast?.removeFromSuperview()
      }, for: .primaryActionTriggered)
      line.addArrangedSubview(button)
    }
    line.alignment = .center
    line.spacing = 12
    line.translatesAutoresizingMaskIntoConstraints = false
    toast.addSubview(line)
    view.addSubview(toast)
    NSLayoutConstraint.activate([
      line.leadingAnchor.constraint(equalTo: toast.leadingAnchor, constant: 18),
      line.trailingAnchor.constraint(equalTo: toast.trailingAnchor, constant: undo == nil ? -18 : -8),
      line.topAnchor.constraint(equalTo: toast.topAnchor, constant: 6),
      line.bottomAnchor.constraint(equalTo: toast.bottomAnchor, constant: -6),
      toast.heightAnchor.constraint(greaterThanOrEqualToConstant: 52),
      toast.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor),
      toast.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor),
      toast.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -150),
    ])
    toast.transform = CGAffineTransform(translationX: 0, y: 24)
    toast.alpha = 0
    UIView.animate(withDuration: CassetteKitTokens.Motion.move) {
      toast.transform = .identity
      toast.alpha = 1
    }
    if UIAccessibility.isVoiceOverRunning {
      UIAccessibility.post(notification: .announcement, argument: words)
      if undo != nil { return }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak toast] in
      guard let toast else { return }
      UIView.animate(withDuration: CassetteKitTokens.Motion.move, animations: {
        toast.transform = CGAffineTransform(translationX: 0, y: 24)
        toast.alpha = 0
      }, completion: { _ in toast.removeFromSuperview() })
    }
  }
}

// MARK: - SavedVC

/// The Saved page: one list, newest first, through the founder's two switches (Yours | Not yours,
/// then Songs | Records, with Artists under Not yours only when one is saved), under time headers.
/// Yours › Songs is the saved-songs playlist, with Play and Shuffle at its top. Opened from
/// Playlists' "Saved songs", it is held on that view, with no switches.
@MainActor
final class SavedVC: UIViewController, UITableViewDataSource, UITableViewDelegate {
  /// The page's left edge for its title, its switches, its headers and its rows' covers.
  static let gutter: CGFloat = 24
  /// The last view used, so Saved opens on it.
  private static let lastViewKey = "cassette.saved.view"
  private let account: Account
  private let savedSongsOnly: Bool
  private lazy var actions = SavedActions(host: self, account: account)
  private let table = UITableView(frame: .zero, style: .plain)
  private let header = UIView()
  private let headerStack = UIStackView()
  private let pageTitle = UILabel()
  private let ownership = UISegmentedControl(items: ["Yours", "Not yours"])
  private let what = UISegmentedControl(items: ["Songs", "Records"])
  private let playRow = UIStackView()
  private let viewEmpty = UILabel()
  private var shown: CassetteSavedView = .yoursSongs
  private var sections = [(when: CassetteSavedWhen, saves: [CassetteSavedItem])]()

  /// `savedSongsOnly`: Playlists' "Saved songs", the same list as Yours › Songs.
  init(account: Account, savedSongsOnly: Bool = false) {
    self.account = account
    self.savedSongsOnly = savedSongsOnly
    super.init(nibName: nil, bundle: nil)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = UIColor.cassette(.surfaceBase)
    navigationItem.largeTitleDisplayMode = .never
    table.translatesAutoresizingMaskIntoConstraints = false
    table.backgroundColor = .clear
    table.separatorStyle = .none
    table.dataSource = self
    table.delegate = self
    table.register(SavedItemCell.self, forCellReuseIdentifier: SavedItemCell.reuseID)
    table.sectionHeaderTopPadding = 0
    buildHeader()
    table.tableHeaderView = header
    // room under the last row, so it never ends pressed against the floating player and tabs
    table.tableFooterView = UIView(frame: CGRect(x: 0, y: 0, width: 0, height: 32))
    view.addSubview(table)
    // the list the tab bar watches as it scrolls (Library forwards it from its places)
    setContentScrollView(table, for: .bottom)
    NSLayoutConstraint.activate([
      table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      table.topAnchor.constraint(equalTo: view.topAnchor),
      table.bottomAnchor.constraint(equalTo: view.bottomAnchor),
    ])
    let last = UserDefaults.standard.string(forKey: Self.lastViewKey).flatMap(CassetteSavedView.init(rawValue:))
    shown = savedSongsOnly ? .yoursSongs : CassetteSavedView.opening(last: last, read: CassetteSaves.shared.read)
    NotificationCenter.default.addObserver(
      self, selector: #selector(savesChanged), name: CassetteSaves.didChange, object: nil
    )
    savesChanged()
  }

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    Task { @MainActor in await CassetteSaves.shared.refresh(force: true) }
  }

  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    sizeHeader()
  }

  /// One of Library's places: Library's title menu names the page ("Saved"), so the page's own
  /// title steps aside, as on Library's other places.
  override func didMove(toParent parent: UIViewController?) {
    super.didMove(toParent: parent)
    pageTitle.isHidden = parent is LibraryContainerVC
    sizeHeader()
  }

  // MARK: The head: title, the two switches, Play and Shuffle

  private func buildHeader() {
    // the place's name is our own words, not a name: it keeps its capitals (card 1267)
    pageTitle.attributedText = NSAttributedString.cassette(
      savedSongsOnly ? "Saved songs" : "Saved",
      .pageTitle,
      color: UIColor.cassette(.textPrimary),
      uppercase: true
    )
    pageTitle.accessibilityTraits = .header
    headerStack.axis = .vertical
    headerStack.spacing = 10
    headerStack.translatesAutoresizingMaskIntoConstraints = false
    headerStack.addArrangedSubview(pageTitle)
    headerStack.setCustomSpacing(16, after: pageTitle)
    if !savedSongsOnly {
      for control in [ownership, what] {
        control.backgroundColor = UIColor.cassette(.surfaceSunken)
        control.selectedSegmentTintColor = UIColor.cassette(.surfaceRaised)
        let words: [NSAttributedString.Key: Any] = [
          .font: UIFont.cassette(.rowTitle).withSize(16), .foregroundColor: UIColor.cassette(.textPrimary),
        ]
        control.setTitleTextAttributes(words, for: .normal)
        control.setTitleTextAttributes(words, for: .selected)
        control.heightAnchor.constraint(equalToConstant: 34).isActive = true
        headerStack.addArrangedSubview(control)
      }
      ownership.addTarget(self, action: #selector(ownershipChanged), for: .valueChanged)
      what.addTarget(self, action: #selector(whatChanged), for: .valueChanged)
    }
    let play = CassetteKey.make(.fill, words: "Play", icon: .play)
    play.addAction(UIAction { [weak self] _ in self?.actions.playSavedSongs() }, for: .primaryActionTriggered)
    let shuffle = CassetteKey.make(.line, words: "Shuffle", icon: .shuffle)
    shuffle.addAction(UIAction { [weak self] _ in self?.actions.playSavedSongs(shuffled: true) }, for: .primaryActionTriggered)
    playRow.axis = .horizontal
    playRow.spacing = 12
    playRow.distribution = .fillEqually
    playRow.addArrangedSubview(play)
    playRow.addArrangedSubview(shuffle)
    headerStack.addArrangedSubview(playRow)
    headerStack.setCustomSpacing(16, after: what)
    // a view with nothing in it: the kit's empty title alone, under the switches
    viewEmpty.font = UIFont.cassette(.sectionTitle)
    viewEmpty.textColor = UIColor.cassette(.textSecondary)
    viewEmpty.textAlignment = .center
    viewEmpty.numberOfLines = 0
    headerStack.addArrangedSubview(viewEmpty)
    headerStack.setCustomSpacing(40, after: playRow)
    header.addSubview(headerStack)
    NSLayoutConstraint.activate([
      headerStack.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: Self.gutter),
      headerStack.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -Self.gutter),
      headerStack.topAnchor.constraint(equalTo: header.topAnchor, constant: 14),
      headerStack.bottomAnchor.constraint(equalTo: header.bottomAnchor, constant: -6),
    ])
  }

  /// A table's head view sizes by hand: fit it to the page's width whenever its parts change.
  private func sizeHeader() {
    let width = table.bounds.width
    guard width > 0 else { return }
    let size = header.systemLayoutSizeFitting(
      CGSize(width: width, height: 0),
      withHorizontalFittingPriority: .required,
      verticalFittingPriority: .fittingSizeLevel
    )
    guard abs(header.frame.height - size.height) > 0.5 || header.frame.width != width else { return }
    header.frame = CGRect(x: 0, y: 0, width: width, height: size.height)
    table.tableHeaderView = header
  }

  @objc
  private func ownershipChanged() {
    let yours = ownership.selectedSegmentIndex == 0
    let next: CassetteSavedView.What = yours && shown.what == .artists ? .songs : shown.what
    show(CassetteSavedView(yours: yours, what: next))
  }

  @objc
  private func whatChanged() {
    let next: CassetteSavedView.What = switch what.selectedSegmentIndex {
    case 1: .records
    case 2: .artists
    default: .songs
    }
    show(CassetteSavedView(yours: shown.yours, what: next))
  }

  private func show(_ view: CassetteSavedView) {
    shown = view
    UserDefaults.standard.set(view.rawValue, forKey: Self.lastViewKey)
    savesChanged()
  }

  /// Nothing saved at all: the kit's empty look, the title alone (the phones' empty rule).
  static let emptyState = UIContentUnavailableConfiguration.cassetteEmpty(
    image: CassetteIcon.bookmark.uiImage,
    title: "Nothing saved yet",
    body: nil
  )

  @objc
  private func savesChanged() {
    let read = CassetteSaves.shared.read
    if shown == .notYoursArtists, !read.hasArtists { shown = .notYoursSongs }
    // the switches: Artists is a choice under Not yours only while one is saved
    ownership.selectedSegmentIndex = shown.yours ? 0 : 1
    let artists = !shown.yours && read.hasArtists
    if artists, what.numberOfSegments == 2 {
      what.insertSegment(withTitle: "Artists", at: 2, animated: false)
    } else if !artists, what.numberOfSegments == 3 {
      what.removeSegment(at: 2, animated: false)
    }
    what.selectedSegmentIndex = switch shown.what {
    case .songs: 0
    case .records: 1
    case .artists: 2
    }
    let saves = read.saves(in: shown)
    sections = CassetteSavedWhen.allCases.compactMap { when in
      let these = saves.filter { $0.when() == when }
      return these.isEmpty ? nil : (when, these)
    }
    playRow.isHidden = shown != .yoursSongs || saves.isEmpty
    viewEmpty.text = saves.isEmpty ? (savedSongsOnly ? "No saved songs yet" : "Nothing saved here yet") : nil
    viewEmpty.isHidden = !saves.isEmpty || (read.saves.isEmpty && !savedSongsOnly)
    contentUnavailableConfiguration = read.saves.isEmpty && !savedSongsOnly ? Self.emptyState : nil
    table.reloadData()
    sizeHeader()
  }

  // MARK: Table

  func numberOfSections(in tableView: UITableView) -> Int { sections.count }

  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { sections[section].saves.count }

  func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
    let cell = tableView.dequeueReusableCell(withIdentifier: SavedItemCell.reuseID, for: indexPath) as! SavedItemCell
    cell.part.configure(sections[indexPath.section].saves[indexPath.row])
    cell.part.onKey = { [weak self] item, key in self?.actions.key(item, key) }
    return cell
  }

  func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
    let host = UIView()
    let label = UILabel()
    // the time header, in a row heading's capitals
    label.attributedText = NSAttributedString(string: sections[section].when.rawValue.uppercased(), attributes: [
      .font: UIFont.cassette(.tileLabel), .foregroundColor: UIColor.cassette(.textPrimary), .kern: 0.4,
    ])
    label.accessibilityTraits = .header
    label.translatesAutoresizingMaskIntoConstraints = false
    host.addSubview(label)
    NSLayoutConstraint.activate([
      label.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: Self.gutter),
      label.trailingAnchor.constraint(lessThanOrEqualTo: host.trailingAnchor, constant: -Self.gutter),
      label.bottomAnchor.constraint(equalTo: host.bottomAnchor, constant: -2),
    ])
    host.backgroundColor = UIColor.cassette(.surfaceBase)
    return host
  }

  func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat { 40 }

  func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    tableView.deselectRow(at: indexPath, animated: true)
    actions.tap(sections[indexPath.section].saves[indexPath.row])
  }

  func tableView(
    _ tableView: UITableView,
    contextMenuConfigurationForRowAt indexPath: IndexPath,
    point: CGPoint
  )
    -> UIContextMenuConfiguration? {
    let item = sections[indexPath.section].saves[indexPath.row]
    return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
      self?.actions.menu(item)
    }
  }

  func tableView(
    _ tableView: UITableView,
    trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
  )
    -> UISwipeActionsConfiguration? {
    let item = sections[indexPath.section].saves[indexPath.row]
    let remove = UIContextualAction(style: .destructive, title: "Remove") { [weak self] _, _, done in
      self?.actions.remove(item)
      done(true)
    }
    remove.image = CassetteIcon.bookmarkFilled.symbolImage
    return UISwipeActionsConfiguration(actions: [remove])
  }
}

// MARK: - SavedItemCell

/// A Saved page row: the part, and nothing else.
@MainActor
final class SavedItemCell: UITableViewCell {
  static let reuseID = "SavedItemCell"
  let part = SavedItemView()

  override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
    super.init(style: style, reuseIdentifier: reuseIdentifier)
    backgroundColor = .clear
    part.translatesAutoresizingMaskIntoConstraints = false
    contentView.addSubview(part)
    NSLayoutConstraint.activate([
      part.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: SavedVC.gutter),
      part.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -SavedVC.gutter + 4),
      part.topAnchor.constraint(equalTo: contentView.topAnchor),
      part.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

// MARK: - The player's way in

extension PopupPlayerVC {
  /// Long-pressing the player's bookmark opens Saved, with the player closed: Library's Saved place,
  /// the same page a person reaches from Library's places (the only way into Saved from outside it).
  func openSaved() {
    guard let host = AppDelegate.mainWindowHostVC else { return }
    host.visualizePopupPlayer(direction: .close, animated: true) {
      host.switchToLibrary(category: .saved)
    }
  }
}
