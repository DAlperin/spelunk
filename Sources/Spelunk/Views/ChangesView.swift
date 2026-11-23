import SwiftUI

/// The working-copy review plus any pinned reviews, as tabs.
/// The active review (working copy or a pinned one, chosen from the toolbar).
struct ReviewTabsView: View {
    @Bindable var ws: Workspace

    var body: some View {
        if let r = ws.review {
            ChangesView(ws: ws, review: r).id(r.target.key)
        } else {
            NoReviewView(ws: ws)
        }
    }
}

/// Puts a pinned review's change into the working copy, after confirmation.
struct CheckoutMenu: View {
    @Bindable var ws: Workspace
    let review: ReviewSession
    /// Icon only, for a narrow sidebar.
    var compact = false
    @State private var options: [ReviewSession.CheckoutOption] = []
    @State private var pending: ReviewSession.CheckoutOption?

    var body: some View {
        Menu {
            if options.isEmpty { Text("Nothing to check out") }
            ForEach(options) { o in Button(o.label) { pending = o } }
        } label: {
            if compact { Image(systemName: "arrow.down.to.line") } else { Label("Check out", systemImage: "arrow.down.to.line") }
        }
        .help("Check out this change into the working copy")
        .fixedSize()
        .task(id: review.target.key) { options = await review.checkoutOptions(repoVCS: ws.vcs.kind) }
        .onChange(of: review.pullRequest?.headSha) { Task { options = await review.checkoutOptions(repoVCS: ws.vcs.kind) } }
        .confirmationDialog(pending?.label ?? "", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })) {
            Button("Check Out") {
                if let o = pending { Task { await ws.checkOut(review, o) } }
                pending = nil
            }
            Button("Cancel", role: .cancel) { pending = nil }
        } message: {
            Text(((pending?.detail.isEmpty ?? true) ? "" : pending!.detail + "\n\n") + (pending?.steps.map { $0.joined(separator: " ") }.joined(separator: "\n") ?? ""))
        }
    }
}

/// What a fixed review was loaded at, how it relates to `@`, and a notice with Reload once the
/// repository or the pull request has moved past it.
struct FreshnessLine: View {
    @Bindable var ws: Workspace
    @Bindable var review: ReviewSession

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let notice {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "exclamationmark.arrow.triangle.2.circlepath").foregroundStyle(Tint.caution)
                    Text(verbatim: notice).font(.caption).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if review.freshness == .gone {
                        Button("Close") { ws.closeReview(review.target.key) }.buttonStyle(.link).font(.caption)
                    } else {
                        Button("Reload") { reload() }.buttonStyle(.link).font(.caption)
                    }
                }
                .noticeBox(Tint.caution)
            }
            if review.workingCopyRelation == "@" {
                HStack(spacing: 4) {
                    Text("This change is checked out, and the working-copy review follows it live.")
                    Button("Switch") { ws.activateReview(nil) }.buttonStyle(.link)
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 4) {
                Text(verbatim: summary).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 4)
                if review.pullRequest == nil { HeadIntelButton(review: review).fixedSize() }
                Button { reload() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless).help("Reload this review from the repository")
            }
            .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var name: String { review.changeID ?? review.shortLabel }

    private var notice: String? {
        if review.pushedSinceLoad { return "New commits were pushed to the pull request since it loaded." }
        switch review.freshness {
        case .current: return nil
        case .rewritten: return "\(name) was rewritten since it loaded; this review shows the old commits."
        case .gone: return "\(name) no longer exists: it was abandoned or hidden."
        }
    }

    private var summary: String {
        var parts: [String] = []
        if let h = review.loadedHead { parts.append("Fixed at " + h.prefix(8)) } else { parts.append("Fixed") }
        if let t = review.lastLoaded { parts.append("loaded " + t.formatted(date: .omitted, time: .shortened)) }
        switch review.workingCopyRelation {
        case "@": parts.append("checked out as @")
        case "@-": parts.append("parent of @")
        default: break
        }
        return parts.joined(separator: " · ")
    }

    private func reload() {
        Task {
            await review.load()
            await ws.checkFreshness([review])
            if case .githubPR = review.target { await review.refreshPullRequest() }
        }
    }
}

/// Says that `@` is now a different change, with a way to review the one it was.
struct MoveNotice: View {
    @Bindable var ws: Workspace
    let move: WorkingCopyMove

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "arrow.triangle.branch").foregroundStyle(Tint.caution)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: "@ moved at \(move.at.formatted(date: .omitted, time: .shortened))").font(.caption.weight(.semibold))
                let showingPrevious = move.previousIsParent && ws.workingReview?.showsParent == true
                Text(verbatim: showingPrevious
                     ? "\(move.previous) is now @-. The new @, \(move.current), is empty, so this review still shows \(move.previous)."
                     : move.previousIsParent
                     ? "\(move.previous) is now @-; this review shows the new @, \(move.current)."
                     : "It was \(move.previous) and is now \(move.current).")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if !showingPrevious {
                    Button("Review \(move.previous)") { ws.startReview(.jj(from: move.previous + "-", to: move.previous)) }
                        .buttonStyle(.link).font(.caption)
                }
            }
            Spacer(minLength: 0)
            Button { ws.workingCopyMove = nil } label: { Image(systemName: "xmark") }
                .buttonStyle(.borderless).font(.caption).help("Dismiss")
        }
        .noticeBox(Tint.caution)
    }
}

