import SwiftUI

/// Shared by the feed and album pages. A character and its work can share a name.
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
        var characterNames = Set<String>()
        var workIDs = Set<Int>()

        func normalized(_ name: String) -> String {
            name.drop(while: { $0 == "#" || $0.isWhitespace })
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        for character in characters {
            let name = normalized(character.name)
            if !name.isEmpty, characterNames.insert(name).inserted {
                result.append(FeedTag(title: "#" + name, destination: .character(character.id)))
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
