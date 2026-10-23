import Foundation

/// Fetches the remote manifest and prefetches tracks from CloudFront (RF-206).
///
/// Runs only on Home, never mid-session, and fails silently: if the network is down the
/// catalog simply keeps using cached and bundled tracks (RF-408).
@MainActor
final class TrackDownloader {
    static let prefetchPerGenre = 3

    private let catalog: TrackCatalog
    private let baseURL: URL?
    private let session: URLSession
    private var isRunning = false

    init(catalog: TrackCatalog, baseURL: URL? = TrackDownloader.configuredBaseURL) {
        self.catalog = catalog
        self.baseURL = baseURL
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.waitsForConnectivity = false
        session = URLSession(configuration: config)
    }

    /// RFContentBaseURL in Info.plist, set from the RF_CONTENT_BASE_URL build setting.
    nonisolated static var configuredBaseURL: URL? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "RFContentBaseURL") as? String,
              !raw.isEmpty, let url = URL(string: raw) else { return nil }
        return url
    }

    /// - Parameters:
    ///   - preferred: the genre the user has picked, fetched first.
    ///   - shouldContinue: checked before every download so a session start stops the work.
    func refresh(preferred: Genre, shouldContinue: @escaping () -> Bool) async {
        guard let baseURL, !isRunning, shouldContinue() else { return }
        isRunning = true
        defer { isRunning = false }

        if let (data, response) = try? await session.data(from: baseURL.appendingPathComponent("manifest.json")),
           (response as? HTTPURLResponse)?.statusCode == 200,
           let manifest = try? JSONDecoder().decode(TrackManifest.self, from: data) {
            catalog.adopt(manifest, data: data)
        }

        let order = [preferred] + Genre.allCases.filter { $0 != preferred }
        for genre in order {
            for track in catalog.missingTracks(for: genre).prefix(Self.prefetchPerGenre) {
                guard shouldContinue() else { return }
                guard let (data, response) = try? await session.data(from: baseURL.appendingPathComponent(track.file)),
                      (response as? HTTPURLResponse)?.statusCode == 200 else { continue }
                try? catalog.store(data, for: track)
            }
        }
    }
}
