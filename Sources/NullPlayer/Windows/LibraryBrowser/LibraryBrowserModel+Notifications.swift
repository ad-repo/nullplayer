import Foundation

/// The library, server and radio notifications that change what the browser lists.
extension LibraryBrowserModel {

    func observeNotifications() {
        let center = NotificationCenter.default
        for name in [PlexManager.accountDidChangeNotification,
                     PlexManager.libraryDidChangeNotification,
                     PlexManager.connectionStateDidChangeNotification] {
            center.addObserver(self, selector: #selector(plexStateDidChange), name: name, object: nil)
        }
        let observers: [(Selector, Notification.Name)] = [
            (#selector(plexServerDidChange), PlexManager.serversDidChangeNotification),
            (#selector(plexContentDidPreload), PlexManager.libraryContentDidPreloadNotification),
            (#selector(mediaLibraryDidChange), MediaLibrary.libraryDidChangeNotification),
            (#selector(radioStationsDidChange), RadioManager.stationsDidChangeNotification),
            (#selector(youtubeChannelsDidChange), YouTubeManager.youtubeChannelsDidChangeNotification),
            (#selector(youtubeVideoLimitDidChange), YouTubeManager.youtubeVideoLimitDidChangeNotification),
            (#selector(youtubeUploadsDidChange), YouTubeChannelUploads.didChangeNotification),
            (#selector(jellyfinMusicLibraryDidChange), JellyfinManager.musicLibraryDidChangeNotification),
            (#selector(jellyfinVideoLibraryDidChange), JellyfinManager.videoLibraryDidChangeNotification),
            (#selector(embyMusicLibraryDidChange), EmbyManager.musicLibraryDidChangeNotification),
            (#selector(embyVideoLibraryDidChange), EmbyManager.videoLibraryDidChangeNotification),
            (#selector(embyLibraryContentDidPreload), EmbyManager.libraryContentDidPreloadNotification),
            (#selector(embyConnectionStateDidChange), EmbyManager.connectionStateDidChangeNotification),
            (#selector(subsonicMusicFolderDidChange), SubsonicManager.musicFolderDidChangeNotification),
            (#selector(playHistoryDidChange), MediaLibraryStore.playHistoryDidChangeNotification),
            (#selector(savedServerMayBeBack), PlexManager.accountDidChangeNotification),
            (#selector(savedServerMayBeBack), SubsonicManager.serversDidChangeNotification),
            (#selector(savedServerMayBeBack), JellyfinManager.serversDidChangeNotification),
            (#selector(savedServerMayBeBack), EmbyManager.serversDidChangeNotification),
            // External source selection (e.g. Subsonic/Jellyfin menu > Show in Library Browser)
            (#selector(handleSetBrowserSource(_:)), NSNotification.Name("SetBrowserSource")),
        ]
        for (selector, name) in observers {
            center.addObserver(self, selector: selector, name: name, object: nil)
        }
    }

    @objc private func playHistoryDidChange() {
        Task { @MainActor [weak self] in
            guard let self, self.browseMode.isHistoryMode else { return }
            self.history.scheduleRefresh()
        }
    }

    @objc private func savedServerMayBeBack() {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.standsInForSavedSource else { return }
            let restored = LibraryBrowserSource.restored()
            if !restored.isLocal { self.currentSource = restored }
        }
    }

    // MARK: - Plex

    @objc private func plexStateDidChange() {
        DispatchQueue.main.async { [weak self] in
            guard let self, case .plex = self.currentSource else { return }
            switch PlexManager.shared.connectionState {
            case .connecting:
                self.loadState = .loading
            // Not reloaded: that would connect again, fail again and so on without end.
            case .error(let error) where self.needsPlexConnection:
                self.loadState = .failed(error.localizedDescription)
            default:
                self.reloadData()
            }
        }
    }

    @objc private func plexServerDidChange() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            // The source's server is not on the account's list: show the first that is.
            if self.currentSource.isPlex, let listed = self.currentSource.configured(),
               listed != self.currentSource {
                self.currentSource = listed
                return
            }
            if case .connecting = PlexManager.shared.connectionState {
                // The server list changed mid-connect; the link state may have, too.
                self.onChange?(.listState)
                return
            }
            // Without a connection, `plexStateDidChange` says what the list shows.
            guard self.currentSource.isPlex, !self.needsPlexConnection else { return }
            NSLog("LibraryBrowserModel: Server changed, clearing cache and reloading")
            self.clearAllCachedData()
            self.reloadData()
        }
    }

    @objc private func plexContentDidPreload() {
        guard case .plex = currentSource else { return }
        reloadData()
    }

    // MARK: - Local library

    /// Debounced: a scan posts this for every batch it imports.
    @objc private func mediaLibraryDidChange() {
        guard currentSource.isLocal, !browseMode.isRadioMode, !browseMode.isHistoryMode else { return }
        localLibraryReloadWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            guard let self, self.currentSource.isLocal, !self.browseMode.isRadioMode, !self.browseMode.isHistoryMode else { return }
            self.loadLocalData()
        }
        localLibraryReloadWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.30, execute: workItem)
    }

    // MARK: - Internet Radio and YouTube

    var isShowingInternetRadioContent: Bool {
        currentSource.isRadio ||
            (currentSource.isYouTube && browseMode == .radio && !radioSlotShowsChannels)
    }

    @objc private func radioStationsDidChange() {
        guard isShowingInternetRadioContent else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            switch self.browseMode {
            case .radio: self.loadRadioStations()
            case .search: self.loadRadioSearchResults()
            default: break
            }
        }
    }

    @objc private func youtubeChannelsDidChange() {
        // Posted off the main thread by `addChannel(url:)`.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.currentSource.isYouTube else { return }
            self.rebuildCurrentModeItems()
        }
    }

    /// A larger limit fetches the expanded channels again; a smaller one shows fewer of the cached uploads.
    @objc private func youtubeVideoLimitDidChange() {
        YouTubeChannelUploads.shared.load(expandedYouTubeChannels.values)
    }

    @objc private func youtubeUploadsDidChange() {
        if showsYouTubeRows { rebuildCurrentModeItems() }
    }

    /// The list shows YouTube rows: the YouTube source, or the Local search's channel and video rows.
    var showsYouTubeRows: Bool {
        if currentSource.isLocal { return browseMode == .search }
        return currentSource.isYouTube
    }

    // MARK: - Jellyfin, Emby and Subsonic

    @objc private func jellyfinMusicLibraryDidChange() {
        DispatchQueue.main.async { [weak self] in
            guard let self, case .jellyfin = self.currentSource else { return }
            self.clearAllCachedData(); self.reloadData()
        }
    }

    @objc private func jellyfinVideoLibraryDidChange() {
        DispatchQueue.main.async { [weak self] in
            guard let self, case .jellyfin = self.currentSource, self.browseMode.isVideoMode else { return }
            self.resetJellyfinVideo()
            self.reloadData()
        }
    }

    @objc private func embyMusicLibraryDidChange() {
        DispatchQueue.main.async { [weak self] in
            guard let self, case .emby = self.currentSource else { return }
            self.clearAllCachedData(); self.reloadData()
        }
    }

    @objc private func embyVideoLibraryDidChange() {
        DispatchQueue.main.async { [weak self] in
            guard let self, case .emby = self.currentSource, self.browseMode.isVideoMode else { return }
            self.resetEmbyVideo()
            self.reloadData()
        }
    }

    @objc private func embyLibraryContentDidPreload() {
        DispatchQueue.main.async { [weak self] in
            guard let self, case .emby = self.currentSource else { return }
            self.reloadData()
        }
    }

    @objc private func embyConnectionStateDidChange() {
        DispatchQueue.main.async { [weak self] in
            guard let self, case .emby = self.currentSource else { return }
            switch EmbyManager.shared.connectionState {
            // `connectThenLoad` shows these. A reload would connect again, fail again and so on without end.
            case .connecting, .error: break
            case .connected, .disconnected: self.reloadData()
            }
        }
    }

    @objc private func subsonicMusicFolderDidChange() {
        DispatchQueue.main.async { [weak self] in
            guard let self, case .subsonic = self.currentSource else { return }
            self.clearAllCachedData(); self.reloadData()
        }
    }

    @objc private func handleSetBrowserSource(_ notification: Notification) {
        guard let source = notification.object as? LibraryBrowserSource else { return }
        currentSource = source
    }
}
