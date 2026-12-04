# Spelunk user guide

Spelunk is a code viewer: the editor is read-only. It changes a repository only through commands
you run from it (jj operations in the History tab, checkouts, rules you add to
`.spelunk/review.rules`), by fetching pull request commits, and by creating git worktrees for head
checkouts outside the repository. It writes to GitHub only when you post a comment, reply, resolve a
thread or submit a review.

Keyboard shortcuts are collected in [keyboard.md](keyboard.md) and the review rule language in
[rules.md](rules.md).

## Getting Started

A Getting Started card opens over the bottom corner of the editor in repository windows. It covers
eight things: opening a file, following a definition and coming back, searching, stepping through
the working copy's changes, reviewing another change, returning to the working copy, recording a code
path and the command palette. Each step is ticked off when you do it, in any order; "Show me" brings
up the part of the window the step is about, and Skip marks it done. All Steps lists them so you can
pick one.

The card stops opening once every step is done or you close it. Help › Getting Started (or "Show
Getting Started" in the palette) shows it again, and Settings › General › "Start the Guide Over"
clears its progress. Progress is kept in `~/Library/Application Support/Spelunk/guide.json`.

## Repositories and windows

- Open a repository with ⌘O (File › Open Repository…) or from the welcome screen, which lists the
  ten most recently opened repositories.
- Each repository opens in its own window. Opening a repository that already has a window brings
  that window forward.
- ⌘N opens a new window with the welcome screen.
- Windows that were open when you quit come back on the next launch, each with the size and place,
  file and line, sidebar and inspector tabs, review and selected hunk it had.
- From the command line: `open dist/Spelunk.app --args -repo ~/path/to/repo`.

A linked git worktree or a jj workspace is a repository of its own here, with its own window; see
[Worktrees](#worktrees).

If the folder is not a jj or git repository but contains repositories, the Files tab lists them so
you can open one, or browse the folder anyway.

When a repository opens, Spelunk lists its files, starts rust-analyzer if there is a `Cargo.toml` at
the root (Settings › Code Intelligence › "Start language servers automatically"), loads the cached
SCIP index if there is one, starts the working-copy review, and opens `README.md`, `src/main.rs` or
`src/lib.rs`.

## The window

- The sidebar has four tabs: Review, Files, Search and History.
- The editor in the middle shows one file, with a breadcrumb bar above it (path and enclosing item)
  and a status bar below. The chip at the right of the breadcrumb says which version of the file is
  open: Working copy (the file on disk), After (as a review has it, with its commit) in green, or
  Before in red. Its menu lists the file's versions (Before, After, Working copy) with the open one
  checked, and picks another. When a fixed review is active and the file open is the working copy's,
  the chip turns orange and reads "not <review>'s version".
- The inspector on the right (toggle it with the rightmost toolbar button) has three tabs, always
  visible. Context follows what you are doing: the symbol under the cursor, or the selected hunk.
  Paths holds the code paths. Claude holds your questions and their answers. Each tab says when it
  has something: Context shows a dot when its subject changed while another tab was showing, Paths
  shows how many code paths there are and a dot when one is new, and Claude shows how many runs are
  going, or how many finished since you last looked.
- The file's outline opens from the last item of the breadcrumb bar, and cargo clippy's problems
  from the status bar.
- The toolbar has Back (hold it for the trail of places you have been) and Forward; one control
  that names where the window is: the repository (its menu restarts the language server, runs cargo
  clippy, generates the SCIP index and reveals the folder in Finder), then the worktree when there is
  more than one checkout, then the jj bookmark; the review menu, the diff picker (Off, Inline, Split)
  while a reviewed file is open, and the Ask and Trace buttons.

## Reading code

### Files, Search and History

Files is the repository's file tree. Type in the filter field (⌘P focuses it) and press Return to
open the first match. The filter menu at the bottom toggles "Source files only" and "Show tests".
While a code path is open, "Path files" limits the tree to files that hold its steps.

The target button next to the filter field turns on following (it is on by default): the tree
expands to whichever file the code view has open and scrolls it into view. Turn it off to keep the
tree where you left it; the palette's "Reveal Open File in Files" reveals the open file once either
way. Files added or deleted on disk appear in or leave the tree at the next refresh.

Search runs ripgrep over the working copy, in every file `.gitignore` does not exclude, and updates
as you type (after a short pause; a one-character query waits for Return). Choosing the tab or
pressing ⇧⌘F puts the cursor in the query field, and ⇧⌘F also fills it with the selected text when
the selection is on one line. The buttons inside the field toggle match case (`Aa`), whole word
(`ab`) and regular expressions (`.*`); Escape clears the query. The line below takes file globs
separated by commas or spaces: `*.rs`, `src/sys/` (a folder), `!tests/` (exclude). Its Definitions
toggle keeps only lines that declare a name containing the query (`fn`, `struct`, `class`, `def`,
`func`, `theorem`, `structure` and similar).

Results are grouped by file, with each match highlighted and a count per file; click a file's header to
collapse it, or Collapse All. The summary says how many matches were found, and when the first 2,000
are shown out of more. An invalid regular expression shows ripgrep's error. The query and results
stay while you use other tabs.

History has two sections:

- Changes shows the jj change graph, or for a git repository without jj, the git log. With the
  revset field empty it shows what `jj log` shows plus the last 30 ancestors of `@`, so history
  under a pushed stack stays in view; type any revset to replace it, or pick a preset such as
  `trunk()..@` from the menu. In a jj
  repository the working-copy box lets you describe `@`, commit, start a new change, or review `@`.
  Each change's context menu can review it, review from it to `@`, edit, start a new change on top,
  squash into the parent, set or push bookmarks, abandon, or copy its id. Push and abandon ask for
  confirmation first. Spelunk passes every jj command its message explicitly and sets `EDITOR` to
  `true` for the tools it starts, so nothing waits on an editor.
- Pull Requests lists the repository's open GitHub pull requests through `gh`: review requested,
  mine, or all open, with a search field that takes GitHub search syntax or `#number`. Each row's
  context menu has Review in Spelunk, Open on GitHub and Copy URL.

### Switching bookmarks

In a jj repository the last part of the toolbar's repository control shows the bookmark `@` is on and,
when there is one, how many commits that bookmark's newest copy has that `@` lacks:
`master-next@upstream · 164 behind`. For a local bookmark, the count is against its copy on a remote
(`upstream` before `origin`). The bookmark is the one you last switched to, as long as the commit it
pointed at then is still under `@`; otherwise it is the nearest bookmarked ancestor of `@`.

Click it, or press ⌃⌘B, for every local bookmark, then every remote one, each newest first. Type to filter,
and press Return or click a row to start a new change on that bookmark (`jj new`). A remote bookmark
is fetched from its remote first, so switching to `master-next@upstream` lands on its current
commit; if the fetch fails, Spelunk switches to the copy fetched last and says so. Fetch runs
`jj git fetch --all-remotes`, which also reaches remotes a plain `jj git fetch` skips when
`git.fetch` is unset and `origin` exists.

When `@` is behind, the list offers New Change on the newest copy, and, if `@` has changes of its
own, Rebase onto It (`jj rebase -b @ -d <bookmark>`), which moves them there.

### Worktrees

When a repository has more than one checkout (linked git worktrees, such as the ones coding agents
make for each task, or jj workspaces), a button next to the repository name says so: "2 worktrees",
with how many changed in the last two minutes ("· 1 active"). In a window on a linked worktree, the
button shows that worktree's branch instead, the repository menu shows the main checkout's name,
and the window's title is "repository — branch".

Click it, or press ⌃⌘W, for every checkout: the main one first, then the others, most recently
changed first. Each row has the branch (or the jj workspace's name, or the folder's), the commit it
is on and its description, how many of its commits this window's checkout lacks ("3 commits not
here"), how many files are uncommitted (in a jj checkout, how many `@` changes), and when anything
in it last changed on disk. A green dot marks one changed in the last two minutes. The list
refreshes every five seconds while it is open, so an agent's commits and edits show up as it works.

- Return, or a click, opens the checkout in its own window, or brings its window forward.
- ⌥Return reviews its commits in this window: the range from where it parted from this checkout
  to its commit, with a front page listing the commits. Uncommitted files are not part of it; open
  the checkout's window for those.
- ⌘Return reveals it in Finder. A row's context menu also has Copy Path.

The review picker (⌃⌘R) lists the same checkouts under Worktrees when they have commits this one
lacks, and Return there opens that review too. Spelunk's own checkouts of review heads, kept under
Application Support for Claude, are not listed.

### Going to a file

⌘K opens the file palette: type fragments of a path separated by spaces. `path:42` opens a line,
`:42` jumps within the open file, `@name` lists symbols in the open file, and `#name` searches
workspace symbols. ⇧⌘K opens the command palette, which lists every action in the app.

### The Context tab

Click a symbol to load it into the inspector's Context tab: its kind, definition, signature and docs, callers
(expandable up to entry points), callees in call order, implementations, references, and mentions in
files of other languages. Test callers are hidden until you show them. Click any entry to go there,
or ⌥-click it to [peek](#peeking) at it without leaving the file you are in. Long lists show their
first 100 rows, with a link under them for the next 100.
Clicking another highlighted occurrence of the same symbol keeps the tab as it is, and clicking where
there is no symbol clears it (in a review, the tab goes back to the selected hunk).
Pin keeps the current symbol while you click elsewhere.

The footer names the provider that answered and has a Details button with the state of every
provider (see [Code intelligence](#code-intelligence)).

### Go to definition, back and forward

⌘-click a symbol, press ⇧⌘D, or use the context menu's "Go to Definition of …". When there are
several definitions the status bar says how many and the first is shown. ⌘[ and ⌘] (or the toolbar
arrows) move back and forward through the places you have been, returning to the exact line and to
the same version of the file.

Hold the toolbar's Back button for the trail: the place you are at and up to eleven places behind
it, newest first, each with its enclosing item, its file and line, and how you got there (file,
search, definition, caller, callee, reference, implementation, hunk, path step, thread, Claude, or
jump for anything else). Choose a place to go straight back to it; the places passed over move to
Forward. "Keep the Last N as a Code Path" at the bottom of the menu makes a new code path from the
listed places, oldest first, and opens it on its last step, which is where you are. The same
command is Code Paths › Keep Trail as Code Path, and "Keep Trail as Code Path" in the palette.

The editor's context menu also has Show Callers, Show Callees, code path and mark commands,
"Add Review Comment…" when the review has a pull request, "Ask Claude About This…", and "Generate
Code Path for … with Claude".

### Peeking

Peek shows a definition, caller or reference in a drawer under the editor, so the editor stays on
the file, line and hunk it was on and nothing is added to Back. The drawer holds the whole target
file, read-only and with the editor's syntax colors, scrolled to the target line, which is
highlighted. Its header names the symbol, the path and line, and what the place is ("caller of
finish · 3 of 6").

Open it in any of these ways:

- ⌥-click a symbol in the editor, press ⌥⇧⌘D for the symbol at the cursor (`gp` in vim mode), or
  choose "Peek Definition of …" from the context menu. Several definitions become the drawer's list.
- In the context pane, ⌥-click a caller, callee or reference row, click the eye that appears on the
  row under the pointer, or choose Peek from the row's context menu. The drawer's list is the list
  the row is in (each call site of a caller is one stop), and the row being shown is highlighted.

The drawer takes keyboard focus when it opens. ↑ and ↓ walk the list (the arrows in the header do
the same), Return or Open goes to the place for real, recording it in history as a click on the row
would, and Esc or the close button dismisses the drawer and returns focus to where it was. Esc
closes it from anywhere in the window unless a text field has focus. Drag the drawer's top edge to
resize it; the height is remembered.

### Hover cards

Rest the pointer on a symbol to see its kind, signature, docs and a link to its definition. The
card stays while the pointer is on the symbol or the card, so its link can be clicked. Keywords get
no card. Turn hover off or change the delay (0.6 s by default) in Settings › Editor › Hover.

### Outline

The last item of the breadcrumb bar names the item the cursor is in (or reads "Outline" when it is
in none). Click it, or run "Show Outline" from the palette, for the open file's items from its
tree-sitter parse, nested as they are in the file, with their line ranges and test items marked. The
item the cursor is in is highlighted. Type to filter by name and press Return for the first match,
or click an item to go there. In the file palette, `@name` searches the same items.

### Minimap

The minimap at the right edge of the editor shows the whole file's line shapes and the visible
area; click or drag to scroll. In a review it adds diff colors, every hunk tinted by its tier, and
the selected hunk outlined. Hover a hunk on the minimap to see what it is. The editor also marks the selected
hunk's extent with a tier-colored bar and dashed lines. Both can be turned off in Settings › Editor ›
Review aids.

### Folding

A function's body can be folded to one "⋯ N lines" line, leaving its signature and closing line
visible. By default, files that belong to the review being shown open with every function folded
that has no changes, inline removed lines, threads or comments, and the function you arrive in stays
open (in review mode; see [Reviewing and browsing](#reviewing-and-browsing)). Settings › Editor ›
Folding can apply this to every file or turn it off. A fold that hides
changed lines keeps the change's color on its placeholder.

Folded functions show a chevron (›) beside their first line's number; with the pointer over the
gutter, open functions show one too (⌄). Click a chevron to fold or unfold that function. The status
bar shows how many of the file's functions are folded, and clicking it gives Fold All Functions,
Unfold All Functions, Reset to Default Folds, and the setting for how files open.

Any jump to a line inside a fold (a hunk, a definition, a code path step, history) unfolds it.
Click a placeholder to open it. Navigate › Fold Function (⌥⌘←) and Unfold Function (⌥⌘→) act on the
function at the cursor, with ⇧ for every function in the file; in vim mode, `za`, `zo`, `zc`, `zR`
and `zM` do the same. Folds are kept per file and version while the window is open, separately for
review mode and browsing, and the split diff view shows no folds so its two sides stay aligned.

### Diff modes

While a file of the review is open, the toolbar's picker sets how the change is drawn:

| Mode | Shows |
|---|---|
| Off | The file without the review's diff: change bars in the gutter only |
| Inline | The open version with the other version's lines in place: removed lines in After, added lines in Before, each numbered with its own line number |
| Split | The old version on the left and the new on the right, scrolled together. The context pane is hidden while Split is on and comes back afterwards; its toolbar button still opens it |

⌥⌘P (Review › Hide Diff) switches to Off, and pressing it again goes back to the last mode used.

Which version of the file is open is the version chip's choice, at the right of the breadcrumb bar:
Before, After or Working copy. Picking Before or After there also sets the version the review's
hunks open in, until you pick the other or open another review. Split always has After on the
right, so picking Before from the chip switches Split to Inline. The palette has the same choices
as "Show Version: …".

### Markdown

Markdown files open rendered, in the editor's colors, with GitHub's extensions: tables, task lists,
strikethrough, footnotes and autolinks. Fenced code in a language the editor knows is highlighted.
Images and links with relative paths resolve against the file's folder: a link to another file in
the repository opens it in the editor, a `#heading` link scrolls to that heading, and web links open
in the browser. The Preview / Source switch above the editor, or ⇧⌘M, shows the markdown source.
Opening a markdown file at a line (a search result, a code path step) shows the source at that line.
A review's diff on a markdown file shows on the source; Off shows the rendered page.

⌘F opens a find bar above the rendered page. Every match is highlighted and the current one is
solid; Return and ⌘G move to the next, ⇧Return and ⇧⌘G to the previous, and a match inside a
collapsed `<details>` opens it. Matching ignores case. Escape or Done closes the bar and leaves the
current match selected.

### Whitespace

Review diffs ignore whitespace by default (`git diff -w`, `jj diff --ignore-all-space`): hunks that
only re-indent or change spacing are left out, and files with nothing else changed drop out of the
review. The toolbar button next to the diff mode picker, the palette commands "Show Whitespace
Changes" / "Ignore Whitespace Changes" and Settings › Review › Diff switch it for every open review.
A pull request whose commits cannot be fetched locally uses GitHub's diff, which always includes
whitespace.

## Code intelligence

Navigation asks the most precise provider available and falls back when it cannot answer:

1. The file's language server: rust-analyzer for `.rs`, sourcekit-lsp for `.swift`, and `lake serve`
   for `.lean`. A server counts as available while it is indexing as well as when ready. The Lean
   server starts when the first `.lean` file opens, in the nearest folder above it that holds a
   `lakefile.toml` or `lakefile.lean`, and goes through elan so the project's `lean-toolchain` picks
   the version.
2. The SCIP index, for Rust. It is generated with `rust-analyzer scip` and cached per repository.
   While rust-analyzer is still warming up, the SCIP index answers first (Settings › Code
   Intelligence › "Answer from the SCIP index while rust-analyzer warms up"). A file modified after
   the index was generated is not answered from it.
3. tree-sitter: definitions found by searching for item keywords and confirming against the parsed
   outline, callers found as call expressions grouped by enclosing function, callees from the
   function body.
4. Text search with ripgrep, for references, implementations (`impl … Name`) and callers.

When the open file is not the working copy (a review's Before or After), the status bar says where
answers come from: "answers from the working copy" in orange when the working copy's intelligence
answers at the matching place, which can differ from the code on screen, or "answers from the review
head" once the review's own rust-analyzer is running. The Context tab's footer adds "about the
working copy's code" in the same case. Any fixed review with Rust files offers "Index head" in its
header to start that rust-analyzer.

Back and Forward reach locations in any open review, not only the active one; the version chip says
which review a file belongs to.

Every answer carries its source. Results from anything below a language server have a small tag:
SCIP (it may trail the working copy), tree-sitter (types are not resolved), or text search (it may
include false matches). Hover the tag for the caveat.

Click the provider status in the status bar, or Details in the inspector's footer, to see each
provider's state. From there you can start, restart or stop a language server, generate or reindex
the SCIP index (generation is never automatic), reveal the index cache, and set the extra arguments
for `cargo clippy` (default `--workspace`).

`cargo clippy` runs on request (palette, repository menu, that popover, or the Problems popover).
Its diagnostics show as dots in the gutter. The status bar shows "Problems" while a Rust file is
open, and the count once clippy has run; click it for the list, each a link to its place, with the
Run cargo clippy button. "Show Problems" in the palette opens the same list.

rust-analyzer starts when a Rust repository opens. sourcekit-lsp starts the first time a Swift file
is opened. Each server keeps a limited number of files open (24 by default). Binary paths can be
set in Settings › Code Intelligence; otherwise Spelunk looks on `PATH`, then (for rust-analyzer) in
Zed's and VS Code's installs and Homebrew, and (for sourcekit-lsp) through `xcrun`.

## Code paths and marks

A code path is a named, ordered list of locations with a note on each: how a request flows, how a
value is built, where a bug travels. Paths are kept per repository.

### Building a path

- ⇧⌘T (or the toolbar's Trace button, the banner's "+ here" button, or "Add to Code Path" in the
  context menu) adds the cursor location after the current step, titled by its enclosing item, and
  puts the cursor in its note field in the banner above the editor. If no path is active, one is
  created.
- Each step remembers how you got there: go to definition, reference, called from, calls,
  implementation, or added by hand. Navigating never adds steps on its own.
- New paths come from the Paths tab's menu or the palette: New Code Path, New Code Path from
  Cursor, or Generate with Claude….
- A path can also be made after the fact: hold the Back button and choose "Keep the Last N as a
  Code Path" (see [Go to definition, back and forward](#go-to-definition-back-and-forward)). Each
  step keeps how its place was reached, and consecutive places on the same line count once.
- In the Paths tab, click a step to go to it. Right-click any step to edit its note, move it
  up or down, set its location to the cursor, or remove it. The path menu at the top of the tab
  also has Rename…, Duplicate and Delete.

Creating a path, adding a step and going to a step leave the inspector on whatever tab it shows, so
a symbol's callers stay in view while you collect steps.

### Following a path

No path is open until you pick one, from the Paths tab or its menu. While one is open, a
banner above the editor shows it:

- The path's steps are a strip of numbered dots, with the current one filled. Click a dot to go to
  that step; hover it for the step's name, place and note. A dashed line between two dots is a hop
  with no call found between them, and a dashed dot is a step whose location was not matched.
- On a step, the second line has its number, its name, how it is reached from the step before, and
  its note as a text field. Type to change the note; Return or Esc hands the keyboard back to the
  code.
- "+ here" adds the cursor location after the current step. The arrows, or ⌥] and ⌥[ (⌥⌘↓ and
  ⌥⌘↑), move to the next and previous step. Clicking the path's name shows it in the Paths tab.
- The × in the banner or the Paths tab, or Code Paths › Close Code Path, closes the path and clears its
  marks from the editor and the file tree.

Steps are numbered in the gutter, and a "→ step N" marker follows a call site that leads to another
step. Between steps, Spelunk looks for a call from one step's function to the next; a hop where it
finds none (a channel, a trait object, an async boundary) is marked inferred.

"Share as Markdown" in the Paths tab, or "Copy Code Path as Markdown" in the palette, copies the path.

### When the code changes

Steps in the working copy, marks included, remember the item they are in, their line and the lines
around it. When their file opens, and again when you visit one, Spelunk checks the file: if the
saved line has moved (code added above it, functions reordered), the step moves with it, searched
for inside its item first and then in the whole file. If the line itself changed, the step keeps its
distance into the item. If nothing matches, the step stays on its last known line and the status bar
says so. Steps in a commit (from a review) never move.

### Paths as text

Code Paths › Copy Code Path as Text copies a path in a plain format with no line numbers: the title
on the first line, then one step per line as `file:symbol:note`. In the file and symbol fields,
write `\:` for a colon and `\\` for a backslash; the note can contain anything but a newline.

```text
SUBSCRIBE from pgwire to the compute replica
src/pgwire/src/protocol.rs:StateMachine\:\:run:Reads the query message and hands it to the adapter.
src/adapter/src/coord.rs:Coordinator\:\:sequence_plan:Plans the SUBSCRIBE and installs a dataflow.
```

Code Paths › Import Code Path from Clipboard reads that format and finds each step by its symbol,
so a script or Claude Code in a terminal can write a path for Spelunk to open. Steps whose symbol is
not found in the named file are marked unverified.

### Paths from Claude

Generate with Claude… (also the Claude tab's Trace button, ⇧⌘↩) turns a question into a path,
anchored at the cursor if you leave that checked. Claude is asked to verify every step in the code,
to say which branch the path takes where the route depends on a condition, and to keep direct calls
apart from dispatch, callbacks, channels and spawned tasks. Notes of steps reached some other way
than a direct call start with how: `[dispatch]`, `[callback]`, `[channel]`, `[spawned task]`,
`[inferred]` (a connection Claude believes in but could not see), or `[boundary]` (the last verified
call before code it cannot read). Steps are matched against the parsed files to fix their line
numbers; a step that cannot be matched to a symbol is marked unverified. A finished path
does not move the editor; open it from its card in the Claude tab or from the path picker. Refine…
and Regenerate start a new run from the same question.

### Marks

⇧⌘B or a double-click in the gutter marks the cursor line, or removes the mark on it; the gutter
shows a bar beside a marked line. Marks are the steps of a code path named Marks, kept per
repository in the order you add them. Marking a line does not open that path or change the
inspector's tab; the status bar says how many marks there are.

Open Marks from the Paths tab's list, Code Paths › Show Marks, or "Show Marks" in the palette. It
behaves like any code path: the banner shows its steps and the current one's note, and steps can be
reordered, renamed or removed in the Paths tab. While Marks is the open path, ⌘1 to ⌘9 go to its
first nine marks and ⌘0 to the tenth. Bookmarks made by earlier versions become marks the first
time the repository opens, with the review or revision each was made in as its note.

## Reviewing

### Review targets

The working copy review is always open: `@` against its parent in a jj repository, or uncommitted
changes against `HEAD` in git. It refreshes as files change on disk and when history moves (a jj
operation such as `jj new`, `jj edit` or `jj describe`, or a git commit or checkout), after a short
delay (0.6 s, Settings › Review › Live review). When `@` is empty (just after `jj new` or `jj commit`), the
working-copy review shows its parent instead, and says so: the header reads "@- <id>" with a line
explaining it, and the toolbar "Working copy · @ empty, showing <id>". The parent's files are the
working copy's, so navigation stays live. As soon as `@` has changes of its own, the review shows
them. Turn this off in Settings › Review › Live review ("When @ is empty, review its parent"); the
Review tab then offers "Review the Parent Change (@-)", which opens that change by its id, so the
review stays on it when `@` moves again.

When `@` becomes a different change (`jj new`, `jj commit`, `jj edit`), the Review tab says so at the
top: "@ moved at 17:53", which change it was, and a link to review that change. The notice goes away
when you dismiss it or `@` moves back. A hunk selection that no longer exists is dropped, and while
the review has no changes the diff picker and review keys are hidden.

### The front page

Opening a review from the toolbar's review menu, History, the palette or ⌃1 to ⌃9 shows its front
page in the editor area, as does "Review overview" at the top of the review list and Review
Overview in the palette. A review opened on one file (a file of a change in History) starts at that
file's first hunk instead. The page has, in order:

- the title, and for a pull request its state, author, base branch, checks and unresolved threads;
- one line of size and progress: commits, files, lines added and removed, important hunks reviewed
  and low-signal hunks;
- the description (the commit message's body or the pull request's);
- Claude's overview once deep triage has run, marked "before latest edits" when the diff has
  changed since, with a Deep Triage button beside Start;
- the commits of a range. Click one to review it on its own, or "All N commits" for the whole
  range; the page stays and its numbers follow;
- the tiers, each with its hunk count and how many are viewed;
- the groups, and the files with a bar of their hunks' tiers.

Clicking an important tier or a file opens its first hunk that is not viewed yet; a group or a
low-signal tier opens as a [group page](#group-pages). J goes to the first
hunk in the list, as it does with nothing selected. Return, or the Start button, does the same on a
fresh review and continues at the next unviewed important hunk once some are viewed. Moving to any
file closes the page; Back does not return to it.

### Reviewing and browsing

The editor shows a review's files in one of two ways. With the diff shown (review mode) you get
removed lines inline, tier bars on hunks, unchanged functions folded, comments, and the whitespace
button. Off shows the same files as ordinary code, with change bars in the gutter: green for added
lines, blue for lines that replace removed ones, and a red tick where lines were deleted. The
toolbar's picker (Off, Inline, Split) shows and switches the choice whenever the open file is
one of the active review's.

How you arrive decides it, not which sidebar tab is showing. Selecting a hunk, moving between hunks
(J and K, or the Navigate menu), a review thread or a comment shows the diff. Opening a file from the
Files tab, search results, the palette or the History file list shows it without the diff while the active
review follows the working copy. Everything else (definitions, references, Back) leaves it as it was.
Moving between hunks leaves the sidebar on its tab, so History or Search stays open while you step
through a review.

A fixed review's diff appears only on its own versions of its files:
opening the working copy of a file the review touches shows that file without the review's diff or
its hunk strip, and the version chip turns orange. Pick After in the chip's menu to go back to the
review's version.

While a file changes on disk (your editor, Claude, a checkout), the open view keeps its place. The
line at the top and the caret follow the code around the edit, and in review mode a folded function
that gains a change unfolds.

The review picker opens any of them from one field. Press ⌃⌘R (Review › Open Review…, or "Open
Review…" in the toolbar's review menu) and type a jj change id, a revset, a range `a..b`, a git ref,
`#123` or a pull request URL. The first row shows what the text resolves to: the change's
description, the number of changes in a range (listed underneath, each openable on its own), or the
pull request's title and author. Return opens the review. Text that names nothing shows why, in
jj's, git's or gh's words. A revset that names several changes opens as the range from below its
root to its head, when it has one of each.

With nothing typed, the picker lists the reviews that are open (with their ⌃1 to ⌃9 positions), the
stack `trunk()..@` and the changes under `@`, reviews opened earlier in this repository, and pull
requests that ask for your review. Typing also filters those rows by id and description. On a
change, ⌥Return reviews from that change up to `@` and ⌘Return shows it in History.

The same reviews open from the review menu in the toolbar ("Compare Revisions…" and "Review a Pull
Request…"), the History tab, or the command palette:

| Target | How to open it |
|---|---|
| A jj change | History › Changes › Review This Change (diffed against its parent) |
| A jj range | Compare Revisions… with from and to revsets, "Stack since trunk()", or Review from Here to @ |
| Uncommitted git changes | Compare Revisions… › Uncommitted git changes |
| A git base to the working tree | Compare Revisions… with a base (default `origin/main`); Spelunk diffs from its merge base with `HEAD` |
| A git commit | History › Changes › Review This Change in a git repository |
| A GitHub pull request | History › Pull Requests › Review in Spelunk, or a PR number in Compare Revisions… |

Revisions written relative to `@` (such as `@-`, or "Review the Parent Change") are resolved to
change ids when the review opens, so the review stays on that change after `@` moves; git refs such
as `HEAD~1` are resolved to commits the same way. A review whose head is `@` written out by id is the
working-copy review. A range that ends at `@` ("Stack since trunk()", Review from Here to @) follows
the working copy: it reloads as files change, like the working-copy review. Every other review is
fixed at the commits it loaded.

A fixed review's header says what it was loaded at: "Fixed at 1c5b729d · loaded 17:52", and
"checked out as @" or "parent of @" when it is. Whenever history moves (and when you switch to the
review) Spelunk checks its revisions again without reloading. If the change was rewritten, or the
commits under it were, the header says so with a Reload link; if it no longer exists (abandoned or
hidden), it offers to close the review. A pull request says when commits were pushed after it
loaded. The ⟳ button reloads any fixed review. Viewed marks are kept by hunk content, so they
survive a reload. Reviews that follow `@` show "following @" instead.

Open reviews are kept per repository and come back when it reopens, showing their last result at
once while they reload. After Check out (or a `jj edit` of your own), a fixed review whose change is
now `@` says so and offers to switch to the working-copy review, which follows the same change live.

Each review you open is pinned in the review menu beside the working copy; ⌃1 to ⌃9 switch between
them. The toolbar names the active review ("Working copy · qqtqomnp", "Change qqtqomnp", "Range a → b",
"PR #123") and how many are open. Each menu row says what the review diffs, its size, and whether it
follows the working copy or is fixed at the commits it loaded, with the time it loaded.

For a pull request, Spelunk fetches the PR's head from a remote that points at the GitHub repository
(`git fetch <remote> pull/N/head`) the first time, then diffs locally from the merge base. If the
commits cannot be fetched, it uses `gh pr diff` and reads file contents from the GitHub API. When
you reopen a review, the last result is shown immediately while it refreshes.

### Linking a local change to its pull request

A local review (the working copy, a jj change or a git branch) looks for an open pull request whose
head branch is one of the reviewed revision's local jj bookmarks, or the git branch name. When it
finds one, the review header shows the pull request, and the review gets the PR's threads, checks,
the review list's Threads mode and the comment composer, while the diff is still computed locally. Threads
anchor to the PR's pushed head, so their line numbers may not match a local change that is ahead of
it until you push.

### Tiers and the review list

Each hunk is sorted into a tier by the [review rules](rules.md):

| Tier | Typical contents |
|---|---|
| Critical | unsafe code, atomics and locking, concurrency and channels, new panic paths, serialization, Drop/Send/Sync, public signatures, changed safety comments |
| Behavior | control flow and logic, added or removed code, changes in languages other than Rust |
| Plumbing | values threaded through calls, module declarations, manifest and dependency changes |
| Docs | Markdown and comment changes |
| Tests | test files and `#[cfg(test)]` / `#[test]` regions |
| Mechanical | formatting-only and comment-wording changes, imports, complete renames, lockfiles, generated files |

"Review overview" at the top of the list shows the review's [front page](#the-front-page). The
list has two modes for hunks, and a third, Threads, when the review has a pull request (see
[Comments, threads and submitting a review](#comments-threads-and-submitting-a-review)). Importance lists the Critical, Behavior and Plumbing tiers, then a "Low
signal" box holding Docs, Tests and Mechanical hunks, which you can mark viewed together or skim
first as a [group page](#group-pages). Files lists
files ordered by their most important hunk. The importance bar and the "x/y important reviewed"
count above the list cover the important tiers only; a review with nothing important says so instead.

The strip above the editor shows the selected hunk's tier, enclosing item, size and summary; hover
the summary to see which rule decided it and what Claude said. In the Context tab, the change
context shows why the hunk got its tier, the callers of the item it changes, the remaining callers
of functions whose calls it removes, the tests that reach it, its attachments, and other hunks in
its group. Esc returns the tab to the hunk after you click a symbol.

### Groups

Related hunks are kept together inside the importance list. Each name the change declares (a
function, type, variant, field, constant or module it adds, removes or redefines) forms a group
with every hunk that mentions it, including mentions in string literals, so a config flag and its
name match. A new or deleted file declares its own name, so it is listed with the `mod` line that
declares it. Names the change only uses, such as library methods, do not form groups, and a name
mentioned nearly everywhere groups only the hunks that declare it. Groups are filed under the tier
of their most important member. Spelling variants such as `ENABLE_FOO`, `enable_foo` and
`EnableFoo` count as one. A hunk that adds or deletes a whole file is titled with the file's name.

Triage › Group with Claude asks a cheaper model (Hunk grouping, `sonnet` by default) for logical
groups too; those are listed first. "Keep Related Hunks Together" in the Triage menu turns grouping
in the list off and on. Settings › Review › Grouping sets the maximum number of groups, how much
overlap merges two groups, and how long a plain word must be to count.

### Group pages

A group, or the Low signal box, can be read as one page instead of one file at a time. Click a
group's row in the review list (its chevron still folds the members away), the page button on the
Low signal box, a group or a low-signal tier on the front page, or press G with a hunk selected.
The editor area then shows the group's hunks as a column of cards in the list's order. Each card
has the hunk's tier, enclosing item, file and line, size and summary, then its diff with the
context lines around it, in the editor's syntax and diff colors. A hunk longer than 36 lines shows
its first lines and a count of the rest.

The review list still drives the page: the selected hunk's card is outlined in its tier's color and
scrolled to the top, and the context pane follows it. J and K move between the page's cards, and
past the last or first card they leave the page for the next hunk in the list. V marks the selected
card viewed and moves to the page's next card that is not; each card also has its own Viewed
toggle, and "Mark All Viewed" in the page's bar marks every hunk on it. Return, Esc, G or a click on
a card opens that hunk in its file in the editor, as does clicking the group's row or the Low signal
box's page button again. Selecting a hunk that is not on the page, or opening any file, closes the
page.

### Quick pass and deep triage

After the rules run, a quick pass sends every hunk the rules did not mark `settled` to the Quick
classification model (`sonnet`, low effort by default) with the diff text only and no tools, in
batches of 120 hunks. The model may move a hunk to another tier, except that the quick pass cannot
lower a hunk the rules call Critical. Each result is cached by hunk content, so reopening a review
or refreshing the working copy only sends hunks never seen before. Turn the automatic pass off in
Settings › Review, or run it from Triage › Classify New Hunks Now.

Deep triage (Triage › Deep Triage with Claude, or "Triage Review with Claude" in the palette) runs
the Review triage model (`opus` by default) in a checkout of the change's head with read-only tools.
It re-checks every hunk, can change any tier, writes a summary for each hunk and an overview of the
change, and proposes a reading order that the list then follows. The overview appears on the
review's front page and in the Context tab's change context, and is marked "(before latest edits)"
once the diff changes.

A sparkle on a hunk means Claude put it in a different tier than the rules did (one sparkle for
the quick pass, several for deep triage); its tooltip gives both tiers and Claude's reason.

### Attachments

Rules can attach extra material to matching hunks: a command's output or files (a plot, a rendered
component), or a Claude answer with findings, examples and suggested actions. Attachments appear in
the Context tab's change context. See [rules.md](rules.md#attachments).

### Commit-by-commit review

When a review's range has more than one commit, a commit stepper appears in the review header and
the commits are listed on the front page. Pick "All N commits" or one commit from either, or step
with the stepper's arrows or the palette's Next Commit in Review and Previous Commit in Review. One commit is diffed against its first parent. Viewed marks
are kept by hunk content, so a hunk you viewed in one commit stays viewed wherever the same hunk
appears.

### PR head indexing

Code intelligence normally answers about the working copy, mapping positions from the reviewed
version to the same identifier there. For a pull request review whose after side is not the
working copy, "Index head" in the pull request header starts a second rust-analyzer in a worktree
at the head commit, so symbols in head files are answered about that code. It costs a second full
index. Settings › Code Intelligence › "Index pull request heads with their own rust-analyzer"
starts it automatically for any opened review whose after side is not the working copy and that
touches Rust files.

Head checkouts are detached git worktrees under the repository's application support folder; the
three most recently used are kept.

### Viewed state

Mark a hunk viewed with V, ⇧⌘V, Space v in vim mode, the Viewed button on the hunk strip, or the
Viewed toggle on its card of a group page. Marks
are stored per review, keyed by hunk content, under a name that keeps meaning the same code: the
pull request number, the jj change id (a change reviewed against its parent keeps its marks across
rebases), or commit ids. A hunk whose content changes needs another look.

### Comments, threads and submitting a review

Comments go to a GitHub pull request, so they need a PR review or a linked PR.

1. Start a comment with C (or `c` / Space c in vim mode, where visual mode comments on the selected
   lines), or "Add Review Comment…" in the editor's context menu. A cursor on an inline removed line
   comments on the old side.
2. Write it in the composer that opens under the line. "Suggest change" inserts a GitHub suggestion
   block with the line's text. A warning appears if the line is outside the diff, since GitHub
   rejects those.
3. ⌘↩ (Add to review) keeps it as a draft. ⌥⌘↩ (Comment now) posts it immediately on its own.
4. Drafts are stored locally, stamped with the pull request and head commit they were written
   against, and listed in the pending review bar below the editor as links to their lines.
5. In the pending review bar, choose Comment, Approve or Request changes and press Submit… (⇧⌘↩).
   A confirmation shows how many comments will be posted and as whom, with an optional summary.
   "Post" sends the review and all drafts in one request.

Existing threads show under their lines in the editor and as speech bubbles in the gutter (orange
for unresolved). N and P (or `]t` and `[t` in vim mode) move between threads, unresolved first; R
resolves or unresolves the current one. The review list's Threads mode (the third choice above the
list, the Threads link in the pull request line of the review header, or "Show Review Threads" in
the palette) lists unresolved threads, then your pending comments, then resolved threads, with the
checks and reviewers below and the account you post as at the foot. Click a thread to go to it. Spelunk writes to GitHub only from these explicit
actions.

### Checking out a change

A pinned review's header has a Check out menu with ways to make the change's head your working copy,
each confirmed first:

| Review | Options |
|---|---|
| jj change or range | `jj new <rev>` (new change on top) or `jj edit <rev>` |
| git range, in a jj repository | `jj new <head>` |
| git range | `git switch --detach <head>` (needs a clean working tree) |
| Pull request, in a jj repository | fetch the PR head as `<remote>/pr/N`, `jj git import`, then `jj new` on it |
| Pull request | `gh pr checkout N` |

### Closing a review

⌥⌘W, the toolbar's close button, "Close …" in the review menu, or Close Review in the palette
closes the review being shown and returns to the working copy. A head rust-analyzer for that review
stops, and a file open at the review's version reopens as the working copy at the same line. The
working copy review cannot be closed. Viewed marks, drafts and Claude results stay stored, so
reopening the same review restores them.

## Claude

Claude features run the `claude` CLI (found on `PATH`, or set in Settings › Claude › Claude CLI).
Sessions load your user settings only, with hooks disabled and no MCP servers or slash commands,
since they often run in a checkout of someone else's change.

| Feature | Model setting (default) | Tools |
|---|---|---|
| Ask | Questions (`opus`) | Read, Grep, Glob |
| Generated code paths | Traces (`opus`) | Read, Grep, Glob |
| Deep triage | Review triage (`opus`) | Read, Grep, Glob |
| Quick classification | Quick classification (`sonnet`, low effort) | none |
| Grouping | Hunk grouping (`sonnet`) | none |
| `llm` rule conditions, New Rule from Description | Rule questions (`sonnet`, low effort) | none; Read, Grep, Glob for the rule writer |
| `claude` attachments | Attachments (`sonnet`) | Read, Grep, Glob |

Each feature's model and effort can be set in Settings › Claude or from the small picker next to the
feature (in the Claude tab, the Triage menu and the rule writer). Aliases (`fable`, `opus`,
`sonnet`, `haiku`) resolve to the latest model in each family; full model names also work. Efforts
are `low`, `medium`, `high`, `xhigh` and `max`.

When the review being shown is not the working copy, asks and traces run in a checkout of the
change's head and can read the change's full diff, so answers refer to that version.

### Ask

⌘L, the toolbar's Ask button, or Space a in vim mode opens the Claude tab with the question field
focused. Leave the location checkbox ticked to tell Claude where you are looking. Ask (⌘↩) answers
in prose with clickable `path:line` citations; Trace (⇧⌘↩) turns the question into a code path.

### The job list

Every ask and trace is a card in the Claude tab, newest first, with its progress (the tools it is
using), cost and time. Any number can be started; at most four Claude sessions run at once (Settings
› Claude › Runs), and the rest wait. The Claude tab and the status bar show how many are running and how many
finished while the tab was not showing. A card's menu has Run Again, Copy Answer and Remove; Clear finished
removes all finished cards.

### Caching

- A finished ask or trace is kept across relaunches (the last 60 by default). Asking the same
  question with the same anchor, at the same revision and review, shows the earlier answer marked
  "Cached" at no cost. Run Again asks anew.
- Review results (quick and deep tiers, `llm` answers, attachment results) are cached by hunk
  content and shared across reviews in the repository.
- Cached results not used for 90 days are removed when the repository is next opened.

## Languages

Rust uses a bundled tree-sitter grammar. Lean has a built-in highlighter and outline: declarations
(`def`, `theorem`, `structure`, `inductive`, `instance`, …) nested under their `namespace` or
`section`, with tactics and doc comments marked. Other languages get a basic highlighter until you install a
grammar in Settings › Languages: pick a preset (Swift, Python, Go, JavaScript, TypeScript + TSX, C,
C++, Java, JSON, Bash, TOML, YAML, …) or give a grammar's git URL, with an optional subdirectory
and tag or branch. Spelunk clones it, reads `tree-sitter.json` for grammar names and file types,
compiles `src/parser.c` and any scanner with the system compiler into a dylib, and copies
`queries/highlights.scm` and `queries/tags.scm` (the outline). Each new grammar is first loaded and
exercised in a separate process, and one that crashes, hangs or has an unsupported ABI is never
loaded into the app. Queries can be edited in place and reloaded. Grammars live in
`~/Library/Application Support/Spelunk/grammars`.

## Settings

### General

Buttons to edit your review rules and view the defaults, a note on windows, and "Start the Guide
Over" for the Getting Started guide.

### Editor

| Setting | Default | Range |
|---|---|---|
| Font size | 13 pt | 9–24 |
| Line spacing | 1.18 | 1.0–1.8 |
| Tab width | 4 spaces | 1–8 |
| Draw the selected hunk's boundary | on | |
| Show the minimap | on | |
| Minimap width | 70 pt | 40–140 |
| Start with function bodies folded | Unchanged functions in review files | never, review files, every file |
| Vim navigation in the code view | off | |
| Show symbol details on hover | on | |
| Hover delay | 0.6 s | 0.2–2.0 |

Text settings apply when a file is next opened.

### Review

| Setting | Default | Range |
|---|---|---|
| Ignore whitespace changes | on | |
| Classify new hunks with Claude automatically | on | |
| Hunks per classification request | 120 | 20–400 |
| Keep related hunks together in the list | on | |
| Most groups per review | 80 | 10–200 |
| Merge groups sharing N% of hunks | 60% | 30–90% |
| Plain words group only when N+ characters | 14 | 8–30 |
| Refresh after files change | 0.6 s | 0.2–3.0 |
| Run attachments marked auto | on | |

### Claude

| Setting | Default | Range |
|---|---|---|
| Model and effort per feature | see [Claude](#claude) | |
| At most N Claude sessions at once | 4 | 1–12 |
| Stop a session after | 30 min | 2–120 |
| Keep the last N asks and traces | 60 | 10–500 |
| Forget cached results unused for | 90 days | 7–365 |
| Claude CLI path | empty (found on `PATH`) | |

### Code Intelligence

| Setting | Default | Range |
|---|---|---|
| Start language servers automatically | on | |
| rust-analyzer path | empty (detect) | |
| sourcekit-lsp path | empty (detect) | |
| lake path for Lean | empty (detect) | |
| Keep N files open in each server | 24 | 4–100 |
| Index pull request heads with their own rust-analyzer | off | |
| Answer from the SCIP index while rust-analyzer warms up | on | |
| Keep N parsed files in memory | 300 | 50–2000 |

### Languages

Installed grammars, with buttons to edit their queries, reveal them, remove them, reload queries,
and add a grammar.
