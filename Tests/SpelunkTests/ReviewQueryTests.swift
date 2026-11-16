import XCTest
@testable import Spelunk

final class ReviewQueryTests: XCTestCase {
    func testPullRequests() {
        XCTAssertEqual(ReviewQuery.parse("#123"), .pullRequest(123))
        XCTAssertEqual(ReviewQuery.parse("  123 "), .pullRequest(123))
        XCTAssertEqual(ReviewQuery.parse("pr 45"), .pullRequest(45))
        XCTAssertEqual(ReviewQuery.parse("PR#45"), .pullRequest(45))
        XCTAssertEqual(ReviewQuery.parse("https://github.com/acme/widgets/pull/9876/files"), .pullRequest(9876))
        XCTAssertEqual(ReviewQuery.parse("github.com/acme/widgets/pull/7"), .pullRequest(7))
    }

    func testLongNumbersAreCommitIds() {
        XCTAssertEqual(ReviewQuery.parse("1234567"), .revision("1234567"))
        XCTAssertEqual(ReviewQuery.parse("#1234567"), .pullRequest(1234567))
        XCTAssertEqual(ReviewQuery.parse("#0"), .revision("#0"))
    }

    func testRanges() {
        XCTAssertEqual(ReviewQuery.parse("trunk()..@"), .range(from: "trunk()", to: "@"))
        XCTAssertEqual(ReviewQuery.parse("main...feature"), .range(from: "main", to: "feature"))
        XCTAssertEqual(ReviewQuery.parse("abc .. def"), .range(from: "abc", to: "def"))
        XCTAssertEqual(ReviewQuery.parse("..@-"), .range(from: "", to: "@-"))
        XCTAssertEqual(ReviewQuery.parse("origin/main.."), .range(from: "origin/main", to: ""))
    }

    func testRevsets() {
        XCTAssertEqual(ReviewQuery.parse("qqtqomnp"), .revision("qqtqomnp"))
        XCTAssertEqual(ReviewQuery.parse("@-"), .revision("@-"))
        XCTAssertEqual(ReviewQuery.parse("release/v1.2"), .revision("release/v1.2"))
        XCTAssertEqual(ReviewQuery.parse("ancestors(a..b, 3)"), .revision("ancestors(a..b, 3)"))
        XCTAssertEqual(ReviewQuery.parse("a..b | c"), .revision("a..b | c"))
        XCTAssertEqual(ReviewQuery.parse("description(\"a..b\")"), .revision("description(\"a..b\")"))
        XCTAssertEqual(ReviewQuery.parse("a::b"), .revision("a::b"))
        XCTAssertEqual(ReviewQuery.parse("   "), .empty)
    }

    func testDirectTargets() {
        XCTAssertEqual(ReviewQuery.parse("#12").directTarget(jj: true), .githubPR(12))
        XCTAssertEqual(ReviewQuery.parse("a..b").directTarget(jj: true), .jj(from: "a", to: "b"))
        XCTAssertEqual(ReviewQuery.parse("..").directTarget(jj: true), .jj(from: "trunk()", to: "@"))
        XCTAssertEqual(ReviewQuery.parse("main..").directTarget(jj: false), .git(base: "main", head: nil))
        XCTAssertEqual(ReviewQuery.parse("main..topic").directTarget(jj: false), .git(base: "main", head: "topic"))
        XCTAssertNil(ReviewQuery.parse("qqtqomnp").directTarget(jj: true))
    }

    func testLogParsing() {
        let s = ReviewResolver.separator
        let out = "ttxntyot\(s)Effectors: a library\(s)2 days ago\(s)main push-x\(s)\nnlxxmlzm\(s)\(s)5 minutes ago\(s)\(s)empty\n"
        let c = ReviewResolver.candidates(fromLog: out)
        XCTAssertEqual(c.count, 2)
        XCTAssertEqual(c[0], ReviewCandidate(id: "ttxntyot", title: "Effectors: a library", age: "2 days", bookmarks: ["main", "push-x"]))
        XCTAssertEqual(c[1], ReviewCandidate(id: "nlxxmlzm", title: "(no description)", age: "5 minutes", isEmpty: true))
        XCTAssertEqual(ReviewResolver.candidates(fromLog: "abc1234\(s)Fix it\(s)3 weeks ago\n").first?.title, "Fix it")
    }

    func testComplaintAndSummary() {
        let r = ShellResult(status: 1, stdout: "", stderr: "Error: Revision `nope` doesn't exist\nHint: something\n")
        XCTAssertEqual(ReviewResolver.complaint(r), "Revision `nope` doesn't exist")
        let json = #"{"author":{"login":"sam"},"isDraft":false,"number":4,"state":"MERGED","title":"Add a thing"}"#
        XCTAssertEqual(ReviewResolver.pullRequestSummary(json: json), "Add a thing · sam · merged")
        XCTAssertNil(ReviewResolver.pullRequestSummary(json: "not json"))
    }

    func testRecents() {
        let a = ReviewTarget.jj(from: "aaaa-", to: "aaaa"), b = ReviewTarget.githubPR(3)
        let t0 = Date(timeIntervalSince1970: 0), t1 = Date(timeIntervalSince1970: 60)
        var list = ReviewRecents.adding(a, title: "First", at: t0, to: [])
        list = ReviewRecents.adding(b, title: "#3 Second", at: t0, to: list)
        XCTAssertEqual(list.map(\.target), [b, a])
        list = ReviewRecents.adding(a, title: "", at: t1, to: list)
        XCTAssertEqual(list.map(\.target), [a, b])
        XCTAssertEqual(list[0].title, "First")
        XCTAssertEqual(list[0].at, t1)
        for i in 0..<30 { list = ReviewRecents.adding(.githubPR(100 + i), title: "", at: t1, to: list) }
        XCTAssertEqual(list.count, ReviewRecents.limit)
    }

    @MainActor func testKinds() {
        XCTAssertEqual(ReviewPickerModel.kind(of: ReviewTarget.jj(from: "abcd-", to: "abcd")), "Change")
        XCTAssertEqual(ReviewPickerModel.kind(of: ReviewTarget.jj(from: "trunk()", to: "@")), "Range")
        XCTAssertEqual(ReviewPickerModel.identity(of: ReviewTarget.jj(from: "trunk()", to: "@")), "trunk()..@")
        XCTAssertEqual(ReviewPickerModel.identity(of: ReviewTarget.jj(from: "abcd-", to: "abcd")), "abcd")
        XCTAssertEqual(ReviewPickerModel.kind(of: ReviewTarget.git(base: "HEAD", head: nil)), "Uncommitted")
    }
}
