//
//  CassettePaperBarTest.swift
//  AmperfyKitTests (Cassette fork)
//
//  BUG-1380: on the light paper, dark covers scrolling under Home's solid bar turned the clock, the
//  wifi, the battery and the Home title white. iOS 26's top edge effect read the covers behind the
//  bar and set the bar's words and the status bar light or dark from them, not from the paper. The
//  app's navigation stack hides that effect under a solid bar, so the bar follows the paper alone.
//  This builds the stack with a page that scrolls under its bar, on both papers, and reads every
//  file that makes a stack: a plain UINavigationController anywhere in the app brings it back.
//  It looks the stack up by name, so the same file runs, and fails, on a tree without it.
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

@testable import AmperfyKit
import UIKit
import XCTest

@MainActor
final class CassettePaperBarTest: XCTestCase {
  /// The app's stack, by name: nil on a tree that has none.
  private func makeStack(
    file: StaticString = #filePath,
    line: UInt = #line
  )
    -> UINavigationController? {
    guard let type = NSClassFromString("AmperfyKit.CassetteNavigationController") as? NSObject.Type,
          let stack = type.init() as? UINavigationController else {
      XCTFail(
        "no paper-held navigation stack: the bar takes its light or dark from the covers",
        file: file,
        line: line
      )
      return nil
    }
    return stack
  }

  /// The paper's own solid bar, as `CassetteTheme.applyGlobalAppearance` and Home make it.
  private var solidBar: UINavigationBarAppearance {
    let bar = UINavigationBarAppearance()
    bar.configureWithOpaqueBackground()
    bar.backgroundColor = .cassette(.surfaceBase)
    bar.shadowColor = .cassette(.hairline)
    return bar
  }

  /// A page like Home: a collection view filling the page, scrolling under the bar.
  private func homeLikePage() -> UICollectionViewController {
    let layout = UICollectionViewFlowLayout()
    layout.itemSize = CGSize(width: 150, height: 150)
    return UICollectionViewController(collectionViewLayout: layout)
  }

  /// Shows `stack` with `page` in the host app's scene on `paper` and lets it lay out.
  private func show(
    _ stack: UINavigationController,
    _ page: UIViewController,
    on paper: UIUserInterfaceStyle
  )
    -> UIWindow {
    stack.setViewControllers([page], animated: false)
    let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
    let window = scene.map { UIWindow(windowScene: $0) } ?? UIWindow(frame: .zero)
    window.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
    window.overrideUserInterfaceStyle = paper
    window.rootViewController = stack
    window.isHidden = false
    stack.view.setNeedsLayout()
    stack.view.layoutIfNeeded()
    RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    return window
  }

  /// Under a solid bar the scroll view's top edge effect is hidden on both papers, so nothing scrolling under the bar
  /// sets the clock's or the title's light or dark: the paper does.
  func testASolidBarHoldsToThePaperOnBothPapers() throws {
    guard #available(iOS 26.0, *) else { throw XCTSkip("the edge effect is iOS 26's") }
    for paper in [UIUserInterfaceStyle.light, .dark] {
      guard let stack = makeStack() else { return }
      stack.navigationBar.standardAppearance = solidBar
      stack.navigationBar.scrollEdgeAppearance = solidBar
      let page = homeLikePage()
      let window = show(stack, page, on: paper)
      defer { window.isHidden = true }
      XCTAssertTrue(
        page.collectionView.topEdgeEffect.isHidden,
        "on the \(paper == .dark ? "dark" : "light") paper the covers under the bar still set the clock"
      )
    }
  }

  /// A page's own solid bar (Home's, Search's) holds the same way as the stack's.
  func testAPagesOwnSolidBarHolds() throws {
    guard #available(iOS 26.0, *) else { throw XCTSkip("the edge effect is iOS 26's") }
    guard let stack = makeStack() else { return }
    let page = homeLikePage()
    page.navigationItem.standardAppearance = solidBar
    page.navigationItem.scrollEdgeAppearance = solidBar
    let window = show(stack, page, on: .light)
    defer { window.isHidden = true }
    XCTAssertTrue(page.collectionView.topEdgeEffect.isHidden)
  }

