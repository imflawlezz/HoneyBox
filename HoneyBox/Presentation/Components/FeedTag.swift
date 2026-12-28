import SwiftUI

/// A character and its work can share a name, so deduplicate by destination.
struct FeedTag: Identifiable, Equatable {
    enum Destination: Hashable {
        case character(Int)
        case work(Int)

        @ViewBuilder
        func view(in env: AppEnvironment) -> some View {
            switch self {
            case .character(let id): CharacterDetailView(env: env, characterId: id)
            case .work(let id): WorkDetailView(env: env, workId: id)
            }
        }
    }

    let title: String
    let destination: Destination
    var id: Destination { destination }

    static func tags(for characters: [CharacterSummary]) -> [FeedTag] {
        var result: [FeedTag] = []
        var characterIDs = Set<Int>()
        var workIDs = Set<Int>()

        func normalized(_ name: String) -> String {
            name.drop(while: { $0 == "#" || $0.isWhitespace })
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        var names: [String: Set<Int>] = [:]
        for character in characters {
            names[normalized(character.name), default: []].insert(character.id)
        }
        for character in characters {
            let name = normalized(character.name)
            if !name.isEmpty, characterIDs.insert(character.id).inserted {
                let ambiguous = (names[name]?.count ?? 0) > 1
                let workName = character.work.map { normalized($0.name) } ?? ""
                let suffix = ambiguous && !workName.isEmpty ? " · " + workName : ""
                result.append(FeedTag(title: "#" + name + suffix, destination: .character(character.id)))
            }
            if let work = character.work {
                let title = normalized(work.name)
                if !title.isEmpty, workIDs.insert(work.id).inserted {
                    result.append(FeedTag(title: "#" + title, destination: .work(work.id)))
                }
            }
        }
        return result
    }
}
