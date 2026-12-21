import BBCHighScores
import Foundation

public struct HighScoreEntry: BBCHighScoreRecord {
    public let score: Int
    public let name: String

    public init(score: Int, name: String) {
        self.score = score
        self.name = name
    }
}

/// Persistent 10-entry high-score table seeded with BBC Chuckie Egg's original
/// "A&F" / 1,000 entries verified from init_highscores (&2815).
public final class HighScores {
    private let store: BBCHighScoreStore<HighScoreEntry>

    public var entries: [HighScoreEntry] { store.entries }
    public var highest: Int { store.highest }

    public init(fileURL: URL? = nil) {
        let resolvedURL = fileURL ?? BBCHighScoreStore<HighScoreEntry>.defaultURL(appFolder: "ChuckieEgg")
        let seed = ChuckieData.defaultHighScores.map { HighScoreEntry(score: $0.score, name: $0.name) }
        self.store = BBCHighScoreStore(
            fileURL: resolvedURL,
            maxEntries: 10,
            defaultHighest: 1000,
            seed: seed
        )
    }

    public func qualifies(_ score: Int) -> Bool {
        store.qualifies(score)
    }

    @discardableResult
    public func insert(score: Int, name: String) -> Int? {
        let finalName = BBCHighScoreStore<HighScoreEntry>.sanitizeName(name, maxLength: 12, fallback: "AAA")
        return store.insert(HighScoreEntry(score: score, name: finalName))
    }
}
