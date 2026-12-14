//
//  CassetteNavigationController.swift
//  AmperfyKit
//
//  Cassette (BUG-1380): the navigation stack whose solid bar holds to the paper, so the clock and the
//  bar's words never take their light or dark from the covers scrolling under them.
//

import UIKit

// MARK: - CassetteNavigationController

/// The app's one navigation stack: every tab, the iPad's detail column and every sheet with a bar is one of these, never
/// a plain `UINavigationController`, so its bar holds to the paper (BUG-1380).
///
/// The bar is solid paper (`CassetteTheme.applyGlobalAppearance`, and Home's and Search's own looks, attribute for
/// attribute). On iOS 26 a scroll view's top edge effect reads what scrolls behind the bar and turns the bar's words and
/// the status bar light or dark to match it, solid bar or not: dark covers under Home's bar turned the clock, the wifi,
/// the battery and the Home title white on the light paper, and light covers would turn them dark on the dark paper.
/// Behind solid paper that effect has nothing to show, so this stack hides it on each scroll view under a solid bar, and
/// the bar and the clock follow the paper alone: dark ink on the light paper, light ink on the dark, whatever scrolls
/// under them. A page whose bar lets its picture through (a record or an artist over its hero, a radio station) keeps its
/// own setting: the hold only ever hides the effect, only under a solid bar, and never shows it again.
open class CassetteNavigationController: UINavigationController {
  override open func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    holdBarToPaper()
  }

  /// Hides the top edge effect of each scroll view that reaches under the bar, when the top page's bar is solid. The
  /// stack does this each time it lays out; a page that swaps in a new list after that (Library's kinds) calls it
  /// once the new list has its place, or that list follows the covers until the stack next lays out.
  @objc
  public func holdBarToPaper() {
    guard #available(iOS 26.0, *), !isNavigationBarHidden, let page = topViewController,
          page.isViewLoaded, Self.isSolid(barOf: page, in: navigationBar) else { return }
    let barBottom = navigationBar.convert(navigationBar.bounds, to: view).maxY
    for scrollView in Self.scrollViews(in: page.view) where !scrollView.topEdgeEffect.isHidden {
      if scrollView.convert(scrollView.bounds, to: view).minY < barBottom {
        scrollView.topEdgeEffect.isHidden = true
      }
    }
  }

  /// The page's bar is solid both scrolled and at the top: its own look where it has one, else the stack's.
  public static func isSolid(barOf page: UIViewController, in bar: UINavigationBar) -> Bool {
    let scrolled = page.navigationItem.standardAppearance ?? bar.standardAppearance
    let atTop = page.navigationItem.scrollEdgeAppearance ?? bar.scrollEdgeAppearance ?? scrolled
    return isSolid(scrolled) && isSolid(atTop)
  }

  /// A bar look that nothing shows through: no blur, and a background colour with no see-through.
  public static func isSolid(_ appearance: UIBarAppearance?) -> Bool {
    guard let appearance, appearance.backgroundEffect == nil,
          let colour = appearance.backgroundColor else { return false }
    return colour.cgColor.alpha >= 1
  }

  /// The page's scroll views, outermost first: a scroll view's own content (Home's shelves, a list's rows) is its own.
  public static func scrollViews(in root: UIView) -> [UIScrollView] {
    var found = [UIScrollView]()
    var queue = [root]
    while !queue.isEmpty {
      let view = queue.removeFirst()
      if let scrollView = view as? UIScrollView {
        found.append(scrollView)
      } else {
        queue.append(contentsOf: view.subviews)
      }
    }
    return found
  }
}
