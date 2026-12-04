# Keyboard reference

## Menu shortcuts

These work in any repository window.

| Shortcut | Command | Menu |
|---|---|---|
| ⌘N | New Window (shows the welcome screen) | File |
| ⌘O | Open Repository… | File |
| ⌃⌘B | Switch Bookmark… (jj repositories) | File |
| ⌃⌘W | Switch Worktree… (repositories with more than one checkout) | File |
| ⌘, | Settings | Spelunk |
| ⌘[ | Back | Navigate |
| ⌘] | Forward | Navigate |
| ⇧⌘D | Go to Definition (of the symbol at the cursor) | Navigate |
| ⌥⇧⌘D | Peek Definition (of the symbol at the cursor, in a drawer under the editor) | Navigate |
| ⌘K | Go to File… | Navigate |
| ⇧⌘K | Command Palette… | Navigate |
| ⌘P | Filter File Tree (switches to the Files tab and focuses its filter) | Navigate |
| ⌘F | Find… in the open file: the code view's find bar, or the find bar above a rendered markdown page | Edit › Find |
| ⌘G / ⇧⌘G | Find Next / Find Previous | Edit › Find |
| ⌘E | Use Selection for Find | Edit › Find |
| ⇧⌘F | Find in Repository… (the Search tab with its field focused, filled with the selected text when it is on one line) | Navigate |
| ⌥⌘← / ⌥⌘→ | Fold / Unfold Function at the cursor | Navigate |
| ⇧⌥⌘← / ⇧⌥⌘→ | Fold / Unfold All Functions | Navigate |
| ⇧⌘T | Add Location to Code Path | Code Paths |
| ⌥] or ⌥⌘↓ | Next Step of the active code path | Code Paths |
| ⌥[ or ⌥⌘↑ | Previous Step of the active code path | Code Paths |
| ⇧⌘B | Toggle Mark at the cursor line (adds it to the Marks code path, or takes it out) | Code Paths |
| ⇧⌘M | Show Markdown Preview / Show Markdown Source (a markdown file is open) | View |
| ⌃⌘R | Open Review… (the review picker) | Review |
| ⌥⌘W | Close Review, Back to Working Copy | Review |
| ⌥⌘P | Hide Diff / Show Diff (Off, or back to the last diff mode) | Review |
| ⌘J | Next Hunk | Review |
| ⇧⌘J | Previous Hunk | Review |
| ⇧⌘V | Mark Hunk Viewed (toggles, then moves to the next hunk) | Review |
| ⌘L | Ask… (opens the Claude tab with the question field focused) | Claude |

Other shortcuts outside the menu bar:

| Shortcut | Where | Action |
|---|---|---|
| ⌃1 … ⌃9 | Review menu in the toolbar | Show the open review at that position (the working copy is first) |
| ⌘1 … ⌘9, ⌘0 | While Marks is the open code path | Go to its first nine marks, and the tenth |
| Press and hold | Back button in the toolbar | List the trail of recent places; choose one to return to it, or keep them as a code path |
| ⌘-click | Code view | Go to definition |
| ⌥-click | Code view | Peek the definition in a drawer under the editor |
| ⌥-click | A caller, callee or reference row in the Context tab | Peek that place |
| Double-click | Gutter | Toggle a mark on that line |

## Moving between panes

Ctrl-w followed by a key moves keyboard focus between the window's panes, as in vim. It works with
vim mode off and from anywhere in the window, text fields included (not while the palette is open).

| Keys | Moves focus to |
|---|---|
| Ctrl-w l | The pane to the right: from the review or file list into the code view, from the code view to the inspector's list |
| Ctrl-w h | The pane to the left |
| Ctrl-w w / Ctrl-w W | The next / previous pane, wrapping around |
| Ctrl-w p | The pane focused before the last move |

With nothing focused, Ctrl-w l goes to the code view and Ctrl-w h to the sidebar. In split diff view
the two sides are separate panes. The palette has Focus Code View, Focus Sidebar and Focus Inspector.

## Review keys

Single-letter keys act on the review shown in the window. They apply when no text field has focus,
the palette and comment composer are closed, and, with vim mode on, the code view does not have
focus (vim bindings apply there instead; see below). In a jj or git repository the working-copy
review is always open, so these keys are always live in the code view when vim mode is off. Moving
to a hunk shows the review's diff in the editor and leaves the sidebar on whichever tab it shows.

Letters are case-insensitive except J.

| Key | Action |
|---|---|
| J | Next hunk, in the order the review list shows. On a group page: the next card, then on past the last one |
| ⇧J | Next important hunk not yet viewed, wrapping around |
| K | Previous hunk. On a group page: the previous card |
| V | Toggle viewed on the selected hunk, then go to the next unviewed important hunk. On a group page: then the page's next unviewed card |
| G | Show the selected hunk's group, or the Low signal box for a low-signal hunk, as a page of excerpt cards; on that page, back to the hunk in its file |
| C | Draft a review comment at the cursor (needs a pull request) |
| N | Next pull request thread (unresolved threads first) |
| P | Previous pull request thread |
| R | Resolve or unresolve the current thread |
| Esc | Return the Context tab to the selected hunk after looking at a symbol. On a group page: open the selected card's hunk in its file |
| Return | On the review's front page: start at the first hunk, or continue at the next unviewed important hunk. On a group page: open the selected card's hunk in its file |

## Editors and sheets

| Shortcut | Where | Action |
|---|---|---|
| ↑ ↓, ↩, Esc | Palette | Move, run the selected item, close |
| ⌥↩ | Review picker, on a change | Review from that change up to the working copy |
| ⌘↩ | Review picker, on a change or pull request | Show it in the History tab |
| ↩ | Worktree switcher | Open the checkout in its own window |
| ⌥↩ | Worktree switcher | Review the checkout's commits in this window |
| ⌘↩ | Worktree switcher | Reveal the checkout in Finder |
| ↑ ↓ | Peek drawer, when it lists several results | Previous, next result |
| ↩ | Peek drawer | Go to the peeked place in the editor |
| Esc | Peek drawer, or anywhere in its window outside a text field | Close the drawer |
| ⌘↩ | Inline comment composer | Add the comment to the pending review |
| ⌥⌘↩ | Inline comment composer | Post the comment now, outside a review |
| Esc | Inline comment composer | Discard the draft |
| ⇧⌘↩ | Pending review bar | Submit… (opens the confirmation) |
| ⌘↩ | Claude tab | Ask |
| ⇧⌘↩ | Claude tab | Trace (turn the question into a code path) |
| ↩, Esc | Code path note (in the banner above the editor) | Stop editing the note and return to the code |
| ↩, Esc | New Rule from Description | Add Rule, Cancel |

## Palettes

⌘K opens the file palette. It takes space-separated fuzzy fragments and lists recent files first. Matching ignores case, but a fragment typed with a capital letter ranks paths with the same case first, so `Res` puts `Resolver.lean` above `resolver.rs`.

| Input | Result |
|---|---|
| `path` | Files whose path matches the fragments |
| `path:42` | That file, at line 42 |
| `:42` | Line 42 of the open file |
| `@name` | Symbols in the open file, from its outline |
| `#name` | Workspace symbols from rust-analyzer; from tree-sitter definitions when rust-analyzer is not running |

⌃⌘R opens the review picker. With nothing typed it lists the open reviews, other checkouts'
commits (Worktrees), the changes under `@`, recent reviews and pull requests that ask for your review; typing filters those rows and resolves
the text.

| Input | Result |
|---|---|
| `qqtqomnp`, `@-`, a bookmark | That jj change (in a git repository: that commit or ref) |
| `a..b` | The range from `a` to `b`; `..b` starts at `trunk()` and `a..` ends at `@` (git: from the merge base of the two, and `a..` ends at the working tree) |
| any other revset | The changes it names, when they form one line from a single root to a single head |
| `#123`, `pr 123`, a short number, a pull request URL | That GitHub pull request |

⇧⌘K opens the command palette. Commands appear only when they apply; the condition is noted where
there is one. Typing filters by title and by the subtitle shown under it.

| Command | Shortcut | Available when |
|---|---|---|
| Go to File… | ⌘K | always |
| Go to Symbol in Workspace… | | always (opens the file palette) |
| Go Back / Go Forward | ⌘[ / ⌘] | there is history in that direction |
| Go to Definition | ⇧⌘D | the cursor is in a file |
| Peek Definition | ⌥⇧⌘D | the cursor is in a file |
| Close Peek | Esc | the peek drawer is open |
| Show Files, Show Search, Show History, Show Getting Started | ⇧⌘F for Search | always |
| Show Review | | a review is open |
| Open Review… | ⌃⌘R | the folder is a jj or git repository |
| Review Working Copy, Review Stack Since trunk() | | jj repository |
| Review Uncommitted Git Changes, Review GitHub Pull Request… | | the repository has git |
| Review Overview | | a review is open (shows its front page) |
| Show Group Page | G | the selected hunk is in a group |
| Show Low Signal Page | G on a low-signal hunk | the review has low-signal hunks |
| Open Hunk in Its File | ↩ | a group page is showing |
| Triage Review with Claude | | a review is open |
| Next Hunk / Previous Hunk | ⌘J / ⇧⌘J | a review is open |
| Mark Hunk Viewed | ⇧⌘V | a hunk is selected |
| Diff: Off, Diff: Inline, Diff: Split | | a review is open (the current mode is hidden) |
| Show Version: *version* | | the open file has other versions (Before, After, Working copy) |
| Submit GitHub Review… | | the review has a pull request |
| Close Review | | a review other than the working copy is shown |
| Add Location to Code Path | ⇧⌘T | a file is open |
| New Code Path, New Code Path from Cursor | | always / a file is open |
| Keep Trail as Code Path | | there is somewhere to go back to |
| Import Code Path from Clipboard | | always |
| Copy Code Path as Text | | a path is active |
| Next Code Path Step / Previous Code Path Step | ⌥⌘↓ / ⌥⌘↑ | a code path is active |
| Copy Code Path as Markdown | | a code path is active |
| Open Code Path: *title* | | one entry per code path (first 20) |
| Ask Claude… | ⌘L | always |
| Turn On Vim Navigation / Turn Off Vim Navigation | | always |
| Ignore Whitespace Changes / Show Whitespace Changes | | always |
| Close Review, Back to Working Copy | ⌥⌘W | a review other than the working copy is shown |
| Hide Diff / Show Diff | ⌥⌘P | a review is active |
| Show Markdown Preview / Show Markdown Source | ⇧⌘M | a markdown file is open |
| Next Commit in Review, Previous Commit in Review, Review All Commits Together | | the review range has more than one commit |
| New Review Rule from Description… | | always |
| Toggle Mark | ⇧⌘B | a file is open |
| Show Marks | | there is at least one mark |
| Show Outline | | the open file has an outline |
| Show Problems | | always |
| Show Review Threads | | the review has a pull request |
| Show Context, Show Code Paths | | always (the inspector's tabs; Ask Claude… shows the third) |
| Copy File Path | | a file is open (copies `path:line`) |
| Copy GitHub Link, Open on GitHub | | a file is open and the repository has git |
| Reveal File in Finder | | a file is open |
| Run cargo clippy | | always |
| Generate SCIP Index | | always |
| Restart *server* | | always (the language server for the open file) |
| Show Tests in File Tree / Hide Tests in File Tree | | always |
| Show Source Files Only / Show All Files in Tree | | always |
| jj: New Change, jj: Describe Working Copy…, jj: Git Fetch, jj: Fetch All Remotes, jj: Undo Last Operation | | jj repository |
| jj: Switch Bookmark… | ⌃⌘B | jj repository |
| Switch Worktree… | ⌃⌘W | the repository has more than one checkout |
| Open Repository… | ⌘O | always |
| Open Recent: *name* | | up to six recent repositories |
| Edit My Review Rules, Edit Repository Review Rules, View Default Review Rules | | always |
| Settings… | ⌘, | always |
| Install Language Grammar… | | always (opens Settings) |

## Vim mode

Turn it on in Settings › Editor › Keyboard ("Vim navigation in the code view") or with the palette
command. It applies to the code view only. The status bar shows the mode (NORMAL, VISUAL, VISUAL
LINE) and any keys typed so far. Keys with ⌘ or ⌥ go to the app as usual, and letters that are not
commands do nothing.

A number before a motion repeats it (`5j`). Esc leaves visual mode, or clears a pending count or
key.

### Motions

Motions work in normal and both visual modes. Arrow keys work as motions too.

| Keys | Motion |
|---|---|
| `h` `j` `k` `l` | Left, down, up, right (`j` and `k` keep the column across short lines) |
| `w` `b` `e` | Next word start, previous word start, word end |
| `W` `B` `E` | The same for whitespace-separated words |
| `0` `^` `$` | Line start, first non-blank, line end |
| `gg` | First line; with a count, that line |
| `G` | Last line; with a count, that line |
| `H` `M` `L` | Top, middle, bottom of the visible area |
| `{` `}` | Previous, next blank line |
| `%` | Matching bracket on the line |
| `f` `F` `t` `T` + char | Find the character forward or backward on the line, onto or just before it |
| `;` `,` | Repeat the last find, same or opposite direction |
| Ctrl-d / Ctrl-u | Half a page down / up |
| Ctrl-f / Ctrl-b | A page down / up |

### Scrolling, search and selection

| Keys | Action |
|---|---|
| `zz` `zt` `zb` | Scroll so the cursor line is centered, at the top, at the bottom |
| `za` `zo` `zc` | Toggle, open, close the fold of the function at the cursor |
| `zR` `zM` | Unfold, fold every function in the file |
| `/` | Open the find bar |
| `n` `N` | Next, previous match of the find bar |
| `*` `#` | Next, previous occurrence of the whole word under the cursor |
| `v` | Toggle visual mode |
| `V` | Toggle visual line mode |
| `y` | Copy the selection to the clipboard and return to normal mode |

### Code intelligence and history

| Keys | Action |
|---|---|
| `gd` | Go to definition |
| `gp` | Peek the definition in the drawer under the editor |
| `gh` | Show the hover card for the symbol under the cursor |
| `K` | Show the hover card when no review is open, otherwise previous hunk. In a jj or git repository the working-copy review is always open, so use `gh` there. |
| Ctrl-o | Back |
| Ctrl-i or Tab | Forward |

### Review bindings

| Keys | Action |
|---|---|
| `J` | Next hunk (takes a count) |
| `K` | Previous hunk (takes a count) |
| `]h` or `]c` | Next hunk (takes a count) |
| `[h` or `[c` | Previous hunk (takes a count) |
| `]u` | Next unviewed important hunk |
| `]t` `[t` | Next, previous pull request thread (takes a count) |
| `c` or `C` | Draft a review comment on the cursor line; in visual mode, on the selected lines |

### Leader keys

The leader is the space bar.

| Keys | Action |
|---|---|
| Space `v` | Toggle viewed on the selected hunk, then go to the next unviewed important hunk |
| Space `c` | Draft a review comment |
| Space `r` | Resolve or unresolve the current thread |
| Space `a` | Open the Claude tab to ask a question |
| Space `p` | Add the cursor location to the code path |

An unknown key after `g`, `z`, `]`, `[` or space beeps.