struct ChangesView: View {
    @Bindable var ws: Workspace
    @Bindable var review: ReviewSession
    @State private var descriptionOpen = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            switch review.state {
            case .loading(let s):
                ProgressView(s).frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed(let e):
                SidebarMessage(icon: "exclamationmark.triangle", title: "Could not load \(review.tracksWorkingCopy ? "the working copy" : ReviewTargetMenu.name(review))", detail: e) {
                    Button("Retry") { Task { await review.load() } }
                    if !review.tracksWorkingCopy { Button("Close Review") { ws.closeReview(review.target.key) } }
                }
            default:
                if review.files.isEmpty {
                    SidebarMessage(icon: "checkmark.circle", title: review.tracksWorkingCopy ? "Working copy has no changes" : "No changes",
                                   detail: review.tracksWorkingCopy && ws.vcs.kind == .jj ? "@ is empty. Its parent change is not part of this review." : nil) {
                        if review.tracksWorkingCopy {
                            Button(ws.vcs.kind == .jj ? "Review the Parent Change (@-)" : "Review the Last Commit") {
                                ws.startReview(ws.vcs.kind == .jj ? .jj(from: "@--", to: "@-") : .git(base: "HEAD~1", head: "HEAD"))
                            }
                        }
                    }
                } else {
                    ReviewOverviewRow(ws: ws, review: review)
                    switch review.listMode {
                    case .importance: tierList
                    case .files: fileList
                    case .threads:
                        if let pr = review.pullRequest { ReviewThreadsList(ws: ws, review: review, pr: pr) } else { tierList }
                    }
                }
            }
        }
    }

    // MARK: Header

    var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            if review.tracksWorkingCopy, let m = ws.workingCopyMove { MoveNotice(ws: ws, move: m) }
            if let pr = review.pullRequest {
                prHeader(pr)
            } else {
                HStack(spacing: 6) {
                    if let id = review.changeID {
                        Text(verbatim: (review.showsParent ? "@- " : review.tracksWorkingCopy ? "@ " : "") + id).font(.caption.monospaced()).foregroundStyle(Tint.changeID)
                    }
                    if !review.files.isEmpty {
                        Text(verbatim: "· \(review.files.count) files · +\(review.addedCount) −\(review.removedCount)")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if review.follows {
                        HStack(spacing: 3) { Circle().fill(Tint.positive).frame(width: 6, height: 6); Text("following @") }
                            .font(.caption).foregroundStyle(.secondary).help("Reloads as files change on disk and as @ moves")
                    } else {
                        CheckoutMenu(ws: ws, review: review).controlSize(.small)
                    }
                }
                Text(review.title).font(.headline).lineLimit(3)
                if review.showsParent {
                    Text("@ is empty, so this shows its parent. Once @ has changes, it shows them instead.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if !review.follows { FreshnessLine(ws: ws, review: review) }
                if let n = review.linkedPR {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.triangle.pull").font(.caption)
                        Text(verbatim: "PR #\(n)").font(.caption.monospaced().weight(.semibold))
                        if let b = review.linkedBookmark { Text(verbatim: b).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(1) }
                        if let pr = review.pullRequest { ChecksSummary(checks: pr.checks) }
                        Spacer()
                        if review.linkedInSync == false {
                            Text("local ahead of push").font(.caption).foregroundStyle(Tint.caution)
                                .help("The pull request's comments anchor to the pushed head; lines may not match until you push.")
                        }
                        Button("Threads") { review.listMode = .threads }.buttonStyle(.link).font(.caption)
                    }
                    .noticeBox(Tint.positive, padding: 6)
                }
                if let e = review.githubError { Text(e).font(.caption).foregroundStyle(Tint.negative).lineLimit(2) }
            }
            if !review.rangeCommits.isEmpty { CommitStepper(review: review) }
            if !review.files.isEmpty {
                ImportanceBar(review: review)
                HStack(spacing: 8) {
                    let p = review.progress
                    if p.total > 0 {
                        ProgressView(value: Double(p.viewed), total: Double(p.total)).frame(minWidth: 30, maxWidth: 70)
                        Text(verbatim: "\(p.viewed)/\(p.total) important reviewed").font(.caption).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                    } else {
                        Text("Nothing important; only low-signal changes").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    if let pr = review.pullRequest {
                        let open = pr.threads.filter { !$0.isResolved }.count
                        if open > 0 {
                            Text(verbatim: "● \(open) unresolved").font(.caption).foregroundStyle(Tint.caution).lineLimit(1).fixedSize()
                        }
                    }
                    Spacer()
                    TriageMenu(ws: ws, review: review)
                }
                Picker("", selection: $review.listMode) {
                    ForEach(ReviewSession.ListMode.allCases.filter { $0 != .threads || review.pullRequest != nil }) { m in Text(m.rawValue).tag(m) }
                }
                .pickerStyle(.segmented).labelsHidden().controlSize(.small)
                .id(review.pullRequest != nil)
                if review.listMode != .threads {
                    ReviewFilterBar(review: review)
                }
            }
            if !review.ruleErrors.isEmpty {
                Label(review.ruleErrors.count == 1 ? "1 rule error" : "\(review.ruleErrors.count) rule errors", systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(Tint.negative)
                    .onTapGesture { RulesFiles.openUserRules() }
                    .help(review.ruleErrors.joined(separator: "\n"))
            }
            if let s = review.ruleState {
                HStack(spacing: 4) { ProgressView().controlSize(.mini); Text(s).lineLimit(1).truncationMode(.tail) }
                    .font(.caption).foregroundStyle(.secondary)
            }
            if review.triaging || review.classifyState?.hasPrefix("Classifying") == true {
                HStack(spacing: 4) {
                    ProgressView().controlSize(.mini)
                    Text(review.triaging ? (review.triageState ?? "Triaging") : (review.classifyState ?? "")).lineLimit(1)
                }
                .font(.caption).foregroundStyle(Tint.claude)
            }
        }
        .padding(.horizontal, 10).padding(.top, 4).padding(.bottom, 8)
    }

    @ViewBuilder func prHeader(_ pr: GitHubService.PullRequestDetails) -> some View {
        HStack(spacing: 6) {
            Text(verbatim: "#" + String(pr.number)).font(.callout.monospaced().weight(.semibold)).fixedSize()
            Tag(pr.isDraft ? "Draft" : pr.state.capitalized, tint: pr.isDraft ? .secondary : pr.state == "OPEN" ? Tint.positive : Tint.merged).fixedSize()
            ChecksSummary(checks: pr.checks).fixedSize()
            Spacer(minLength: 4)
            // Labels give way to icons as the sidebar narrows; nothing wraps.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    HeadIntelButton(review: review).fixedSize()
                    CheckoutMenu(ws: ws, review: review).controlSize(.small)
                }
                HStack(spacing: 6) {
                    HeadIntelButton(review: review).fixedSize()
                    CheckoutMenu(ws: ws, review: review, compact: true).controlSize(.small)
                }
                HStack(spacing: 6) {
                    HeadIntelButton(review: review, compact: true).fixedSize()
                    CheckoutMenu(ws: ws, review: review, compact: true).controlSize(.small)
                }
            }
        }
        .lineLimit(1)
        Text(pr.title).font(.headline).lineLimit(3)
        HStack(spacing: 4) {
            Text(verbatim: "\(pr.author) → \(pr.baseRef)")
            if let d = pr.reviewDecision {
                Text("·")
                Text(d == "REVIEW_REQUIRED" ? "review required" : d.replacingOccurrences(of: "_", with: " ").lowercased())
                    .foregroundStyle(d == "APPROVED" ? Tint.positive : d == "CHANGES_REQUESTED" ? Tint.negative : .secondary)
            }
        }
        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
        FreshnessLine(ws: ws, review: review)
        if let b = review.linkedBookmark {
            HStack(spacing: 4) {
                Image(systemName: "link").font(.caption2)
                Text(verbatim: "local review of \(b)").lineLimit(1).truncationMode(.middle)
                if let sync = review.linkedInSync {
                    Text("·")
                    Text(sync ? "matches pushed head" : "local ahead of push").foregroundStyle(sync ? Tint.positive : Tint.caution)
                        .help(sync ? "" : "Comments anchor to the pushed head; lines may not match until you push.")
                }
            }
            .font(.caption).foregroundStyle(.secondary)
        }
        if !review.body.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text(Prose.unwrap(review.body)).font(.caption).foregroundStyle(.secondary).lineLimit(descriptionOpen ? 30 : 2)
                    .textSelection(.enabled)
                Button(descriptionOpen ? "Less" : "More") { descriptionOpen.toggle() }.buttonStyle(.link).font(.caption)
            }
        }
    }

    // MARK: Lists

    var selection: Binding<String?> {
        Binding(get: { ws.selectedHunkID }, set: { id in
            if let id, let h = review.allHunks.first(where: { $0.id == id }) { ws.selectHunk(h) }
        })
    }

    var tierList: some View {
        let filtering = review.isFiltering
        let sections: [(tier: ChangeTier, items: [TierSection.Item], hunks: [Hunk])] = review.tierSections.compactMap { section in
            if !filtering { return (section.tier, section.items, section.hunks) }
            var items: [TierSection.Item] = []
            var keptHunks: [Hunk] = []
            for item in section.items {
                switch item {
                case .hunk(let h):
                    if review.matchesFilter(h) {
                        items.append(.hunk(h))
                        keptHunks.append(h)
                    }
                case .group(let g, let members):
                    let matched = members.filter(review.matchesFilter)
                    if !matched.isEmpty {
                        items.append(.group(g, matched))
                        keptHunks.append(contentsOf: matched)
                    }
                }
            }
            return items.isEmpty ? nil : (section.tier, items, keptHunks)
        }
        let low = ChangeTier.lowSignal.flatMap { review.hunks(in: $0) }.filter { !filtering || review.matchesFilter($0) }
        return Group {
            if filtering && sections.isEmpty && low.isEmpty {
                SidebarMessage(icon: "line.3.horizontal.decrease.circle", title: "No matching hunks",
                               detail: "Try clearing the filter or showing viewed hunks.") {
                    Button("Clear filters") { review.clearFilters() }
                }
            } else {
                List(selection: selection) {
                    if review.grouping || review.groupState != nil {
                        HStack(spacing: 4) {
                            if review.grouping { ProgressView().controlSize(.mini) }
                            Text(review.groupState ?? "").lineLimit(1).truncationMode(.tail)
                        }
                        .font(.caption).foregroundStyle(Tint.claude).selectionDisabled()
                    }
                    ForEach(sections, id: \.tier) { section in
                        let hs = section.hunks
                        Section {
                            ForEach(section.items) { item in
                                switch item {
                                case .hunk(let h):
                                    ImportantHunkRow(review: review, hunk: h, selected: ws.selectedHunkID == h.id).tag(h.id).id(h.id)
                                case .group(let g, let members):
                                    GroupRow(review: review, group: g, hunks: members, shown: ws.reviewPage == .group(g.id)) { ws.toggleCards(.group(g.id)) }
                                        .selectionDisabled()
                                    if filtering || review.expandedGroups.contains(g.id) {
                                        ForEach(members) { h in
                                            ImportantHunkRow(review: review, hunk: h, selected: ws.selectedHunkID == h.id, showTier: review.tier(of: h) != section.tier)
                                                .padding(.leading, 14)
                                                .overlay(alignment: .leading) { Rectangle().fill(Color.secondary.opacity(0.25)).frame(width: 1.5).padding(.leading, 5) }
                                                .tag(h.id).id(h.id)
                                        }
                                    }
                                }
                            }
                        } header: {
                            HStack(spacing: 5) {
                                Image(systemName: section.tier.glyph).font(.glyph).foregroundStyle(section.tier.color)
                                Text(section.tier.title).foregroundStyle(section.tier.color)
                                Spacer()
                                Text(verbatim: "\(hs.filter(review.isViewed).count)/\(hs.count)").foregroundStyle(.secondary)
                            }
                        }
                    }
                    if !low.isEmpty {
                        Section {
                            LowSignalBox(review: review, hunks: low, open: $review.showLowSignal, shown: ws.reviewPage == .lowSignal) { ws.toggleCards(.lowSignal) }
                                .selectionDisabled()
                            if filtering || review.showLowSignal {
                                ForEach(ChangeTier.lowSignal) { tier in
                                    ForEach(review.hunks(in: tier).filter { !filtering || review.matchesFilter($0) }) { h in
                                        LowSignalRow(review: review, hunk: h).tag(h.id).id(h.id)
                                    }
                                }
                            }
                        }
                    }
                }
                .listStyle(.sidebar)
                .modifier(FollowsSelection(id: ws.selectedHunkID))
            }
        }
    }

    @ViewBuilder func row(_ h: Hunk) -> some View {
        if review.tier(of: h).isLowSignal { LowSignalRow(review: review, hunk: h).tag(h.id) }
        else { ImportantHunkRow(review: review, hunk: h, selected: ws.selectedHunkID == h.id).tag(h.id) }
    }

    var fileList: some View {
        let filtering = review.isFiltering
        let visibleFiles: [(file: FileDiff, hunks: [Hunk])] = review.files
            .sorted { review.fileTier($0) < review.fileTier($1) }
            .compactMap { f in
                let hs = filtering ? f.hunks.filter(review.matchesFilter) : f.hunks
                return hs.isEmpty ? nil : (f, hs)
            }
        return Group {
            if filtering && visibleFiles.isEmpty {
                SidebarMessage(icon: "line.3.horizontal.decrease.circle", title: "No matching hunks",
                               detail: "Try clearing the filter or showing viewed hunks.") {
                    Button("Clear filters") { review.clearFilters() }
                }
            } else {
                List(selection: selection) {
                    ForEach(visibleFiles, id: \.file.id) { entry in
                        let f = entry.file
                        Section {
                            ForEach(entry.hunks) { h in
                                if review.tier(of: h).isLowSignal { LowSignalRow(review: review, hunk: h).tag(h.id).id(h.id) }
                                else { ImportantHunkRow(review: review, hunk: h, selected: ws.selectedHunkID == h.id).tag(h.id).id(h.id) }
                            }
                        } header: {
                            HStack {
                                Image(systemName: review.fileTier(f).glyph).font(.glyph).foregroundStyle(review.fileTier(f).color)
                                Text(f.path).lineLimit(1).truncationMode(.middle)
                                Spacer()
                                Text(verbatim: "+\(f.addedCount) −\(f.removedCount)").font(.caption2.monospaced()).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .listStyle(.sidebar)
                .modifier(FollowsSelection(id: ws.selectedHunkID))
            }
        }
    }
}

/// Scrolls a list just far enough to show the row with `id` whenever `id` changes, so stepping
/// through hunks from the keyboard or the editor keeps the selected row in view.
struct FollowsSelection: ViewModifier {
    let id: String?
    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content.onChange(of: id) { _, new in
                guard let new else { return }
                // On the next turn, once a group the hunk is in has expanded; and again once the row is
                // laid out, since the first scroll goes by an estimated row height.
                DispatchQueue.main.async {
                    proxy.scrollTo(new)
                    DispatchQueue.main.async { proxy.scrollTo(new) }
                }
            }
        }
    }
}

/// A row for related hunks inside the importance list. Its chevron folds the members away; the
/// rest of the row shows them as a page of cards.
struct GroupRow: View {
    @Bindable var review: ReviewSession
    let group: HunkGroup
    let hunks: [Hunk]
    /// The group's page is the one in the editor area.
    var shown = false
    var showPage: () -> Void = {}
    var body: some View {
        let open = review.expandedGroups.contains(group.id)
        HStack(spacing: 6) {
            Button {
                if open { review.expandedGroups.remove(group.id) } else { review.expandedGroups.insert(group.id) }
            } label: {
                Image(systemName: "chevron.right").font(.glyph).rotationEffect(.degrees(open ? 90 : 0))
                    .foregroundStyle(.secondary).frame(width: 10, height: 20).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(open ? "Hide the group's hunks in the list" : "List the group's hunks")
            Button(action: showPage) {
            HStack(spacing: 6) {
                Image(systemName: group.glyph).font(.subheadline)
                    .foregroundStyle(group.kind == .claude ? Tint.claude : group.kind == .removes ? Tint.negative : group.kind == .adds ? Tint.positive : .secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(group.title).font(.callout.weight(.medium)).lineLimit(1).truncationMode(.tail)
                    Text(verbatim: "\(hunks.count) hunks · \(Set(hunks.map(\.path)).count) files" + (group.rationale.map { " · " + $0 } ?? ""))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                }
                Spacer(minLength: 4)
                Text(verbatim: "\(hunks.filter(review.isViewed).count)/\(hunks.count)").font(.caption2.monospaced()).foregroundStyle(.secondary).fixedSize()
            }
            .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help((group.rationale ?? group.title) + (shown ? "\nClick to go back to the selected hunk in its file (G)" : "\nClick to read the group's hunks as one page (G)"))
        }
        .padding(.vertical, 3)
        .listRowBackground(shown ? RoundedRectangle(cornerRadius: Radius.box, style: .continuous).fill(Color.secondary.opacity(0.18)).padding(.horizontal, 10) : nil)
    }
}

struct GroupHeader: View {
    let review: ReviewSession
    let group: HunkGroup
    let hunks: [Hunk]
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: group.glyph).font(.glyph)
                .foregroundStyle(group.kind == .claude ? Tint.claude : group.kind == .removes ? Tint.negative : group.kind == .adds ? Tint.positive : .secondary)
            Text(group.title).lineLimit(1).truncationMode(.tail).help(group.rationale ?? group.title)
            Spacer(minLength: 4)
            Text(verbatim: "\(hunks.filter(review.isViewed).count)/\(hunks.count) · \(Set(hunks.map(\.path)).count) files")
                .foregroundStyle(.secondary).fixedSize()
        }
    }
}

