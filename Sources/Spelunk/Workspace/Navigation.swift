import Foundation

/// Why the editor moved. Navigation state (the current code-path step, which subject the context
/// pane shows, whether the diff is shown) is decided here from the reason, in one place.
enum NavReason: Equatable {
    case hunk, step, thread, symbol, definition, reference, history, citation, search, manual
    /// Opening a file from the Files tab or the palette; `search` is a result in the Search tab.
    case browse
    /// A click inside the code: updates the symbol context but is not a move.
    case click
}

extension Workspace {
    /// Starts a navigation and returns its generation. Async work started for it (loading a review
    /// document, resolving a definition) commits only while the generation is still current, so a
    /// slow answer never moves the editor after the user has gone somewhere else.
    @discardableResult
    func beginNavigation(_ reason: NavReason) -> Int {
        navGeneration += 1
        navReason = reason
        if reason != .step && reason != .click { traces.currentStepID = nil }
        // A hunk may be a card of the page being shown; `selectHunk` decides.
        if reason != .click && reason != .hunk { reviewPage = nil }
        switch reason {
        case .hunk:
            Guide.shared.note(.steppedHunk)
            diffShown = true
            if !contextPinned { contextFocus = .hunk }
        case .symbol, .click, .definition:
            if !contextPinned { contextFocus = .symbol }
        case .thread:
            diffShown = true
        case .browse, .search:
            Guide.shared.note(.openedFile)
            if review?.follows == true { diffShown = false }
        case .history:
            Guide.shared.note(.wentBack)
        default:
            break
        }
        return navGeneration
    }

    func isCurrentNavigation(_ generation: Int) -> Bool { generation == navGeneration }

    /// The context pane shows the selected hunk's change context (rather than a symbol).
    var showsHunkContext: Bool {
        reviewing && changeContext != nil && contextFocus == .hunk && !contextPinned
    }

    /// Closes the review being shown and returns to the working copy: its head rust-analyzer stops,
    /// and a file open at the review's version reopens as the working copy at the same line.
    func closeActiveReview() {
        guard let key = activeReviewKey else { return }
        let doc = document, line = cursor?.line ?? 0
        closeReview(key)
        Guide.shared.note(.closedReview)
        if let doc, !doc.isWorkingCopy, doc.side != .old {
            open(CodeLocation(path: doc.path, range: SourceRange(line: line)), record: false, reason: .manual)
        }
        statusMessage = "Back to the working copy"
    }

    /// Makes a review active (nil: the working-copy review). Selection that belongs to the previous
    /// review is cleared, and a review with no hunk selected shows its front page.
    /// `showList` brings the Review tab forward, for requests to open a review rather than to close one.
    func activateReview(_ key: String?, showList: Bool = true) {
        if key != nil { Guide.shared.note(.openedReview) }
        if key != activeReviewKey {
            diffShown = true
            reviewSide = .after
            activeReviewKey = key
            selectedHunkID = nil
            changeContext = nil
            commentDraft = nil
            currentThreadID = nil
            splitDocument = nil
            traces.currentStepID = nil
            reviewPage = nil
        }
        if showList { sidebarTab = .changes }
        if let r = review, !r.follows {
            Task {
                await checkFreshness([r])
                if case .githubPR = r.target { await r.refreshPullRequest() }
            }
        }
        if showList, review != nil, selectedHunkID == nil { reviewPage = .overview }
    }
}
