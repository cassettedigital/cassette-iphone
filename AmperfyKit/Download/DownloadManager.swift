//
//  DownloadManager.swift
//  AmperfyKit
//
//  Created by Maximilian Bauer on 09.03.19.
//  Copyright (c) 2019 Maximilian Bauer. All rights reserved.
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

import CoreData
import Foundation
import os.log

public typealias VoidAsyncClosure = @MainActor () async -> ()
public typealias PreDownloadIsValidCB = @Sendable (_ downloadInfos: [DownloadElementInfo]) async
  -> [DownloadElementInfo]

// MARK: - DownloadOperation

class DownloadOperation: AsyncOperation, @unchecked Sendable {
  private let lock = NSLock()

  /// cassette (#1337): the operation is a slot, not a fixed request. It is handed itself when it
  /// starts, and the manager picks which waiting request it serves at that moment.
  public init(run: @escaping @MainActor (DownloadOperation) async -> ()) {
    self.run = run
  }

  override public func main() {
    Task {
      await withCheckedContinuation { conti in
        Task {
          var continueExecution = true
          lock.withLock {
            if isCancelled {
              continueExecution = false
              conti.resume()
            } else {
              continuation = conti
            }
          }
          guard continueExecution else { return }
          await self.run(self)
        }
      }
      finish()
    }
  }

  override open func cancel() {
    super.cancel()

    complete()
  }

  public func complete() {
    lock.withLock {
      continuation?.resume()
      continuation = nil
    }
  }

  private let run: @MainActor (DownloadOperation) async -> ()
  private var continuation: CheckedContinuation<(), Never>?
}

// MARK: - DownloadManager

