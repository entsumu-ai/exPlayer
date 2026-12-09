import Foundation
import AVFoundation
import MediaPlayer
import UIKit

@MainActor
final class AudioPlayerManager: ObservableObject {
    @Published var queue: [TrackItem] = []
    @Published var currentIndex: Int = -1
    @Published var queueSourceLabel: String = ""
    @Published var isPlaying: Bool = false
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var isShuffle: Bool = false
    @Published var loopMode: LoopMode = .all

    var currentTrack: TrackItem? {
        guard currentIndex >= 0, currentIndex < queue.count else { return nil }
        return queue[currentIndex]
    }

    private let player = AVPlayer()
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var routeObserver: NSObjectProtocol?
    private var interruptionObserver: NSObjectProtocol?
    private var lastPersistTick: Date = .distantPast
    private var lastFolderSwitchAt: Date = .distantPast
    private var lastRemoteSeekEndAt: Date = .distantPast
    private var isRemoteSeeking: Bool = false
    private weak var libraryRef: LibraryManager?

    private struct SavedPlaybackState: Codable {
        var trackPaths: [String]
        var currentIndex: Int
        var currentTime: Double
        var sourceLabel: String
        var isShuffle: Bool
        var loopMode: LoopMode
    }

    private let stateKey = "explayer_ios_playback_state_v1"

    init() {
        configureAudioSession()
        configureRemoteCommands()
        observePlayerEvents()
    }

