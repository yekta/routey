import ProxyCore
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Bindable var model: AppModel
    @State private var isImporting = false

    var body: some View {
        NavigationStack {
            Form {
                ConnectionSection(model: model)
                if case .connected = model.state {
                    TrafficSection(traffic: model.traffic)
                }
                ServerSection(model: model)
                Section {
                    Button("Import Config…") { isImporting = true }
                    ShareLink(item: ConfigFile(config: model.config), preview: SharePreview("Routey.json")) {
                        Text("Export Config…")
                    }
                } footer: {
                    Text("The same file as Routey on the Mac.")
                }
            }
            .navigationTitle("Routey")
            .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
                do {
                    try model.importConfig(from: result.get())
                } catch {
                    model.error = error.localizedDescription
                }
            }
        }
    }
}

private struct ConnectionSection: View {
    @Bindable var model: AppModel

    var body: some View {
        Section {
            Toggle(isOn: Binding(get: { model.state.isOn }, set: { model.setOn($0) })) {
                Text("VPN")
                StatusText(state: model.state)
            }
            .disabled(model.isBusy || model.state == .notSetUp)
            if let error = model.error {
                Text(error)
                    .font(.callout)
                    .foregroundStyle(.red)
            }
        }
    }
}

private struct TrafficSection: View {
    let traffic: AppModel.Traffic

    var body: some View {
        Section {
            LabeledContent("Upload", value: speed(traffic.upload))
            LabeledContent("Download", value: speed(traffic.download))
            LabeledContent("Latency", value: latency)
            if let error = traffic.serverError {
                Text(error)
                    .font(.callout)
                    .foregroundStyle(.red)
            }
        } header: {
            Text("Traffic")
        } footer: {
            Text("\(traffic.connections) \(traffic.connections == 1 ? "connection" : "connections").")
        }
        .monospacedDigit()
    }

    private var latency: String {
        guard let latency = traffic.latency else { return "—" }
        let milliseconds = Double(latency.components.attoseconds) / 1e15 + Double(latency.components.seconds) * 1000
        return "\(Int(milliseconds.rounded())) ms"
    }

    private func speed(_ bytesPerSecond: Double) -> String {
        "\(Int64(bytesPerSecond).formatted(.byteCount(style: .file)))/s"
    }
}

private struct ServerSection: View {
    @Bindable var model: AppModel
    @State private var isAdding = false

    var body: some View {
        let links = model.config.vless.servers
        Section {
            ForEach(links, id: \.self) { link in
                ServerRow(summary: AppModel.summary(of: link), isInUse: link == model.config.vless.server) {
                    guard link != model.config.vless.server else { return }
                    _ = model.useLink(link)
                }
            }
            .onDelete { offsets in
                for link in offsets.map({ links[$0] }) {
                    model.forget(link)
                }
            }
            Button("Add Server") { isAdding = true }
                .sheet(isPresented: $isAdding) {
                    AddServerSheet(model: model)
                }
        } header: {
            Text("Servers")
        }
    }
}

private struct AddServerSheet: View {
    let model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var link = ""
    @State private var error: String?
    @FocusState private var isFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Link", text: $link, prompt: Text("vless://…"), axis: .vertical)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .focused($isFocused)
                } footer: {
                    if let error {
                        Text(error)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Add Server")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm, action: add)
                        .disabled(link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear { isFocused = true }
        }
    }

    private func add() {
        error = model.useLink(link)
        guard error == nil else { return }
        dismiss()
    }
}

private struct ServerRow: View {
    let summary: Result<(title: String, detail: String), Error>
    let isInUse: Bool
    let use: () -> Void

    var body: some View {
        // Concrete colours: inside a button, .primary and .secondary would take the tint.
        Button(action: use) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .foregroundStyle(Color.primary)
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(Color.secondary)
                }
                Spacer()
                if isInUse {
                    Image(systemName: "checkmark")
                        .fontWeight(.semibold)
                        .foregroundStyle(.tint)
                }
            }
            .contentShape(Rectangle())
        }
    }

    private var title: String {
        guard case let .success(server) = summary else { return "A link that doesn't work" }
        return server.title
    }

    private var detail: String {
        switch summary {
        case let .success(server): return server.detail
        case let .failure(error): return error.localizedDescription
        }
    }
}

/// The config, shared as a JSON file.
private struct ConfigFile: Transferable {
    let config: ProxyConfig

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { file in
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            return try encoder.encode(file.config)
        }
        .suggestedFileName("Routey.json")
    }
}
