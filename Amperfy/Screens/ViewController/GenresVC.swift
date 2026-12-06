//
//  GenresVC.swift
//  Amperfy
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

import AmperfyKit
import CoreData
import UIKit

// MARK: - GenresVC

/// Library > Genres: a grid of genre tiles (GenreTileCell, design wave 7), two to a row, as Search's
/// start page shows them. A tap opens the genre; the long-press is the genre's menu.
class GenresVC: BasicCollectionViewController, @preconcurrency NSFetchedResultsControllerDelegate {
  override var sceneTitle: String? { "Genres" }

  let account: Account
  private var fetchedResultsController: GenreFetchedResultsController!
  private var dataSource: UICollectionViewDiffableDataSource<Int, NSManagedObjectID>!
  /// The tiles' records, found once per genre (a cover on disk) and kept while the grid lives.
  private var tileCache = [NSManagedObjectID: GenreTileCell.Genre]()

  init(account: Account) {
    self.account = account
    let layout = UICollectionViewFlowLayout()
    layout.scrollDirection = .vertical
    layout.minimumLineSpacing = CassetteRows.genreTileGap
    layout.minimumInteritemSpacing = CassetteRows.genreTileGap
    super.init(collectionViewLayout: layout)
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    appDelegate.userStatistics.visited(.genres)
    collectionView.backgroundColor = .backgroundColor
    collectionView.alwaysBounceVertical = true
    collectionView.register(
      GenreTileCell.self,
      forCellWithReuseIdentifier: GenreTileCell.reuseIdentifier
    )
    dataSource = UICollectionViewDiffableDataSource<Int, NSManagedObjectID>(
      collectionView: collectionView
    ) { [weak self] collectionView, indexPath, objectID in
      let cell = collectionView.dequeueReusableCell(
        withReuseIdentifier: GenreTileCell.reuseIdentifier,
        for: indexPath
      ) as! GenreTileCell
      if let self, let genre = tile(for: objectID) {
        cell.tile.show(genre)
      }
      return cell
    }
    collectionView.dataSource = dataSource

    #if !targetEnvironment(macCatalyst)
      refreshControl = UIRefreshControl()
    #endif
    refreshControl?.addTarget(self, action: #selector(Self.handleRefresh), for: .valueChanged)
    collectionView.refreshControl = refreshControl

    makeFetch()
    // cassette Layer 3 Phase 3.2: rebuild the fetch when Server Mode toggles or music lands, so
    // the ownership predicate changes between on-device-only and the full catalogue.
    appDelegate.notificationHandler.register(
      self,
      selector: #selector(cassetteLibraryFilterChanged),
      name: CassetteLibraryFilterProvider.filterChangedNotification,
      object: nil
    )

    containableAtIndexPathCallback = { [weak self] indexPath in
      self?.genre(at: indexPath)
    }
    playContextAtIndexPathCallback = { [weak self] indexPath in
      guard let genre = self?.genre(at: indexPath) else { return nil }
      // phone-taste: only the genre's songs on this phone (OneTapPlay).
      return PlayContext(containable: genre, index: 0, playables: OneTapPlay.playables(of: genre))
    }
  }

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    navigationController?.navigationBar.prefersLargeTitles = true
  }

  override func viewIsAppearing(_ animated: Bool) {
    super.viewIsAppearing(animated)
    extendSafeAreaToAccountForMiniPlayer()
    applySnapshot()
  }

  override func viewWillTransition(
    to size: CGSize,
    with coordinator: UIViewControllerTransitionCoordinator
  ) {
    super.viewWillTransition(to: size, with: coordinator)
    coordinator.animate(alongsideTransition: { _ in
      self.collectionView.collectionViewLayout.invalidateLayout()
    })
  }

  private func makeFetch() {
    fetchedResultsController?.delegate = nil
    fetchedResultsController = GenreFetchedResultsController(
      coreDataCompanion: appDelegate.storage.main, account: account,
      isGroupedInAlphabeticSections: false
    )
    fetchedResultsController.delegate = self
    fetchedResultsController.fetch()
  }

  @objc
  private func cassetteLibraryFilterChanged() {
    tileCache = [:]
    makeFetch()
    applySnapshot()
  }

  func controllerDidChangeContent(_ controller: NSFetchedResultsController<NSFetchRequestResult>) {
    MainActor.assumeIsolated {
      applySnapshot()
    }
  }

