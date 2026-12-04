//
//  Playlist.swift
//  Winamp23
//
//  Observable ordered list of tracks plus the current/selected state the
//  playlist editor and the PlaybackController act on. Pure model: it computes
//  the next/previous index (honoring shuffle/repeat) but does not touch audio.
//

import Foundation
import Observation

@MainActor
@Observable
final class Playlist {
    struct Track: Identifiable, Hashable {
        let id = UUID()
        let url: URL
        var title: String
        var duration: TimeInterval?
    }

    private(set) var tracks: [Track] = []
    /// Index of the track currently loaded for playback, if any.
    var currentIndex: Int?
    /// Editor selection (track ids).
    var selection: Set<Track.ID> = []

    var currentTrack: Track? {
        guard let i = currentIndex, tracks.indices.contains(i) else { return nil }
        return tracks[i]
    }

    func add(urls: [URL]) {
        for url in urls {
            tracks.append(Track(url: url,
                                title: url.deletingPathExtension().lastPathComponent,
                                duration: nil))
        }
    }

    func removeAll() {
        tracks.removeAll()
        currentIndex = nil
        selection.removeAll()
    }

    func removeSelected() {
        guard !selection.isEmpty else { return }
        let keepCurrentID = currentTrack?.id
        tracks.removeAll { selection.contains($0.id) }
        selection.removeAll()
        currentIndex = keepCurrentID.flatMap { id in tracks.firstIndex { $0.id == id } }
    }

    func setDuration(_ duration: TimeInterval, for id: Track.ID) {
        guard let i = tracks.firstIndex(where: { $0.id == id }) else { return }
        tracks[i].duration = duration
    }

    // MARK: - Selection / editing

    func selectAll() { selection = Set(tracks.map(\.id)) }
    func selectNone() { selection.removeAll() }
    func invertSelection() { selection = Set(tracks.map(\.id)).subtracting(selection) }

    /// Removes everything that isn't selected.
    func crop() {
        guard !selection.isEmpty else { return }
        let keepCurrentID = currentTrack?.id
        tracks.removeAll { !selection.contains($0.id) }
        selection.removeAll()
        currentIndex = keepCurrentID.flatMap { id in tracks.firstIndex { $0.id == id } }
    }

    func sortByTitle() {
        let keepCurrentID = currentTrack?.id
        tracks.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        currentIndex = keepCurrentID.flatMap { id in tracks.firstIndex { $0.id == id } }
    }

    // MARK: - M3U

    /// Serializes the playlist as an extended M3U document.
    func exportM3U() -> String {
        var lines = ["#EXTM3U"]
        for track in tracks {
            let seconds = track.duration.map { Int($0.rounded()) } ?? -1
            lines.append("#EXTINF:\(seconds),\(track.title)")
            lines.append(track.url.path)
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Appends tracks parsed from an M3U file (absolute paths or paths relative
    /// to the playlist file's folder).
    func importM3U(_ text: String, relativeTo base: URL) {
        let folder = base.deletingLastPathComponent()
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            let url = line.hasPrefix("/")
                ? URL(fileURLWithPath: line)
                : folder.appendingPathComponent(line)
            add(urls: [url])
        }
    }

    func nextIndex(shuffle: Bool, repeatAll: Bool) -> Int? {
        guard !tracks.isEmpty else { return nil }
        if shuffle { return tracks.indices.randomElement() }
        guard let cur = currentIndex else { return 0 }
        if cur + 1 < tracks.count { return cur + 1 }
        return repeatAll ? 0 : nil
    }

    func previousIndex(shuffle: Bool, repeatAll: Bool) -> Int? {
        guard !tracks.isEmpty else { return nil }
        if shuffle { return tracks.indices.randomElement() }
        guard let cur = currentIndex else { return 0 }
        if cur - 1 >= 0 { return cur - 1 }
        return repeatAll ? tracks.count - 1 : nil
    }
}