/// Compact filter bar for the review list: text query, unviewed-only toggle, and active tier chip.
struct ReviewFilterBar: View {
    @Bindable var review: ReviewSession

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                HStack(spacing: 4) {
                    Image(systemName: "magnifyingglass").font(.caption2).foregroundStyle(.secondary)
                    TextField("Filter hunks…", text: $review.filterQuery)
                        .textFieldStyle(.plain)
                        .font(.caption)
                        .onKeyPress(.escape) { review.filterQuery = ""; return .handled }
                    if !review.filterQuery.isEmpty {
                        Button { review.filterQuery = "" } label: { Image(systemName: "xmark.circle.fill").font(.caption2) }
                            .buttonStyle(.borderless).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 6).padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: Radius.box, style: .continuous).fill(Color.secondary.opacity(0.08)))
                Button { review.filterUnviewedOnly.toggle() } label: {
                    Text("Unviewed")
                        .font(.caption2.weight(review.filterUnviewedOnly ? .semibold : .regular))
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .foregroundStyle(review.filterUnviewedOnly ? Color.white : Color.secondary)
                        .background(RoundedRectangle(cornerRadius: Radius.box, style: .continuous)
                            .fill(review.filterUnviewedOnly ? Color.accentColor : Color.secondary.opacity(0.1)))
                }
                .buttonStyle(.plain)
                .fixedSize()
                .help("Show only hunks not yet marked viewed")
            }
            if let tf = review.filterTier {
                HStack(spacing: 4) {
                    Text("Tier:").font(.caption2).foregroundStyle(.secondary)
                    Button { review.filterTier = nil } label: {
                        HStack(spacing: 3) {
                            Text(tf.label)
                            Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                        }
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(tierColor(tf).opacity(0.16), in: Capsule())
                        .foregroundStyle(tierColor(tf))
                    }
                    .buttonStyle(.plain)
                    .help("Click to show all tiers")
                    Spacer()
                }
            }
        }
    }

    private func tierColor(_ tf: ReviewSession.TierFilter) -> Color {
        switch tf {
        case .tier(let t): t.color
        case .lowSignal: .secondary
        }
    }
}

