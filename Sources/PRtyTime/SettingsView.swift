import Observation
import PRtyTimeCore
import ServiceManagement
import SwiftUI

// No @State here: in the macOS 27 SDK it's a macro whose plugin only ships with
// Xcode, so it doesn't build with the Command Line Tools alone.
struct SettingsView: View {
    var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") { GeneralSettings() }
            Tab("Panel", systemImage: "menubar.rectangle") { PanelSettings() }
            Tab("Notifications", systemImage: "bell.badge") { NotificationSettings() }
            Tab("Filters", systemImage: "line.3.horizontal.decrease.circle") { FilterSettings() }
        }
    }
}

private extension View {
    /// The window fits each tab, as in other Settings windows.
    func settingsTab() -> some View {
        formStyle(.grouped)
            .frame(width: 420)
            .fixedSize()
    }
}

private struct GeneralSettings: View {
    @AppStorage(Prefs.pollMinutes) private var pollMinutes = Prefs.Default.pollMinutes
    @AppStorage(Prefs.slowOnBattery) private var slowOnBattery = Prefs.Default.slowOnBattery
    @AppStorage(Prefs.checkUpdates) private var checkUpdates = Prefs.Default.checkUpdates
    private let loginItem = LoginItem.shared
    private let store = PRStore.shared

    var body: some View {
        Form {
            Section {
                Stepper("Check every \(Int(pollMinutes)) min", value: $pollMinutes, in: 1...30, step: 1)
                Toggle("Check less often on battery", isOn: $slowOnBattery)
                    .help("At most every 5 min on battery, and every 15 min in Low Power Mode")
                // A closure, not `set: loginItem.set`: passing the method crashes Swift 6.3's compiler.
                Toggle("Launch at login", isOn: Binding(get: { loginItem.isEnabled }, set: { loginItem.set($0) }))
                if let error = loginItem.error {
                    Text(error).font(.caption).foregroundStyle(Color.danger)
                }
            }
            Section {
                HStack(spacing: 10) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 36, height: 36)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(AppInfo.name).font(.headline)
                        Text("Version \(AppInfo.version)").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Link(destination: AppInfo.repo) {
                        Label("GitHub", systemImage: "arrow.up.right.square")
                    }
                    .help(AppInfo.repo.absoluteString)
                }
                if let update = store.update {
                    HStack {
                        Text("Version \(update.version) is available")
                        Spacer()
                        UpdateButton(release: update)
                    }
                }
                Toggle("Check for updates daily", isOn: $checkUpdates)
                    .onChange(of: checkUpdates) { _, on in store.updateChecksChanged(on) }
            }
        }
        .settingsTab()
    }
}

private struct PanelSettings: View {
    @AppStorage(Prefs.showLineCounts) private var showLineCounts = Prefs.Default.showLineCounts
    @AppStorage(Prefs.showChecks) private var showChecks = Prefs.Default.showChecks
    @AppStorage(Prefs.customRepoOrder) private var customRepoOrder = Prefs.Default.customRepoOrder
    private let hotKey = HotKey.shared
    private let panel = PanelState.shared

