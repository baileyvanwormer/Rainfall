import AVFoundation
import XCTest
@testable import Rainfall

/// The v1 music bundled in the app (RF-201, RF-206).
final class MusicCatalogTests: XCTestCase {
    func testEveryGenreHasBundledTracks() {
        let catalog = TrackCatalog(bundle: .main)
        let expected: [Genre: Int] = [.lofi: 5, .jazz: 5, .piano: 4, .ambient: 4]
        for genre in Genre.allCases {
            XCTAssertEqual(catalog.playableTracks(for: genre).count, expected[genre], genre.rawValue)
        }
    }

    /// The engine skips any track whose format differs from the rain loop's, so every track must match it.
    func testEveryTrackMatchesTheEngineFormat() throws {
        let catalog = TrackCatalog(bundle: .main)
        let rain = try AVAudioFile(forReading: XCTUnwrap(catalog.rainLoopURL)).processingFormat
        for track in catalog.manifest.tracks {
            let url = try XCTUnwrap(catalog.localURL(for: track), track.id)
            let format = try AVAudioFile(forReading: url).processingFormat
            XCTAssertEqual(format.sampleRate, rain.sampleRate, track.id)
            XCTAssertEqual(format.channelCount, rain.channelCount, track.id)
        }
    }
}
