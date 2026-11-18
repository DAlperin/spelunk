import AppKit

/// What a repository window showed when it was last open, so it reopens the same way.
struct WindowSession: Codable, Equatable {
    var frame: String?
    var file: String?
    var line: Int?
    var sidebarTab: String?
    var inspectorPane: String?
    var showInspector: Bool?
    /// The pinned review being shown; nil for the working copy's.
    var review: String?
    var hunk: String?
    var overview: Bool?

    /// The window's frame, when it still fits on a connected screen.
    var restorableFrame: NSRect? {
        guard let s = frame else { return nil }
        let r = NSRectFromString(s)
        guard r.width >= 400, r.height >= 300 else { return nil }
        return NSScreen.screens.contains { $0.visibleFrame.intersects(r) } ? r : nil
    }
}

extension Workspace {
    private var sessionURL: URL { AppPaths.support(for: root).appendingPathComponent("window.json") }

    var currentSession: WindowSession {
        WindowSession(
            frame: window.map { NSStringFromRect($0.frame) },
            file: document?.isWorkingCopy == true ? document?.path : nil,
            line: cursor?.line ?? selection?.start.line,
            sidebarTab: sidebarTab.rawValue,
            inspectorPane: inspectorPane.rawValue,
            showInspector: showInspector,
            review: activeReviewKey,
            hunk: selectedHunkID,
            overview: reviewPage == .overview)
    }

    /// Writes the session when it differs from the one last written.
    func saveSession() {
        guard sessionRestored else { return }
        let s = currentSession
        guard s != lastSavedSession, let d = try? JSONEncoder().encode(s) else { return }
        try? d.write(to: sessionURL, options: .atomic)
        lastSavedSession = s
    }

    /// Saves the session every couple of seconds while the window is open, so a crash or a forced
    /// quit loses little.
    func startSavingSession() {
        sessionSaver?.cancel()
        sessionSaver = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                self?.saveSession()
            }
        }
    }

    /// Takes the window the workspace is shown in, and gives it its saved frame the first time.
    func attach(_ window: NSWindow) {
        let first = self.window == nil
        self.window = window
        guard first, let s = savedSession, let f = s.restorableFrame else { return }
        window.setFrame(f, display: true)
    }

    var savedSession: WindowSession? {
        (try? Data(contentsOf: sessionURL)).flatMap { try? JSONDecoder().decode(WindowSession.self, from: $0) }
    }

    /// Puts back the saved file, tabs and review. Returns false when there is no saved file to open.
    @discardableResult
    func restoreSession() -> Bool {
        defer { sessionRestored = true; startSavingSession() }
        guard let s = savedSession else { return false }
        lastSavedSession = s
        if let t = s.sidebarTab.flatMap(SidebarTab.init(rawValue:)) { sidebarTab = t }
        if let p = s.inspectorPane.flatMap(InspectorPane.init(rawValue:)) { inspectorPane = p }
        if let i = s.showInspector { showInspector = i }
        if let k = s.review, pinnedReviews.contains(where: { $0.target.key == k }) {
            activateReview(k, showList: false)
        }
        var opened = false
        if let f = s.file, allFileSet.contains(f) {
            open(CodeLocation(path: f, range: SourceRange(line: s.line ?? 0)), record: false)
            opened = true
        }
        if let id = s.hunk { restoreHunk(id, file: s.file) }
        if s.overview == true, review != nil, s.hunk == nil { reviewPage = .overview }
        return opened
    }

    /// Selects the saved hunk once the review's hunks have loaded. With a file reopened, the editor
    /// stays where it is; otherwise the hunk opens. Gives up after ten seconds.
    private func restoreHunk(_ id: String, file: String?) {
        let key = activeReviewKey
        Task { [weak self] in
            for _ in 0..<50 {
                guard let self, self.activeReviewKey == key, self.selectedHunkID == nil else { return }
                if let r = self.review, let h = r.allHunks.first(where: { $0.id == id }) {
                    if file == nil {
                        self.selectHunk(h)
                    } else {
                        self.selectedHunkID = h.id
                        if h.path == file, !self.contextPinned { self.contextFocus = .hunk; self.loadChangeContext(for: h) }
                    }
                    return
                }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }
}