  /// A bar that lets its picture through (a record's or an artist's over its hero) keeps the effect: the hold is only
  /// for solid paper.
  func testABarThatLetsThePictureThroughKeepsTheEffect() throws {
    guard #available(iOS 26.0, *) else { throw XCTSkip("the edge effect is iOS 26's") }
    guard let stack = makeStack() else { return }
    let page = homeLikePage()
    let clear = UINavigationBarAppearance()
    clear.configureWithTransparentBackground()
    page.navigationItem.standardAppearance = clear
    page.navigationItem.scrollEdgeAppearance = clear
    let window = show(stack, page, on: .light)
    defer { window.isHidden = true }
    XCTAssertFalse(page.collectionView.topEdgeEffect.isHidden)
  }

  /// A paper-tinted bar the covers show through (a colour with see-through, no blur) keeps the effect: only solid
  /// paper holds.
  func testATintedSeeThroughBarKeepsTheEffect() throws {
    guard #available(iOS 26.0, *) else { throw XCTSkip("the edge effect is iOS 26's") }
    guard let stack = makeStack() else { return }
    let page = homeLikePage()
    let tinted = UINavigationBarAppearance()
    tinted.configureWithOpaqueBackground()
    tinted.backgroundEffect = nil
    tinted.backgroundColor = UIColor.cassette(.surfaceBase).withAlphaComponent(0.85)
    page.navigationItem.standardAppearance = tinted
    page.navigationItem.scrollEdgeAppearance = tinted
    let window = show(stack, page, on: .light)
    defer { window.isHidden = true }
    XCTAssertFalse(page.collectionView.topEdgeEffect.isHidden)
  }

  /// A list a page swaps in after the stack has laid out (Library's kinds) is held once the page asks.
  func testAListSwappedInLaterIsHeldWhenThePageAsks() throws {
    guard #available(iOS 26.0, *) else { throw XCTSkip("the edge effect is iOS 26's") }
    guard let stack = makeStack() else { return }
    stack.navigationBar.standardAppearance = solidBar
    stack.navigationBar.scrollEdgeAppearance = solidBar
    let page = UIViewController()
    let window = show(stack, page, on: .light)
    defer { window.isHidden = true }
    let swappedIn = UIScrollView(frame: page.view.bounds)
    page.view.addSubview(swappedIn)
    let hold = NSSelectorFromString("holdBarToPaper")
    guard stack.responds(to: hold) else {
      return XCTFail("a page that swaps its list has no way to hold the new one")
    }
    stack.perform(hold)
    XCTAssertTrue(swappedIn.topEdgeEffect.isHidden)
  }

  /// A bar that is solid only once the page scrolls (see-through at the top) keeps the effect too.
  func testABarSeeThroughAtTheTopKeepsTheEffect() throws {
    guard #available(iOS 26.0, *) else { throw XCTSkip("the edge effect is iOS 26's") }
    guard let stack = makeStack() else { return }
    let page = homeLikePage()
    let clear = UINavigationBarAppearance()
    clear.configureWithTransparentBackground()
    page.navigationItem.standardAppearance = solidBar
    page.navigationItem.scrollEdgeAppearance = clear
    let window = show(stack, page, on: .light)
    defer { window.isHidden = true }
    XCTAssertFalse(page.collectionView.topEdgeEffect.isHidden)
  }

