//
//  PlaybackController.swift
//  Winamp23
//
//  Coordinates the AudioPlayer and the Playlist: it decides what to load when
//  the user hits prev/next/eject or a track ends, so transport is playlist-
//  aware while the AudioPlayer stays a pure single-file engine.
//

import Foundation
import Observation

@MainActor
@Observable
final class PlaybackController {
    let player: AudioPlayer
    let playlist: Playlist

    init(player: AudioPlayer, playlist: Playlist) {
        self.player = player
        self.playlist = playlist
        player.onTrackFinished = { [weak self] in self?.playNext(auto: true) }
    }

    /// Appends files and starts playing the first newly added one.
    func openAndPlay(urls: [URL]) {
        guard !urls.isEmpty else { return }
        let firstNew = playlist.tracks.count
        playlist.add(urls: urls)
        play(at: firstNew)
    }

    func play(at index: Int) {
        guard playlist.tracks.indices.contains(index) else { return }
        playlist.currentIndex = index
        let track = playlist.tracks[index]
        player.load(url: track.url)
        playlist.setDuration(player.duration, for: track.id)
        player.play()
    }

    /// Advances to the next track. `auto` (end-of-track) stops at the list end
    /// when repeat is off; a manual press simply does nothing there.
    func playNext(auto: Bool = false) {
        guard let next = playlist.nextIndex(shuffle: player.shuffleEnabled,
                                            repeatAll: player.repeatEnabled) else {
            if auto { player.stop() }
            return
        }
        play(at: next)
    }

    func playPrevious() {
        guard let prev = playlist.previousIndex(shuffle: player.shuffleEnabled,
                                                repeatAll: player.repeatEnabled) else { return }
        play(at: prev)
    }
}
