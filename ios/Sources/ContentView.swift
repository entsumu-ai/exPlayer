import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject var library: LibraryManager
    @EnvironmentObject var player: AudioPlayerManager

    @AppStorage("explayer_ios_theme") private var savedThemeRaw: String = AppTheme.darkMono.rawValue

    private var theme: AppTheme {
        AppTheme(rawValue: savedThemeRaw) ?? .darkMono
    }

    var body: some View {
        VStack(spacing: 0) {
            // ヘッダー
            headerBar

            // メインコンテンツ（フォルダ一覧）
            FolderBrowserView(theme: theme)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            // 下部プレイヤードック
            PlayerDockView(theme: theme)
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

            Menu {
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
