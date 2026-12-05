import SwiftUI
import UniformTypeIdentifiers

enum MainTab {
    case folders
    case playlists
}

struct ContentView: View {
    @EnvironmentObject var library: LibraryManager
    @EnvironmentObject var player: AudioPlayerManager

    @AppStorage("explayer_ios_theme") private var savedThemeRaw: String = AppTheme.darkMono.rawValue
    @State private var activeTab: MainTab = .folders

    private var theme: AppTheme {
        AppTheme(rawValue: savedThemeRaw) ?? .darkMono
    }

    var body: some View {
        VStack(spacing: 0) {
            // ヘッダー
            headerBar

            // メインコンテンツ
            Group {
                if activeTab == .folders {
                    FolderBrowserView(theme: theme)
                } else {
                    PlaylistBrowserView(theme: theme)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // 下部プレイヤードック
            PlayerDockView(theme: theme)

            // 下部タブバー
            bottomTabBar
        }
        .background(theme.bgApp.ignoresSafeArea())
        .foregroundColor(theme.textPrimary)
        .preferredColorScheme(theme.colorScheme)
    }

    private var headerBar: some View {
        HStack {
            HStack(spacing: 8) {
                Image(systemName: "play.square.fill")
                    .font(.title2)
                    .foregroundColor(theme.accent)
                Text("exPlayer")
                    .font(.headline.bold())
                    .foregroundColor(theme.textPrimary)
            }
            Spacer()
            Menu {
                ForEach(AppTheme.allCases) { item in
                    Button {
                        savedThemeRaw = item.rawValue
                    } label: {
                        if item == theme {
                            Label(item.displayName, systemImage: "checkmark")
                        } else {
                            Text(item.displayName)
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "paintpalette")
                    Text(theme.displayName)
                        .font(.caption.bold())
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(theme.bgElevated)
                .foregroundColor(theme.textPrimary)
                .cornerRadius(8)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(theme.bgSurface)
        .overlay(
            Rectangle()
                .frame(height: 0.5)
                .foregroundColor(theme.textSecondary.opacity(0.2)),
            alignment: .bottom
        )
    }

    private var bottomTabBar: some View {
        HStack(spacing: 0) {
            tabButton(title: "フォルダ", icon: "folder.fill", tab: .folders)
            tabButton(title: "再生リスト", icon: "music.note.list", tab: .playlists)
        }
        .padding(.top, 8)
        .padding(.bottom, 4)
        .background(theme.bgSurface)
        .overlay(
            Rectangle()
                .frame(height: 0.5)
                .foregroundColor(theme.textSecondary.opacity(0.2)),
            alignment: .top
        )
    }

    private func tabButton(title: String, icon: String, tab: MainTab) -> some View {
        Button {
            activeTab = tab
        } label: {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 20))
                Text(title)
                    .font(.caption2.bold())
            }
            .frame(maxWidth: .infinity)
            .foregroundColor(activeTab == tab ? theme.accent : theme.textSecondary)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - フォルダ画面

struct FolderBrowserView: View {
    @EnvironmentObject var library: LibraryManager
    @EnvironmentObject var player: AudioPlayerManager
    let theme: AppTheme

    @State private var currentPath: String = ""
    @State private var searchText: String = ""
    @State private var showFileImporter: Bool = false
    @State private var showFolderImporter: Bool = false
    @State private var showNewFolderAlert: Bool = false
    @State private var newFolderName: String = ""
    @State private var renameTarget: FolderItem?
    @State private var renameText: String = ""
    @State private var trackForPlaylistSheet: TrackItem?
    @State private var toastMessage: String?

    private var breadcrumb: String {
        if currentPath.isEmpty { return "ルート（このiPhone内 / exPlayer）" }
        return "ルート / " + currentPath.replacingOccurrences(of: "/", with: " / ")
    }

    private var filteredContents: (folders: [FolderItem], tracks: [TrackItem]) {
        let _ = library.refreshToken
        let raw = library.contents(of: currentPath)
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return raw }
        return (
            raw.folders.filter { $0.name.lowercased().contains(q) },
            raw.tracks.filter { $0.name.lowercased().contains(q) }
        )
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                // パス・戻るバー
                HStack(spacing: 8) {
                    if !currentPath.isEmpty {
                        Button {
                            goUpFolder()
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.body.bold())
                                .frame(width: 32, height: 32)
                                .background(theme.bgElevated)
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)
                    }
                    Text(breadcrumb)
                        .font(.subheadline.bold())
                        .foregroundColor(theme.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.head)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 6)

                // アクションチップ
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Button {
                            newFolderName = ""
                            showNewFolderAlert = true
                        } label: {
                            Label("フォルダ作成", systemImage: "folder.badge.plus")
                                .font(.caption.bold())
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(theme.bgSurface)
                                .foregroundColor(theme.textPrimary)
                                .cornerRadius(18)
                        }

                        Menu {
                            Button {
                                showFileImporter = true
                            } label: {
                                Label("曲ファイルを選ぶ（複数可）", systemImage: "music.note")
                            }
                            Button {
                                showFolderImporter = true
                            } label: {
                                Label("フォルダを丸ごと取り込む", systemImage: "folder.fill")
                            }
                        } label: {
                            Label("追加", systemImage: "plus")
                                .font(.caption.bold())
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(theme.accent)
                                .foregroundColor(theme.accentText)
                                .cornerRadius(18)
                        }

                        Button {
                            let tracks = searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                ? library.recursiveTracks(in: currentPath)
                                : filteredContents.tracks
                            if tracks.isEmpty {
                                showToast("このフォルダに再生できる曲がありません")
                            } else {
                                let label = currentPath.isEmpty ? "ルート" : (currentPath as NSString).lastPathComponent
                                player.startQueue(tracks: tracks, startIndex: 0, sourceLabel: label)
                            }
                        } label: {
                            Label("連続再生", systemImage: "play.fill")
                                .font(.caption.bold())
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(theme.bgSurface)
                                .foregroundColor(theme.textPrimary)
                                .cornerRadius(18)
                        }
                    }
                    .padding(.horizontal, 14)
                }
                .padding(.bottom, 8)

                // 検索バー
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(theme.textSecondary)
                    TextField("このフォルダ内を検索...", text: $searchText)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                        .font(.subheadline)
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(theme.textSecondary)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(theme.bgSurface)
                .cornerRadius(10)
                .padding(.horizontal, 14)
                .padding(.bottom, 8)

                // リスト本体
                let items = filteredContents
                if items.folders.isEmpty && items.tracks.isEmpty {
                    ScrollView {
                        VStack(spacing: 12) {
                            Image(systemName: "music.note.house")
                                .font(.system(size: 40))
                                .foregroundColor(theme.textSecondary)
                            Text(searchText.isEmpty
                                 ? "このフォルダにはまだ曲がありません。\n「＋ 追加」から曲やフォルダを取り込むか、\niPhoneの「ファイル」アプリで\n『このiPhone内 > exPlayer』に\nMP3を入れてください。"
                                 : "検索に一致する項目がありません。")
                                .font(.subheadline)
                                .multilineTextAlignment(.center)
                                .foregroundColor(theme.textSecondary)
                        }
                        .padding(.top, 56)
                        .padding(.horizontal, 24)
                    }
                } else {
                    ScrollView {
                        LazyVStack(spacing: 6) {
                            ForEach(items.folders) { folder in
                                folderRow(folder)
                            }
                            ForEach(Array(items.tracks.enumerated()), id: \.element.id) { idx, track in
                                trackRow(track, index: idx, allVisible: items.tracks)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.bottom, 16)
                    }
                }
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.audio],
                allowsMultipleSelection: true
            ) { result in
                switch result {
                case .success(let urls):
                    let count = library.importURLs(urls, into: currentPath)
                    showToast(count > 0 ? "\(count) 曲を追加しました" : "取り込める音声ファイルがありませんでした")
                case .failure(let error):
                    showToast("読み込みエラー: \(error.localizedDescription)")
                }
            }

            if let msg = toastMessage {
                Text(msg)
                    .font(.caption.bold())
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(theme.bgElevated)
                    .foregroundColor(theme.textPrimary)
                    .cornerRadius(20)
                    .shadow(radius: 6)
                    .padding(.bottom, 12)
            }
        }
        .fileImporter(
            isPresented: $showFolderImporter,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                let count = library.importURLs(urls, into: currentPath)
                showToast(count > 0 ? "フォルダごと \(count) 曲を追加しました" : "フォルダ内に音声ファイルがありませんでした")
            case .failure(let error):
                showToast("読み込みエラー: \(error.localizedDescription)")
            }
        }
        .alert("新しいフォルダ名", isPresented: $showNewFolderAlert) {
            TextField("例: ドライブ用", text: $newFolderName)
            Button("キャンセル", role: .cancel) {}
            Button("作成") {
                library.createFolder(name: newFolderName, in: currentPath)
                showToast("フォルダを作成しました")
            }
        }
        .alert("フォルダ名を変更", isPresented: Binding(
            get: { renameTarget != nil },
            set: { if !$0 { renameTarget = nil } }
        )) {
            TextField("フォルダ名", text: $renameText)
            Button("キャンセル", role: .cancel) { renameTarget = nil }
            Button("変更") {
                if let target = renameTarget {
                    library.renameFolder(at: target.url, to: renameText)
                    showToast("名前を変更しました")
                }
                renameTarget = nil
            }
        }
        .sheet(item: $trackForPlaylistSheet) { track in
            AddTrackToPlaylistSheet(track: track, theme: theme)
        }
    }

    private func folderRow(_ folder: FolderItem) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "folder.fill")
                .font(.title3)
                .foregroundColor(theme.folderColor)
                .frame(width: 38, height: 38)
                .background(theme.bgSurface)
                .cornerRadius(10)

            VStack(alignment: .leading, spacing: 2) {
                Text(folder.name)
                    .font(.body.weight(.medium))
                    .foregroundColor(theme.textPrimary)
                    .lineLimit(1)
                Text("\(folder.trackCount) 曲")
                    .font(.caption)
                    .foregroundColor(theme.textSecondary)
            }

            Spacer()

            Button {
                let folderTracks = library.recursiveTracks(in: folder.relativePath)
                if folderTracks.isEmpty {
                    showToast("「\(folder.name)」に再生できる曲がありません")
                } else {
                    player.startQueue(tracks: folderTracks, startIndex: 0, sourceLabel: folder.name)
                }
            } label: {
                Image(systemName: "play.fill")
                    .font(.caption.bold())
                    .frame(width: 32, height: 32)
                    .background(theme.bgElevated)
                    .foregroundColor(theme.accent)
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)

            Menu {
                Button("名前変更") {
                    renameText = folder.name
                    renameTarget = folder
                }
                Button("削除", role: .destructive) {
                    library.deleteItem(at: folder.url)
                    showToast("フォルダを削除しました")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .frame(width: 34, height: 34)
                    .foregroundColor(theme.textSecondary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(theme.bgApp)
        .cornerRadius(12)
        .contentShape(Rectangle())
        .onTapGesture {
            currentPath = folder.relativePath
            searchText = ""
        }
    }

    private func trackRow(_ track: TrackItem, index: Int, allVisible: [TrackItem]) -> some View {
        let isPlayingThis = player.currentTrack?.id == track.id
        return HStack(spacing: 12) {
            Image(systemName: isPlayingThis ? "waveform" : "music.note")
                .font(.body.bold())
                .foregroundColor(isPlayingThis ? theme.accent : theme.textSecondary)
                .frame(width: 38, height: 38)
                .background(theme.bgSurface)
                .cornerRadius(10)

            VStack(alignment: .leading, spacing: 2) {
                Text(track.name)
                    .font(.body.weight(isPlayingThis ? .bold : .medium))
                    .foregroundColor(isPlayingThis ? theme.accent : theme.textPrimary)
                    .lineLimit(1)
                Text(track.formattedSize)
                    .font(.caption)
                    .foregroundColor(theme.textSecondary)
            }

            Spacer()

            Button {
                trackForPlaylistSheet = track
            } label: {
                Image(systemName: "text.badge.plus")
                    .frame(width: 34, height: 34)
                    .foregroundColor(theme.textSecondary)
            }
            .buttonStyle(.plain)

            Menu {
                Button("再生リストに追加") {
                    trackForPlaylistSheet = track
                }
                Button("削除", role: .destructive) {
                    library.deleteItem(at: track.url)
                    showToast("曲を削除しました")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .frame(width: 34, height: 34)
                    .foregroundColor(theme.textSecondary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(isPlayingThis ? theme.bgElevated : theme.bgApp)
        .cornerRadius(12)
        .contentShape(Rectangle())
        .onTapGesture {
            let label = currentPath.isEmpty ? "ルート" : (currentPath as NSString).lastPathComponent
            player.startQueue(tracks: allVisible, startIndex: index, sourceLabel: label)
        }
    }

    private func goUpFolder() {
        let parent = (currentPath as NSString).deletingLastPathComponent
        currentPath = parent == "." ? "" : parent
        searchText = ""
    }

    private func showToast(_ text: String) {
        toastMessage = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            if toastMessage == text {
                toastMessage = nil
            }
        }
    }
}

// MARK: - 再生リスト画面

struct PlaylistBrowserView: View {
    @EnvironmentObject var library: LibraryManager
    @EnvironmentObject var player: AudioPlayerManager
    let theme: AppTheme

    @State private var selectedPlaylistId: UUID?
    @State private var showNewPlaylistAlert: Bool = false
    @State private var newPlaylistName: String = ""
    @State private var showRenameAlert: Bool = false
    @State private var renameText: String = ""
    @State private var showPickTracksSheet: Bool = false

    private var selectedPlaylist: Playlist? {
        guard let id = selectedPlaylistId else { return nil }
        return library.playlists.first(where: { $0.id == id })
    }

    var body: some View {
        if let playlist = selectedPlaylist {
            playlistDetailView(playlist)
        } else {
            playlistIndexView
        }
    }

    private var playlistIndexView: some View {
        VStack(spacing: 0) {
            HStack {
                Button {
                    newPlaylistName = ""
                    showNewPlaylistAlert = true
                } label: {
                    Label("新規再生リスト", systemImage: "plus")
                        .font(.caption.bold())
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(theme.accent)
                        .foregroundColor(theme.accentText)
                        .cornerRadius(18)
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            if library.playlists.isEmpty {
                ScrollView {
                    VStack(spacing: 10) {
                        Image(systemName: "music.note.list")
                            .font(.system(size: 38))
                            .foregroundColor(theme.textSecondary)
                        Text("再生リストがまだありません。\n「新規再生リスト」から作成できます。")
                            .font(.subheadline)
                            .multilineTextAlignment(.center)
                            .foregroundColor(theme.textSecondary)
                    }
                    .padding(.top, 56)
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(library.playlists) { pl in
                            let validCount = pl.trackPaths.compactMap { library.track(for: $0) }.count
                            HStack(spacing: 12) {
                                Image(systemName: "music.note.list")
                                    .font(.title3)
                                    .foregroundColor(theme.folderColor)
                                    .frame(width: 38, height: 38)
                                    .background(theme.bgSurface)
                                    .cornerRadius(10)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(pl.name)
                                        .font(.body.weight(.medium))
                                        .foregroundColor(theme.textPrimary)
                                    Text("\(validCount) 曲")
                                        .font(.caption)
                                        .foregroundColor(theme.textSecondary)
                                }

                                Spacer()

                                Button(role: .destructive) {
                                    library.deletePlaylist(id: pl.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .frame(width: 34, height: 34)
                                        .foregroundColor(theme.textSecondary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(theme.bgApp)
                            .cornerRadius(12)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                selectedPlaylistId = pl.id
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                }
            }
        }
        .alert("新しい再生リスト名", isPresented: $showNewPlaylistAlert) {
            TextField("例: ドライブ定番", text: $newPlaylistName)
            Button("キャンセル", role: .cancel) {}
            Button("作成") {
                library.createPlaylist(name: newPlaylistName)
            }
        }
    }

    private func playlistDetailView(_ pl: Playlist) -> some View {
        let resolvedTracks = pl.trackPaths.compactMap { library.track(for: $0) }
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button {
                    selectedPlaylistId = nil
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.body.bold())
                        .frame(width: 32, height: 32)
                        .background(theme.bgElevated)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)

                Text(pl.name)
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 6)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button {
                        if !resolvedTracks.isEmpty {
                            player.startQueue(tracks: resolvedTracks, startIndex: 0, sourceLabel: pl.name)
                        }
                    } label: {
                        Label("すべて再生", systemImage: "play.fill")
                            .font(.caption.bold())
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(theme.accent)
                            .foregroundColor(theme.accentText)
                            .cornerRadius(18)
                    }

                    Button {
                        showPickTracksSheet = true
                    } label: {
                        Label("曲を追加", systemImage: "plus")
                            .font(.caption.bold())
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(theme.bgSurface)
                            .foregroundColor(theme.textPrimary)
                            .cornerRadius(18)
                    }

                    Button {
                        renameText = pl.name
                        showRenameAlert = true
                    } label: {
                        Text("名前変更")
                            .font(.caption.bold())
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(theme.bgSurface)
                            .foregroundColor(theme.textPrimary)
                            .cornerRadius(18)
                    }
                }
                .padding(.horizontal, 14)
            }
            .padding(.bottom, 8)

            if resolvedTracks.isEmpty {
                ScrollView {
                    Text("この再生リストにはまだ曲がありません。\n「曲を追加」から選べます。")
                        .font(.subheadline)
                        .multilineTextAlignment(.center)
                        .foregroundColor(theme.textSecondary)
                        .padding(.top, 56)
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(Array(resolvedTracks.enumerated()), id: \.element.id) { idx, track in
                            let isPlayingThis = player.currentTrack?.id == track.id
                            HStack(spacing: 10) {
                                Image(systemName: isPlayingThis ? "waveform" : "music.note")
                                    .foregroundColor(isPlayingThis ? theme.accent : theme.textSecondary)
                                    .frame(width: 34, height: 34)
                                    .background(theme.bgSurface)
                                    .cornerRadius(8)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(track.name)
                                        .font(.body.weight(isPlayingThis ? .bold : .medium))
                                        .foregroundColor(isPlayingThis ? theme.accent : theme.textPrimary)
                                        .lineLimit(1)
                                    Text(track.formattedSize)
                                        .font(.caption)
                                        .foregroundColor(theme.textSecondary)
                                }

                                Spacer()

                                Button {
                                    moveTrack(in: pl, from: idx, offset: -1)
                                } label: {
                                    Image(systemName: "chevron.up")
                                        .frame(width: 28, height: 32)
                                        .foregroundColor(idx > 0 ? theme.textSecondary : theme.textSecondary.opacity(0.25))
                                }
                                .disabled(idx == 0)
                                .buttonStyle(.plain)

                                Button {
                                    moveTrack(in: pl, from: idx, offset: 1)
                                } label: {
                                    Image(systemName: "chevron.down")
                                        .frame(width: 28, height: 32)
                                        .foregroundColor(idx < resolvedTracks.count - 1 ? theme.textSecondary : theme.textSecondary.opacity(0.25))
                                }
                                .disabled(idx >= resolvedTracks.count - 1)
                                .buttonStyle(.plain)

                                Button {
                                    var nextPaths = resolvedTracks.map { $0.relativePath }
                                    nextPaths.remove(at: idx)
                                    library.updatePlaylistTracks(id: pl.id, trackPaths: nextPaths)
                                } label: {
                                    Image(systemName: "xmark")
                                        .frame(width: 28, height: 32)
                                        .foregroundColor(theme.textSecondary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(isPlayingThis ? theme.bgElevated : theme.bgApp)
                            .cornerRadius(12)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                player.startQueue(tracks: resolvedTracks, startIndex: idx, sourceLabel: pl.name)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 16)
                }
            }
        }
        .alert("再生リスト名を変更", isPresented: $showRenameAlert) {
            TextField("名前", text: $renameText)
            Button("キャンセル", role: .cancel) {}
            Button("変更") {
                library.renamePlaylist(id: pl.id, to: renameText)
            }
        }
        .sheet(isPresented: $showPickTracksSheet) {
            PickTracksForPlaylistSheet(playlist: pl, theme: theme)
        }
    }

    private func moveTrack(in pl: Playlist, from idx: Int, offset: Int) {
        var paths = pl.trackPaths.filter { library.track(for: $0) != nil }
        let target = idx + offset
        guard target >= 0, target < paths.count else { return }
        paths.swapAt(idx, target)
        library.updatePlaylistTracks(id: pl.id, trackPaths: paths)
    }
}

// MARK: - シート：単曲を再生リストへ追加

struct AddTrackToPlaylistSheet: View {
    @EnvironmentObject var library: LibraryManager
    @Environment(\.dismiss) private var dismiss
    let track: TrackItem
    let theme: AppTheme

    @State private var newName: String = ""

    var body: some View {
        NavigationStack {
            List {
                Section("追加する曲") {
                    Text(track.name)
                        .font(.subheadline.bold())
                }
                Section("再生リストを選択") {
                    ForEach(library.playlists) { pl in
                        Button {
                            library.addTrack(track.relativePath, to: pl.id)
                            dismiss()
                        } label: {
                            HStack {
                                Text(pl.name)
                                Spacer()
                                if pl.trackPaths.contains(track.relativePath) {
                                    Image(systemName: "checkmark")
                                        .foregroundColor(theme.accent)
                                }
                            }
                        }
                    }
                }
                Section("新しく作成して追加") {
                    HStack {
                        TextField("新しい再生リスト名", text: $newName)
                        Button("作成") {
                            if let created = library.createPlaylist(name: newName) {
                                library.addTrack(track.relativePath, to: created.id)
                                dismiss()
                            }
                        }
                        .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            .navigationTitle("再生リストに追加")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
            }
        }
        .preferredColorScheme(theme.colorScheme)
    }
}

// MARK: - シート：再生リストに複数曲を選択追加

struct PickTracksForPlaylistSheet: View {
    @EnvironmentObject var library: LibraryManager
    @Environment(\.dismiss) private var dismiss
    let playlist: Playlist
    let theme: AppTheme

    @State private var selectedPaths: Set<String> = []

    var body: some View {
        NavigationStack {
            List(library.allTracks) { track in
                Button {
                    if selectedPaths.contains(track.relativePath) {
                        selectedPaths.remove(track.relativePath)
                    } else {
                        selectedPaths.insert(track.relativePath)
                    }
                } label: {
                    HStack {
                        Image(systemName: selectedPaths.contains(track.relativePath) ? "checkmark.circle.fill" : "circle")
                            .foregroundColor(selectedPaths.contains(track.relativePath) ? theme.accent : theme.textSecondary)
                        Text(track.name)
                            .foregroundColor(theme.textPrimary)
                            .lineLimit(1)
                    }
                }
            }
            .navigationTitle("曲を選択")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let kept = playlist.trackPaths.filter { selectedPaths.contains($0) }
                        let added = library.allTracks
                            .map { $0.relativePath }
                            .filter { selectedPaths.contains($0) && !kept.contains($0) }
                        library.updatePlaylistTracks(id: playlist.id, trackPaths: kept + added)
                        dismiss()
                    }
                }
            }
            .onAppear {
                selectedPaths = Set(playlist.trackPaths)
            }
        }
        .preferredColorScheme(theme.colorScheme)
    }
}

// MARK: - 下部プレイヤードック

struct PlayerDockView: View {
    @EnvironmentObject var player: AudioPlayerManager
    let theme: AppTheme

    @State private var isDraggingSlider: Bool = false
    @State private var dragValue: Double = 0

    var body: some View {
        VStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                Text(player.currentTrack?.name ?? "曲が選択されていません")
                    .font(.subheadline.bold())
                    .foregroundColor(theme.textPrimary)
                    .lineLimit(1)

                Text(subtitleText)
                    .font(.caption2)
                    .foregroundColor(theme.textSecondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 8) {
                Text(formatTime(isDraggingSlider ? dragValue : player.currentTime))
                    .font(.caption2.monospacedDigit())
                    .foregroundColor(theme.textSecondary)
                    .frame(width: 36, alignment: .leading)

                Slider(
                    value: Binding(
                        get: { isDraggingSlider ? dragValue : player.currentTime },
                        set: { dragValue = $0 }
                    ),
                    in: 0...max(player.duration, 1),
                    onEditingChanged: { editing in
                        isDraggingSlider = editing
                        if !editing {
                            player.seek(to: dragValue)
                        }
                    }
                )
                .tint(theme.accent)

                Text(formatTime(player.duration))
                    .font(.caption2.monospacedDigit())
                    .foregroundColor(theme.textSecondary)
                    .frame(width: 36, alignment: .trailing)
            }

            HStack {
                Button {
                    player.toggleShuffle()
                } label: {
                    Image(systemName: "shuffle")
                        .font(.body)
                        .frame(width: 44, height: 44)
                        .foregroundColor(player.isShuffle ? theme.accent : theme.textSecondary)
                }

                Spacer()

                Button {
                    player.previousTrack()
                } label: {
                    Image(systemName: "backward.end.fill")
                        .font(.title3)
                        .frame(width: 44, height: 44)
                        .foregroundColor(theme.textPrimary)
                }

                Spacer()

                Button {
                    player.togglePlayPause()
                } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title2)
                        .frame(width: 52, height: 52)
                        .background(theme.accent)
                        .foregroundColor(theme.accentText)
                        .clipShape(Circle())
                }

                Spacer()

                Button {
                    player.nextTrack(auto: false)
                } label: {
                    Image(systemName: "forward.end.fill")
                        .font(.title3)
                        .frame(width: 44, height: 44)
                        .foregroundColor(theme.textPrimary)
                }

                Spacer()

                Button {
                    player.cycleLoopMode()
                } label: {
                    Image(systemName: player.loopMode == .one ? "repeat.1" : "repeat")
                        .font(.body)
                        .frame(width: 44, height: 44)
                        .foregroundColor(player.loopMode == .off ? theme.textSecondary : theme.accent)
                }
            }
            .padding(.horizontal, 8)
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(theme.bgSurface)
        .overlay(
            Rectangle()
                .frame(height: 0.5)
                .foregroundColor(theme.textSecondary.opacity(0.2)),
            alignment: .top
        )
    }

    private var subtitleText: String {
        guard player.currentTrack != nil else {
            return "フォルダから曲を追加して再生"
        }
        return "\(player.queueSourceLabel) (\(player.currentIndex + 1) / \(player.queue.count))"
    }

    private func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let total = Int(seconds)
        let m = total / 60
        let s = total % 60
        return String(format: "%d:%02d", m, s)
    }
}
