// SettingsView.swift — AETHER account connections and iPad settings.
// GPL-3.0 — AETHER.

import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var youtube: YouTubeMusicAccount
    @EnvironmentObject private var player: FakePlayer
    @EnvironmentObject private var router: MusicRouter
    @ObservedObject private var stats = ListeningStats.shared
    @ObservedObject private var device = DeviceLibrary.shared
    @ObservedObject private var transfer = PlaylistTransfer.shared
    @ObservedObject private var eq = EQStore.shared
    @State private var shareFile: PlaylistTransfer.ShareFile?
    @State private var showTransferImporter = false
    @State private var showConnectionSheet = false
    @State private var showCreatePlaylist = false
    @State private var newPlaylistTitle = ""
    @State private var playlistToRename: YouTubePlaylist?
    @State private var playlistToDelete: YouTubePlaylist?
    @State private var editedPlaylistTitle = ""
    var sidebarExpanded = true
    var onToggleSidebar: () -> Void = {}
    var onOpenNowPlaying: () -> Void = {}
    var showsSidebarToggle = true
    var bottomClearance: CGFloat = 120

    var body: some View {
        GeometryReader { geometry in
            let compact = geometry.size.width < 500
            ZStack {
                Ink.black
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        HStack(alignment: .center) {
                            Text("Settings")
                                .font(AETHERFont.monument(compact ? 54 : 64))
                                .foregroundStyle(.white)
                            Spacer()
                            if showsSidebarToggle {
                                SidebarToggleButton(expanded: sidebarExpanded, action: onToggleSidebar)
                            }
                        }
                        .padding(.top, compact ? 12 : 24)

                        VStack(alignment: .leading, spacing: 16) {
                            Text("Connections")
                                .font(AETHERFont.display(28))
                                .foregroundStyle(.white)
                            accountCard
                        }

                        listeningCard

                        transferCard

                        equaliserCard

                        PlaybackPreferencesView()

                        VStack(alignment: .leading, spacing: 8) {
                            Text("About this connection")
                                .font(AETHERFont.display(22))
                                .foregroundStyle(.white)
                            Text("AETHER signs in to YouTube Music with the session Google’s sign-in page leaves behind (kept in the device Keychain), reads your home, playlists and search, and plays songs directly in AETHER. Signing in is optional: the demo library works without an account.")
                                .font(AETHERFont.meta(14))
                                .foregroundStyle(Ink.grey)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.top, 4)
                    }
                    .frame(maxWidth: min(geometry.size.width - 2 * Ink.edgePadding, 900), alignment: .leading)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, Ink.edgePadding)
                    .padding(.bottom, bottomClearance)
                }
            }
        }
        .background(Ink.black)
        .task { await youtube.restoreSession() }
        .task { await youtube.refreshPlaylists() }
        .sheet(item: $shareFile) { file in
            ShareSheet(url: file.url)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .fileImporter(
            isPresented: $showTransferImporter,
            allowedContentTypes: Self.transferTypes,
            allowsMultipleSelection: false) { result in
                if case .success(let urls) = result, let url = urls.first {
                    importPlaylistFile(url)
                }
            }
        .sheet(isPresented: $showConnectionSheet) {
            YouTubeMusicSignInView()
                .environmentObject(youtube)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationBackground(Ink.black)
        }
        .alert("Create playlist", isPresented: $showCreatePlaylist) {
            TextField("Playlist name", text: $newPlaylistTitle)
            Button("Create") {
                let title = newPlaylistTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !title.isEmpty else { return }
                Task { await youtube.createPlaylist(title: title) }
                newPlaylistTitle = ""
            }
            Button("Cancel", role: .cancel) { newPlaylistTitle = "" }
        } message: { Text("A private playlist will be created in your YouTube Music account.") }
        .alert("Rename playlist", isPresented: Binding(get: { playlistToRename != nil }, set: { if !$0 { playlistToRename = nil } })) {
            TextField("Playlist name", text: $editedPlaylistTitle)
            Button("Save") {
                if let playlist = playlistToRename {
                    let title = editedPlaylistTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !title.isEmpty { Task { await youtube.renamePlaylist(playlist, title: title) } }
                }
                playlistToRename = nil
            }
            Button("Cancel", role: .cancel) { playlistToRename = nil }
        }
        .alert("Delete playlist?", isPresented: Binding(get: { playlistToDelete != nil }, set: { if !$0 { playlistToDelete = nil } })) {
            Button("Delete", role: .destructive) {
                if let playlist = playlistToDelete { Task { await youtube.deletePlaylist(playlist) } }
                playlistToDelete = nil
            }
            Button("Cancel", role: .cancel) { playlistToDelete = nil }
        } message: { Text("This removes the playlist from your YouTube Music account.") }
    }

    /// The equaliser: the seven tunings Android ships, drawn from the same filter arithmetic the
    /// engine is given. It shapes songs already on the phone — files, not the streaming player.
    @ViewBuilder
    private var equaliserCard: some View {
        let profile = eq.profile
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text("Equaliser")
                    .font(AETHERFont.display(28))
                    .foregroundStyle(.white)
                Spacer()
                Toggle("", isOn: Binding(
                    get: { eq.isEnabled },
                    set: { on in
                        eq.setEnabled(on)
                        player.equaliserChanged()
                    }))
                    .labelsHidden()
                    .tint(Ink.signal)
            }

            Text(eq.isEnabled
                 ? "Shaping songs already on this phone — kept songs and files you imported."
                 : "Off. Turn it on to shape songs on this phone; streaming songs play as the service sends them.")
                .font(AETHERFont.meta(12))
                .foregroundStyle(Ink.grey)
                .fixedSize(horizontal: false, vertical: true)

            EqualiserCurve(filters: profile.filters)
                .frame(height: 92)
                .opacity(eq.isEnabled ? 1 : 0.4)

            Text(profile.name.uppercased())
                .font(AETHERFont.label(9)).tracking(1.4)
                .foregroundStyle(.white)
            if let detail = profile.detail {
                Text(detail)
                    .font(AETHERFont.meta(11))
                    .foregroundStyle(Ink.dim)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(EQTunings.all) { tuning in
                        Button {
                            eq.choose(tuning)
                            player.equaliserChanged()
                        } label: {
                            Text(tuning.name)
                                .font(AETHERFont.label(9)).tracking(1.1)
                                .foregroundStyle(tuning.id == profile.id ? Ink.black : .white)
                                .padding(.horizontal, 14).frame(height: 34)
                                .background(tuning.id == profile.id ? AnyShapeStyle(.white) : AnyShapeStyle(Ink.coal),
                                            in: Capsule())
                                .overlay(Capsule().stroke(Ink.hairline, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .disabled(!eq.isEnabled)
                        .opacity(eq.isEnabled ? 1 : 0.5)
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Ink.coal.opacity(0.55), in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Ink.hairline, lineWidth: 1))
    }

    /// Android's listening statistics, kept on this phone: what was played and who by.
    @ViewBuilder
    private var listeningCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text("Listening")
                    .font(AETHERFont.display(28))
                    .foregroundStyle(.white)
                Spacer()
                Button("Reset") { stats.reset() }
                    .font(AETHERFont.label(9)).tracking(1.2)
                    .foregroundStyle(Ink.grey)
                    .buttonStyle(.plain)
                    .accessibilityLabel("Reset listening statistics")
            }

            HStack(spacing: 26) {
                statBlock("\(stats.songsPlayed)", "songs played")
                statBlock("\(stats.minutesListened)", "minutes")
                statBlock("\(Int(stats.secondsToday / 60))", "minutes today")
                statBlock("\(device.kept.count + device.imported.count)", "on this phone")
            }

            if !stats.topArtists().isEmpty {
                Rectangle().fill(Ink.hairline).frame(height: 1)
                VStack(alignment: .leading, spacing: 8) {
                    Strapline(text: "Most heard")
                    ForEach(stats.topArtists()) { entry in
                        HStack(spacing: 10) {
                            Text(entry.name)
                                .font(AETHERFont.body(14))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            Text("\(Int(entry.tally.seconds / 60)) min")
                                .font(AETHERFont.micro(9))
                                .foregroundStyle(Ink.grey)
                        }
                    }
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Ink.coal.opacity(0.55), in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Ink.hairline, lineWidth: 1))
    }

    private func statBlock(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(AETHERFont.display(26)).foregroundStyle(.white)
            Text(label.uppercased()).font(AETHERFont.label(8)).tracking(1.2).foregroundStyle(Ink.dim)
        }
    }

    /// Android's transfer panes: collections out as M3U8 or CSV, playlist files back in.
    @ViewBuilder
    private var transferCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Transfer")
                .font(AETHERFont.display(28))
                .foregroundStyle(.white)
            Text("Take a playlist out of AETHER as a file another player can read, or bring a playlist file in and let AETHER find its songs in YouTube Music.")
                .font(AETHERFont.meta(13))
                .foregroundStyle(Ink.grey)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                Menu {
                    if youtube.playlists.isEmpty {
                        Text("Connect YouTube Music to export its playlists.")
                    }
                    ForEach(youtube.playlists) { playlist in
                        Menu(playlist.title) {
                            Button("M3U8") { export(playlist, format: .m3u8) }
                            Button("CSV") { export(playlist, format: .csv) }
                        }
                    }
                } label: {
                    Label("Export a playlist", systemImage: "square.and.arrow.up")
                        .font(AETHERFont.label(9)).tracking(1.1)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14).frame(height: 36)
                        .background(Ink.coal, in: Capsule())
                        .overlay(Capsule().stroke(Ink.hairline, lineWidth: 1))
                }
                .buttonStyle(.plain)

                Button { showTransferImporter = true } label: {
                    Label("Import a playlist file", systemImage: "square.and.arrow.down")
                        .font(AETHERFont.label(9)).tracking(1.1)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14).frame(height: 36)
                        .background(Ink.coal, in: Capsule())
                        .overlay(Capsule().stroke(Ink.hairline, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(transfer.isBusy)
            }

            if transfer.isBusy {
                HStack(spacing: 8) {
                    ProgressView().tint(.white).scaleEffect(0.7)
                    Text("Finding the songs…").font(AETHERFont.meta(12)).foregroundStyle(Ink.grey)
                }
            } else if let message = transfer.message {
                Text(message)
                    .font(AETHERFont.meta(12))
                    .foregroundStyle(Ink.grey)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Ink.coal.opacity(0.55), in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Ink.hairline, lineWidth: 1))
    }

    /// What the system picker offers: the three text shapes a playlist file comes in.
    private static var transferTypes: [UTType] {
        var types: [UTType] = [.commaSeparatedText, .plainText]
        for suffix in ["m3u", "m3u8"] {
            if let type = UTType(filenameExtension: suffix) { types.append(type) }
        }
        return types
    }

    private func export(_ playlist: YouTubePlaylist, format: PlaylistText.Format) {
        Task {
            switch await youtube.playlistPage(id: playlist.id) {
            case .loaded(let page):
                shareFile = transfer.write(tracks: page.tracks.compactMap(\.track),
                                           name: page.title, format: format)
            case .failed:
                break
            }
        }
    }

    private func importPlaylistFile(_ url: URL) {
        Task {
            let songs = await transfer.importFile(url, account: youtube,
                                                  name: url.deletingPathExtension().lastPathComponent)
            guard let first = songs.first else { return }
            onOpenNowPlaying()
            await player.playYouTube(first, queue: songs)
        }
    }

    @ViewBuilder
    private var accountCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Image(systemName: "play.rectangle.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(Ink.coal, in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 4) {
                    Text("YouTube Music")
                        .font(AETHERFont.body(18))
                        .foregroundStyle(.white)
                    Text(youtube.isConnected ? "YouTube Music connected" : "Sign in to sync your library")
                        .font(AETHERFont.meta(12))
                        .foregroundStyle(Ink.grey)
                        .lineLimit(2)
                }
                Spacer(minLength: 8)
                if youtube.isConnected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Ink.signal)
                        .accessibilityLabel("Connected")
                }
            }


            HStack(spacing: 12) {
                if youtube.isConnected {
                    Button {
                        Task { await youtube.refreshPlaylists() }
                    } label: {
                        Label("Refresh playlists", systemImage: "arrow.clockwise")
                    }
                    .disabled(youtube.isLoading)

                    Button(role: .destructive) {
                        youtube.disconnect()
                    } label: {
                        Label("Disconnect", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                } else {
                    Button { showConnectionSheet = true } label: {
                        Label("Sign in to YouTube Music", systemImage: "person.crop.circle.badge.checkmark")
                    }
                }
                if youtube.isLoading { ProgressView().tint(.white) }
            }
            .buttonStyle(.bordered)
            .tint(.white)

            if let message = youtube.errorMessage {
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(AETHERFont.meta(12))
                    .foregroundStyle(Ink.signal)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !youtube.playlists.isEmpty {
                Rectangle().fill(Ink.hairline).frame(height: 1)
                HStack {
                    Text("YOUR PLAYLISTS")
                        .font(AETHERFont.micro(10))
                        .tracking(1.6)
                        .foregroundStyle(Ink.dim)
                    Spacer()
                    Button { showCreatePlaylist = true } label: {
                        Label("New", systemImage: "plus")
                            .font(AETHERFont.meta(11)).foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                }
                LazyVStack(spacing: 8) {
                    ForEach(youtube.playlists) { playlist in
                        playlistRow(playlist)
                    }
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Ink.coal.opacity(0.55), in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Ink.hairline, lineWidth: 1))
    }

    private func playlistRow(_ playlist: YouTubePlaylist) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button { Task { await youtube.togglePlaylist(playlist) } } label: {
                    HStack(spacing: 10) {
                        AsyncImage(url: playlist.artworkURL) { $0.resizable().scaledToFill() } placeholder: {
                            RoundedRectangle(cornerRadius: 8).fill(Ink.coal)
                                .overlay(Image(systemName: "music.note.list").foregroundStyle(Ink.grey))
                        }
                        .frame(width: 52, height: 52).clipShape(RoundedRectangle(cornerRadius: 8))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(playlist.title).font(AETHERFont.body(15)).foregroundStyle(.white).lineLimit(1)
                            Text("\(playlist.itemCount ?? 0) videos · \(playlist.subtitle)")
                                .font(AETHERFont.meta(11)).foregroundStyle(Ink.grey).lineLimit(1)
                        }
                        Spacer(minLength: 2)
                        Image(systemName: youtube.selectedPlaylistID == playlist.id ? "chevron.up" : "chevron.down")
                            .foregroundStyle(Ink.grey)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                // The playlist's own page: art, Play, and every song with its menu.
                Button { router.open(.playlist(id: playlist.id)) } label: {
                    Image(systemName: "arrow.up.right.square")
                        .font(.system(size: 15))
                        .foregroundStyle(Ink.grey)
                        .frame(width: 34, height: 52)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open \(playlist.title)")
            }

            if youtube.selectedPlaylistID == playlist.id {
                if youtube.loadingPlaylistIDs.contains(playlist.id) {
                    ProgressView("Loading playlist…").tint(.white).frame(maxWidth: .infinity, alignment: .leading)
                } else if let message = youtube.playlistErrors[playlist.id] {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(message).font(AETHERFont.meta(11)).foregroundStyle(Ink.signal)
                        Button("Try again") { Task { await youtube.loadPlaylist(playlist) } }
                            .font(AETHERFont.meta(12)).tint(.white)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    ForEach(youtube.videosByPlaylist[playlist.id] ?? []) { video in
                        Button {
                            Task {
                                onOpenNowPlaying()
                                await player.playYouTube(video, queue: youtube.videosByPlaylist[playlist.id] ?? [video])
                            }
                        } label: {
                            HStack(spacing: 10) {
                                AsyncImage(url: video.artworkURL) { $0.resizable().scaledToFill() } placeholder: {
                                    RoundedRectangle(cornerRadius: 6).fill(Ink.coal)
                                        .overlay(Image(systemName: "music.note").foregroundStyle(Ink.grey))
                                }
                                .frame(width: 44, height: 44).clipShape(RoundedRectangle(cornerRadius: 6))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(video.title).font(AETHERFont.body(13)).foregroundStyle(.white).lineLimit(2)
                                    Text(video.channelTitle).font(AETHERFont.meta(10)).foregroundStyle(Ink.grey).lineLimit(1)
                                }
                                Spacer(minLength: 2)
                                Image(systemName: "arrow.up.right").font(.system(size: 11)).foregroundStyle(Ink.dim)
                            }
                            .padding(.vertical, 4).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            if video.playlistEntryID != nil {
                                Button("Remove from playlist", systemImage: "trash", role: .destructive) {
                                    Task { await youtube.remove(video, from: playlist) }
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(8)
        .background(Ink.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 12))
        .contextMenu {
            Button("Rename playlist", systemImage: "pencil") {
                editedPlaylistTitle = playlist.title
                playlistToRename = playlist
            }
            Button("Delete playlist", systemImage: "trash", role: .destructive) {
                playlistToDelete = playlist
            }
        }
    }

}
