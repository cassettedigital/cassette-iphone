//
//  SaveKey.swift
//  Amperfy (Cassette fork)
//
//  Round Save (the founder, 2026-12-05): the bookmark is Save's one glyph, outline when not saved,
//  filled once saved, and it answers with motion, not words: the fill springs on the kit's spring
//  and the phone taps once. No toast, no line.
//

import AmperfyKit
import UIKit

// MARK: - SaveKey

@MainActor
enum SaveKey {
  /// The bookmark, outline or filled. Drawn once per size: a key redrawn on every refresh asks for
  /// another layout pass.
  static func image(saved: Bool, size: CassetteIconSize = .prominent) -> UIImage? {
    let key = "\(saved)-\(size.rawValue)"
    if let image = drawn[key] { return image }
    let image = (saved ? CassetteIcon.bookmarkFilled : CassetteIcon.bookmark).uiImage(size: size)
    drawn[key] = image
    return image
  }

  private static var drawn = [String: UIImage]()

  /// The words a key or menu item says: what pressing it does (the same rule as Resume).
  static func menuTitle(saved: Bool) -> String { saved ? "Remove from Saved" : "Save" }

  /// What VoiceOver reads on a glyph-only key.
  static func accessibilityLabel(saved: Bool) -> String { saved ? "Saved. Remove from Saved" : "Save" }

  /// The act's answer: the glyph springs into its new state (up from 70%, past full and back, on
  /// the kit's spring) and the phone taps once, lightly. With Reduce Motion it simply changes.
  static func answer(_ view: UIView?) {
    if let app = UIApplication.shared.delegate as? AppDelegate {
      Haptics.light.vibrate(isHapticsEnabled: app.storage.settings.user.isHapticsEnabled)
    }
    guard let view, view.window != nil, !UIAccessibility.isReduceMotionEnabled else { return }
    let curve = CassetteKitTokens.Motion.springCurve
    view.transform = CGAffineTransform(scaleX: 0.7, y: 0.7)
    let animator = UIViewPropertyAnimator(
      duration: CassetteKitTokens.Motion.spring,
      timingParameters: UICubicTimingParameters(
        controlPoint1: CGPoint(x: curve.x1, y: curve.y1),
        controlPoint2: CGPoint(x: curve.x2, y: curve.y2)
      )
    )
    animator.addAnimations { view.transform = .identity }
    animator.startAnimation()
  }

  /// Saves or takes away, and answers on `view` (the key's glyph).
  @discardableResult
  static func toggle(_ save: CassetteSave, answering view: UIView?) -> Bool {
    let saved = CassetteSaves.shared.toggle(save)
    answer(view)
    return saved
  }
}

// MARK: - NowPlayingSaveKey

/// Now Playing's bookmark, in the title row left of the ···, on a record and on a station alike:
/// it saves the song you're hearing, or on a station the song on air. The nib's old heart slot
/// (kept, hidden and zero wide, since favorites were removed) becomes it.
@MainActor
final class NowPlayingSaveKey: NSObject {
  private weak var button: UIButton?
  private let player: PlayerFacade
  /// The mark last drawn, so the image changes only when the state does.
  private var shown: Bool?
  /// Long-pressing the player's bookmark opens Saved (round Save, part 2).
  var onOpenSaved: (() -> ())?

  init(adopting button: UIButton, player: PlayerFacade, width: CGFloat = 40) {
    self.button = button
    self.player = player
    super.init()
    button.isHidden = false
    // the nib's slot is zero wide (a width with no constant, square)
    if let slot = button.constraints.first(where: { $0.firstAttribute == .width && $0.secondItem == nil }) {
      slot.constant = width
    }
    var config = UIButton.Configuration.cassetteBare()
    config.baseForegroundColor = UIColor.cassette(.textPrimary)
    config.contentInsets = .zero
    button.configuration = config
    button.tintColor = UIColor.cassette(.textPrimary)
    button.addAction(UIAction { [weak self] _ in self?.pressed() }, for: .primaryActionTriggered)
    let hold = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
    button.addGestureRecognizer(hold)
    button.accessibilityCustomActions = [UIAccessibilityCustomAction(name: "Open Saved") { [weak self] _ in
      self?.onOpenSaved?()
      return true
    }]
    NotificationCenter.default.addObserver(
      self, selector: #selector(savesChanged), name: CassetteSaves.didChange, object: nil
    )
    refresh()
  }

