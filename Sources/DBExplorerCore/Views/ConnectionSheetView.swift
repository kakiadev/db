import SwiftUI

public struct ConnectionSheetView: View {
    @ObservedObject var vm: ExplorerViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var connectionName: String = ""
    @State private var uri: String = ""
    @State private var selectedProfileId: UUID? = nil
    @State private var showSaveSuccess: Bool = false

    public init(vm: ExplorerViewModel) {
        self.vm = vm
    }

    public var body: some View {
        VStack(spacing: 16) {
            // Header
            HStack(spacing: 14) {
                KakiaBrandLogo(size: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Connect to Database")
                        .font(.title2)
                        .fontWeight(.bold)
                    Text("Enter a MongoDB URI, Atlas connection string, or select a saved profile")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
            }

            Divider()

            // Presets / Saved Profiles
            if !vm.savedProfiles.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("SAVED PROFILES")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(.secondary)
                        Spacer()
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(vm.savedProfiles) { profile in
                                HStack(spacing: 6) {
                                    Button(action: {
                                        self.uri = profile.uri
                                        self.connectionName = profile.name
                                        self.selectedProfileId = profile.id
                                    }) {
                                        HStack(spacing: 6) {
                                            Image(systemName: "server.rack")
                                                .font(.caption)
                                                .foregroundColor(selectedProfileId == profile.id ? KakiaTheme.cyanAccent : .secondary)
                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(profile.name)
                                                    .font(.system(size: 12, weight: .medium))
                                                    .lineLimit(1)
                                                Text(profile.uri)
                                                    .font(.system(size: 9))
                                                    .foregroundColor(.secondary)
                                                    .lineLimit(1)
                                                    .frame(maxWidth: 140, alignment: .leading)
                                            }
                                        }
                                    }
                                    .buttonStyle(.plain)

                                    Button(action: {
                                        if selectedProfileId == profile.id {
                                            selectedProfileId = nil
                                        }
                                        vm.deleteProfile(id: profile.id)
                                    }) {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.caption2)
                                            .foregroundColor(.secondary.opacity(0.7))
                                    }
                                    .buttonStyle(.plain)
                                    .help("Delete profile")
                                }
                                .padding(.vertical, 6)
                                .padding(.horizontal, 8)
                                .background(
                                    RoundedRectangle(cornerRadius: 8)
                                        .stroke(selectedProfileId == profile.id ? KakiaTheme.cyanAccent : Color.gray.opacity(0.25), lineWidth: selectedProfileId == profile.id ? 2 : 1)
                                        .background(
                                            selectedProfileId == profile.id
                                            ? KakiaTheme.cyanAccent.opacity(0.12)
                                            : Color(NSColor.controlBackgroundColor)
                                        )
                                        .cornerRadius(8)
                                )
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }

            // URI Input Form
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Connection URI")
                        .font(.caption)
                        .fontWeight(.semibold)

                    TextField("mongodb://localhost:27017 or mongodb+srv://...", text: $uri)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.body, design: .monospaced))
                        .onChange(of: uri) { newUri in
                            if connectionName.isEmpty || connectionName == "Local MongoDB" || connectionName == "Local (With Auth)" {
                                connectionName = URIResolver.deriveName(from: newUri)
                            }
                        }
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Profile Name")
                            .font(.caption)
                            .fontWeight(.semibold)
                        Spacer()
                        if showSaveSuccess {
                            HStack(spacing: 4) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(KakiaTheme.emeraldActive)
                                Text("Saved to profiles!")
                                    .font(.caption2)
                                    .foregroundColor(KakiaTheme.emeraldActive)
                            }
                            .transition(.opacity)
                        }
                    }

                    TextField("e.g. Campos Staging, Production Replica", text: $connectionName)
                        .textFieldStyle(.roundedBorder)
                }
            }

            if let err = vm.connectionError {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(KakiaTheme.rubyRed)
                    Text(err)
                        .font(.caption)
                        .foregroundColor(KakiaTheme.rubyRed)
                        .lineLimit(2)
                    Spacer()
                }
                .padding(8)
                .background(KakiaTheme.rubyRed.opacity(0.1))
                .cornerRadius(6)
            }

            Spacer()

            // Action Buttons
            HStack {
                Button(action: {
                    let saved = vm.saveProfile(name: connectionName, uri: uri, id: selectedProfileId)
                    selectedProfileId = saved.id
                    connectionName = saved.name
                    withAnimation {
                        showSaveSuccess = true
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                        withAnimation {
                            showSaveSuccess = false
                        }
                    }
                }) {
                    HStack(spacing: 4) {
                        Image(systemName: "square.and.arrow.down")
                        Text(selectedProfileId != nil ? "Update Profile" : "Save as Profile")
                    }
                }
                .disabled(uri.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Spacer()

                Button("Cancel") {
                    vm.isShowingConnectionSheet = false
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button(action: {
                    Task {
                        // Auto-save profile if it doesn't exist
                        if !uri.isEmpty && selectedProfileId == nil {
                            _ = vm.saveProfile(name: connectionName, uri: uri)
                        }
                        await vm.connect(uri: uri)
                        if vm.isConnected {
                            vm.isShowingConnectionSheet = false
                            dismiss()
                        }
                    }
                }) {
                    if vm.isConnecting {
                        HStack(spacing: 6) {
                            ProgressView()
                                .controlSize(.small)
                            Text("Connecting...")
                        }
                        .padding(.horizontal, 8)
                    } else {
                        Text("Connect")
                    }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(uri.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || vm.isConnecting)
            }
        }
        .padding(20)
        .frame(width: 540, height: 420)
        .onAppear {
            if uri.isEmpty {
                uri = vm.currentUri
                connectionName = URIResolver.deriveName(from: vm.currentUri)
                if let match = vm.savedProfiles.first(where: { $0.uri == vm.currentUri }) {
                    selectedProfileId = match.id
                    connectionName = match.name
                }
            }
        }
    }
}
