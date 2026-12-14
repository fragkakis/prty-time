import Foundation

/// Settings' rules for which PRs the panel lists and notifies about, besides
/// hiding bots and idle team requests.
///
/// A PR matching a Hide rule is out. With Only rules, a PR must also be in one
/// of the orgs or repos listed there (if any are) and be opened by one of the
/// authors listed (if any are), the way GitHub search combines `org:`/`repo:`
/// and `author:`. Author rules leave your own PRs alone, so Only rules naming
/// your teammates don't empty My PRs. Names match ignoring case, as on GitHub.
/// `hideDrafts` takes out drafts, except your own.
public struct PRFilter: Sendable, Hashable {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        /// The account owning the repo, an organization or a user: "acme".
        case org
        /// "owner/name".
        case repo
        /// The login of whoever opened the PR.
        case author
    }

    public struct Rule: Codable, Sendable, Hashable, Identifiable {
        public var kind: Kind
        public var value: String
        /// Same for rules that match the same PRs.
        public var id: String { "\(kind.rawValue):\(PRFilter.key(value))" }

        public init(kind: Kind, value: String) {
            self.kind = kind
            self.value = value
        }

        /// From what was typed or pasted: "acme", "acme/api", "@octocat", or a
        /// GitHub URL of the org, repo (or one of its PRs) or user. nil when it
        /// isn't one name, or "owner/name" for a repo.
        public init?(kind: Kind, input: String) {
            var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
            for prefix in ["https://", "http://", "www.", "github.com/", "@"] where text.lowercased().hasPrefix(prefix) {
                text.removeFirst(prefix.count)
            }
            let parts = text.split(separator: "/")
            let name: [Substring]
            switch kind {
            case .org, .author:
                guard parts.count == 1 else { return nil }
                name = parts
            case .repo:
                // A PR's URL goes on past the repo.
                guard parts.count >= 2 else { return nil }
                name = Array(parts.prefix(2))
            }
            let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_.[]"))
            guard name.allSatisfy({ $0.unicodeScalars.allSatisfy(allowed.contains) }) else { return nil }
            self.kind = kind
            value = name.joined(separator: "/")
        }
    }

    /// The author rules in a list of logins typed with commas (or new lines)
    /// between them: "@foo,bar, baz" is foo, bar and baz. Spaces around a name
    /// and a leading "@" are dropped, as are repeats. `rejected`: the entries
    /// that aren't a login.
    public static func authors(in text: String) -> (rules: [Rule], rejected: [String]) {
        var rules: [Rule] = []
        var rejected: [String] = []
        for entry in text.split(whereSeparator: { $0 == "," || $0.isNewline }) {
            let entry = entry.trimmingCharacters(in: .whitespaces)
            if entry.isEmpty { continue }
            guard let rule = Rule(kind: .author, input: entry) else {
                rejected.append(entry)
                continue
            }
            if !rules.contains(where: { $0.id == rule.id }) { rules.append(rule) }
        }
        return (rules, rejected)
    }

    public var hide: [Rule]
    public var only: [Rule]
    /// Hides drafts, except your own.
    public var hideDrafts: Bool

    public init(hide: [Rule] = [], only: [Rule] = [], hideDrafts: Bool = false) {
        self.hide = hide
        self.only = only
        self.hideDrafts = hideDrafts
    }

    // Written out: as `RawRepresentable` it would otherwise compare and hash `rawValue`.
    public static func == (a: Self, b: Self) -> Bool { a.hide == b.hide && a.only == b.only && a.hideDrafts == b.hideDrafts }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(hide)
        hasher.combine(only)
        hasher.combine(hideDrafts)
    }

    /// Whether `pr` is listed. `mine`: you opened it, so author rules don't apply.
    public func shows(_ pr: PullRequest, mine: Bool) -> Bool {
        if hideDrafts && pr.isDraft && !mine { return false }
        return shows(repo: pr.repo, author: pr.author?.login, mine: mine)
    }

    /// Whether a PR in `repo` ("owner/name") opened by `author` is listed, going
    /// by the Hide and Only rules alone: for merged PRs, which aren't drafts.
    public func shows(repo: String, author: String?, mine: Bool) -> Bool {
        if hide.isEmpty && only.isEmpty { return true }
        let repo = Self.key(repo)
        let owner = repo.split(separator: "/").first.map(String.init) ?? repo
        let author = author.map(Self.key)
        func matches(_ rule: Rule) -> Bool {
            switch rule.kind {
            case .org: owner == Self.key(rule.value)
            case .repo: repo == Self.key(rule.value)
            case .author: !mine && author == Self.key(rule.value)
            }
        }
        if hide.contains(where: matches) { return false }
        let places = only.filter { $0.kind != .author }
        let authors = only.filter { $0.kind == .author }
        if !places.isEmpty && !places.contains(where: matches) { return false }
        if !mine && !authors.isEmpty && !authors.contains(where: matches) { return false }
        return true
    }

    /// What names are compared by. GitHub shows app bots as "name[bot]", but
    /// GraphQL gives their login without the suffix.
    static func key(_ name: String) -> String {
        let name = name.lowercased()
        return name.hasSuffix("[bot]") ? String(name.dropLast(5)) : name
    }
}

/// JSON, for `@AppStorage`. Not `Codable`: with `RawRepresentable`, Swift would
/// encode it through `rawValue`, which encodes it again.
extension PRFilter: RawRepresentable {
    private struct Stored: Codable {
        var hide: [Rule]?
        var only: [Rule]?
        var hideDrafts: Bool?
    }

    /// Anything unreadable is no rules.
    public init(rawValue: String) {
        let stored = try? JSONDecoder().decode(Stored.self, from: Data(rawValue.utf8))
        self.init(hide: stored?.hide ?? [], only: stored?.only ?? [], hideDrafts: stored?.hideDrafts ?? false)
    }

    public var rawValue: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = (try? encoder.encode(Stored(hide: hide, only: only, hideDrafts: hideDrafts))) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }
}
