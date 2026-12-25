import SwiftUI

protocol LibraryChoice: CaseIterable, Identifiable, Hashable {
    var title: String { get }
    var systemImage: String { get }
}

extension AuthorSortOption: LibraryChoice {}
extension AlbumSortOption: LibraryChoice {}
extension AlbumFilterOption: LibraryChoice {}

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
    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            LibraryMenu(title: "Filter albums", selection: $filter, icon: filter.filterIcon)
        }
    }
}