actor DownloadManager: NSObject, DownloadManageable {
  internal var urlSession: URLSession?
  internal var tasks = [URLSessionTask: DownloadTaskInfo]()
  internal let log: OSLog
  internal let taskQueue: OperationQueue
  internal let fileManager = CacheFileManager.shared

  private let name: String
  private let networkMonitor: NetworkMonitorFacade
  private let storage: AsyncCoreDataAccessWrapper
  private let requestManager: DownloadRequestManager
  private let getDownloadDelegateCB: GetDownloadManagerDelegateCB
  private let notificationHandler: EventNotificationHandler
  private let eventLogger: EventLogger
  private let settings: AmperfySettings
  private let urlCleanser: URLCleanser

  private var isRunning = false
  private var taskOperations = [DownloadRequest: DownloadOperation]()
  private var backgroundFetchCompletionHandler: CompleteHandlerBlock?
  private var isFailWithPopupError: Bool = true
  private var preDownloadIsValidCheck: PreDownloadIsValidCB?
  private var isCacheSizeLimited: Bool
  @MainActor
  private var _urlSessionIdentifier: String?

  // cassette (#1337, BUG-1250): which ask goes next, and never the same thing twice.
  // Each waiting request holds a place in line; when a slot opens, the highest place goes.
  // With `newestAskFirst` (covers) a fresh ask from a surface on screen takes the newest place,
  // ahead of every ask before it; otherwise asks keep the order they came in.
  private struct Waiting {
    let request: DownloadRequest
    var place: Int
  }

  private var waiting = [String: Waiting]()
  /// The ids being fetched right now.
  private var fetching = Set<String>()
  /// Ids an ask has claimed while it writes its request, with the place it asked for. A second ask
  /// for the same id only moves the place; it never writes a second request.
  private var claimed = [String: Int]()
  /// Ids the server said it has nothing for, remembered for this run and never asked for again.
  private var nothingThere = Set<String>()
  private var asks = 0
  private var newestAskFirst = false
  /// cassette (board #1378, BUG-1278): true once `initialize` has installed the session and the
  /// "only once" check. Home's first covers ask the moment the downloader is made, before the
  /// task that installs the check had run, so every cover on screen skipped the check and was
  /// fetched again on every launch. Every way in waits for this first.
  private var isInitialized = false
  private var initializedWaiters = [CheckedContinuation<(), Never>]()

  init(
    name: String,
    storage: AsyncCoreDataAccessWrapper,
    requestManager: DownloadRequestManager,
    getDownloadDelegateCB: @escaping GetDownloadManagerDelegateCB,
    eventLogger: EventLogger,
    settings: AmperfySettings,
    networkMonitor: NetworkMonitorFacade,
    notificationHandler: EventNotificationHandler,
    urlCleanser: URLCleanser,
    limitCacheSize: Bool,
    isFailWithPopupError: Bool
  ) {
    self.name = name
    self.log = OSLog(subsystem: "Amperfy", category: name)
    self.storage = storage
    self.requestManager = requestManager
    self.getDownloadDelegateCB = getDownloadDelegateCB
    self.eventLogger = eventLogger
    self.settings = settings
    self.networkMonitor = networkMonitor
    self.notificationHandler = notificationHandler
    self.urlCleanser = urlCleanser
    self.isCacheSizeLimited = limitCacheSize
    self.isFailWithPopupError = isFailWithPopupError
    self.taskQueue = OperationQueue()

    super.init()
  }

  @MainActor
  public func initialize(
    urlSession: URLSession,
    validationCB: PreDownloadIsValidCB?
  ) {
    taskQueue.maxConcurrentOperationCount = getDownloadDelegateCB().parallelDownloadsCount
    let newestAskFirst = getDownloadDelegateCB().newestAskFirst

    notificationHandler.register(
      self,
      selector: #selector(networkStatusChanged(notification:)),
      name: .offlineModeChanged,
      object: nil
    )
    notificationHandler.register(
      self,
      selector: #selector(networkStatusChanged(notification:)),
      name: .networkStatusChanged,
      object: nil
    )
    Task {
      await _initialize(
        urlSession: urlSession,
        validationCB: validationCB,
        newestAskFirst: newestAskFirst
      )
    }
  }

  @MainActor
  public var urlSessionIdentifier: String? {
    _urlSessionIdentifier
  }

  private func _initialize(
    urlSession: URLSession,
    validationCB: PreDownloadIsValidCB?,
    newestAskFirst: Bool
  ) {
    self.newestAskFirst = newestAskFirst
    self.urlSession = urlSession
    let ident = self.urlSession?.configuration.identifier
    preDownloadIsValidCheck = validationCB
    isInitialized = true
    let waiters = initializedWaiters
    initializedWaiters = []
    for waiter in waiters { waiter.resume() }
    Task { @MainActor in
      _urlSessionIdentifier = ident
    }
  }

  /// Returns once `initialize` has run (board #1378): no request is checked against a missing
  /// "only once" rule or sent through a missing session.
  private func untilInitialized() async {
    guard !isInitialized else { return }
    await withCheckedContinuation { initializedWaiters.append($0) }
  }

  nonisolated func getBackgroundFetchCompletionHandler() async -> CompleteHandlerBlock? {
    await Task {
      await backgroundFetchCompletionHandler
    }.value
  }

  nonisolated func setBackgroundFetchCompletionHandler(_ newValue: CompleteHandlerBlock?) {
    Task {
      await _setBackgroundFetchCompletionHandler(newValue)
    }
  }

  private func _setBackgroundFetchCompletionHandler(_ newValue: CompleteHandlerBlock?) {
    backgroundFetchCompletionHandler = newValue
  }

  @MainActor
  func download(object: Downloadable) {
    guard !object.isCached,
          let downloadInfo = object.threadSafeInfo
    else { return }
    let id = object.uniqueID

    Task.detached {
      await self.untilInitialized()
      // cassette (#1337): an id already waiting, on its way or being written only moves up.
      guard await self.claim([id], fresh: true).contains(id) else { return }
      let isStorageExceeded = await self.storageExceedsCacheLimit()
      guard await !self.isCacheSizeLimited || !isStorageExceeded
      else { await self.release([id]); return }

      var validDls = [downloadInfo]
      if let isValidCheck = await self.preDownloadIsValidCheck {
        validDls = await isValidCheck(validDls)
        guard !validDls.isEmpty else { await self.release([id]); return }
      }

      guard let request = await self.requestManager.add(downloadInfo: downloadInfo),
            await self.isAllowedToTriggerDownload
      else { await self.release([id]); return }
      await self.addDownloadTaskOperation(downloadRequest: request)
      await self.release([id])
    }
  }

  @MainActor
  func download(objects: [Downloadable]) {
    let asked = objects.filter { !$0.isCached }
      .compactMap { object in object.threadSafeInfo.map { (object.uniqueID, $0) } }
    guard !asked.isEmpty else { return }

    Task.detached {
      await self.untilInitialized()
      // cassette (#1337): a batch (a backfill, a whole record) is never an ask from the screen,
      // so it keeps its order behind fresh asks; ids already in line are left where they are.
      let claimedIds = await self.claim(asked.map(\.0), fresh: false)
      let downloadObjects = asked.filter { claimedIds.contains($0.0) }.map(\.1)
      guard !downloadObjects.isEmpty else { return }
      let isStorageExceeded = await self.storageExceedsCacheLimit()
      guard await !self.isCacheSizeLimited || !isStorageExceeded
      else { await self.release(claimedIds); return }

      var validDls = downloadObjects
      if let isValidCheck = await self.preDownloadIsValidCheck {
        validDls = await isValidCheck(validDls)
      }

      guard !validDls.isEmpty else { await self.release(claimedIds); return }
      let requests = await self.requestManager.add(downloadInfos: validDls)
      if await self.isAllowedToTriggerDownload {
        for request in requests {
          await self.addDownloadTaskOperation(downloadRequest: request)
        }
      }
      await self.release(claimedIds)
    }
  }

  /// cassette (#1337): claims the ids no ask holds yet and returns them. For an id already
  /// waiting, being fetched or being written, a fresh ask only moves it to the front (the newest
  /// place); nothing new is written. Ids the server has nothing for are never claimed.
  private func claim(_ ids: [String], fresh: Bool) -> Set<String> {
    var claimedIds = Set<String>()
    for id in ids where !nothingThere.contains(id) && !fetching.contains(id) {
      let place = nextPlace(fresh: fresh)
      if var line = waiting[id] {
        if place > line.place { line.place = place; waiting[id] = line }
      } else if let held = claimed[id] {
        claimed[id] = max(held, place)
      } else {
        claimed[id] = place
        claimedIds.insert(id)
      }
    }
    return claimedIds
  }

  /// Lets go of ids whose ask ended without a request. A no-op for ids already in line.
  private func release(_ ids: Set<String>) {
    for id in ids { claimed.removeValue(forKey: id) }
  }

  /// The next place in line: a fresh ask goes ahead of all before it when the newest ask comes
  /// first; every other ask (and every manager that keeps order) goes behind them.
  private func nextPlace(fresh: Bool) -> Int {
    asks += 1
    return fresh && newestAskFirst ? asks : -asks
  }

  @MainActor
  func removeFinishedDownload(for object: Downloadable) {
    Task {
      await requestManager.removeFinishedDownload(for: object.uniqueID)
    }
  }

  @MainActor
  func removeFinishedDownload(for objects: [Downloadable]) {
    Task {
      await requestManager.removeFinishedDownload(for: objects.compactMap { $0.uniqueID })
    }
  }

  nonisolated func start() {
    Task {
      await _start()
    }
  }

  func _start() async {
    await untilInitialized()
    isRunning = true
    await setupDownloadQueue()
  }

  nonisolated func stop() {
    Task {
      await self._stop()
    }
  }

  private func _stop() {
    isRunning = false
    cancelDownloads()
  }

  nonisolated func cancelDownloads() {
    Task {
      await self._cancelDownloads()
    }
  }

  private func _cancelDownloads() async {
    tasks.removeAll()
    taskQueue.cancelAllOperations()
    taskOperations.removeAll()
    waiting.removeAll()
    fetching.removeAll()
    await requestManager.cancelDownloads()
    guard let urlSessionTasks = await urlSession?.allTasks else { return }
    for task in urlSessionTasks {
      task.cancel()
    }
  }

  nonisolated func suspendDownloads() {
    Task {
      await self._suspendDownloads()
    }
  }

  private func _suspendDownloads() async {
    os_log("Suspend active downloads", log: self.log, type: .info)
    tasks.removeAll()
    let objectIDs = taskOperations.compactMap { $0.key.objectID }
      + waiting.values.map(\.request.objectID)
    try? await storage.perform { asyncCompanion in
      for objectID in objectIDs {
        let download = Download(
          managedObject: asyncCompanion.context
            .object(with: objectID) as! DownloadMO
        )
        download.suspend()
      }
      asyncCompanion.saveContext()
    }

    taskOperations.removeAll()
    waiting.removeAll()
    fetching.removeAll()
    taskQueue.cancelAllOperations()
    guard let urlSessionTasks = await urlSession?.allTasks else { return }
    for task in urlSessionTasks {
      task.cancel()
    }
  }

  nonisolated func clearFinishedDownloads() {
    Task {
      await _clearFinishedDownloads()
    }
  }

  private func _clearFinishedDownloads() async {
    await requestManager.clearFinishedDownloads()
  }

  nonisolated func resetFailedDownloads() {
    Task {
      await _resetFailedDownloads()
    }
  }

  func _resetFailedDownloads() async {
    await untilInitialized()
    let failedRequests = await requestManager.getAndResetFailedDownloads()
    guard isAllowedToTriggerDownload else { return }
    for failedRequest in await validated(failedRequests, context: "failed") {
      addDownloadTaskOperation(downloadRequest: failedRequest)
    }
  }

  /// Re-apply the enqueue-time rule to requests being dispatched from STORAGE rather
  /// than from a fresh `download(object:)` call.
  ///
  /// `preDownloadIsValidCheck` used to run only on the enqueue path, but the queue is
  /// persisted: both the launch restore and the failed-download retry pull rows that
  /// were validated against state which has since moved on. An artwork request created
  /// while its row was empty therefore kept re-fetching after the row had been filled,
  /// overwriting the cached image — including a cover the user had picked — on every
  /// launch, forever, because the request is never cleared.
  private func validated(
    _ requests: [DownloadRequest],
    context: String
  ) async
    -> [DownloadRequest] {
    guard let isValidCheck = preDownloadIsValidCheck, !requests.isEmpty else { return requests }
    let stillValid = Set(await isValidCheck(requests.map(\.info)))
    let kept = requests.filter { stillValid.contains($0.info) }
    if kept.count != requests.count {
      os_log(
        "Download Manager (%s): skipped %d stale %s request(s)",
        log: self.log,
        type: .info,
        self.name,
        requests.count - kept.count,
        context
      )
    }
    return kept
  }

  func storageExceedsCacheLimit() -> Bool {
    guard settings.user.cacheLimit != 0 else { return false }
    return fileManager.completePlayableCacheSize > settings.user.cacheLimit
  }

  private func setupDownloadQueue() async {
    guard isAllowedToTriggerDownload else { return }
    let downloadRequests = await validated(
      await requestManager.getRequestedDownloads(),
      context: "queued"
    )
    for downloadRequest in downloadRequests {
      addDownloadTaskOperation(downloadRequest: downloadRequest)
    }
  }

  /// cassette (#1337): an id is in line once. A request for an id already waiting only moves it
  /// up (when its place is newer); one for an id being fetched is dropped. Each new id adds one
  /// slot, and a slot serves whichever request is first in line when it starts, not the one that
  /// added it, so a cover asked for now goes ahead of the shelves asked for before.
  private func addDownloadTaskOperation(downloadRequest: DownloadRequest) {
    let id = downloadRequest.id
    let place = claimed.removeValue(forKey: id) ?? nextPlace(fresh: false)
    guard !nothingThere.contains(id), !fetching.contains(id) else { return }
    if var line = waiting[id] {
      if place > line.place { line.place = place; waiting[id] = line }
      return
    }
    waiting[id] = Waiting(request: downloadRequest, place: place)
    taskQueue.addOperation(DownloadOperation { slot in
      await self.startNext(on: slot)
    })
  }

  private func startNext(on slot: DownloadOperation) async {
    guard let next = waiting.values.max(by: { $0.place < $1.place }) else {
      slot.complete()
      return
    }
    let downloadRequest = next.request
    waiting.removeValue(forKey: downloadRequest.id)
    fetching.insert(downloadRequest.id)
    taskOperations[downloadRequest] = slot
    await manageDownload(downloadRequest: downloadRequest)
  }

  /// The request is done (fetched, failed or dropped): its slot frees and its id may be asked again.
  private func endSlot(_ downloadRequest: DownloadRequest) {
    taskOperations[downloadRequest]?.complete()
    taskOperations.removeValue(forKey: downloadRequest)
    fetching.remove(downloadRequest.id)
  }

  private func manageDownload(downloadRequest: DownloadRequest) async {
    guard isAllowedToTriggerDownload else {
      endSlot(downloadRequest)
      return
    }
    try? await storage.perform { asyncCompanion in
      let download = Download(
        managedObject: asyncCompanion.context
          .object(with: downloadRequest.objectID) as! DownloadMO
      )
      download.reset()
      download.isDownloading = true
      asyncCompanion.saveContext()
    }
    os_log("Fetching %s ...", log: self.log, type: .info, downloadRequest.title)

    do {
      let url = try await getDownloadDelegateCB().prepareDownload(
        downloadInfo: downloadRequest.info,
        storage: storage
      )
      let downloadTaskInfo = DownloadTaskInfo(request: downloadRequest, url: url)
      fetch(downloadTaskInfo: downloadTaskInfo)
    } catch {
      if let fetchError = error as? DownloadError {
        await finishDownload(downloadRequest: downloadRequest, task: nil, error: fetchError)
      } else {
        await finishDownload(downloadRequest: downloadRequest, task: nil, error: .fetchFailed)
      }
    }
  }

  func finishDownload(
    downloadRequest: DownloadRequest,
    task: URLSessionTask?,
    error: DownloadError
  ) async {
    let isCanceled = try? await storage.performAndGet { asyncCompanion in
      let download = Download(
        managedObject: asyncCompanion.context
          .object(with: downloadRequest.objectID) as! DownloadMO
      )
      if !download.isCanceled {
        download.error = error
      }
      download.isDownloading = false
      asyncCompanion.library.saveContext()
      return download.isCanceled
    }
    if let isCanceled, !isCanceled {
      await getDownloadDelegateCB().failedDownload(
        downloadInfo: downloadRequest.info,
        storage: storage
      )
    }
    if let isCanceled, !isCanceled, error != .apiErrorResponse, error != .alreadyDownloaded {
      os_log(
        "Fetching %s FAILED: %s",
        log: self.log,
        type: .info,
        downloadRequest.title,
        error.description
      )
      let shortMessage =
        "Error \"\(error.description)\" occurred while downloading object \"\(downloadRequest.title)\"."
      let responseError = ResponseError(
        type: .api,
        message: shortMessage,
        cleansedURL: task?.originalRequest?.url?.asCleansedURL(cleanser: urlCleanser)
      )
      await eventLogger.report(
        topic: "Download Error",
        error: responseError,
        displayPopup: isFailWithPopupError
      )
    }

    if let task { tasks.removeValue(forKey: task) }
    endSlot(downloadRequest)
  }

  func finishDownload(
    downloadRequest: DownloadRequest,
    task: URLSessionTask,
    fileURL: URL,
    fileMimeType: String?
  ) async {
    let responseError = await getDownloadDelegateCB().validateDownloadedData(
      fileURL: fileURL,
      downloadURL: task.originalRequest?.url
    )

    if let responseError {
      os_log(
        "Fetching %s API-ERROR StatusCode: %d, Message: %s",
        log: log,
        type: .error,
        downloadRequest.title,
        responseError.statusCode,
        responseError.message
      )
      await eventLogger.report(
        topic: "Download",
        error: responseError,
        displayPopup: isFailWithPopupError
      )
      // cassette (#1337): a server that says it has nothing here is believed for the rest of the run.
      if await getDownloadDelegateCB().saysNothingThere(responseError) {
        nothingThere.insert(downloadRequest.id)
      }
      await finishDownload(downloadRequest: downloadRequest, task: task, error: .apiErrorResponse)
      return
    }

    os_log(
      "Fetching %s SUCCESS (%{iec-bytes}d) (%s)",
      log: self.log,
      type: .info,
      downloadRequest.title,
      fileManager.getFileSize(url: fileURL) ?? 0,
      fileMimeType ?? "no MIME type"
    )
    await getDownloadDelegateCB().completedDownload(
      downloadInfo: downloadRequest.info,
      fileURL: fileURL,
      fileMimeType: fileMimeType,
      storage: storage
    )

    let downloadElementUniqueId = try? await storage.performAndGet { asyncCompanion in
      let download = Download(
        managedObject: asyncCompanion.context
          .object(with: downloadRequest.objectID) as! DownloadMO
      )
      download.isDownloading = false
      asyncCompanion.saveContext()
      return download.element?.uniqueID
    }
    if let downloadElementUniqueId {
      await notificationHandler.post(
        name: .downloadFinishedSuccess,
        object: self,
        userInfo: DownloadNotification(id: downloadElementUniqueId).asNotificationUserInfo
      )
    }
    if isCacheSizeLimited, storageExceedsCacheLimit() {
      await requestManager.cancelDownloads()
    }
    tasks.removeValue(forKey: task)
    endSlot(downloadRequest)
  }

  private var isAllowedToTriggerDownload: Bool {
    isRunning &&
      settings.user.isOnlineMode &&
      networkMonitor.isConnectedToNetwork &&
      (!isCacheSizeLimited || !storageExceedsCacheLimit())
  }

  @objc
  nonisolated private func networkStatusChanged(notification: Notification) {
    Task {
      guard await isRunning else { return }
      if await isAllowedToTriggerDownload {
        os_log(
          "Download Manager (%s): Online Mode | Internet; setup download queue",
          log: self.log,
          type: .info,
          self.name
        )
        await setupDownloadQueue()
      } else {
        os_log(
          "Download Manager (%s): Offline Mode | No Internet; suspend downloads",
          log: self.log,
          type: .info,
          self.name
        )
        suspendDownloads()
      }
    }
  }
}
