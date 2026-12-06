import Foundation

@MainActor
final class LibraryManager: ObservableObject {
    static let supportedExtensions: Set<String> = ["mp3", "m4a", "wav", "aac", "flac", "ogg", "caf"]

    @Published var playlists: [Playlist] = []
    @Published var allTracks: [TrackItem] = []
    @Published var refreshToken: UUID = UUID()

    let rootDirectory: URL
    private let playlistsFileURL: URL
    private let fm = FileManager.default

    init() {
        self.rootDirectory = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("exPlayer", isDirectory: true)
        try? fm.createDirectory(at: appSupport, withIntermediateDirectories: true)
        self.playlistsFileURL = appSupport.appendingPathComponent("playlists.json")

        loadPlaylists()
        reloadAllTracks()
    }

    func url(for relativePath: String) -> URL {
        if relativePath.isEmpty {
            return rootDirectory
        }
        return rootDirectory.appendingPathComponent(relativePath)
    }

    func relativePath(for url: URL) -> String {
        let rootPath = rootDirectory.standardizedFileURL.path
        let targetPath = url.standardizedFileURL.path
        if targetPath == rootPath { return "" }
        if targetPath.hasPrefix(rootPath + "/") {
            return String(targetPath.dropFirst(rootPath.count + 1))
        }
        return url.lastPathComponent
    }

    func reloadAllTracks() {
        var found: [TrackItem] = []
        if let enumerator = fm.enumerator(
            at: rootDirectory,
            includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) {
            for case let fileURL as URL in enumerator {
                let values = try? fileURL.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
                if values?.isDirectory == true { continue }
                let ext = fileURL.pathExtension.lowercased()
                guard Self.supportedExtensions.contains(ext) else { continue }
                let size = Int64(values?.fileSize ?? 0)
                let rel = relativePath(for: fileURL)
                let displayName = fileURL.deletingPathExtension().lastPathComponent
                found.append(TrackItem(
                    name: displayName,
                    fileName: fileURL.lastPathComponent,
                    relativePath: rel,
                    url: fileURL,
                    fileSize: size
                ))
            }
        }
        allTracks = found.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        refreshToken = UUID()
    }

    func contents(of folderRelativePath: String) -> (folders: [FolderItem], tracks: [TrackItem]) {
        let dirURL = url(for: folderRelativePath)
        guard let items = try? fm.contentsOfDirectory(
            at: dirURL,
            includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return ([], [])
        }

        var folders: [FolderItem] = []
        var tracks: [TrackItem] = []

        for itemURL in items {
            let values = try? itemURL.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
            if values?.isDirectory == true {
                let rel = relativePath(for: itemURL)
                let count = countAudioFiles(in: itemURL)
                folders.append(FolderItem(
                    name: itemURL.lastPathComponent,
                    relativePath: rel,
                    url: itemURL,
                    trackCount: count
                ))
            } else {
                let ext = itemURL.pathExtension.lowercased()
                guard Self.supportedExtensions.contains(ext) else { continue }
                let rel = relativePath(for: itemURL)
                let size = Int64(values?.fileSize ?? 0)
                tracks.append(TrackItem(
                    name: itemURL.deletingPathExtension().lastPathComponent,
                    fileName: itemURL.lastPathComponent,
                    relativePath: rel,
                    url: itemURL,
                    fileSize: size
                ))
            }
        }

        folders.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        tracks.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return (folders, tracks)
    }

