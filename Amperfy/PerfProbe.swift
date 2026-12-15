//
//  PerfProbe.swift
//  Amperfy
//
//  cassette (board #1500, 2026-12-14): the measuring half of `ios-speed`
//  (BuildTools/ios-speed/README.md), built from the 12-10 performance audit's probe.
//
//  Compiled ONLY when the speed check builds the app with the PERF_PROBE condition; no build
//  that ships carries a line of it. Even then it does nothing without the launch argument
//  `-perf.on YES`. It writes <app tmp>/perf-probe.log as it goes and <app tmp>/perf-result.json
//  at the end, which BuildTools/ios-speed/judge.py reads against its budgets.
//
//  What it measures:
//  - the launch: process start to didFinishLaunching, to the first frame, to Home on screen;
//  - main-thread stalls over 50 ms (a watchdog thread pinging the main queue);
//  - every picture on Home that changes while it is on screen (keyed by the picture's view and
//    its place in the list, so a recycled cell is not counted), for a few seconds after launch;
//  - with `-perf.screen <name>`: pushes that screen, waits, then scrolls its list down and up at a
//    steady 2500 pt/s, counting frames that take over 1.5 frames, pictures that land while on
//    screen, and the size each picture was decoded at against its frame;
//  - memory (phys_footprint, and its peak);
//  - every cloud call. The probe answers every call to cassette.digital's hosts itself, from the
//    stand-in cloud on 127.0.0.1 (`-perf.port`), so nothing reaches the real cloud; a call to the
//    bare cassette.digital is counted (each one costs a person a redirect, board #1493);
//  - every picture decoded on the main thread (PictureDecodeGuard, inside the decoders);
//  - with `-perf.homeVisits <n>`: leaves Home and comes back n times (a screen pushed over it and taken
//    off), for the cloud calls Home makes each time it appears; `-perf.offlineMode YES` turns Offline
//    Mode on once Home is up, as the app icon's quick action did (Cassette clears it at launch);
//  - with `-perf.freshCatalog YES`: starts without the cloud's radio catalog, as a phone that never had it;
//  - with `-perf.slowAhead <seconds>`: the mix page's cover decodes ahead that much slower;
//  - with `-perf.refsFlood YES`: 5,000 more pictures' ladder references, how many the loader keeps, and how many
//    of the radio catalog's station marks it forgot.
//  - with `-perf.radioAway <seconds>` (Radio): once it settles, away that long and back, and what its On now cards
//    say once back.
//

