//
//  SongEndpointRows.swift
//  Profile
//
//  The listener's own addresses under Share Now Playing.
//

import Player
import SwiftUI

struct SongEndpointRows: View {
    let broadcaster: SongBroadcaster
    @State private var isAdding = false

    var body: some View {
        ForEach(broadcaster.endpoints) { endpoint in
            Toggle(isOn: Binding(get: { endpoint.isOn }, set: { broadcaster.setOn($0, for: endpoint.id) })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: endpoint.name)
                    if endpoint.isOn, let status = broadcaster.status[endpoint.id] {
                        Text(description(of: status))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .swipeActions { removeButton(endpoint) }
            .contextMenu {
                Button("Try Again", systemImage: "arrow.clockwise") { broadcaster.retry(endpoint.id) }
                    .disabled(!endpoint.isOn)
                removeButton(endpoint)
            }
            .accessibilityAction(named: Text("Remove")) { broadcaster.remove(endpoint.id) }
        }
        Button("Add Address", systemImage: "plus") { isAdding = true }
            .sheet(isPresented: $isAdding) { AddSongEndpoint(broadcaster: broadcaster) }
    }

    private func removeButton(_ endpoint: SongEndpoint) -> some View {
        Button("Remove", systemImage: "trash", role: .destructive) { broadcaster.remove(endpoint.id) }
    }

    private func description(of status: SongBroadcaster.Status) -> String {
        switch status {
        case .sending: String(localized: "Sending…")
        case .ok: String(localized: "Working")
        case .refused(401), .refused(403): String(localized: "The key isn't right")
        case let .refused(code): String(localized: "The address answered with error \(code)")
        case .unreachable: String(localized: "Can't reach this address")
        }
    }
}

private struct AddSongEndpoint: View {
    let broadcaster: SongBroadcaster
    @State private var address = ""
    @State private var key = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let endpoint = SongEndpoint(address: address, key: key)
        NavigationStack {
            Form {
                Section {
                    TextField("Address", text: $address, prompt: Text(verbatim: "https://"))
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        #endif
                } footer: {
                    Text("For Discord, open a channel's settings, then Integrations, and paste a webhook URL. cisum keeps one message there up to date.")
                }
                if endpoint?.isDiscord != true {
                    Section {
                        SecureField("Key (optional)", text: $key)
                    } footer: {
                        Text("Only if your address asks for one.")
                    }
                }
            }
            .modifier(SettingsSurface())
            #if os(macOS)
            .frame(width: 420, height: 300)
            #else
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .navigationTitle("Add Address")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        guard let endpoint else { return }
                        broadcaster.add(endpoint)
                        dismiss()
                    }
                    .disabled(endpoint == nil)
                }
            }
        }
    }
}