    func recursiveTracks(in folderRelativePath: String) -> [TrackItem] {
        let dirURL = url(for: folderRelativePath)
        var found: [TrackItem] = []
        if let enumerator = fm.enumerator(
            at: dirURL,
            includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) {
            for case let fileURL as URL in enumerator {
                let values = try? fileURL.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
                if values?.isDirectory == true { continue }
                let ext = fileURL.pathExtension.lowercased()
                guard Self.supportedExtensions.contains(ext) else { continue }
                let rel = relativePath(for: fileURL)
                let size = Int64(values?.fileSize ?? 0)
                found.append(TrackItem(
                    name: fileURL.deletingPathExtension().lastPathComponent,
                    fileName: fileURL.lastPathComponent,
                    relativePath: rel,
                    url: fileURL,
                    fileSize: size
                ))
            }
        }
        return found.sorted { $0.relativePath.localizedStandardCompare($1.relativePath) == .orderedAscending }
    }

    private func countAudioFiles(in dirURL: URL) -> Int {
        guard let enumerator = fm.enumerator(
            at: dirURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }
        var count = 0
        for case let fileURL as URL in enumerator {
            let isDir = (try? fileURL.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if !isDir && Self.supportedExtensions.contains(fileURL.pathExtension.lowercased()) {
                count += 1
            }
        }
        return count
    }

    func track(for relativePath: String) -> TrackItem? {
        if let cached = allTracks.first(where: { $0.relativePath == relativePath }) {
            return cached
        }
        let fileURL = url(for: relativePath)
        guard fm.fileExists(atPath: fileURL.path) else { return nil }
        let size = Int64((try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        return TrackItem(
            name: fileURL.deletingPathExtension().lastPathComponent,
            fileName: fileURL.lastPathComponent,
            relativePath: relativePath,
            url: fileURL,
            fileSize: size
        )
    }

    // MARK: - フォルダ・ファイル操作

    func createFolder(name: String, in parentRelativePath: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let safeName = trimmed.replacingOccurrences(of: "/", with: "_")
        let target = url(for: parentRelativePath).appendingPathComponent(safeName, isDirectory: true)
        try? fm.createDirectory(at: target, withIntermediateDirectories: true)
        reloadAllTracks()
    }

    func renameFolder(at folderURL: URL, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let safeName = trimmed.replacingOccurrences(of: "/", with: "_")
        let oldRel = relativePath(for: folderURL)
        let destURL = folderURL.deletingLastPathComponent().appendingPathComponent(safeName)
        guard destURL != folderURL, !fm.fileExists(atPath: destURL.path) else { return }

        do {
            try fm.moveItem(at: folderURL, to: destURL)
            let newRel = relativePath(for: destURL)
            // 再生リスト内のパスも追従更新
            for i in playlists.indices {
                playlists[i].trackPaths = playlists[i].trackPaths.map { path in
                    if path == oldRel || path.hasPrefix(oldRel + "/") {
                        return newRel + path.dropFirst(oldRel.count)
                    }
                    return path
                }
            }
            savePlaylists()
            reloadAllTracks()
        } catch {
            print("Rename failed: \(error)")
        }
    }

    func deleteItem(at itemURL: URL) {
        let targetRel = relativePath(for: itemURL)
        try? fm.removeItem(at: itemURL)
        for i in playlists.indices {
            playlists[i].trackPaths.removeAll { path in
                path == targetRel || path.hasPrefix(targetRel + "/")
            }
        }
        savePlaylists()
        reloadAllTracks()
    }

    @discardableResult
    func importURLs(_ urls: [URL], into folderRelativePath: String) -> Int {
        let destDir = url(for: folderRelativePath)
        var importedCount = 0

        for srcURL in urls {
            let accessed = srcURL.startAccessingSecurityScopedResource()
            defer {
                if accessed { srcURL.stopAccessingSecurityScopedResource() }
            }

            let isDir = (try? srcURL.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDir {
                importedCount += copyDirectory(from: srcURL, toParent: destDir)
            } else if Self.supportedExtensions.contains(srcURL.pathExtension.lowercased()) {
                if copySingleFile(from: srcURL, toDir: destDir) {
                    importedCount += 1
                }
            }
        }

        reloadAllTracks()
        return importedCount
    }

    private func copyDirectory(from srcDir: URL, toParent parentDir: URL, depth: Int = 0) -> Int {
        // 無限再帰・自分自身へのコピーを完全に防止
        guard depth < 20 else { return 0 }
        let srcPath = srcDir.resolvingSymlinksInPath().standardizedFileURL.path
        let parentPath = parentDir.resolvingSymlinksInPath().standardizedFileURL.path
        if parentPath == srcPath || parentPath.hasPrefix(srcPath + "/") {
            return 0
        }

        // コピー先を作る前に元フォルダの中身を確定させる
        guard let items = try? fm.contentsOfDirectory(at: srcDir, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else {
            return 0
        }

        let targetDir = uniqueURL(for: parentDir.appendingPathComponent(srcDir.lastPathComponent, isDirectory: true))
        let targetPath = targetDir.resolvingSymlinksInPath().standardizedFileURL.path
        try? fm.createDirectory(at: targetDir, withIntermediateDirectories: true)

        var count = 0
        for item in items {
            let itemPath = item.resolvingSymlinksInPath().standardizedFileURL.path
            if itemPath == targetPath || itemPath == srcPath { continue }
            let isDir = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDir {
                count += copyDirectory(from: item, toParent: targetDir, depth: depth + 1)
            } else if Self.supportedExtensions.contains(item.pathExtension.lowercased()) {
                if copySingleFile(from: item, toDir: targetDir) {
                    count += 1
                }
            }
        }
        return count
    }

    private func copySingleFile(from srcURL: URL, toDir destDir: URL) -> Bool {
        let destURL = uniqueURL(for: destDir.appendingPathComponent(srcURL.lastPathComponent))
        do {
            try fm.copyItem(at: srcURL, to: destURL)
            return true
        } catch {
            print("Copy failed: \(error)")
            return false
        }
    }

    private func uniqueURL(for desiredURL: URL) -> URL {
        if !fm.fileExists(atPath: desiredURL.path) { return desiredURL }
        let dir = desiredURL.deletingLastPathComponent()
        let ext = desiredURL.pathExtension
        let base = desiredURL.deletingPathExtension().lastPathComponent
        var n = 2
        while true {
            let candidateName = ext.isEmpty ? "\(base) (\(n))" : "\(base) (\(n)).\(ext)"
            let candidate = dir.appendingPathComponent(candidateName)
            if !fm.fileExists(atPath: candidate.path) {
                return candidate
            }
            n += 1
        }
    }

    // MARK: - 再生リスト管理

    private func loadPlaylists() {
        guard let data = try? Data(contentsOf: playlistsFileURL),
              let decoded = try? JSONDecoder().decode([Playlist].self, from: data) else {
            playlists = []
            return
        }
        playlists = decoded
    }

    func savePlaylists() {
        if let data = try? JSONEncoder().encode(playlists) {
            try? data.write(to: playlistsFileURL, options: .atomic)
        }
    }

    @discardableResult
    func createPlaylist(name: String) -> Playlist? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let pl = Playlist(name: trimmed)
        playlists.append(pl)
        savePlaylists()
        return pl
    }

    func renamePlaylist(id: UUID, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let idx = playlists.firstIndex(where: { $0.id == id }) else { return }
        playlists[idx].name = trimmed
        savePlaylists()
    }

    func deletePlaylist(id: UUID) {
        playlists.removeAll { $0.id == id }
        savePlaylists()
    }

    func addTrack(_ trackPath: String, to playlistId: UUID) {
        guard let idx = playlists.firstIndex(where: { $0.id == playlistId }) else { return }
        if !playlists[idx].trackPaths.contains(trackPath) {
            playlists[idx].trackPaths.append(trackPath)
            savePlaylists()
        }
    }

    func updatePlaylistTracks(id: UUID, trackPaths: [String]) {
        guard let idx = playlists.firstIndex(where: { $0.id == id }) else { return }
        playlists[idx].trackPaths = trackPaths
        savePlaylists()
    }
}