/// One proportional bar for the tier mix, with clickable segments and counts to filter by tier.
struct ImportanceBar: View {
    @Bindable var review: ReviewSession

    var body: some View {
        let counts = ChangeTier.important.map { ($0, review.hunks(in: $0).count) }
        let low = ChangeTier.lowSignal.reduce(0) { $0 + review.hunks(in: $1).count }
        let total = max(1, counts.reduce(0) { $0 + $1.1 } + low)
        VStack(alignment: .leading, spacing: 3) {
            GeometryReader { g in
                HStack(spacing: 2) {
                    ForEach(counts.filter { $0.1 > 0 }, id: \.0) { t, n in
                        let selected = review.filterTier == .tier(t)
                        RoundedRectangle(cornerRadius: 2)
                            .fill(t.color.opacity(review.filterTier == nil || selected ? 1 : 0.3))
                            .frame(width: max(4, g.size.width * CGFloat(n) / CGFloat(total)))
                            .onTapGesture { toggle(.tier(t)) }
                            .help("Click to filter to \(t.title.lowercased()) hunks")
                    }
                    if low > 0 {
                        let selected = review.filterTier == .lowSignal
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color.secondary.opacity(review.filterTier == nil || selected ? 0.35 : 0.14))
                            .onTapGesture { toggle(.lowSignal) }
                            .help("Click to filter to low-signal hunks")
                    }
                }
            }
            .frame(height: 5)
            HStack(spacing: 4) {
                ForEach(counts.filter { $0.1 > 0 }, id: \.0) { t, n in
                    let selected = review.filterTier == .tier(t)
                    Button { toggle(.tier(t)) } label: {
                        Text(verbatim: "\(n) \(t.title.lowercased())")
                            .fontWeight(selected ? .semibold : .regular)
                            .underline(selected)
                            .foregroundStyle(t.color.opacity(review.filterTier == nil || selected ? 1 : 0.5))
                    }
                    .buttonStyle(.plain).fixedSize()
                    .help("Filter to \(t.title.lowercased()) hunks")
                    Text("·").foregroundStyle(.tertiary)
                }
                let lowSelected = review.filterTier == .lowSignal
                Button { toggle(.lowSignal) } label: {
                    Text(verbatim: "\(low) low-signal")
                        .fontWeight(lowSelected ? .semibold : .regular)
                        .underline(lowSelected)
                        .foregroundStyle(Color.secondary.opacity(review.filterTier == nil || lowSelected ? 1 : 0.5))
                }
                .buttonStyle(.plain).fixedSize()
                .disabled(low == 0)
                .help("Filter to low-signal hunks")
            }
            .font(.caption).lineLimit(1)
        }
    }

    private func toggle(_ tf: ReviewSession.TierFilter) {
        review.filterTier = review.filterTier == tf ? nil : tf
    }
}

