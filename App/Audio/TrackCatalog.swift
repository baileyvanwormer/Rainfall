import CryptoKit
import Foundation

/// One entry in the track manifest (RF-206).
struct Track: Codable, Hashable, Identifiable {
    var id: String
    var title: String
    var artist: String
    var genre: Genre
    var duration: TimeInterval
    /// Path relative to the content base URL, e.g. "tracks/lofi-03.m4a".
    var file: String
    var sha256: String
    var license: String
    /// Part of the starter set shipped in the app bundle.
    var bundled: Bool

    /// e.g. "Late Library · Kōdo" (RF-402)
    var credit: String { "\(title) · \(artist)" }
}

struct TrackManifest: Codable {
    var version: Int
    var tracks: [Track]
}

/// Knows every track and where its audio lives: the app bundle or the download cache (RF-206).
final class TrackCatalog {
    private(set) var manifest: TrackManifest
    let cacheDirectory: URL
    private let bundle: Bundle

    init(bundle: Bundle = .main, fileManager: FileManager = .default) {
        self.bundle = bundle
        let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        cacheDirectory = support.appendingPathComponent("Tracks", isDirectory: true)
        try? fileManager.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        // Downloads are re-fetchable, so keep them out of iCloud backup.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var dir = cacheDirectory
        try? dir.setResourceValues(values)

        let bundled = Self.decode(bundle.url(forResource: "manifest", withExtension: "json"))
        let cached = Self.decode(cacheDirectory.appendingPathComponent("manifest.json"))
        if let cached, cached.version >= (bundled?.version ?? 0) {
            manifest = Self.merge(cached, keepingBundledFrom: bundled)
        } else {
            manifest = bundled ?? TrackManifest(version: 0, tracks: [])
        }
    }

    var rainLoopURL: URL? { bundle.url(forResource: "rain-loop", withExtension: "m4a") }
    var bellURL: URL? { bundle.url(forResource: "bell", withExtension: "m4a") }

    func localURL(for track: Track) -> URL? {
        if track.bundled, let url = bundle.url(forResource: track.id, withExtension: "m4a") {
            return url
        }
        let cached = cachedURL(for: track)
        return FileManager.default.fileExists(atPath: cached.path) ? cached : nil
    }

    /// Tracks that can play right now, offline (RF-206 fallback).
    func playableTracks(for genre: Genre) -> [Track] {
        manifest.tracks.filter { $0.genre == genre && localURL(for: $0) != nil }
    }

    func missingTracks(for genre: Genre) -> [Track] {
        manifest.tracks.filter { $0.genre == genre && localURL(for: $0) == nil }
    }

    func adopt(_ remote: TrackManifest, data: Data) {
        guard remote.version >= manifest.version else { return }
        try? data.write(to: cacheDirectory.appendingPathComponent("manifest.json"), options: .atomic)
        manifest = Self.merge(remote, keepingBundledFrom: manifest)
    }

    /// Stores a downloaded file only if its hash matches the manifest.
    func store(_ data: Data, for track: Track) throws {
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard digest == track.sha256.lowercased() else { throw CocoaError(.fileReadCorruptFile) }
        try data.write(to: cachedURL(for: track), options: .atomic)
    }

    private func cachedURL(for track: Track) -> URL {
        cacheDirectory.appendingPathComponent("\(track.id).m4a")
    }

    private static func decode(_ url: URL?) -> TrackManifest? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(TrackManifest.self, from: data)
    }

    /// A remote manifest can't know what this build bundles, so bundled flags come from the bundle.
    private static func merge(_ manifest: TrackManifest, keepingBundledFrom bundled: TrackManifest?) -> TrackManifest {
        let bundledIDs = Set(bundled?.tracks.filter(\.bundled).map(\.id) ?? [])
        var merged = manifest
        merged.tracks = manifest.tracks.map { track in
            var track = track
            track.bundled = bundledIDs.contains(track.id)
            return track
        }
        return merged
    }
}

/// RF-201: shuffled, back to back, never the same track twice in a row.
struct ShuffleQueue {
    let genre: Genre
    private(set) var tracks: [Track]
    private var bag: [Track] = []
    private(set) var last: Track?

    init(genre: Genre, tracks: [Track]) {
        self.genre = genre
        self.tracks = tracks
    }

    mutating func next() -> Track? {
        guard !tracks.isEmpty else { return nil }
        if bag.isEmpty {
            bag = tracks.shuffled()
            if bag.count > 1, bag.first == last {
                bag.swapAt(0, bag.count - 1)
            }
        }
        let track = bag.removeFirst()
        last = track
        return track
    }

    /// Picks up newly downloaded tracks without restarting the rotation.
    mutating func update(tracks newTracks: [Track]) {
        let added = newTracks.filter { !tracks.contains($0) }
        tracks = newTracks
        bag.append(contentsOf: added.shuffled())
    }
}