#if PERF_PROBE

  import AmperfyKit
  import Darwin
  import ObjectiveC
  import QuartzCore
  import UIKit

  // MARK: - PerfLog

  final class PerfLog: @unchecked Sendable {
    static let shared = PerfLog()
    private let q = DispatchQueue(label: "perf.log")
    private let handle: FileHandle?
    /// The process start, in seconds since 1970.
    let t0: Double

    private init() {
      let path = NSTemporaryDirectory() + "perf-probe.log"
      if !FileManager.default.fileExists(atPath: path) {
        FileManager.default.createFile(atPath: path, contents: nil)
      }
      handle = FileHandle(forWritingAtPath: path)
      handle?.seekToEndOfFile()
      var kinfo = kinfo_proc()
      var size = MemoryLayout<kinfo_proc>.stride
      var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
      sysctl(&mib, 4, &kinfo, &size, nil, 0)
      let st = kinfo.kp_proc.p_starttime
      t0 = Double(st.tv_sec) + Double(st.tv_usec) / 1e6
    }

    /// Milliseconds since the process started.
    func ms() -> Int { Int((Date().timeIntervalSince1970 - t0) * 1000) }

    func log(_ s: String) {
      let line = "[\(ms())ms] \(s)\n"
      q.async { self.handle?.write(line.data(using: .utf8)!) }
    }

    func flush() { q.sync {} }
  }

  // MARK: - PerfCounters

  /// Counted from any thread: the cloud stand-in and the decode guard run off the main thread.
  final class PerfCounters: @unchecked Sendable {
    static let shared = PerfCounters()
    private let lock = NSLock()
    private var _bareHostCalls = [String]()
    private var _cloudCalls = 0
    private var _mainThreadDecodes = [String]()
    private var _stalls = [(start: Int, ms: Int)]()

    func bareHost(_ path: String) { lock.withLock { _bareHostCalls.append(path) } }
    func cloudCall() { lock.withLock { _cloudCalls += 1 } }
    func mainThreadDecode(_ site: String) { lock.withLock { _mainThreadDecodes.append(site) } }
    func stall(start: Int, ms: Int) { lock.withLock { _stalls.append((start, ms)) } }

    var bareHostCalls: [String] { lock.withLock { _bareHostCalls } }
    var cloudCalls: Int { lock.withLock { _cloudCalls } }
    var mainThreadDecodes: [String] { lock.withLock { _mainThreadDecodes } }
    var stalls: [(start: Int, ms: Int)] { lock.withLock { _stalls } }
  }

  func perfFootprintMB() -> (Double, Double) {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(
      MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size
    )
    let kr = withUnsafeMutablePointer(to: &info) {
      $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
      }
    }
    guard kr == KERN_SUCCESS else { return (0, 0) }
    return (
      Double(info.phys_footprint) / 1_048_576,
      Double(info.ledger_phys_footprint_peak) / 1_048_576
    )
  }

  // MARK: - PerfCloudStandIn

  /// Answers every request to cassette.digital, www.cassette.digital and media.cassette.digital
  /// from the stand-in cloud on 127.0.0.1, so a speed run never reaches the real cloud and never
  /// sends anything signed in to it. Installed in every URLSession made with the default or
  /// ephemeral configuration (and the shared session) before the app makes any of them.
  final class PerfCloudStandIn: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var port = 4733
    static let hosts: Set<String> = ["cassette.digital", "www.cassette.digital", "media.cassette.digital"]

    nonisolated(unsafe) private static var forwardSession: URLSession = {
      let config = URLSessionConfiguration.ephemeral
      config.protocolClasses = (config.protocolClasses ?? []).filter { $0 != PerfCloudStandIn.self }
      config.timeoutIntervalForRequest = 30
      return URLSession(configuration: config)
    }()

    private var forwardTask: URLSessionDataTask?

    override class func canInit(with request: URLRequest) -> Bool {
      guard let host = request.url?.host?.lowercased() else { return false }
      return hosts.contains(host)
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
      guard let url = request.url, let host = url.host?.lowercased(),
            var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
      else {
        client?.urlProtocol(self, didFailWithError: URLError(.badURL))
        return
      }
      PerfCounters.shared.cloudCall()
      if host == "cassette.digital" {
        PerfCounters.shared.bareHost(url.path)
        PerfLog.shared.log("BARE HOST call: \(request.httpMethod ?? "GET") \(url.path)")
      }
      parts.scheme = "http"
      parts.host = "127.0.0.1"
      parts.port = Self.port
      guard let target = parts.url else {
        client?.urlProtocol(self, didFailWithError: URLError(.badURL))
        return
      }
      var forward = URLRequest(url: target)
      forward.httpMethod = request.httpMethod
      forward.allHTTPHeaderFields = request.allHTTPHeaderFields
      forward.setValue(host, forHTTPHeaderField: "X-Speed-Host")
      forward.httpBody = request.httpBody ?? Self.read(request.httpBodyStream)
      forward.timeoutInterval = 30
      forwardTask = Self.forwardSession.dataTask(with: forward) { [self] data, response, error in
        if let error {
          client?.urlProtocol(self, didFailWithError: error)
          return
        }
        if let http = response as? HTTPURLResponse,
           let answer = HTTPURLResponse(
             url: url,
             statusCode: http.statusCode,
             httpVersion: "HTTP/1.1",
             headerFields: http.allHeaderFields as? [String: String]
           ) {
          client?.urlProtocol(self, didReceive: answer, cacheStoragePolicy: .allowed)
        }
        if let data { client?.urlProtocol(self, didLoad: data) }
        client?.urlProtocolDidFinishLoading(self)
      }
      forwardTask?.resume()
    }

    override func stopLoading() {
      forwardTask?.cancel()
      forwardTask = nil
    }

    private static func read(_ stream: InputStream?) -> Data? {
      guard let stream else { return nil }
      stream.open()
      defer { stream.close() }
      var data = Data()
      var buffer = [UInt8](repeating: 0, count: 16384)
      while stream.hasBytesAvailable {
        let n = stream.read(&buffer, maxLength: buffer.count)
        if n <= 0 { break }
        data.append(buffer, count: n)
      }
      return data
    }

    /// The default and ephemeral configurations, and the shared session, all carry the stand-in.
    static func install() {
      URLProtocol.registerClass(PerfCloudStandIn.self)
      for (original, replacement) in [
        ("defaultSessionConfiguration", #selector(URLSessionConfiguration.perf_defaultConfiguration)),
        ("ephemeralSessionConfiguration", #selector(URLSessionConfiguration.perf_ephemeralConfiguration)),
      ] {
        guard let a = class_getClassMethod(URLSessionConfiguration.self, NSSelectorFromString(original)),
              let b = class_getClassMethod(URLSessionConfiguration.self, replacement)
        else { continue }
        method_exchangeImplementations(a, b)
      }
    }
  }

  extension URLSessionConfiguration {
    // After the exchange each of these names the system's original.
    @objc
    class func perf_defaultConfiguration() -> URLSessionConfiguration {
      let config = perf_defaultConfiguration()
      config.protocolClasses = [PerfCloudStandIn.self] + (config.protocolClasses ?? [])
      return config
    }

    @objc
    class func perf_ephemeralConfiguration() -> URLSessionConfiguration {
      let config = perf_ephemeralConfiguration()
      config.protocolClasses = [PerfCloudStandIn.self] + (config.protocolClasses ?? [])
      return config
    }
  }

  // MARK: - PerfProbe

  @MainActor
  final class PerfProbe: NSObject {
    static var shared: PerfProbe?
    static var isOn: Bool { UserDefaults.standard.bool(forKey: "perf.on") }

    /// Called first thing in didFinishLaunching.
    static func start() {
      guard isOn, shared == nil else { return }
      let port = UserDefaults.standard.integer(forKey: "perf.port")
      if port > 0 { PerfCloudStandIn.port = port }
      PerfCloudStandIn.install()
      PictureDecodeGuard.onMainThread = { site in
        PerfCounters.shared.mainThreadDecode(site)
        PerfLog.shared.log("MAIN-THREAD DECODE \(site)")
      }
      LaunchPictures.onScreenWait = { line in PerfLog.shared.log("AHEAD \(line)") }
      // `-perf.freshCatalog YES`: the phone has never had the cloud's radio catalog (a new install, or a phone
      // that has never opened Radio), so it starts from the copy bundled with the app.
      let freshCatalog = UserDefaults.standard.bool(forKey: "perf.freshCatalog")
      if freshCatalog {
        UserDefaults.standard.removeObject(forKey: RadioCatalog.cacheKey)
        URLCache.shared.removeCachedResponse(for: URLRequest(url: RadioCatalog.cloudURL))
      }
      let p = PerfProbe()
      shared = p
      p.didFinishLaunchingMs = PerfLog.shared.ms()
      if freshCatalog {
        p.result["radioCatalogFreshAtStart"] = RadioCatalog.shared.isBundled
        PerfLog.shared.log("radio catalog: \(RadioCatalog.shared.isBundled ? "bundled" : "the cloud's (already read)")")
      }
      PerfLog.shared.log(
        "didFinishLaunching (probe start) mem=\(String(format: "%.0f", perfFootprintMB().0))MB"
      )
      p.startWatchdog()
      p.link = CADisplayLink(target: p, selector: #selector(PerfProbe.tick(_:)))
      p.link?.add(to: .main, forMode: .common)
    }

    var link: CADisplayLink?
    var lastTS: CFTimeInterval = 0
    var didFinishLaunchingMs = 0
    var firstFrameMs: Int?
    var homeAppearMs: Int?
    var homeCellsMs: Int?
    /// Seconds Home is watched for pictures that change after launch.
    var homeWatchSeconds: Double {
      let s = UserDefaults.standard.double(forKey: "perf.homeSeconds")
      return s > 0 ? s : 8
    }

    // picture tracking: (image view, place in its list) -> (image identity, was visible last frame)
    var seen: [String: (ObjectIdentifier?, Bool)] = [:]
    var lateSwaps = 0
    var lateDetail = [String]()
    /// Of those, pictures that were an empty square first (board #1574: the mix page's cover).
    var blankSwaps = 0
    // words tracking while a screen opens (board #1573): (label, place in its list) -> (its words, was visible)
    var seenWords: [String: (String, Bool)] = [:]
    var lateWords = 0
    var lateWordsDetail = [String]()
    /// Of those, lines on Radio's On now cards that changed without motion, or traded what a card said for
    /// another answer or back for the station's description (board #1573). Today's reveal, from the
    /// description up through the song with a rise, is neither.
    var radioLinesTakenBack = 0
    var radioLinesDetail = [String]()
    lazy var radioDescriptions = Set(RadioCatalog.shared.stations.map(\.description))
    /// Back on Radio after `-perf.radioAway`: On now lines that changed without motion (board #1573).
    var radioBackUnanimated = 0
    var radioBackDetail = [String]()
    var backAt: CFTimeInterval = 0
    var phase = "launch"
    var screenName: String? { UserDefaults.standard.string(forKey: "perf.screen") }
    var pushed: UIViewController?
    var pushAt: CFTimeInterval = 0
    var appearedMs: Int?
    var scrollView: UIScrollView?
    var scrollState = 0 // 0 idle, 1 down, 2 pause, 3 up, 4 done
    var pauseUntil: CFTimeInterval = 0
    var frames = 0, hitches = 0
    var hitchMs = 0.0, worstMs = 0.0, scrollStart: CFTimeInterval = 0
    var sizeReport: [String: (frames: Int, framePx: Double, imgPx: Double)] = [:]
    var oversized = [String]()
    var result: [String: Any] = [:]

    nonisolated func startWatchdog() {
      let t = Thread {
        while true {
          let sem = DispatchSemaphore(value: 0)
          let start = Date()
          DispatchQueue.main.async { sem.signal() }
          sem.wait()
          let blocked = Int(Date().timeIntervalSince(start) * 1000)
          if blocked > 50 {
            let began = PerfLog.shared.ms() - blocked
            PerfCounters.shared.stall(start: began, ms: blocked)
            PerfLog.shared.log("STALL main blocked \(blocked)ms (started at \(began)ms)")
          }
          usleep(8000)
        }
      }
      t.qualityOfService = .userInteractive
      t.start()
    }

    func keyWindow() -> UIWindow? {
      UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
    }

    func find<T: UIView>(_ type: T.Type, in v: UIView, depth: Int = 0, into out: inout [T]) {
      if depth > 40 { return }
      if let t = v as? T { out.append(t) }
      for s in v.subviews where !s.isHidden && s.alpha > 0.01 {
        find(type, in: s, depth: depth + 1, into: &out)
      }
    }

    /// The list place of the cell holding `view`, so a recycled cell's new picture is not a change.
    func place(of view: UIView) -> String {
      var v: UIView? = view
      while let cur = v {
        if let cell = cur as? UICollectionViewCell,
           let cv = cell.superview as? UICollectionView,
           let ip = cv.indexPath(for: cell) {
          return "c\(ip.section).\(ip.item)"
        }
        if let cell = cur as? UITableViewCell,
           let tv = cell.superview as? UITableView,
           let ip = tv.indexPath(for: cell) {
          return "t\(ip.section).\(ip.row)"
        }
        if let header = cur as? UICollectionReusableView, !(header is UICollectionViewCell) {
          return "h\(Int(header.frame.minY))"
        }
        v = cur.superview
      }
      return "-"
    }

    func cellName(of view: UIView) -> String {
      var v: UIView? = view
      while let cur = v {
        if cur is UICollectionViewCell || cur is UITableViewCell || cur is UICollectionReusableView {
          return String(describing: type(of: cur))
        }
        v = cur.superview
      }
      return String(describing: type(of: view))
    }

    func visibleImageViews(in root: UIView, window: UIWindow) -> [UIImageView] {
      var ivs: [UIImageView] = []
      find(UIImageView.self, in: root, into: &ivs)
      let wb = window.bounds
      return ivs.filter { iv in
        guard iv.bounds.width >= 30, iv.bounds.height >= 30, iv.window != nil else { return false }
        return iv.convert(iv.bounds, to: window).intersects(wb)
      }
    }

    /// Counts pictures that change while staying on screen (landed late), and decoded size vs frame.
    func trackPictures(root: UIView, window: UIWindow, label: String) {
      let scale = window.screen.scale
      var nowVisible = Set<String>()
      for iv in visibleImageViews(in: root, window: window) {
        let id = "\(ObjectIdentifier(iv).hashValue)@\(place(of: iv))"
        nowVisible.insert(id)
        let img = iv.image.map { ObjectIdentifier($0) }
        if let prev = seen[id], prev.1, prev.0 != img, img != nil {
          lateSwaps += 1
          if prev.0 == nil { blankSwaps += 1 }
          let px = iv.image
            .map { "\(Int($0.size.width * $0.scale))x\(Int($0.size.height * $0.scale))" } ?? "-"
          let what =
            "\(cellName(of: iv)) frame \(Int(iv.bounds.width))x\(Int(iv.bounds.height))pt decoded \(px)px (was \(prev.0 == nil ? "empty" : "another picture"))"
          lateDetail.append(what)
          PerfLog.shared.log("\(label) picture landed while visible: \(what)")
        }
        seen[id] = (img, true)
        // A record page's glow is a deliberately tiny picture drawn soft (CoverGlowView), not one off its size.
        if let im = iv.image, iv.contentMode == .scaleAspectFill || iv.contentMode == .scaleToFill, !isGlow(iv) {
          let frameSide = max(iv.bounds.width, iv.bounds.height)
          let framePx = frameSide * scale
          let imgPx = max(im.size.width * im.scale, im.size.height * im.scale)
          if framePx > 0, imgPx > 0 {
            let ratio = imgPx / framePx
            let key =
              "\(label) \(cellName(of: iv)) frame \(Int(frameSide))pt -> decoded \(Int(imgPx))px (x\(String(format: "%.1f", ratio)))"
            sizeReport[key, default: (0, framePx, imgPx)].frames += 1
          }
        }
      }
      for (k, v) in seen where v.1 && !nowVisible.contains(k) { seen[k] = (v.0, false) }
    }

    /// Counts words that change while staying on screen as a screen opens: a line that says one thing as
    /// the screen slides in and another a moment later (board #1573, On now's song lines). Words that
    /// first appear are not counted, only words that change in place.
    func trackWords(root: UIView, window: UIWindow, label: String) {
      var labels: [UILabel] = []
      find(UILabel.self, in: root, into: &labels)
      let wb = window.bounds
      var nowVisible = Set<String>()
      for l in labels {
        guard l.window != nil, l.bounds.width >= 1, l.bounds.height >= 1,
              l.convert(l.bounds, to: window).intersects(wb) else { continue }
        let id = "\(ObjectIdentifier(l).hashValue)@\(place(of: l))"
        nowVisible.insert(id)
        let words = l.attributedText?.string ?? l.text ?? ""
        if let prev = seenWords[id], prev.1, prev.0 != words {
          lateWords += 1
          let what = "\"\(prev.0.prefix(40))\" became \"\(words.prefix(40))\""
          lateWordsDetail.append(what)
          PerfLog.shared.log("\(label) words changed while visible: \(what)")
          if let line = radioCardLine(l) {
            let moving = !(l.layer.animationKeys() ?? []).isEmpty
            if phase == "back" {
              // back after a while, a card may go back to its description; it does so with motion
              if !moving {
                radioBackUnanimated += 1
                radioBackDetail.append("\(line): \(what)")
                PerfLog.shared.log("\(label) back: On now \(line) changed without motion: \(what)")
              }
              seenWords[id] = (words, true)
              continue
            }
            let tookBack = line == "nowLabel" && !prev.0.isEmpty && !radioDescriptions.contains(prev.0)
            if !moving || tookBack {
              radioLinesTakenBack += 1
              let why = tookBack ? "took back" : "changed without motion"
              radioLinesDetail.append("\(line) \(why): \(what)")
              PerfLog.shared.log("\(label) On now \(line) \(why): \(what)")
            }
          }
        }
        seenWords[id] = (words, true)
      }
      for (k, v) in seenWords where v.1 && !nowVisible.contains(k) { seenWords[k] = (v.0, false) }
    }

    /// How many On now cards on screen still show their station's description instead of what's on; nil when
    /// the screen has none (board #1573: in the speed check every station says what's on).
    func radioCardsOnDescription(in root: UIView, window: UIWindow) -> Int? {
      var cards: [RadioOnAirCard] = []
      find(RadioOnAirCard.self, in: root, into: &cards)
      let wb = window.bounds
      let shown = cards.filter { $0.window != nil && $0.convert($0.bounds, to: window).intersects(wb) }
      guard !shown.isEmpty else { return nil }
      return shown.filter { card in
        let now = Mirror(reflecting: card).children.first { $0.label == "nowLabel" }?.value as? UILabel
        return now?.text == card.station.description
      }.count
    }

    /// On now cards on screen, with their song line and meta line.
    func radioCards(in root: UIView, window: UIWindow) -> [(card: RadioOnAirCard, now: UILabel?, meta: UILabel?)] {
      var cards: [RadioOnAirCard] = []
      find(RadioOnAirCard.self, in: root, into: &cards)
      let wb = window.bounds
      return cards.filter { $0.window != nil && $0.convert($0.bounds, to: window).intersects(wb) }.map { card in
        let kids = Mirror(reflecting: card).children
        return (card, kids.first { $0.label == "nowLabel" }?.value as? UILabel,
                kids.first { $0.label == "metaLabel" }?.value as? UILabel)
      }
    }

    /// On now cards whose meta line is empty but still in the stack, where its spacing lifts the words above it
    /// (board #1573: a station whose network is its own name, KEXP); nil when the screen has no cards. The first
    /// card's song line's top, in the card, goes to the log.
    func radioEmptyMetaShown(in root: UIView, window: UIWindow) -> (shown: Int, noMeta: Int)? {
      let cards = radioCards(in: root, window: window)
      guard !cards.isEmpty else { return nil }
      if let first = cards.first, let now = first.now {
        let top = first.card.convert(now.bounds, from: now).minY
        PerfLog.shared.log("first On now card: song line top \(String(format: "%.1f", top))pt, meta line hidden \(first.meta?.isHidden ?? true)")
      }
      let noMeta = cards.filter { ($0.meta?.text ?? "").isEmpty }
      return (noMeta.filter { !($0.meta?.isHidden ?? true) }.count, noMeta.count)
    }

    /// On now cards still saying what Home heard, a song past its window or a show past its end (board #1573):
    /// in the speed check's away launch every read after Home's fails, so a card that still says anything but its
    /// description, or an end time, says it from before.
    func radioCardsStale(in root: UIView, window: UIWindow) -> Int {
      radioCards(in: root, window: window).filter { card in
        (card.now?.text ?? "") != card.card.station.description || (card.meta?.text ?? "").contains("until")
      }.count
    }

    /// "nowLabel" or "metaLabel" when the label is that line of an On now card.
    func radioCardLine(_ label: UILabel) -> String? {
      var v = label.superview
      while let cur = v {
        if let card = cur as? RadioOnAirCard {
          return Mirror(reflecting: card).children.first { ($0.value as? UILabel) === label }?.label
        }
        v = cur.superview
      }
      return nil
    }

    func isGlow(_ view: UIView) -> Bool {
      var parent = view.superview
      while let p = parent {
        if p is CoverGlowView { return true }
        parent = p.superview
      }
      return false
    }

    func homeVC() -> UIViewController? {
      guard let tab = keyWindow()?.rootViewController.flatMap(findTab) else { return nil }
      return (tab.selectedViewController as? UINavigationController)?.viewControllers.first
    }

    func findTab(_ vc: UIViewController) -> UITabBarController? {
      if let t = vc as? UITabBarController { return t }
      for c in vc.children { if let t = findTab(c) { return t } }
      return nil
    }

    func fmt(_ d: Double) -> String { String(format: "%.1f", d) }

    @objc
    func tick(_ l: CADisplayLink) {
      guard let window = keyWindow() else { return }
      let now = l.timestamp
      defer { lastTS = now }
      let ms = PerfLog.shared.ms()
      if firstFrameMs == nil {
        firstFrameMs = ms
        PerfLog.shared.log("first display-link frame")
      }

      if phase == "launch" {
        if let home = homeVC(), home.view.window != nil {
          if homeAppearMs == nil {
            homeAppearMs = ms
            PerfLog.shared.log("Home on screen: \(type(of: home))")
          }
          if homeCellsMs == nil, let cv = (home as? UICollectionViewController)?.collectionView,
             cv.visibleCells.count > 0 {
            homeCellsMs = ms
            PerfLog.shared.log(
              "Home first cells: \(cv.visibleCells.count) visible, mem=\(String(format: "%.0f", perfFootprintMB().0))MB"
            )
          }
          trackPictures(root: home.view, window: window, label: "Home")
          syncAllIfAsked()
        }
        if let h = homeAppearMs, Double(ms - h) > homeWatchSeconds * 1000, syncAllState != 1 {
          finishLaunch()
          ownAllIfAsked()
          if let name = screenName {
            phase = "push"
            push(name)
          } else if !homeVisitsIfAsked() {
            finish()
          }
        }
        return
      }

      guard let vc = pushed else { return }
      if appearedMs == nil, vc.view.window != nil,
         vc.navigationController?.transitionCoordinator == nil {
        appearedMs = Int((now - pushAt) * 1000)
        PerfLog.shared.log("\(type(of: vc)) appeared \(appearedMs!)ms after push")
      }
      trackPictures(root: vc.view, window: window, label: screenName ?? "screen")
      if phase == "push" || phase == "back" { trackWords(root: vc.view, window: window, label: screenName ?? "screen") }

      if phase == "push", appearedMs != nil, now - pushAt > 4.0 {
        var svs: [UIScrollView] = []
        find(UIScrollView.self, in: vc.view, into: &svs)
        scrollView = svs.filter { $0 is UITableView || $0 is UICollectionView }
          .max { $0.contentSize.height < $1.contentSize.height }
        guard let sv = scrollView else {
          PerfLog.shared.log("no list found")
          result["screenError"] = "no list found"
          finish()
          return
        }
        result["screen"] = screenName
        result["screenAppearedMs"] = appearedMs
        result["screenLatePicturesOnOpen"] = lateSwaps
        result["screenBlankPicturesOnOpen"] = blankSwaps
        result["screenLateWordsOnOpen"] = lateWords
        result["screenRadioLinesTakenBack"] = radioLinesTakenBack
        result["screenRadioLinesDetail"] = Array(radioLinesDetail.prefix(12))
        result["screenLateWordsDetail"] = Array(lateWordsDetail.prefix(12))
        result["screenListHeight"] = Int(sv.contentSize.height)
        if let onDescription = radioCardsOnDescription(in: vc.view, window: window) {
          result["screenRadioCardsOnDescription"] = onDescription
          PerfLog.shared.log("On now cards on their description once settled: \(onDescription)")
        }
        if let emptyMeta = radioEmptyMetaShown(in: vc.view, window: window) {
          result["screenRadioEmptyMetaShown"] = emptyMeta.shown
          result["screenRadioCardsNoMeta"] = emptyMeta.noMeta
          PerfLog.shared.log("On now cards with no meta line \(emptyMeta.noMeta), of them still in the stack \(emptyMeta.shown)")
        }
        PerfLog.shared.log(
          "settled: late pictures after push \(lateSwaps), words changed \(lateWords); list content \(Int(sv.contentSize.height))pt"
        )
        logSizes()
        lateSwaps = 0
        let away = UserDefaults.standard.double(forKey: "perf.radioAway")
        if away > 0, let nav = vc.navigationController {
          // board #1573: away from Radio a while and back, as a person does mid-session; the cards ask again.
          phase = "away"
          let other = UIViewController()
          other.view.backgroundColor = .systemBackground
          nav.pushViewController(other, animated: false)
          PerfLog.shared.log("away from Radio for \(Int(away))s")
          Task { @MainActor in
            try? await Task.sleep(for: .seconds(away))
            nav.popViewController(animated: false)
            PerfLog.shared.log("back on Radio")
            self.seenWords = [:]
            self.backAt = CACurrentMediaTime()
            self.phase = "back"
          }
          return
        }
        phase = "scroll"
        scrollState = 1
        scrollStart = now
        return
      }

      if phase == "back", now - backAt > 5.0 {
        let stale = radioCardsStale(in: vc.view, window: window)
        result["screenRadioStaleAfterBack"] = stale
        result["screenRadioBackUnanimated"] = radioBackUnanimated
        result["screenRadioBackDetail"] = Array(radioBackDetail.prefix(12))
        PerfLog.shared.log("back: On now cards still on what Home heard \(stale), lines changed without motion \(radioBackUnanimated)")
        lateSwaps = 0
        phase = "scroll"
        scrollState = 1
        scrollStart = now
        return
      }

      if phase == "scroll", let sv = scrollView {
        let dt = now - lastTS
        let expected = l.targetTimestamp - l.timestamp
        if lastTS > 0, scrollState == 1 || scrollState == 3 {
          frames += 1
          let deltaMs = dt * 1000, expMs = expected * 1000
          if deltaMs > expMs * 1.5 {
            hitches += 1
            hitchMs += deltaMs - expMs
            worstMs = max(worstMs, deltaMs)
          }
        }
        let speed: CGFloat = 2500
        let maxY = max(0, sv.contentSize.height - sv.bounds.height + sv.adjustedContentInset.bottom)
        let minY = -sv.adjustedContentInset.top
        switch scrollState {
        case 1:
          let y = min(maxY, sv.contentOffset.y + speed * CGFloat(min(dt, 0.05)))
          sv.contentOffset.y = y
          if y >= maxY || now - scrollStart > 12 { scrollState = 2; pauseUntil = now + 1 }
        case 2:
          if now > pauseUntil { scrollState = 3 }
        case 3:
          let y = max(minY, sv.contentOffset.y - speed * CGFloat(min(dt, 0.05)))
          sv.contentOffset.y = y
          if y <= minY || now - scrollStart > 26 { scrollState = 4; pauseUntil = now + 3 }
        default:
          if now > pauseUntil {
            let secs = now - scrollStart - 1
            let rate = hitchMs / max(secs, 0.1)
            result["scrollFrames"] = frames
            result["scrollHitches"] = hitches
            result["scrollHitchMsPerS"] = rate
            result["scrollWorstMs"] = Int(worstMs)
            result["scrollLatePictures"] = lateSwaps
            PerfLog.shared.log(
              "SCROLL \(screenName ?? "") frames=\(frames) hitches=\(hitches) hitchTime=\(Int(hitchMs))ms (\(fmt(rate))ms/s) worst=\(Int(worstMs))ms; pictures landed while visible=\(lateSwaps)"
            )
            logSizes()
            finish()
          }
        }
      }
    }

    func logSizes() {
      let rungs = CassetteKitTokens.Images.rungs.map(Double.init)
      for (k, v) in sizeReport.sorted(by: { $0.key < $1.key }) {
        PerfLog.shared.log("  \(k) seen \(v.frames) frames")
        // board #1498: a picture smaller than its frame is soft (the founder: always sharp at the true
        // drawn size), and one more than a ladder step above the rung its frame needs is decoded at a
        // size nothing asked for. One step above is a bitmap another frame already holds, shown again
        // rather than decoded twice (CassetteImageLoader.cachedImage).
        let needed = rungs.first { $0 >= v.framePx } ?? rungs[rungs.count - 1]
        let allowed = rungs.first { $0 > needed } ?? needed
        if v.imgPx < v.framePx * 0.95 || v.imgPx > allowed + 1 {
          oversized.append(k)
        }
      }
      sizeReport = [:]
    }

    func finishLaunch() {
      let (m, p) = perfFootprintMB()
      let first = firstFrameMs ?? 0
      let stallsBeforeFirstFrame = PerfCounters.shared.stalls.filter { $0.start < first }
      result["didFinishLaunchingMs"] = didFinishLaunchingMs
      result["firstFrameMs"] = first
      result["launchMainBlockedMs"] = first - didFinishLaunchingMs
      result["longestStallBeforeFirstFrameMs"] = stallsBeforeFirstFrame.map(\.ms).max() ?? 0
      result["homeOnScreenMs"] = homeAppearMs
      result["homeFirstCellsMs"] = homeCellsMs
      result["homeLatePictures"] = lateSwaps
      result["homeLatePictureDetail"] = lateDetail
      result["memAfterLaunchMB"] = Int(m)
      PerfLog.shared.log(
        "launch summary: first frame \(first)ms, late pictures on Home \(lateSwaps); mem=\(String(format: "%.0f", m))MB peak=\(String(format: "%.0f", p))MB"
      )
      logSizes()
      lateSwaps = 0
      blankSwaps = 0
      lateDetail = []
      seen = [:]
    }

    /// Writes perf-result.json and stops.
    func finish() {
      phase = "done"
      link?.invalidate()
      let (_, peak) = perfFootprintMB()
      result["memPeakMB"] = Int(peak)
      result["bareHostCalls"] = PerfCounters.shared.bareHostCalls
      result["cloudCalls"] = PerfCounters.shared.cloudCalls
      result["mainThreadDecodes"] = PerfCounters.shared.mainThreadDecodes
      result["picturesOffSize"] = oversized
      if UserDefaults.standard.bool(forKey: "perf.freshCatalog") {
        result["radioCatalogFromCloud"] = !RadioCatalog.shared.isBundled
      }
      result["stalls"] = PerfCounters.shared.stalls.map { ["startMs": $0.start, "ms": $0.ms] }
      PerfLog.shared.log("DONE")
      PerfLog.shared.flush()
      if let data = try? JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys]) {
        try? data.write(to: URL(fileURLWithPath: NSTemporaryDirectory() + "perf-result.json"))
      }
    }

    /// 0 not asked or not started, 1 running, 2 done.
    var syncAllState = 0

    /// `-perf.syncAll YES` (with `-perf.streaming YES`, the setup's first launch only) reads the test music
    /// server's whole library into the store: the account's first sync, then every album's songs. The shipped
    /// build never does this; it is how the speed check's own simulator gets a library of a known size.
    func syncAllIfAsked() {
      guard syncAllState == 0, UserDefaults.standard.bool(forKey: "perf.syncAll"),
            let ad = UIApplication.shared.delegate as? AppDelegate,
            let info = ad.storage.settings.accounts.active
      else { return }
      syncAllState = 1
      PerfLog.shared.log("syncAll: reading the test library")
      Task { @MainActor in
        // The test computer appears through the sign-in flow a moment after Home: until it has, the
        // account has no music server and the first sync fails. Try once a second for two minutes.
        var info = info
        for attempt in 1 ... 120 {
          if let active = ad.storage.settings.accounts.active { info = active }
          let syncer = ad.getMeta(info).librarySyncer
          do {
            try await syncer.syncInitial(statusNotifyier: nil)
            let account = ad.storage.main.library.getAccount(info: info)
            if !ad.storage.main.library.getAlbums(for: account).isEmpty { break }
          } catch {
            if attempt % 10 == 1 { PerfLog.shared.log("syncAll: first sync not yet (\(error))") }
          }
          try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
        let syncer = ad.getMeta(info).librarySyncer
        let account = ad.storage.main.library.getAccount(info: info)
        let albums = ad.storage.main.library.getAlbums(for: account)
        var failed = 0
        for album in albums {
          do { try await syncer.sync(album: album) } catch { failed += 1 }
        }
        let songs = ad.storage.main.library.getSongs(for: account).count
        result["syncedAlbums"] = albums.count
        result["syncedSongs"] = songs
        PerfLog.shared.log("syncAll: \(albums.count) albums, \(songs) songs, \(failed) album syncs failed")
        syncAllState = 2
      }
    }

    /// `-perf.ownAll YES` records every song in the store as on this phone (the speed check's own
    /// simulator only), so the shipped on-phone-only build has a library to show.
    func ownAllIfAsked() {
      guard UserDefaults.standard.bool(forKey: "perf.ownAll"),
            let ad = UIApplication.shared.delegate as? AppDelegate,
            let info = ad.storage.settings.accounts.active
      else { return }
      let mgr = DeviceOwnershipManager(context: ad.storage.main.context)
      let account = ad.storage.main.library.getAccount(info: info)
      let songs = ad.storage.main.library.getSongs(for: account)
      let entries = songs.map {
        DeviceOwnershipManager.BatchEntry(
          cassetteLocalId: "perf-" + $0.id,
          mbid: nil,
          subsonicTrackId: $0.id,
          fileExtension: "mp3",
          downloadedAt: Date(),
          contentFingerprint: nil
        )
      }
      try? mgr.recordBatch(entries)
      result["ownedSongs"] = entries.count
      PerfLog.shared.log("ownAll: recorded \(entries.count) songs as owned")
    }

    /// `-perf.homeVisits <n>` (board #1573): n times, a blank screen pushed over Home and taken off half a
    /// second later, then three seconds on Home. The first push comes a moment after Home first appears, so
    /// anything Home queued for a couple of seconds later should not go out while it is gone.
    func homeVisitsIfAsked() -> Bool {
      let visits = UserDefaults.standard.integer(forKey: "perf.homeVisits")
      guard visits > 0, let nav = homeVC()?.navigationController else { return false }
      phase = "visits"
      // `-perf.offlineMode YES`: Offline Mode on once Home is up, as the app icon's quick action turned it on
      // (Cassette clears it at every launch, and no longer offers the action or a toggle).
      if UserDefaults.standard.bool(forKey: "perf.offlineMode") {
        AmperKit.shared.storage.settings.user.isOfflineMode = true
        PerfLog.shared.log("Offline Mode on: online \(AmperKit.shared.storage.settings.user.isOnlineMode)")
      }
      Task { @MainActor in
        try? await Task.sleep(for: .milliseconds(200))
        for visit in 1 ... visits {
          let away = UIViewController()
          away.view.backgroundColor = .systemBackground
          nav.pushViewController(away, animated: false)
          try? await Task.sleep(for: .milliseconds(500))
          nav.popViewController(animated: false)
          PerfLog.shared.log("back on Home (visit \(visit))")
          try? await Task.sleep(for: .seconds(3))
        }
        result["homeVisits"] = visits
        floodRefsIfAsked()
        finish()
      }
      return true
    }

    /// `-perf.refsFlood YES`: five thousand pictures' ladder references, as a long session of Search and
    /// Radio would send, and how many the loader keeps after them (it keeps a capped number).
    func floodRefsIfAsked() {
      guard UserDefaults.standard.bool(forKey: "perf.refsFlood") else { return }
      for i in 0 ..< 5000 {
        CassetteImageLoader.shared.register(
          "https://www.cassette.digital/perf-flood/\(i).png",
          CassetteImageRef(src: "https://media.cassette.digital/i/{rung}/x/perf-flood-\(i)", w: 600, h: 600, kind: "cover")
        )
      }
      let kept = Mirror(reflecting: CassetteImageLoader.shared).children
        .first { $0.label == "refs" }.map { ($0.value as? [String: CassetteImageRef])?.count ?? -1 } ?? -1
      result["cloudRefsAfterFlood"] = kept
      PerfLog.shared.log("references kept after 5000 more: \(kept)")
      // board #1573: the catalog's station marks keep their ladder copies however many more come in (the bundled
      // catalog has none, so all count as forgotten)
      let refs = Mirror(reflecting: CassetteImageLoader.shared).children
        .first { $0.label == "refs" }?.value as? [String: CassetteImageRef] ?? [:]
      let marks = Set(RadioCatalog.shared.stations.compactMap(\.image).filter { !$0.isEmpty })
      let lost = RadioCatalog.shared.isBundled ? marks.count : marks.filter { refs[$0] == nil }.count
      result["catalogMarksLostAfterFlood"] = lost
      PerfLog.shared.log("catalog marks forgotten after 5000 more: \(lost) of \(marks.count)")
    }

    func push(_ name: String) {
      guard let nav = homeVC()?.navigationController,
            let ad = UIApplication.shared.delegate as? AppDelegate,
            let info = ad.storage.settings.accounts.active
      else {
        PerfLog.shared.log("no nav")
        result["screenError"] = "no nav"
        finish()
        return
      }
      let account = ad.storage.main.library.getAccount(info: info)
      let lib = ad.storage.main.library
      if name == "carplay" {
        // board #1574: CarPlay's first draw of its Albums list, built on the phone as a car would ask for
        // it (no car needed, nothing pushed): one page of rows, timed, each cover drawn the way the car's
        // list draws it. A cover decoded on the main thread counts as on any screen. Not in the default
        // screens: a measurement, named in IOS_SPEED_SCREENS.
        let car = CarPlaySceneDelegate()
        car.activeAccountInfo = info
        car.activeAccount = account
        let albums = lib.getAlbums(for: account).sorted { $0.name < $1.name }.prefix(24)
        let decodes = PerfCounters.shared.mainThreadDecodes.count
        let start = CACurrentMediaTime()
        for album in albums { _ = car.createDetailTemplate(for: album, onlyCached: false) }
        let ms = (CACurrentMediaTime() - start) * 1000
        let decoded = PerfCounters.shared.mainThreadDecodes.count - decodes
        PerfLog.shared.log("CARPLAY albums: \(albums.count) rows in \(String(format: "%.1f", ms)) ms, \(decoded) covers decoded on the main thread")
        result["carplayAlbumsRows"] = albums.count
        result["carplayAlbumsMs"] = Int(ms.rounded())
        result["carplayAlbumsMainThreadDecodes"] = decoded
        finish()
        return
      }
      var vc: UIViewController?
      switch name {
      case "albums":
        vc = LibraryDisplayType.albums.controller(account: account, settings: ad.storage.settings)
      case "artists": vc = AppStoryboard.Main.segueToArtists(account: account)
      case "songs": vc = AppStoryboard.Main.segueToSongs(account: account)
      case "playlists": vc = AppStoryboard.Main.segueToPlaylists(account: account)
      case "radios": vc = AppStoryboard.Main.segueToRadios(account: account)
      case "search": vc = AppStoryboard.Main.segueToSearch(account: account)
      case "album":
        if let a = lib.getAlbums(for: account).max(by: { $0.songCount < $1.songCount }) {
          vc = AppStoryboard.Main.segueToAlbumDetail(account: account, album: a)
        }
      case "artist":
        if let a = lib.getArtists(for: account).max(by: { $0.albumCount < $1.albumCount }) {
          vc = AppStoryboard.Main.segueToArtistDetail(account: account, artist: a)
        }
      case "mix":
        // board #1574: a mood mix's page opened cold. The rig's library has no moods, so the mix is made
        // here: Wind down, of the library's first songs, with its cover asked of the stand-in cloud. The
        // launch before (setup-mix) put both its covers on the phone, the page's and the Home tile's; this
        // one opens it with neither in memory, as after a relaunch with Home's tile off screen.
        let songs = Array(lib.getSongs(for: account).prefix(20)) as [AbstractPlayable]
        let mix = HomeManager.MadeForYouMix(
          kind: .mood(key: "wind-down", hexColor: "#4A5A78"), title: "Wind Down", subtitle: nil,
          songs: songs, leadAlbums: [], coverVariant: "window"
        )
        if UserDefaults.standard.bool(forKey: "perf.mixSetup"), let tile = MixCoverCache.address(for: mix) {
          MixCoverCache.prefetch([tile]) {}
        }
        // `-perf.slowAhead <seconds>`: the cover's decode ahead takes that much longer, as on a busy phone.
        let slow = UserDefaults.standard.double(forKey: "perf.slowAhead")
        if slow > 0 {
          LaunchPictures.shared.register(kind: MixCoverCache.launchKind) { entry in
            Thread.sleep(forTimeInterval: slow)
            return MixCoverCache.decodeAhead(entry)
          }
          PerfLog.shared.log("mix covers decode ahead \(Int(slow * 1000)) ms slower")
        }
        vc = MixDetailVC(account: account, mix: mix)
      default: break
      }
      guard let v = vc else {
        PerfLog.shared.log("unknown screen \(name)")
        result["screenError"] = "unknown screen \(name)"
        finish()
        return
      }
      PerfLog.shared.log("push \(name)")
      pushed = v
      pushAt = CACurrentMediaTime()
      nav.pushViewController(v, animated: true)
    }
  }

#endif
