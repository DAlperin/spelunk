import XCTest
@testable import Spelunk

final class WorktreesTests: XCTestCase {
    private let porcelain = """
    worktree /src/repo
    HEAD 1111111111111111111111111111111111111111
    detached

    worktree /tmp/agents/t3-abc
    HEAD 2222222222222222222222222222222222222222
    branch refs/heads/t3/peek-drawer

    worktree /tmp/agents/old
    HEAD 3333333333333333333333333333333333333333
    branch refs/heads/old-try
    locked
    prunable gitdir file points to non-existent location

    worktree /Users/me/Library/Application Support/Spelunk/repo-x/checkouts/444444444444
    HEAD 4444444444444444444444444444444444444444
    detached

    """

    func testGitPorcelainGivesMainThenLinkedCheckouts() {
        let list = Worktrees.parseGit(porcelain)
        XCTAssertEqual(list.map(\.path), ["/src/repo", "/tmp/agents/t3-abc", "/tmp/agents/old",
                                          "/Users/me/Library/Application Support/Spelunk/repo-x/checkouts/444444444444"])
        XCTAssertEqual(list.map(\.kind), [.main, .linked, .linked, .linked])
        XCTAssertNil(list[0].branch)
        XCTAssertEqual(list[0].head, "1111111111111111111111111111111111111111")
        XCTAssertEqual(list[1].branch, "t3/peek-drawer")
        XCTAssertEqual(list[1].name, "t3/peek-drawer")
        XCTAssertEqual(list[0].name, "repo")
        XCTAssertTrue(list[2].locked)
        XCTAssertTrue(list[2].missing)
        XCTAssertFalse(list[1].locked || list[1].missing)
    }

    func testBareMainRepositoryIsLeftOut() {
        let list = Worktrees.parseGit("worktree /src/repo.git\nbare\n\nworktree /src/wt\nHEAD abc\nbranch refs/heads/main\n")
        XCTAssertEqual(list.map(\.path), ["/src/wt"])
    }

    func testJJWorkspaceListTakesNameCommitAndRoot() {
        let list = Worktrees.parseJJ("default\tabc123\t/src/repo\nagent\tdef456\t/src/repo-agent\nlost\t789\t\n")
        XCTAssertEqual(list.map(\.workspace), ["default", "agent"])
        XCTAssertEqual(list.map(\.head), ["abc123", "def456"])
        XCTAssertEqual(list[1].name, "agent")
        XCTAssertEqual(list[0].name, "repo")
    }

    func testMergeJoinsByPathAndHidesSpelunkCheckouts() {
        let git = Worktrees.parseGit(porcelain)
        let jj = Worktrees.parseJJ("default\taaaa\t/src/repo/\nagent\tbbbb\t/src/repo-agent\n")
        let merged = Worktrees.merge(git: git, jj: jj, hidden: ["/Users/me/Library/Application Support/Spelunk"])
        XCTAssertEqual(merged.map(\.path), ["/src/repo", "/tmp/agents/t3-abc", "/tmp/agents/old", "/src/repo-agent"])
        XCTAssertEqual(merged[0].kind, .main)
        XCTAssertEqual(merged[0].head, "aaaa", "jj's working-copy commit is newer than git's HEAD")
        XCTAssertEqual(merged[0].workspace, "default")
        XCTAssertEqual(merged[3].kind, .jjWorkspace)
    }

    func testDefaultWorkspaceIsMainWithoutGit() {
        let merged = Worktrees.merge(git: [], jj: Worktrees.parseJJ("agent\tb\t/x/agent\ndefault\ta\t/x/repo\n"), hidden: [])
        XCTAssertEqual(merged.first { $0.kind == .main }?.path, "/x/repo")
    }

    func testOrderPutsMainFirstThenMostRecentlyActive() {
        let now = Date()
        var a = Checkout(path: "/a", kind: .linked, branch: "a"); a.lastActivity = now.addingTimeInterval(-3600)
        var b = Checkout(path: "/b", kind: .linked, branch: "b"); b.lastActivity = now.addingTimeInterval(-10)
        let c = Checkout(path: "/c", kind: .linked, branch: "c")
        var m = Checkout(path: "/m", kind: .main); m.lastActivity = now.addingTimeInterval(-86400 * 3)
        XCTAssertEqual(Worktrees.ordered([a, c, m, b]).map(\.path), ["/m", "/b", "/a", "/c"])
        XCTAssertTrue(b.isActive(now: now))
        XCTAssertFalse(a.isActive(now: now))
    }

    func testActivityLabel() {
        let now = Date()
        XCTAssertNil(Worktrees.activityLabel(nil, now: now))
        XCTAssertEqual(Worktrees.activityLabel(now.addingTimeInterval(-30), now: now), "active now")
        XCTAssertEqual(Worktrees.activityLabel(now.addingTimeInterval(-600), now: now), "10 min ago")
        XCTAssertEqual(Worktrees.activityLabel(now.addingTimeInterval(-7200), now: now), "2 h ago")
        XCTAssertEqual(Worktrees.activityLabel(now.addingTimeInterval(-86400 * 2), now: now), "2 d ago")
    }

    func testStatusPathsFollowRenames() {
        XCTAssertEqual(Worktrees.statusPaths(" M src/a.rs\n?? notes.md\nR  old.rs -> new.rs\n"), ["src/a.rs", "notes.md", "new.rs"])
    }
}
