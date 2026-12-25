import SwiftUI

struct ServerSetupView: View {
    private struct Address: Identifiable {
        let id = UUID()
        var text = ""
        var url: URL? { ServerConnectionManager.normalizeBaseURL(text) }
    }

    @ObservedObject var env: AppEnvironment
    var isFirstRun = false
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: UUID?
    @State private var addresses: [Address] = []

    var body: some View {
        List {
            Section {
                ForEach($addresses) { $address in
                    HStack {
                        TextField("Server address", text: $address.text)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($focus, equals: address.id)
                            .submitLabel(.done)
                        if !address.text.isEmpty && address.url == nil {
                            Image(systemName: "exclamationmark.circle")
                                .foregroundStyle(.orange)
                                .accessibilityLabel("Invalid address")
                        }
                    }
                }
                .onDelete { addresses.remove(atOffsets: $0) }
                .onMove { addresses.move(fromOffsets: $0, toOffset: $1) }

                Button {
                    let row = Address()
                    addresses.append(row)
                    focus = row.id
                } label: {
                    Label("Add Server", systemImage: "plus.circle.fill")
                }
            } footer: {
                if addresses.count > 1 { Text("Servers are tried from top to bottom.") }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Servers")
        .toolbar {
            ConnectionToolbar(connection: env.connection)
            ToolbarItem(placement: .topBarTrailing) { EditButton() }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    env.urlStore.setCandidateURLs(addresses.map(\.text))
                    if !isFirstRun {
                        Task { await env.connection.probeNow(reason: "settings") }
                        dismiss()
                    }
                }
                .disabled(!addresses.contains { $0.url != nil } ||
                          addresses.contains { !$0.text.isEmpty && $0.url == nil })
            }
        }
        .onAppear {
            addresses = env.urlStore.candidateURLs.map { Address(text: $0) }
            if addresses.isEmpty { addresses = [Address()] }
        }
    }
}