struct ChecksSummary: View {
    let checks: [GitHubService.Check]
    @State private var show = false
    var body: some View {
        let failed = checks.filter(\.isFailure).count, pending = checks.filter(\.isPending).count
        Button { show.toggle() } label: {
            HStack(spacing: 3) {
                Circle().fill(failed > 0 ? Tint.negative : pending > 0 ? Tint.caution : Tint.positive).frame(width: 6, height: 6)
                Text(verbatim: failed > 0 ? "\(failed) failing" : pending > 0 ? "\(pending) pending" : "\(checks.count) checks")
            }
            .font(.caption).foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .popover(isPresented: $show) { ChecksList(checks: checks) }
    }
}

/// Deep triage, quick classification and list options, in one menu.
struct TriageMenu: View {
    @Bindable var ws: Workspace
    @Bindable var review: ReviewSession

    var body: some View {
        Menu {
            Button(review.llm.values.contains { $0.pass == .deep } ? "Re-run Deep Triage" : "Deep Triage with Claude") {
                Task { await review.triageWithClaude() }
            }
            .disabled(review.triaging || review.state != .ready)
            modelMenu("Deep triage model", .triage)
            Divider()
            Button("Classify New Hunks Now") { Task { await review.quickClassify() } }
            modelMenu("Quick classification model", .classify)
            if let s = review.classifyState { Text(s) }
            if let s = review.triageState { Text(s) }
            Divider()
            Toggle("Keep Related Hunks Together", isOn: $review.groupRelated)
            Button(review.claudeGroups.isEmpty ? "Group with Claude" : "Regroup with Claude") { Task { await review.groupWithClaude() } }
                .disabled(review.grouping || review.state != .ready)
            modelMenu("Grouping model", .group)
            if let s = review.groupState { Text(s) }
            Divider()
            Button("New Rule from Description…") { ws.showRuleWriter = true }
            Button("Edit Review Rules…") { RulesFiles.openUserRules() }
            modelMenu("Rule questions model", .rules)
            modelMenu("Attachments model", .attach)
        } label: {
            Label("Triage", systemImage: "sparkles")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .font(.caption)
    }

    func modelMenu(_ title: String, _ task: ClaudeTask) -> some View {
        Menu(title + ": " + ClaudeModels.label(Claude.model(for: task))) {
            ForEach(ClaudeModels.aliases, id: \.id) { m in
                Button(m.label) { UserDefaults.standard.set(m.id, forKey: task.modelKey) }
            }
        }
    }
}

struct ImportantHunkRow: View {
    let review: ReviewSession
    let hunk: Hunk
    let selected: Bool
    /// Marks the hunk's own tier when it is listed under another tier's group.
    var showTier = false