  /// The genres in the fetch's order (alphabetical), one section.
  private func applySnapshot() {
    guard let dataSource else { return }
    let ids = (fetchedResultsController.fetchedObjects ?? []).map(\.objectID)
    var snapshot = NSDiffableDataSourceSnapshot<Int, NSManagedObjectID>()
    snapshot.appendSections([0])
    snapshot.appendItems(ids, toSection: 0)
    dataSource.apply(snapshot, animatingDifferences: false)
    applyEmptyState(emptyContentState, isEmpty: ids.isEmpty)
  }

  lazy var emptyContentState = ListEmptyState(empty: .cassetteEmpty(
    image: .genre,
    title: "No genres yet",
    body: nil
  ))

  private func genre(at indexPath: IndexPath) -> Genre? {
    guard let objectID = dataSource?.itemIdentifier(for: indexPath),
          let genreMO = (
            try? appDelegate.storage.main.context
              .existingObject(with: objectID)
          ) as? GenreMO
    else { return nil }
    return Genre(managedObject: genreMO)
  }

  /// A tile's words and record: the genre's name, its albums, and the first of them with a cover on
  /// disk (the cover keys the tile's colour, as on Search's start page).
  private func tile(for objectID: NSManagedObjectID) -> GenreTileCell.Genre? {
    if let hit = tileCache[objectID] { return hit }
    guard let genreMO = (
      try? appDelegate.storage.main.context
        .existingObject(with: objectID)
    ) as? GenreMO
    else { return nil }
    let genre = Genre(managedObject: genreMO)
    let setting = appDelegate.storage.settings.accounts.getSetting(account.info).read
      .artworkDisplayPreference
    let albums = genre.albums
    var cover: UIImage?
    var coverPath: String?
    for album in albums.prefix(12) {
      if let image = LibraryEntityImage.coverImage(
        libraryEntity: album,
        artworkDisplayPreference: setting,
        useCache: true
      ) {
        cover = image
        coverPath = album.imagePath(setting: setting)
        break
      }
    }
    let tile = GenreTileCell.Genre(
      name: genre.name,
      albumCount: max(genre.albumCount, albums.count),
      cover: cover,
      coverPath: coverPath
    )
    tileCache[objectID] = tile
    return tile
  }

  override func collectionView(
    _ collectionView: UICollectionView,
    didSelectItemAt indexPath: IndexPath
  ) {
    guard let genre = genre(at: indexPath) else { return }
    navigationController?.pushViewController(
      AppStoryboard.Main.segueToGenreDetail(account: account, genre: genre),
      animated: true
    )
  }

  @objc
  func handleRefresh(refreshControl: UIRefreshControl) {
    guard appDelegate.storage.settings.user.isOnlineMode else {
      self.refreshControl?.endRefreshing()
      return
    }
    Task { @MainActor in
      do {
        try await AutoDownloadLibrarySyncer(
          storage: self.appDelegate.storage,
          account: self.account,
          librarySyncer: self.appDelegate.getMeta(self.account.info).librarySyncer,
          playableDownloadManager: self.appDelegate.getMeta(account.info)
            .playableDownloadManager
        )
        .syncNewestLibraryElements()
      } catch {
        self.appDelegate.eventLogger.report(
          topic: "Genres Newest Elements Sync",
          error: error,
          isBackground: true
        )
      }
      self.refreshControl?.endRefreshing()
    }
  }
}

// MARK: UICollectionViewDelegateFlowLayout

extension GenresVC: UICollectionViewDelegateFlowLayout {
  func collectionView(
    _ collectionView: UICollectionView,
    layout collectionViewLayout: UICollectionViewLayout,
    sizeForItemAt indexPath: IndexPath
  )
    -> CGSize {
    let width = collectionView.bounds.width - collectionView.safeAreaInsets.left - collectionView
      .safeAreaInsets.right
    return CGSize(
      width: CassetteRows.genreTileWidth(rowWidth: width, columns: 2),
      height: GenreTileCell.height
    )
  }

  func collectionView(
    _ collectionView: UICollectionView,
    layout collectionViewLayout: UICollectionViewLayout,
    insetForSectionAt section: Int
  )
    -> UIEdgeInsets {
    UIEdgeInsets(
      top: CassetteRows.genreTileGap,
      left: CassetteRows.genreTileGutter,
      bottom: CassetteRows.genreTileGutter,
      right: CassetteRows.genreTileGutter
    )
  }
}
