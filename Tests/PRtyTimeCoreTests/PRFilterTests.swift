import Foundation
import Testing
@testable import PRtyTimeCore

@Suite struct PRFilterTests {
    private func rule(_ kind: PRFilter.Kind, _ value: String) -> PRFilter.Rule {
        PRFilter.Rule(kind: kind, value: value)
    }

    private func pr(_ id: String, in repo: String, by author: String) -> PullRequest {
        var p = PRtyTimeCoreTests.pr(id, author: author, details: false)
        p.repo = repo
        return p
    }

    // MARK: - Typing a rule

    @Test func parsesNamesAndGitHubURLs() {
        #expect(PRFilter.Rule(kind: .org, input: " acme ")?.value == "acme")
        #expect(PRFilter.Rule(kind: .org, input: "https://github.com/acme")?.value == "acme")
        #expect(PRFilter.Rule(kind: .repo, input: "acme/api")?.value == "acme/api")
        #expect(PRFilter.Rule(kind: .repo, input: "https://github.com/acme/api/pull/12#discussion_r1")?.value == "acme/api")
        #expect(PRFilter.Rule(kind: .repo, input: "github.com/acme/my_repo.js/")?.value == "acme/my_repo.js")
        #expect(PRFilter.Rule(kind: .author, input: "@octocat")?.value == "octocat")
        #expect(PRFilter.Rule(kind: .author, input: "renovate[bot]")?.value == "renovate[bot]")
    }

    @Test func rejectsWhatIsntOneName() {
        #expect(PRFilter.Rule(kind: .org, input: "") == nil)
        #expect(PRFilter.Rule(kind: .org, input: "acme/api") == nil)
        #expect(PRFilter.Rule(kind: .author, input: "two words") == nil)
        #expect(PRFilter.Rule(kind: .repo, input: "acme") == nil)
        #expect(PRFilter.Rule(kind: .repo, input: "acme/") == nil)
        #expect(PRFilter.Rule(kind: .repo, input: "acme/a?pi") == nil)
    }

    @Test func readsAuthorsFromACommaSeparatedList() {
        #expect(PRFilter.authors(in: "@foo,bar, baz").rules == [rule(.author, "foo"), rule(.author, "bar"), rule(.author, "baz")])
        #expect(PRFilter.authors(in: "  foo ,\n@bar\n,, renovate[bot],").rules.map(\.value) == ["foo", "bar", "renovate[bot]"])
        // Repeats are dropped, whatever their case.
        #expect(PRFilter.authors(in: "foo, @Foo, bar").rules.map(\.value) == ["foo", "bar"])
        #expect(PRFilter.authors(in: "").rules.isEmpty)
        #expect(PRFilter.authors(in: " , ").rules.isEmpty)

        let missingComma = PRFilter.authors(in: "foo bar, baz, acme/api")
        #expect(missingComma.rules.map(\.value) == ["baz"])
        #expect(missingComma.rejected == ["foo bar", "acme/api"])
    }

    @Test func sameRuleInAnotherCaseHasTheSameID() {
        #expect(rule(.repo, "Acme/API").id == rule(.repo, "acme/api").id)
        #expect(rule(.org, "acme").id != rule(.author, "acme").id)
    }

    // MARK: - Matching

    @Test func noRulesShowEverything() {
        #expect(PRFilter().shows(repo: "acme/api", author: "bob", mine: false))
        #expect(PRFilter().shows(repo: "acme/api", author: nil, mine: false))
    }

    @Test func hideRulesIgnoringCase() {
        let filter = PRFilter(hide: [rule(.org, "Acme"), rule(.repo, "other/Legacy"), rule(.author, "renovate[bot]")])
        #expect(!filter.shows(repo: "acme/api", author: "bob", mine: false))
        #expect(!filter.shows(repo: "other/legacy", author: "bob", mine: false))
        #expect(filter.shows(repo: "other/api", author: "bob", mine: false))
        // GraphQL gives app bots' logins without "[bot]".
        #expect(!filter.shows(repo: "other/api", author: "renovate", mine: false))
        // An org isn't a prefix of other orgs' names.
        #expect(filter.shows(repo: "acme-labs/api", author: "bob", mine: false))
    }

    @Test func onlyOrgsAndReposCombineEitherOr() {
        let filter = PRFilter(only: [rule(.org, "acme"), rule(.repo, "me/dotfiles")])
        #expect(filter.shows(repo: "acme/api", author: "bob", mine: false))
        #expect(filter.shows(repo: "me/dotfiles", author: "bob", mine: false))
        #expect(!filter.shows(repo: "me/blog", author: "bob", mine: false))
        // Places apply to your own PRs too.
        #expect(!filter.shows(repo: "me/blog", author: me, mine: true))
    }

    @Test func onlyAuthorsNarrowOnlyPlaces() {
        let filter = PRFilter(only: [rule(.org, "acme"), rule(.author, "alice"), rule(.author, "bob")])
        #expect(filter.shows(repo: "acme/api", author: "alice", mine: false))
        #expect(filter.shows(repo: "acme/api", author: "bob", mine: false))
        #expect(!filter.shows(repo: "acme/api", author: "carol", mine: false))
        #expect(!filter.shows(repo: "other/api", author: "alice", mine: false))
        #expect(!filter.shows(repo: "acme/api", author: nil, mine: false))
    }

