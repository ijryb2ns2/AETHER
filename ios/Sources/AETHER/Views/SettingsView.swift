// SettingsView.swift — AETHER account connections and iPad settings.
// GPL-3.0 — AETHER.

import SwiftUI
import UIKit

struct SettingsView: View {
    @EnvironmentObject private var youtube: YouTubeMusicAccount
    @State private var showConnectionSheet = false
    var sidebarExpanded = true
    var onToggleSidebar: () -> Void = {}


    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Ink.black
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        HStack(alignment: .center) {
                            Text("Settings")
                                .font(AETHERFont.monument(56))
                                .foregroundStyle(.white)
                            Spacer()
                            SidebarToggleButton(expanded: sidebarExpanded, action: onToggleSidebar)
                        }
                        .padding(.top, 24)

                        VStack(alignment: .leading, spacing: 16) {
                            Text("Connections")
                                .font(AETHERFont.display(28))
                                .foregroundStyle(.white)
                            accountCard
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Text("About this connection")
                                .font(AETHERFont.display(22))
                                .foregroundStyle(.white)
                            Text("AETHER uses Google sign-in and the official YouTube Data API to show account playlist information. It does not retrieve, download, or play audio. Open a playlist in the official YouTube Music app to listen there.")
                                .font(AETHERFont.meta(14))
                                .foregroundStyle(Ink.grey)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.top, 4)
                    }
                    .frame(maxWidth: min(geometry.size.width - 2 * Ink.edgePadding, 900), alignment: .leading)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, Ink.edgePadding)
                    .padding(.bottom, 120)
                }
            }
        }
        .background(Ink.black)
        .task { await youtube.restoreSession() }
        .sheet(isPresented: $showConnectionSheet) {
            YouTubeConnectionSheet()
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(Ink.black)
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
                    Text(youtube.isConnected
                         ? (youtube.accountEmail ?? "Google account connected")
                         : (youtube.isConfigured ? "Connect to view your playlists" : "Google OAuth setup required"))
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

            if !youtube.isConfigured {
                Text("To enable sign-in, configure a Google OAuth iOS client ID and matching reversed URL scheme in the app's Xcode build settings. No password or client secret belongs in this app or repository.")
                    .font(AETHERFont.meta(12))
                    .foregroundStyle(Ink.grey)
                    .fixedSize(horizontal: false, vertical: true)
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
                        Label("Connect Google account", systemImage: "person.crop.circle.badge.checkmark")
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
                Text("YOUR PLAYLISTS")
                    .font(AETHERFont.micro(10))
                    .tracking(1.6)
                    .foregroundStyle(Ink.dim)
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
                            Text("\(playlist.itemCount) videos · \(playlist.subtitle)")
                                .font(AETHERFont.meta(11)).foregroundStyle(Ink.grey).lineLimit(1)
                        }
                        Spacer(minLength: 2)
                        Image(systemName: youtube.selectedPlaylistID == playlist.id ? "chevron.up" : "chevron.down")
                            .foregroundStyle(Ink.grey)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Button { youtube.openInYouTubeMusic(playlist) } label: {
                    Image(systemName: "arrow.up.right.square").foregroundStyle(Ink.grey).frame(width: 40, height: 48)
                }
                .buttonStyle(.plain).accessibilityLabel("Open playlist in YouTube Music")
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
                        Button { youtube.openInYouTubeMusic(video) } label: {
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
                    }
                }
            }
        }
        .padding(8)
        .background(Ink.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 12))
    }

    private static var activeWindow: UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)
    }
}

private struct YouTubeConnectionSheet: View {
    @EnvironmentObject private var youtube: YouTubeMusicAccount
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 20) {
            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .font(AETHERFont.meta(14))
                    .foregroundStyle(Ink.grey)
            }
            Image(systemName: "play.rectangle.fill")
                .font(.system(size: 36))
                .foregroundStyle(.white)
                .padding(.top, 4)
            Text("Connect YouTube Music")
                .font(AETHERFont.display(30))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
            Text("Sign in securely with Google to read your YouTube playlist metadata. AETHER never sees or stores your Google password, and playback stays in the official YouTube Music app.")
                .font(AETHERFont.meta(14))
                .foregroundStyle(Ink.grey)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            if !youtube.isConfigured {
                Label("App OAuth setup is still required", systemImage: "info.circle")
                    .font(AETHERFont.meta(12))
                    .foregroundStyle(Ink.signal)
                    .multilineTextAlignment(.center)
            }
            if let message = youtube.errorMessage {
                Text(message)
                    .font(AETHERFont.meta(12))
                    .foregroundStyle(Ink.signal)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button {
                guard let window = Self.activeWindow else { return }
                Task { await youtube.connect(from: window) }
            } label: {
                Label(youtube.isLoading ? "Opening secure sign-in…" : "Continue with Google",
                      systemImage: "person.crop.circle.badge.checkmark")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.white)
            .foregroundStyle(.black)
            .disabled(youtube.isLoading)

            Link(destination: URL(string: "https://music.youtube.com")!) {
                Text("Open the official YouTube Music app")
                    .font(AETHERFont.meta(12))
                    .foregroundStyle(Ink.grey)
                    .underline()
            }
            Spacer(minLength: 0)
        }
        .padding(28)
        .frame(maxWidth: 520, maxHeight: .infinity)
        .frame(maxWidth: .infinity)
        .background(Ink.black.ignoresSafeArea())
        .onChange(of: youtube.isConnected) { _, connected in
            if connected { dismiss() }
        }
    }

    private static var activeWindow: UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)
    }
}
