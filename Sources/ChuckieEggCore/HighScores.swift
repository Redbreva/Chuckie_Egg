import Foundation

public struct HighScoreEntry: Codable, Equatable, Sendable {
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
    public private(set) var entries: [HighScoreEntry]
    private let fileURL: URL

    public var highest: Int { entries.first?.score ?? 1000 }

    public init(fileURL: URL? = nil) {
        if let url = fileURL {
            self.fileURL = url
        } else {
            let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
                .appendingPathComponent("ChuckieEgg", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            self.fileURL = dir.appendingPathComponent("highscores.json")
        }
        if let data = try? Data(contentsOf: self.fileURL),
           let decoded = try? JSONDecoder().decode([HighScoreEntry].self, from: data),
           !decoded.isEmpty {
            self.entries = Array(decoded.prefix(10))
        } else {
            self.entries = ChuckieData.defaultHighScores.map { HighScoreEntry(score: $0.score, name: $0.name) }
        }
    }

    public func qualifies(_ score: Int) -> Bool {
        guard score > 0 else { return false }
        if entries.count < 10 { return true }
        return score > (entries.last?.score ?? 0)
    }

    @discardableResult
    public func insert(score: Int, name: String) -> Int? {
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = cleaned.isEmpty ? "AAA" : String(cleaned.prefix(12))
        entries.append(HighScoreEntry(score: score, name: finalName))
        entries.sort { $0.score > $1.score }
        if entries.count > 10 { entries = Array(entries.prefix(10)) }
        save()
        return entries.firstIndex { $0.score == score && $0.name == finalName }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(entries) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}