    var body: some View {
        let viewed = review.isViewed(hunk)
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: viewed ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(viewed ? Tint.positive : .secondary).font(.callout)
                .onTapGesture { review.toggleViewed(hunk) }
                .help("Mark viewed (V)")
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    if showTier {
                        let t = review.tier(of: hunk)
                        Image(systemName: t.glyph).font(.glyph).foregroundStyle(t.color).help(t.title)
                    }
                    Text(review.analyses[hunk.id]?.enclosing ?? hunk.path.lastPathComponent)
                        .font(.codeName).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 2)
                    badges
                    Text(verbatim: sizeText).font(.caption2.monospaced()).foregroundStyle(.secondary)
                }
                Text(review.summary(of: hunk)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                Text(verbatim: review.location(of: hunk)).font(.caption2.monospaced()).foregroundStyle(.tertiary)
            }
        }
        .opacity(viewed && !selected ? 0.55 : 1)
        .padding(.vertical, 3)
    }

    var sizeText: String {
        hunk.addedCount == 0 ? "−\(hunk.removedCount)" : hunk.removedCount == 0 ? "+\(hunk.addedCount)" : "+\(hunk.addedCount) −\(hunk.removedCount)"
    }

    @ViewBuilder var badges: some View {
        let threads = review.threads(for: hunk)
        if !threads.isEmpty {
            let open = threads.filter { !$0.isResolved }.count
            Label(String(threads.count), systemImage: "text.bubble").labelStyle(.titleAndIcon)
                .font(.caption2).foregroundStyle(open > 0 ? Tint.caution : .secondary)
        }
        if !review.pending(for: hunk).isEmpty { Image(systemName: "pencil.circle.fill").font(.caption2).foregroundStyle(Tint.info) }
        if !review.attachments(for: hunk).isEmpty { Image(systemName: "paperclip").font(.caption2).foregroundStyle(.secondary).help("Has attachments") }
        if let t = review.triage(of: hunk), let rule = review.ruleTier(of: hunk), rule != review.tier(of: hunk) {
            Image(systemName: t.isQuick ? "sparkle" : "sparkles").font(.caption2).foregroundStyle(Tint.claude)
                .help("\(t.isQuick ? "The quick pass" : "Claude's triage") moved this from \(rule.title) to \(review.tier(of: hunk).title): \(t.reason)")
        }
    }
}

