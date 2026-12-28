import SwiftUI

protocol LibraryChoice: CaseIterable, Identifiable, Hashable {
    var title: String { get }
    var systemImage: String { get }
}

extension AuthorSortOption: LibraryChoice {}
extension AlbumSortOption: LibraryChoice {}

struct LibraryMenu<Choice: LibraryChoice>: View {
    let title: String
    @Binding var selection: Choice
    var icon: String?

    var body: some View {
        Menu {
            Picker(title, selection: $selection) {
                ForEach(Array(Choice.allCases)) { option in
                    Label(option.title, systemImage: option.systemImage)
                        .tag(option)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            if let icon {
                Image(systemName: icon)
            } else {
                HStack(spacing: 5) {
                    Text(selection.title)
                        .font(.subheadline.weight(.semibold))
                    Image(systemName: "chevron.down")
                        .font(.caption2.bold())
                }
                .lineLimit(1)
            }
        }
        .menuIndicator(.hidden)
        .tint(.primary)
        .accessibilityLabel(title)
        .accessibilityValue(selection.title)
    }
}

struct AlbumFilterToolbar: ToolbarContent {
    @Binding var filter: AlbumFilterOption
    var albums: [AlbumCard] = []
    var showFavorites = true

    var facetYears: [Int]? = nil

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            AlbumFilterMenu(filter: $filter, albums: albums, showFavorites: showFavorites, facetYears: facetYears)
        }
    }
}

struct AlbumFilterMenu: View {
    @Binding var filter: AlbumFilterOption
    var albums: [AlbumCard] = []
    var showFavorites = true
    var facetYears: [Int]? = nil

    private var years: [String] {
        var values = Set<Int>(facetYears ?? albums.compactMap { Int($0.releaseDate?.prefix(4) ?? "") })
        if let year = filter.year, let value = Int(year) { values.insert(value) }
        return values.sorted(by: >).compactMap { (1900...2100).contains($0) ? String($0) : nil }
    }

    var body: some View {
        Menu {
            if showFavorites {
                Toggle("Favorites", systemImage: "heart", isOn: $filter.favoritesOnly)
            }
            Picker("Media", selection: $filter.media) {
                Label("All Media", systemImage: "square.grid.2x2").tag(AlbumFilterOption.Media.any)
                Label("Photos Only", systemImage: "photo").tag(AlbumFilterOption.Media.photos)
                Label("Animated", systemImage: "play.rectangle.on.rectangle").tag(AlbumFilterOption.Media.animated)
            }
            .pickerStyle(.inline)
            Picker("Views", selection: $filter.views) {
                Text("Any Views").tag(AlbumFilterOption.Views.any)
                Text("Unseen").tag(AlbumFilterOption.Views.unseen)
                Text("Watched").tag(AlbumFilterOption.Views.watched)
                Text("5 or More Views").tag(AlbumFilterOption.Views.frequent)
            }
            .pickerStyle(.menu)
            if !years.isEmpty {
                Picker("Release Year", selection: $filter.year) {
                    Text("All Years").tag(String?.none)
                    ForEach(years, id: \.self) { Text($0).tag(Optional($0)) }
                }
                .pickerStyle(.menu)
            }
            if filter != .all {
                Button("Reset Filters", systemImage: "arrow.counterclockwise") { filter = .all }
            }
        } label: {
            Label("Filter albums", systemImage: filter == .all
                  ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill")
        }
    }
}