    deinit {
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
        }
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        if let routeObserver {
            NotificationCenter.default.removeObserver(routeObserver)
        }
        if let interruptionObserver {
            NotificationCenter.default.removeObserver(interruptionObserver)
        }
    }

    func attachLibrary(_ library: LibraryManager) {
        self.libraryRef = library
        restoreState(using: library)
    }

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
        } catch {
            print("AVAudioSession setup failed: \(error)")
        }
    }

    private func configureRemoteCommands() {
        let commandCenter = MPRemoteCommandCenter.shared()

        commandCenter.playCommand.isEnabled = true
        commandCenter.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                self?.play()
            }
            return .success
        }

        commandCenter.pauseCommand.isEnabled = true
        commandCenter.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                self?.pause()
            }
            return .success
        }

        commandCenter.togglePlayPauseCommand.isEnabled = true
        commandCenter.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                self?.togglePlayPause()
            }
            return .success
        }

        commandCenter.nextTrackCommand.isEnabled = true
        commandCenter.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let now = Date()
                // 長押し中・長押し直後の誤爆（ディスプレイオーディオの曲送り追従）を無視
                if self.isRemoteSeeking
                    || now.timeIntervalSince(self.lastRemoteSeekEndAt) < 0.4
                    || now.timeIntervalSince(self.lastFolderSwitchAt) < 0.4 {
                    self.updateNowPlayingInfo()
                    return
                }
                self.nextTrack(auto: false)
            }
            return .success
        }

        commandCenter.previousTrackCommand.isEnabled = true
        commandCenter.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let now = Date()
                if self.isRemoteSeeking
                    || now.timeIntervalSince(self.lastRemoteSeekEndAt) < 0.4
                    || now.timeIntervalSince(self.lastFolderSwitchAt) < 0.4 {
                    self.updateNowPlayingInfo()
                    return
                }
                self.previousTrack()
            }
            return .success
        }

        // Bluetooth / カーステレオの曲送り長押し（早送り信号）で次のフォルダへ移動
        commandCenter.seekForwardCommand.isEnabled = true
        commandCenter.seekForwardCommand.addTarget { [weak self] event in
            guard let seekEvent = event as? MPSeekCommandEvent else { return .commandFailed }
            Task { @MainActor in
                guard let self else { return }
                if seekEvent.type == .beginSeeking {
                    if !self.isRemoteSeeking {
                        self.isRemoteSeeking = true
                        self.switchFolder(offset: 1)
                    }
                } else if seekEvent.type == .endSeeking {
                    self.isRemoteSeeking = false
                    self.lastRemoteSeekEndAt = Date()
                    self.updateNowPlayingInfo()
                }
            }
            return .success
        }

        // Bluetooth / カーステレオの曲戻し長押し（巻き戻し信号）で前のフォルダへ移動
        commandCenter.seekBackwardCommand.isEnabled = true
        commandCenter.seekBackwardCommand.addTarget { [weak self] event in
            guard let seekEvent = event as? MPSeekCommandEvent else { return .commandFailed }
            Task { @MainActor in
                guard let self else { return }
                if seekEvent.type == .beginSeeking {
                    if !self.isRemoteSeeking {
                        self.isRemoteSeeking = true
                        self.switchFolder(offset: -1)
                    }
                } else if seekEvent.type == .endSeeking {
                    self.isRemoteSeeking = false
                    self.lastRemoteSeekEndAt = Date()
                    self.updateNowPlayingInfo()
                }
            }
            return .success
        }

        commandCenter.changePlaybackPositionCommand.isEnabled = true
        commandCenter.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            Task { @MainActor in
                self?.seek(to: posEvent.positionTime)
            }
            return .success
        }
    }

    private func observePlayerEvents() {
        let interval = CMTime(seconds: 0.5, preferredTimescale: CMTimeScale(NSEC_PER_SEC))
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self else { return }
                let sec = time.seconds
                if sec.isFinite && sec >= 0 {
                    self.currentTime = sec
                }
                if let item = self.player.currentItem {
                    let dur = item.duration.seconds
                    if dur.isFinite && dur > 0 {
                        self.duration = dur
                    }
                }
                self.updateNowPlayingInfo()

                if self.isPlaying && Date().timeIntervalSince(self.lastPersistTick) >= 5.0 {
                    self.lastPersistTick = Date()
                    self.persistState()
                }
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self, let endedItem = notification.object as? AVPlayerItem else { return }
            Task { @MainActor in
                if endedItem === self.player.currentItem {
                    self.nextTrack(auto: true)
                }
            }
        }

        // 車から降りてBluetoothが切断されたとき等に確実に停止する
        routeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let userInfo = notification.userInfo,
                  let reasonValue = userInfo[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue) else {
                return
            }
            if reason == .oldDeviceUnavailable {
                Task { @MainActor in
                    self?.pause()
                }
            }
        }

        // 着信やナビ割り込み時の停止・復帰
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let userInfo = notification.userInfo,
                  let typeValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: typeValue) else {
                return
            }
            Task { @MainActor in
                guard let self else { return }
                if type == .began {
                    self.pause()
                } else if type == .ended {
                    let optionsValue = userInfo[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                    let options = AVAudioSession.InterruptionOptions(rawValue: optionsValue)
                    if options.contains(.shouldResume) {
                        self.play()
                    }
                }
            }
        }
    }

    // MARK: - 再生操作

    func startQueue(tracks: [TrackItem], startIndex: Int, sourceLabel: String) {
        guard !tracks.isEmpty else { return }
        queue = tracks
        queueSourceLabel = sourceLabel
        let safeIndex = max(0, min(startIndex, tracks.count - 1))
        loadAndPlay(index: safeIndex, startAt: 0, autoPlay: true)
    }

    private func loadAndPlay(index: Int, startAt: Double, autoPlay: Bool) {
        guard index >= 0, index < queue.count else { return }
        currentIndex = index
        let track = queue[index]

        let item = AVPlayerItem(url: track.url)
        player.replaceCurrentItem(with: item)
        currentTime = startAt
        duration = 0

        if startAt > 0 {
            let cmTime = CMTime(seconds: startAt, preferredTimescale: 600)
            player.seek(to: cmTime)
        }

        if autoPlay {
            configureAudioSession()
            player.play()
            isPlaying = true
        } else {
            player.pause()
            isPlaying = false
        }

        updateNowPlayingInfo()
        persistState()
    }

    func play() {
        if player.currentItem == nil {
            if let library = libraryRef {
                restoreState(using: library)
            }
            if player.currentItem == nil, let library = libraryRef, !library.allTracks.isEmpty {
                startQueue(tracks: library.allTracks, startIndex: 0, sourceLabel: "すべての曲")
                return
            }
        }
        guard player.currentItem != nil else { return }
        configureAudioSession()
        player.play()
        isPlaying = true
        updateNowPlayingInfo()
        persistState()
    }

    func pause() {
        player.pause()
        isPlaying = false
        updateNowPlayingInfo()
        persistState()
    }

    func togglePlayPause() {
        if isPlaying {
            pause()
        } else {
            play()
        }
    }

    func seek(to seconds: Double) {
        let clamped = max(0, min(seconds, max(duration, 0)))
        let cmTime = CMTime(seconds: clamped, preferredTimescale: 600)
        player.seek(to: cmTime) { [weak self] _ in
            Task { @MainActor in
                self?.currentTime = clamped
                self?.updateNowPlayingInfo()
                self?.persistState()
            }
        }
    }

    func nextTrack(auto: Bool) {
        guard !queue.isEmpty else { return }

        if auto && loopMode == .one {
            seek(to: 0)
            play()
            return
        }

        if isShuffle && queue.count > 1 {
            var nextIdx = currentIndex
            while nextIdx == currentIndex {
                nextIdx = Int.random(in: 0..<queue.count)
            }
            loadAndPlay(index: nextIdx, startAt: 0, autoPlay: true)
            return
        }

        if currentIndex + 1 < queue.count {
            loadAndPlay(index: currentIndex + 1, startAt: 0, autoPlay: true)
        } else if loopMode == .all || !auto {
            loadAndPlay(index: 0, startAt: 0, autoPlay: true)
        } else {
            pause()
            seek(to: 0)
        }
    }

    func previousTrack() {
        guard !queue.isEmpty else { return }
        if currentTime > 3.0 {
            seek(to: 0)
            return
        }
        let prevIdx = currentIndex > 0 ? currentIndex - 1 : queue.count - 1
        loadAndPlay(index: prevIdx, startAt: 0, autoPlay: true)
    }

    @discardableResult
    func switchFolder(offset: Int) -> String? {
        guard let library = libraryRef else { return nil }
        // 長押し中の連続発火（2〜3フォルダ飛ばし）を防止
        let now = Date()
        guard now.timeIntervalSince(lastFolderSwitchAt) >= 0.25 else { return nil }
        lastFolderSwitchAt = now

        let currentFolderRel: String
        if let track = currentTrack {
            let parent = (track.relativePath as NSString).deletingLastPathComponent
            currentFolderRel = parent == "." ? "" : parent
        } else {
            currentFolderRel = ""
        }

        let targetFolder: FolderItem?
        if currentFolderRel.isEmpty {
            let rootFolders = library.contents(of: "").folders.filter { $0.trackCount > 0 }
            guard !rootFolders.isEmpty else { return nil }
            targetFolder = offset >= 0 ? rootFolders.first : rootFolders.last
        } else {
            let grandParentRaw = (currentFolderRel as NSString).deletingLastPathComponent
            let grandParentRel = grandParentRaw == "." ? "" : grandParentRaw
            let siblings = library.contents(of: grandParentRel).folders.filter { $0.trackCount > 0 }
            guard !siblings.isEmpty else { return nil }

            if let curIdx = siblings.firstIndex(where: { $0.relativePath == currentFolderRel }) {
                let nextIdx = (curIdx + offset + siblings.count) % siblings.count
                targetFolder = siblings[nextIdx]
            } else {
                targetFolder = offset >= 0 ? siblings.first : siblings.last
            }
        }

        guard let nextFolder = targetFolder else { return nil }
        let nextTracks = library.recursiveTracks(in: nextFolder.relativePath)
        guard !nextTracks.isEmpty else { return nil }

        let generator = UIImpactFeedbackGenerator(style: .medium)
        generator.impactOccurred()

        startQueue(tracks: nextTracks, startIndex: 0, sourceLabel: nextFolder.name)
        return nextFolder.name
    }

    func cycleLoopMode() {
        switch loopMode {
        case .off: loopMode = .all
        case .all: loopMode = .one
        case .one: loopMode = .off
        }
        persistState()
    }

    func toggleShuffle() {
        isShuffle.toggle()
        persistState()
    }

    // MARK: - ロック画面 / カーステレオ表示

    private func updateNowPlayingInfo() {
        guard let track = currentTrack else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.name,
            MPMediaItemPropertyArtist: "exPlayer",
            MPMediaItemPropertyAlbumTitle: queueSourceLabel.isEmpty ? "ライブラリ" : queueSourceLabel,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]

        if duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = duration
        }

        if let icon = UIImage(named: "AppIcon") {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: icon.size) { _ in icon }
        }

        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    // MARK: - 再生状態の永続化（次回乗車時の自動再開用）

    private func persistState() {
        let state = SavedPlaybackState(
            trackPaths: queue.map { $0.relativePath },
            currentIndex: currentIndex,
            currentTime: currentTime,
            sourceLabel: queueSourceLabel,
            isShuffle: isShuffle,
            loopMode: loopMode
        )
        if let data = try? JSONEncoder().encode(state) {
            UserDefaults.standard.set(data, forKey: stateKey)
        }
    }

    private func restoreState(using library: LibraryManager) {
        guard let data = UserDefaults.standard.data(forKey: stateKey),
              let state = try? JSONDecoder().decode(SavedPlaybackState.self, from: data) else {
            return
        }

        isShuffle = state.isShuffle
        loopMode = state.loopMode

        let restoredTracks = state.trackPaths.compactMap { library.track(for: $0) }
        guard !restoredTracks.isEmpty else { return }

        queue = restoredTracks
        queueSourceLabel = state.sourceLabel
        let safeIndex = max(0, min(state.currentIndex, restoredTracks.count - 1))
        loadAndPlay(index: safeIndex, startAt: state.currentTime, autoPlay: false)
    }
}