    @Test func authorRulesLeaveYourOwnPRsAlone() {
        let only = PRFilter(only: [rule(.author, "alice")])
        #expect(only.shows(repo: "acme/api", author: me, mine: true))
        let hide = PRFilter(hide: [rule(.author, me)])
        #expect(hide.shows(repo: "acme/api", author: me, mine: true))
    }

    @Test func hideWinsOverOnly() {
        let filter = PRFilter(hide: [rule(.repo, "acme/legacy")], only: [rule(.org, "acme")])
        #expect(filter.shows(repo: "acme/api", author: "bob", mine: false))
        #expect(!filter.shows(repo: "acme/legacy", author: "bob", mine: false))
    }

    @Test func hideDraftsLeavesOutDraftsByOthers() {
        func draft(_ id: String, by author: String, isDraft: Bool = true) -> PullRequest {
            var pr = pr(id, in: "acme/api", by: author)
            pr.isDraft = isDraft
            return pr
        }
        let filter = PRFilter(hideDrafts: true)
        #expect(!filter.shows(draft("A", by: "bob"), mine: false))
        #expect(filter.shows(draft("B", by: "bob", isDraft: false), mine: false))
        #expect(filter.shows(draft("C", by: me), mine: true))
        // Off by default.
        #expect(PRFilter().shows(draft("A", by: "bob"), mine: false))

        let buckets: [Bucket: [PullRequest]] = [
            .direct: [draft("A", by: "bob"), draft("B", by: "bob", isDraft: false)],
            .mine: [draft("C", by: me)],
        ]
        let sections = MenuSections(buckets: buckets, staleDays: 30, hideBots: true, filter: filter, now: now)
        #expect(sections.toReview.map(\.id) == ["B"])
        #expect(sections.mine.map(\.id) == ["C"])
    }

    // MARK: - Saving

    @Test func savesAsJSON() {
        let filter = PRFilter(hide: [rule(.repo, "acme/legacy")], only: [rule(.org, "acme"), rule(.author, "alice")])
        #expect(PRFilter(rawValue: filter.rawValue) == filter)
        #expect(PRFilter(rawValue: "") == PRFilter())
        #expect(PRFilter(rawValue: "not json") == PRFilter())
        let drafts = PRFilter(hideDrafts: true)
        #expect(PRFilter(rawValue: drafts.rawValue) == drafts)
        #expect(drafts != PRFilter())
        // A list missing from the JSON is empty, and drafts are shown.
        #expect(PRFilter(rawValue: #"{"hide":[{"kind":"org","value":"acme"}]}"#) == PRFilter(hide: [rule(.org, "acme")]))
    }

    // MARK: - Panel and notifications

    @Test func panelLeavesOutFilteredPRs() {
        let buckets: [Bucket: [PullRequest]] = [
            .direct: [pr("D", in: "acme/legacy", by: "bob")],
            .team: [pr("T1", in: "acme/api", by: "carol"), pr("T2", in: "acme/api", by: "alice")],
            .reviewed: [pr("R", in: "acme/api", by: "carol")],
            .mine: [pr("M1", in: "acme/api", by: me), pr("M2", in: "acme/legacy", by: me)],
        ]
        let filter = PRFilter(hide: [rule(.repo, "acme/legacy")], only: [rule(.author, "alice")])
        let sections = MenuSections(buckets: buckets, staleDays: 30, hideBots: true, filter: filter, now: now)
        #expect(sections.toReview.map(\.id) == ["T2"])
        #expect(sections.reviewed.isEmpty)
        #expect(sections.mine.map(\.id) == ["M1"])
        #expect(sections.badgeCount == 1)
    }

    @Test func filteredPRsDontNotifyButAreRecorded() {
        let hidden = DiffSettings(filter: PRFilter(hide: [rule(.org, "o")]), now: now)
        let request = PRtyTimeCoreTests.pr("A", details: false)
        let filtered = diff([:], [.team: [request]], settings: hidden)
        #expect(filtered.notifications.isEmpty)
        #expect(filtered.snapshot.unread.isEmpty)
        #expect(filtered.snapshot.teamRequests == ["A"])

        // Removing the rule later doesn't announce it as a new request.
        let later = ActivityDiff.run(previous: filtered.snapshot, poll: poll([.team: [request]]), settings: DiffSettings(now: now))
        #expect(later.notifications.isEmpty)
    }

    @Test func filteredMergesDontNotify() {
        let settings = DiffSettings(filter: PRFilter(hide: [rule(.author, "alice")]), now: now)
        let merged = ClosedPR(id: "A", number: 9, title: "Title A", url: URL(string: "https://github.com/o/repo/pull/9")!,
                              repo: "o/repo", author: Actor(login: "alice"), merged: true, mergedBy: "bob")
        let seeded = ActivityDiff.run(previous: nil, poll: poll([.reviewed: [PRtyTimeCoreTests.pr("A")]]), settings: settings).snapshot
        let result = ActivityDiff.run(previous: seeded, poll: PollData(viewer: me, buckets: [:], closed: [merged]), settings: settings)
        #expect(result.notifications.isEmpty)
    }
}