/// Docs, tests and mechanical hunks, acknowledged together.
struct LowSignalBox: View {
    let review: ReviewSession
    let hunks: [Hunk]
    @Binding var open: Bool
    /// The box's page is the one in the editor area.
    var shown = false
    var showPage: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Button { open.toggle() } label: {
                    HStack(spacing: 4) {
                        Image(systemName: open ? "chevron.down" : "chevron.right").font(.caption2)
                        Image(systemName: "minus").font(.caption2).foregroundStyle(.secondary)
                        Text("Low signal").fontWeight(.medium).fixedSize()
                        Text(verbatim: "\(hunks.count)").font(.caption).foregroundStyle(.secondary).fixedSize()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Spacer()
                let unviewed = hunks.filter { !review.isViewed($0) }
                Button(action: showPage) { Image(systemName: "rectangle.grid.1x2") }
                    .buttonStyle(.borderless).foregroundStyle(shown ? Color.accentColor : .secondary)
                    .help(shown ? "Back to the selected hunk in its file (G)" : "Skim these hunks as one page of excerpts (G)")
                Button("Mark viewed") { review.markViewed(hunks) }.controlSize(.small).disabled(unviewed.isEmpty).fixedSize()
            }
            if !open {
                ForEach(ChangeTier.lowSignal) { t in
                    let hs = review.hunks(in: t)
                    if !hs.isEmpty {
                        Text(verbatim: "\(t.title) \(hs.count) · " + Self.describe(hs, review)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: Radius.box, style: .continuous).strokeBorder(Color.secondary.opacity(0.25)))
    }

    static func describe(_ hs: [Hunk], _ r: ReviewSession) -> String {
        var seen: [String] = []
        for h in hs {
            let s = r.reasons(of: h).first ?? h.path.lastPathComponent
            if !seen.contains(s) { seen.append(s) }
        }
        return seen.prefix(3).joined(separator: ", ")
    }
}

struct LowSignalRow: View {
    let review: ReviewSession
    let hunk: Hunk
    var body: some View {
        let viewed = review.isViewed(hunk)
        HStack(spacing: 6) {
            Image(systemName: viewed ? "checkmark.circle.fill" : "circle").font(.caption)
                .foregroundStyle(viewed ? Tint.positive : .secondary)
                .onTapGesture { review.toggleViewed(hunk) }
            Text(review.analyses[hunk.id]?.enclosing ?? hunk.path.lastPathComponent).font(.caption.monospaced()).lineLimit(1)
            Text(review.reasons(of: hunk).first ?? "").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            Spacer()
            Text(verbatim: review.location(of: hunk)).font(.caption2.monospaced()).foregroundStyle(.tertiary)
        }
        .opacity(viewed ? 0.55 : 0.85)
    }
}

/// Starts or shows the review head's own rust-analyzer.
struct HeadIntelButton: View {
    @Bindable var review: ReviewSession
    /// An icon or dot without words, for a narrow sidebar.
    var compact = false
    var body: some View {
        let _ = review.headIntelVersion
        if review.afterIsWorkingCopy || review.tracksWorkingCopy || !review.files.contains(where: { $0.path.hasSuffix(".rs") }) {
            EmptyView()
        } else if let h = review.headIntel {
            TimelineView(.periodic(from: .now, by: 2)) { _ in
                HStack(spacing: 3) {
                    Circle().fill(h.server.status == .ready ? Tint.positive : h.server.status.isUsable ? Tint.caution : .gray).frame(width: 6, height: 6)
                    if !compact { Text(h.server.status == .ready ? "head indexed" : "indexing head").font(.caption).foregroundStyle(.secondary) }
                }
                .help("This review head's own rust-analyzer: \(h.server.status.label). Symbols in the review's files are answered about its own code.")
            }
        } else {
            Button { Task { await review.startHeadIntel() } } label: {
                if compact { Image(systemName: "cpu") } else { Text("Index head") }
            }
                .buttonStyle(.link).font(.caption)
                .help("Start a rust-analyzer on this review's head so answers come from its own code (a second full index)")
        }
    }
}

/// Picks the whole range or one of its commits, with buttons to step through them.
struct CommitStepper: View {
    @Bindable var review: ReviewSession

    var body: some View {
        let commits = review.rangeCommits
        let index = review.selectedCommit.flatMap { c in commits.firstIndex { $0.id == c } }
        VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 6) {
            Menu {
                Button { review.selectCommit(nil) } label: {
                    if index == nil { Label("All \(commits.count) commits", systemImage: "checkmark") } else { Text("All \(commits.count) commits") }
                }
                Divider()
                ForEach(Array(commits.enumerated()), id: \.element.id) { i, c in
                    Button { review.selectCommit(c.id) } label: {
                        let title = "\(i + 1). \(c.short)  \(c.title)"
                        if index == i { Label(title, systemImage: "checkmark") } else { Text(title) }
                    }
                }
            } label: {
                Label(index.map { "Commit \($0 + 1) of \(commits.count)" } ?? "All \(commits.count) commits", systemImage: "list.number")
            }
            .menuStyle(.borderlessButton)
            .help("Review the whole range, or one commit at a time")
            Spacer(minLength: 4)
            Button { review.stepCommit(-1) } label: { Image(systemName: "chevron.left") }
                .help("Previous commit")
            Button { review.stepCommit(1) } label: { Image(systemName: "chevron.right") }
                .help("Next commit")
        }
        if let i = index {
            Text(verbatim: "\(commits[i].short) · \(commits[i].title) · \(commits[i].author)")
                .font(.caption).foregroundStyle(.secondary).lineLimit(2).padding(.leading, 2)
        }
        }
        .buttonStyle(.borderless)
        .font(.caption)
        .padding(.horizontal, 6).padding(.vertical, 3)
        .background(index == nil ? Color.clear : Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: Radius.box, style: .continuous))
    }
}