  /// Only what reaches under the bar: a scroll view lower on the page keeps its effect, and the page's own shelves
  /// inside its scroll view are left alone.
  func testOnlyWhatScrollsUnderTheBar() throws {
    guard #available(iOS 26.0, *) else { throw XCTSkip("the edge effect is iOS 26's") }
    guard let stack = makeStack() else { return }
    stack.navigationBar.standardAppearance = solidBar
    stack.navigationBar.scrollEdgeAppearance = solidBar
    let page = UIViewController()
    let list = UIScrollView(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
    // no inset under the bar, so the shelf sits behind it, as a shelf does once the list scrolls
    list.contentInsetAdjustmentBehavior = .never
    let shelf = UIScrollView(frame: CGRect(x: 0, y: 0, width: 402, height: 150))
    list.addSubview(shelf)
    let lower = UIScrollView(frame: CGRect(x: 0, y: 600, width: 402, height: 200))
    page.view.addSubview(list)
    page.view.addSubview(lower)
    let window = show(stack, page, on: .light)
    defer { window.isHidden = true }
    XCTAssertTrue(list.topEdgeEffect.isHidden, "the page's list scrolls under the bar")
    XCTAssertFalse(shelf.topEdgeEffect.isHidden, "a shelf inside the list is the list's own")
    XCTAssertFalse(lower.topEdgeEffect.isHidden, "a scroll view lower down is never under the bar")
  }

  // MARK: Callers

  /// The repo's root, from this file's place in it (AmperfyKitTests/Cases/Cassette/).
  private var repoRoot: URL {
    URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
  }

  /// Every stack the app makes is the paper-held one: a plain `UINavigationController(` anywhere in the app's own
  /// files is a bar that takes its light or dark from the covers again.
  func testEveryStackInTheAppHoldsToThePaper() throws {
    let app = repoRoot.appendingPathComponent("Amperfy")
    let files = try XCTUnwrap(FileManager.default.enumerator(
      at: app,
      includingPropertiesForKeys: nil
    ))
    var plain = [String]()
    var held = 0
    for case let file as URL in files where file.pathExtension == "swift" {
      let text = try String(contentsOf: file, encoding: .utf8)
      for (number, line) in text.components(separatedBy: "\n").enumerated() {
        if line.contains("UINavigationController(") {
          plain.append("\(file.lastPathComponent):\(number + 1)")
        }
        if line.contains("CassetteNavigationController(") { held += 1 }
      }
    }
    XCTAssertEqual(
      plain,
      [],
      "plain navigation stacks: their bars follow the covers, not the paper"
    )
    // the tabs (Home, Search, Library), the iPad's detail column and the sheets with a bar
    XCTAssertGreaterThanOrEqual(held, 11)
  }

  /// Library swaps its list in place when a kind is picked, after the stack has laid out: it holds each new one.
  func testLibraryHoldsEachKindItSwapsIn() throws {
    let library = repoRoot
      .appendingPathComponent("Amperfy/Screens/ViewController/LibraryContainerVC.swift")
    let text = try String(contentsOf: library, encoding: .utf8)
    let embed = try XCTUnwrap(
      text.components(separatedBy: "private func embed(child: UIViewController) {").dropFirst()
        .first,
      "Library no longer embeds its kinds the way this test reads"
    )
    let body = embed.components(separatedBy: "\n  }\n").first ?? ""
    XCTAssertTrue(
      body.contains("holdBarToPaper()"),
      "a kind picked in Library is not held: its covers set the clock's light or dark until the stack lays out again"
    )
  }

  // MARK: Stacks the scan above can't see (the hostile read, 2026-12-14)

  /// SwiftUI makes its own stacks, which a scan for UIKit's misses. Each one in the app is in a sheet (Settings,
  /// a form sheet, whose bar sits below the status bar) or in a window of its own (the Mac's Settings window,
  /// with no status bar): no clock is over either bar, so nothing under it can turn the clock white. A stack
  /// anywhere else fails here, to be looked at.
  func testEverySwiftUIStackIsInASheetOrAWindowOfItsOwn() throws {
    let stacks = try AppSource
      .offenders(matching: #"\b(NavigationStack|NavigationView|NavigationSplitView)\s*[({]"#)
    let files = Set(stacks.map { String($0.split(separator: ":")[0]) })
    XCTAssertEqual(
      files,
      [
        "Amperfy/SwiftUI/Settings/SettingsView.swift",
        "Amperfy/SwiftUI/Settings/SettingsTabView.swift",
      ],
      "a SwiftUI stack outside Settings: is its bar under the clock?"
    )
    // the phone's Settings is a form sheet
    let ops = try AppSource.text("Amperfy/Screens/ViewController/CommonScreenOperations.swift")
    let present = try XCTUnwrap(AppSource.body(
      of: "private func presentCassetteSettings()",
      in: ops
    ))
    XCTAssertTrue(
      present.contains("segueToSettings()") && present
        .contains("modalPresentationStyle = .formSheet")
    )
    // the split view is only for Settings' own window, which only the Mac's settings scene makes
    let host = try AppSource.text("Amperfy/Screens/ViewController/SettingsHostVC.swift")
    let ownWindow = try XCTUnwrap(host.range(of: "if isForOwnWindow {"))
    let split = try XCTUnwrap(host.range(of: "SettingsTabView()"))
    let sheet = try XCTUnwrap(host.range(of: "SettingsView(onDone:"))
    XCTAssertLessThan(ownWindow.lowerBound, split.lowerBound)
    XCTAssertLessThan(split.lowerBound, sheet.lowerBound)
    let windows = try AppSource.offenders(matching: #"SettingsHostVC\(isForOwnWindow: true\)"#)
    XCTAssertEqual(
      Set(windows.map { String($0.split(separator: ":")[0]) }),
      ["Amperfy/SettingsSceneDelegate.swift"]
    )
  }

  /// UIKit wraps a bare page handed to a split view's column in a plain stack of its own, one this scan's
  /// `UINavigationController(` never sees. Every column is handed a held stack, except the inspector (lyrics,
  /// the queue), and the split view with an inspector is made only for the Mac window, where no clock sits
  /// over a bar. If it ever reaches the phone or the iPad, its inspector needs a held stack: this fails.
  func testEveryColumnUIKitCouldWrapIsHeldOrOnlyOnTheMac() throws {
    var bare = [String]()
    for file in try AppSource.swiftFiles() {
      let text = file.lines.joined(separator: "\n")
      var rest = text[...]
      while let call = rest.range(of: "setViewController(") {
        let line = text[..<call.lowerBound].components(separatedBy: "\n").count
        let args = rest[call.upperBound...].prefix(160)
        let held = [
          "embeddInNavigation(",
          "self.embeddInNavigation(",
          "CassetteNavigationController(",
          "defaultSecondaryVC",
          "nil,",
        ]
        .contains { args.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix($0) }
        if !held { bare.append("\(file.path):\(line)") }
        rest = rest[call.upperBound...]
      }
    }
    XCTAssertEqual(
      Set(bare.map { String($0.split(separator: ":")[0]) }),
      ["Amperfy/Screens/ViewController/SplitVC.swift"],
      "a split view column UIKit wraps in a plain stack: \(bare)"
    )
    let made = try AppSource.offenders(matching: #"SplitVC\("#)
    XCTAssertEqual(made.count, 1, "the split view is made somewhere new: \(made)")
    XCTAssertTrue(made.allSatisfy { $0.hasPrefix("Amperfy/Screens/AppStoryboard.swift:") })
    let storyboard = try AppSource.text("Amperfy/Screens/AppStoryboard.swift")
    let window = try XCTUnwrap(AppSource.body(
      of: "func segueToMainWindow(account: Account)",
      in: storyboard
    ))
    let mac = try XCTUnwrap(window.range(of: "#if targetEnvironment(macCatalyst)"))
    let splitView = try XCTUnwrap(window.range(of: "SplitVC("))
    let other = try XCTUnwrap(window.range(of: "#else"))
    XCTAssertTrue(
      mac.lowerBound < splitView.lowerBound && splitView.lowerBound < other.lowerBound,
      "the split view with an inspector is made for the phone or the iPad"
    )
  }
}