  @objc
  private func held(_ gesture: UILongPressGestureRecognizer) {
    guard gesture.state == .began else { return }
    onOpenSaved?()
  }

  @objc
  private func savesChanged() { refresh() }

  /// Follows what's playing and whether it's saved.
  func refresh() {
    guard let button else { return }
    let save = CassetteSave.playing(player, from: .player)
    // Dimmed, not disabled, when nothing playing can be saved: a press does nothing then, and
    // the long-press still opens Saved (a disabled button gets no touches at all). Dimmed by its
    // ink, since the player resets its keys' alpha.
    button.configuration?.baseForegroundColor = UIColor.cassette(.textPrimary)
      .withAlphaComponent(save != nil ? 1 : 0.35)
    button.accessibilityTraits = save != nil ? .button : [.button, .notEnabled]
    let saved = CassetteSaves.shared.isSaved(save)
    if saved != shown {
      shown = saved
      button.configuration?.image = SaveKey.image(saved: saved)
    }
    button.accessibilityLabel = SaveKey.accessibilityLabel(saved: saved)
  }

  private func pressed() {
    guard let save = CassetteSave.playing(player, from: .player) else { return }
    SaveKey.toggle(save, answering: button)
  }
}

// MARK: - SaveBarItem

/// A page head's bookmark, in the top corner beside the ··· (the album and artist pages): saves
/// the page's record or artist. A bar item like the ···, so it wears the same glass circle; the
/// fill answers with the system's bounce, since a bar item's own view can't be moved.
@MainActor
final class SaveBarItem: NSObject {
  let item: UIBarButtonItem
  /// The bar items to add after the ···: a gap (iOS 26 joins neighbouring items into one glass
  /// pill; the drawing has two circles), then the bookmark.
  var items: [UIBarButtonItem] { [.fixedSpace(0), item] }
  private let save: () -> CassetteSave?
  private var shown: Bool?

  init(save: @escaping () -> CassetteSave?) {
    self.save = save
    self.item = UIBarButtonItem(image: CassetteIcon.bookmark.symbolImage, style: .plain, target: nil, action: nil)
    super.init()
    item.target = self
    item.action = #selector(pressed)
    NotificationCenter.default.addObserver(
      self, selector: #selector(refresh), name: CassetteSaves.didChange, object: nil
    )
    refresh()
  }

  @objc
  func refresh() {
    let save = save()
    item.isEnabled = save != nil
    let saved = CassetteSaves.shared.isSaved(save)
    if saved != shown {
      shown = saved
      item.image = (saved ? CassetteIcon.bookmarkFilled : CassetteIcon.bookmark).symbolImage
    }
    item.accessibilityLabel = SaveKey.accessibilityLabel(saved: saved)
  }

  @objc
  private func pressed() {
    guard let save = save() else { return }
    CassetteSaves.shared.toggle(save)
    SaveKey.answer(nil)
    if !UIAccessibility.isReduceMotionEnabled {
      item.addSymbolEffect(.bounce)
    }
  }
}

// MARK: - What's playing, as a save

extension CassetteSave {
  /// The song you're hearing, or on a station the song on air, as the station names it. Nil when
  /// there's nothing to save: a podcast, or a station between songs naming only its show.
  @MainActor
  static func playing(_ player: PlayerFacade, from source: Source.Kind) -> CassetteSave? {
    guard let playable = player.currentlyPlaying else { return nil }
    if let radio = playable.asRadio {
      let station = RadioCatalog.shared.station(forStreamUrl: radio.url)
      let live = player.currentRadioLive
      var artist = live?.songArtist
      var title = live?.songTitle
      if title?.isEmpty ?? true, let heard = player.currentRadioNowPlaying,
         heard.title.caseInsensitiveCompare(live?.show ?? "") != .orderedSame {
        // the stream's own "artist - title", when it isn't the show's name
        artist = heard.artist
        title = heard.title
      }
      return .onAir(
        artist: artist,
        title: title,
        stationId: station?.slug,
        stationName: station?.name ?? radio.title
      )
    }
    if let song = playable.asSong { return .song(song, from: source) }
    return nil
  }
}
