import SwiftUI
import AppKit

/// Multi-engine connection dialog, ported from veloxdb's ConnectionDialog.
public struct ConnectionDialogView: View {
    @ObservedObject var vm: WorkspaceViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var name: String = ""
    @State private var engine: EngineType = .postgres
    @State private var uri: String = ""
    @State private var host: String = "localhost"
    @State private var port: String = "5432"
    @State private var user: String = ""
    @State private var password: String = ""
    @State private var database: String = ""
    @State private var filePath: String = ""
    @State private var sslMode: SSLMode = .prefer
    @State private var useURI: Bool = true
    @State private var testMessage: String?
    @State private var testFailed: Bool = false
    @State private var isTesting: Bool = false
    @State private var profileId: UUID = UUID()
    @State private var wrangler: WranglerAccount?

    public init(vm: WorkspaceViewModel) {
        self.vm = vm
    }

    private var supportedEngines: [EngineType] {
        EngineType.allCases.filter { $0.isSupported }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                KakiaBrandLogo(size: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text(vm.editingProfile == nil ? "New connection" : "Edit connection")
                        .font(.title2).fontWeight(.bold)
                    Text("PostgreSQL, MySQL, SQLite, MongoDB, Redis, ClickHouse, Turso, Cloudflare D1")
                        .font(.caption).foregroundColor(.secondary)
                }
                Spacer()
            }

            Divider()