/// A message in the sidebar's list area: icon, title, detail and actions, at the top of the column.
struct SidebarMessage<Actions: View>: View {
    let icon: String
    let title: String
    var detail: String?
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.largeTitle).foregroundStyle(.tertiary)
            Text(title).font(.headline).multilineTextAlignment(.center)
            if let detail { Text(detail).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).textSelection(.enabled) }
            HStack { actions }.controlSize(.small).padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16).padding(.top, 40)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

enum Prose {
    /// Joins the lines of each paragraph of hard-wrapped text, as Markdown does. Blank lines, list
    /// items, headings, quotes, indented lines and fenced code keep their own lines.
    static func unwrap(_ text: String) -> String {
        var out: [String] = []
        var fenced = false
        var joinable = false
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.hasSuffix("\r") ? String(raw.dropLast()) : String(raw)
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                fenced.toggle()
                out.append(line)
                joinable = false
                continue
            }
            if fenced || trimmed.isEmpty {
                out.append(line)
                joinable = false
                continue
            }
            if joinable, !startsBlock(line, trimmed), let last = out.popLast() {
                out.append(last + " " + trimmed)
            } else {
                out.append(line)
            }
            joinable = !line.hasPrefix("    ") && !line.hasPrefix("\t") && !trimmed.hasPrefix("#")
        }
        return out.joined(separator: "\n")
    }

    private static func startsBlock(_ line: String, _ trimmed: String) -> Bool {
        if line.hasPrefix("    ") || line.hasPrefix("\t") { return true }
        if trimmed.hasPrefix("#") || trimmed.hasPrefix(">") || trimmed.hasPrefix("|") { return true }
        if ["- ", "* ", "+ "].contains(where: trimmed.hasPrefix) { return true }
        let digits = trimmed.prefix { $0.isNumber }
        return !digits.isEmpty && (trimmed.dropFirst(digits.count).hasPrefix(". ") || trimmed.dropFirst(digits.count).hasPrefix(") "))
    }
}
