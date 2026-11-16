import GameCore

extension MatchRecord {
    var archerySubtitle: String {
        let seed = moveLog.flatMap { try? MoveLog<Archery>.decoded(from: $0) }?.state.seed
        let title: String
        if let seed { title = ArcheryVenue.resolve(seed: seed, selected: archeryVenue).title }
        else { title = ArcheryVenue(rawValue: archeryVenue ?? "")?.title ?? "무작위" }
        return "\(mode.title) · \(title)"
    }
}