    var body: some View {
        Form {
            Section {
                Toggle("Show lines added and removed", isOn: $showLineCounts)
                Toggle("Show checks and merge conflicts", isOn: $showChecks)
                    .onChange(of: showChecks) { _, on in if on { PRStore.shared.refreshNow() } }
                Toggle("Drag repos into your own order", isOn: $customRepoOrder)
                if customRepoOrder {
                    LabeledContent {
                        Button("Reset Order") { panel.repoOrder = [] }
                            .disabled(panel.repoOrder.isEmpty)
                    } label: {
                        Text("Repos you haven't moved go below the rest, newest activity first.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Section("Keyboard") {
                LabeledContent("Open the panel from anywhere") { ShortcutRecorder() }
                if let error = hotKey.error {
                    Text(error).font(.caption).foregroundStyle(Color.danger)
                }
                if hotKey.openFailed {
                    Text("The shortcut couldn't open the panel on this version of macOS. Click the menu-bar icon instead.")
                        .font(.caption).foregroundStyle(Color.danger)
                }
                Text("In the panel, ↑ and ↓ pick a PR, ↩ opens it, and ⌘1 and ⌘2 switch tabs.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .settingsTab()
    }
}

private struct NotificationSettings: View {
    @AppStorage(Prefs.notifyKey(.myPRs)) private var notifyMyPRs = Prefs.Default.notify
    @AppStorage(Prefs.notifyKey(.reviewRequests)) private var notifyRequests = Prefs.Default.notify
    @AppStorage(Prefs.notifyKey(.reviewing)) private var notifyReviewing = Prefs.Default.notify
    @AppStorage(Prefs.notifyKey(.merged)) private var notifyMerged = Prefs.Default.notify
    @AppStorage(Prefs.notifyKey(.checks)) private var notifyChecks = Prefs.Default.notify
    @AppStorage(Prefs.notificationGrouping) private var grouping = Prefs.Default.notificationGrouping
    @AppStorage(Prefs.showChecks) private var showChecks = Prefs.Default.showChecks

    var body: some View {
        Form {
            Section("Notify me about") {
                Toggle("Reviews and comments on my PRs", isOn: $notifyMyPRs)
                Toggle("New review requests", isOn: $notifyRequests)
                Toggle("Activity on PRs I review", isOn: $notifyReviewing)
                Toggle("Merges of my PRs and PRs I review", isOn: $notifyMerged)
                Toggle("Failed checks on my PRs", isOn: $notifyChecks)
                    .disabled(!showChecks)
            }
            Section {
                Picker("Group notifications", selection: $grouping) {
                    ForEach(NotificationGrouping.allCases, id: \.self) { Text($0.label).tag($0) }
                }
            }
        }
        .settingsTab()
    }
}

private struct FilterSettings: View {
    @AppStorage(Prefs.ignoreBots) private var ignoreBots = Prefs.Default.ignoreBots
    @AppStorage(Prefs.staleDays) private var staleDays = Prefs.Default.staleDays
    @AppStorage(Prefs.prFilter) private var prFilter = Prefs.Default.prFilter

    var body: some View {
        Form {
            Section {
                Toggle("Ignore bots (hide their PRs, mute their comments)", isOn: $ignoreBots)
                Stepper("Hide team requests idle for \(staleDays) days", value: $staleDays, in: 1...365)
                Toggle("Hide draft PRs (except your own)", isOn: $prFilter.hideDrafts)
            }
            Section("Hide PRs from") {
                RuleList(list: .hide, rules: $prFilter.hide)
                AuthorsField(list: .hide, rules: $prFilter.hide)
                caption("Hidden PRs leave the panel, the badge and notifications, even when Only show lists them.")
            }
            Section("Only show PRs from") {
                RuleList(list: .only, rules: $prFilter.only)
                AuthorsField(list: .only, rules: $prFilter.only)
                caption("Empty shows everything. Add organizations or repositories to see only PRs in them, "
                    + "and authors to see only PRs they opened. Authors leave your own PRs alone.")
            }
        }
        .settingsTab()
        .onChange(of: prFilter) { old, new in PRStore.shared.filterChanged(from: old, to: new) }
        // Next time, the fields show the saved authors, tidied.
        .onDisappear { FilterEditor.shared.authors = [:] }
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

enum FilterList {
    case hide, only
}

/// The organization and repository rules of one of the Filters tab's lists,
/// and a row to add one. Its authors are in `AuthorsField`.
private struct RuleList: View {
    let list: FilterList
    let rules: Binding<[PRFilter.Rule]>
    private let editor = FilterEditor.shared

    var body: some View {
        ForEach(rules.wrappedValue.filter { $0.kind != .author }) { rule in
            HStack(spacing: 8) {
                Image(systemName: rule.kind.symbol)
                    .foregroundStyle(.secondary)
                    .frame(width: 18)
                    .accessibilityHidden(true)
                Text(rule.value)
                Spacer()
                Text(rule.kind.label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button { rules.wrappedValue.removeAll { $0.id == rule.id } } label: { Image(systemName: "minus.circle.fill") }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help("Remove")
                    .accessibilityLabel("Remove \(rule.kind.label.lowercased()) \(rule.value)")
            }
        }
        HStack(spacing: 8) {
            // A menu, not a pop-up Picker, to line its icon up with the rules' above.
            Menu {
                Picker("Kind", selection: Binding(get: { kind }, set: { editor.kind[list] = $0 })) {
                    ForEach([PRFilter.Kind.org, .repo], id: \.self) { Label($0.label, systemImage: $0.symbol).tag($0) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } label: {
                Label(kind.label, systemImage: kind.symbol)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .accessibilityLabel("Kind, \(kind.label)")
            TextField("Name", text: Binding(get: { text }, set: { editor.text[list] = $0 }), prompt: Text(kind.example))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.leading)
                .onSubmit(add)
            Button("Add", action: add)
                .disabled(newRule == nil)
        }
    }

    private var kind: PRFilter.Kind { editor.kind[list] ?? .org }
    private var text: String { editor.text[list] ?? "" }

    /// What the add row would add: nothing when it isn't a name, or is listed already.
    private var newRule: PRFilter.Rule? {
        guard let rule = PRFilter.Rule(kind: kind, input: text),
              !rules.wrappedValue.contains(where: { $0.id == rule.id })
        else { return nil }
        return rule
    }

    private func add() {
        guard let rule = newRule else { return }
        rules.wrappedValue.append(rule)
        editor.text[list] = ""
    }
}

/// The author rules of one of the Filters tab's lists, as logins with commas
/// between them. Applied as they're typed.
private struct AuthorsField: View {
    let list: FilterList
    let rules: Binding<[PRFilter.Rule]>
    private let editor = FilterEditor.shared

    var body: some View {
        let typed = editor.authors[list]
        TextField("Authors", text: Binding(get: { typed ?? saved }, set: { apply($0) }), prompt: Text("octocat, hubot"), axis: .vertical)
            .lineLimit(2...6)
            .multilineTextAlignment(.leading)
            .help("GitHub usernames, with commas between them")
        let rejected = PRFilter.authors(in: typed ?? "").rejected
        if !rejected.isEmpty {
            Text("Not a username: \(rejected.joined(separator: ", ")). Put a comma between usernames.")
                .font(.caption)
                .foregroundStyle(Color.danger)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var saved: String {
        rules.wrappedValue.filter { $0.kind == .author }.map(\.value).joined(separator: ", ")
    }

    private func apply(_ text: String) {
        editor.authors[list] = text
        let updated = rules.wrappedValue.filter { $0.kind != .author } + PRFilter.authors(in: text).rules
        if updated != rules.wrappedValue { rules.wrappedValue = updated }
    }
}

/// What's typed in the Filters tab's add rows and author fields, kept here
/// because `@State` isn't available (see `SettingsView`).
@MainActor @Observable
final class FilterEditor {
    static let shared = FilterEditor()

    var kind: [FilterList: PRFilter.Kind] = [:]
    var text: [FilterList: String] = [:]
    /// The author fields as typed, until Settings closes.
    var authors: [FilterList: String] = [:]
}

private extension PRFilter.Kind {
    var label: String {
        switch self {
        case .org: "Organization"
        case .repo: "Repository"
        case .author: "Author"
        }
    }

    var symbol: String {
        switch self {
        case .org: "building.2"
        case .repo: "book.closed"
        case .author: "person"
        }
    }

    /// The add row's placeholder.
    var example: String {
        switch self {
        case .org: "acme"
        case .repo: "acme/api"
        case .author: "octocat"
        }
    }
}

/// Shows the panel's shortcut; click to type a new one.
private struct ShortcutRecorder: View {
    private let hotKey = HotKey.shared

    var body: some View {
        HStack(spacing: 4) {
            Button { hotKey.recording.toggle() } label: {
                Text(hotKey.recording ? "Type a shortcut…" : hotKey.shortcut?.label ?? "Set shortcut")
                    .frame(minWidth: 100)
            }
            .help(hotKey.recording ? "Esc cancels" : "Click, then type the new shortcut")
            if hotKey.shortcut != nil && !hotKey.recording {
                Button { hotKey.set(nil) } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help("Turn off the shortcut")
                    .accessibilityLabel("Turn off the shortcut")
            }
        }
    }
}

@MainActor @Observable
final class LoginItem {
    static let shared = LoginItem()

    private(set) var isEnabled = SMAppService.mainApp.status == .enabled
    private(set) var error: String?

    func set(_ on: Bool) {
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        isEnabled = SMAppService.mainApp.status == .enabled
    }
}