            Group {
                enginePicker

                if engine == .d1 {
                    wranglerBanner
                }

                TextField("Display name", text: $name)
                    .textFieldStyle(.roundedBorder)

                Picker("Input", selection: $useURI) {
                    Text("URI").tag(true)
                    Text("Fields").tag(false)
                }
                .pickerStyle(.segmented)
                .frame(width: 180)

                if useURI {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Connection URI").font(.caption).foregroundColor(.secondary)
                        TextField(placeholderURI, text: $uri)
                            .font(.system(.body, design: .monospaced))
                            .textFieldStyle(.roundedBorder)
                            .onChange(of: uri) { value in
                                if let detected = EngineType.detect(fromURI: value) {
                                    engine = detected
                                    applyEngineDefaults(detected, keepURI: true)
                                }
                            }
                    }
                } else if engine.isFileBased {
                    HStack {
                        TextField("Database file", text: $filePath)
                            .textFieldStyle(.roundedBorder)
                        Button("Browse…") { pickFile() }
                    }
                } else {
                    fieldGrid
                }
            }

            Group {
                if !engine.isFileBased && !useURI && engine != .d1 {
                    Picker("TLS", selection: $sslMode) {
                        ForEach(SSLMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 240)
                }

                if !engine.isSupported {
                    Text("\(engine.displayName) is recognized but not yet supported in the Swift port (no native driver).")
                        .font(.caption)
                        .foregroundColor(KakiaTheme.amberWarning)
                }

                if let testMessage {
                    Text(testMessage)
                        .font(.caption)
                        .foregroundColor(testFailed ? KakiaTheme.rubyRed : KakiaTheme.emeraldActive)
                }
            }

            Spacer()

            HStack {
                Button("Test connection") { Task { await testConnection() } }
                    .disabled(isTesting || !engine.isSupported)
                if isTesting { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save & Connect") { Task { await saveAndConnect() } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!engine.isSupported)
            }
        }
        .padding(24)
        .frame(width: 640, height: 520)
        .onAppear { bootstrap() }
    }

    private var enginePicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(supportedEngines) { item in
                    Button(action: {
                        engine = item
                        applyEngineDefaults(item, keepURI: false)
                    }) {
                        VStack(spacing: 4) {
                            Image(systemName: item.icon)
                            Text(item.displayName)
                                .font(.system(size: 10, weight: .medium))
                        }
                        .frame(width: 72, height: 52)
                        .background(engine == item ? KakiaTheme.cyanAccent.opacity(0.18) : Color.gray.opacity(0.08))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(engine == item ? KakiaTheme.cyanAccent.opacity(0.6) : Color.clear, lineWidth: 1)
                        )
                        .cornerRadius(8)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private var fieldGrid: some View {
        if engine == .d1 {
            VStack(alignment: .leading, spacing: 8) {
                labeled("Account ID", text: $host)
                labeled("Database ID (optional)", text: $database)
                VStack(alignment: .leading, spacing: 2) {
                    Text("API Token").font(.caption).foregroundColor(.secondary)
                    SecureField("Cloudflare API token", text: $password).textFieldStyle(.roundedBorder)
                }
                Text("Token needs Account → D1 → Read (Edit to run writes). Leave Database ID empty to list every D1 database in the account.")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        } else {
            VStack(spacing: 8) {
                HStack {
                    labeled("Host", text: $host)
                    labeled("Port", text: $port).frame(width: 100)
                }
                HStack {
                    labeled("User", text: $user)
                    SecureField("Password", text: $password).textFieldStyle(.roundedBorder)
                }
                labeled(engine == .mongodb ? "Database (optional)" : "Database", text: $database)
            }
        }
    }

    @ViewBuilder
    private var wranglerBanner: some View {
        if let wrangler {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "terminal.fill")
                    .foregroundColor(KakiaTheme.cyanAccent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Wrangler CLI")
                        .font(.caption)
                        .fontWeight(.semibold)
                    Text(wrangler.accountName ?? "Logged in")
                        .font(.caption)
                    Text(wrangler.accountId)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundColor(.secondary)
                        .textSelection(.enabled)
                    if wrangler.tokenExpired {
                        Text("OAuth token looks expired — run wrangler login, or paste a new API token.")
                            .font(.caption2)
                            .foregroundColor(KakiaTheme.amberWarning)
                    }
                }
                Spacer()
                Button("Use this account") {
                    applyWrangler(wrangler)
                }
                .controlSize(.small)
            }
            .padding(10)
            .background(KakiaTheme.cyanAccent.opacity(0.08))
            .cornerRadius(8)
        } else {
            Text("No Wrangler login found in ~/.wrangler. Run `npx wrangler login`, or paste the account ID and API token.")
                .font(.caption2)
                .foregroundColor(.secondary)
        }
    }

    private func applyWrangler(_ wrangler: WranglerAccount) {
        host = wrangler.accountId
        if useURI {
            let db = database.trimmingCharacters(in: .whitespacesAndNewlines)
            uri = db.isEmpty ? "d1://\(wrangler.accountId)" : "d1://\(wrangler.accountId)/\(db)"
        }
        if let token = wrangler.oauthToken, !wrangler.tokenExpired {
            password = token
        }
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            name = wrangler.accountName.map { "D1 — \($0)" } ?? "Cloudflare D1"
        }
    }

    private func labeled(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundColor(.secondary)
            TextField(title, text: text).textFieldStyle(.roundedBorder)
        }
    }

    private var placeholderURI: String {
        switch engine {
        case .postgres: return "postgresql://user:pass@localhost:5432/dbname"
        case .mysql: return "mysql://user:pass@localhost:3306/dbname"
        case .sqlite: return "sqlite:///path/to/file.db"
        case .mongodb: return "mongodb://localhost:27017"
        case .redis: return "redis://localhost:6379"
        case .clickhouse: return "clickhouse://localhost:8123/default"
        case .libsql, .turso: return "libsql://your-db.turso.io"
        case .d1: return "d1://<account_id>/<database_id>"
        default: return "scheme://host:port/db"
        }
    }

    private func bootstrap() {
        if let existing = vm.editingProfile {
            profileId = existing.id
            name = existing.name
            engine = existing.engine
            uri = existing.uri
            useURI = true
            password = KeychainStore.password(for: existing.id) ?? ""
            if let config = EngineConnectionConfig.parse(uri: existing.uri) {
                host = config.host
                port = String(config.port)
                user = config.user
                database = config.database
                filePath = config.filePath ?? ""
                sslMode = config.sslMode
                if password.isEmpty { password = config.password }
            }
        } else {
            applyEngineDefaults(.postgres, keepURI: false)
        }
        wrangler = WranglerDiscovery.detect()
    }

    private func applyEngineDefaults(_ item: EngineType, keepURI: Bool) {
        if let p = item.defaultPort { port = String(p) }
        if !keepURI {
            uri = placeholderURI
            if item == .sqlite || item == .d1 { useURI = false }
        }
        if item == .d1 {
            wrangler = WranglerDiscovery.detect()
            if host.isEmpty || host == "localhost", let wrangler {
                host = wrangler.accountId
            }
        }
    }

    private func pickFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedFileTypes = ["db", "sqlite", "sqlite3", ""]
        if panel.runModal() == .OK, let url = panel.url {
            filePath = url.path
        }
    }

    private func builtURI() -> String {
        if useURI { return uri.trimmingCharacters(in: .whitespacesAndNewlines) }
        if engine.isFileBased {
            return "sqlite://\(filePath)"
        }
        if engine == .d1 {
            let account = host.trimmingCharacters(in: .whitespacesAndNewlines)
            let db = database.trimmingCharacters(in: .whitespacesAndNewlines)
            if db.isEmpty { return "d1://\(account)" }
            return "d1://\(account)/\(db)"
        }
        var comps = URLComponents()
        comps.scheme = engine == .mongodb ? "mongodb" : engine.rawValue
        comps.host = host
        comps.port = Int(port)
        comps.user = user.isEmpty ? nil : user
        comps.password = password.isEmpty ? nil : password
        if !database.isEmpty { comps.path = "/\(database)" }
        return comps.string ?? uri
    }

    private func assembledProfile() -> ConnectionProfile {
        let built = builtURI()
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let display: String
        if !trimmedName.isEmpty {
            display = trimmedName
        } else if engine.isFileBased {
            display = (filePath as NSString).lastPathComponent
        } else if !host.isEmpty {
            display = "\(engine.displayName) @ \(host)"
        } else {
            display = engine.displayName
        }
        return ConnectionProfile(id: profileId, name: display, uri: built, engine: engine)
    }

    private func testConnection() async {
        isTesting = true
        testMessage = nil
        let profile = assembledProfile()
        do {
            try await ConnectionManager.shared.connect(profile: profile)
            await ConnectionManager.shared.disconnect(profileId: profile.id)
            testFailed = false
            testMessage = "Connected successfully."
        } catch {
            testFailed = true
            testMessage = error.localizedDescription
        }
        isTesting = false
    }

    private func saveAndConnect() async {
        let profile = assembledProfile()
        vm.saveProfile(profile, password: password)
        dismiss()
        await vm.connect(profile)
    }
}
