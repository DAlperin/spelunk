import SwiftUI

/// The toolbar's Back button. A click goes back one place; holding it lists the trail of recent
/// places with how each was reached, to return to any of them or keep them as a code path.
struct BackButton: View {
    @Bindable var ws: Workspace

    var body: some View {
        Menu {
            TrailItems(ws: ws)
        } label: {
            Image(systemName: "chevron.left")
        } primaryAction: {
            ws.goBack()
        }
        .menuIndicator(.hidden)
        .disabled(ws.backStack.isEmpty)
        .help("Back (⌘[). Hold for the trail of places you have been.")
    }
}

/// The trail as menu items, newest first, then the command that keeps it as a code path.
struct TrailItems: View {
    let ws: Workspace

    var body: some View {
        let trail = ws.trail
        let keepable = Trail.steps(trail).count
        Section("Trail") {
            ForEach(Array(trail.enumerated()), id: \.offset) { i, place in
                Button { ws.goBack(by: i) } label: {
                    Label {
                        Text(place.title)
                        Text(verbatim: (i == 0 ? "now · " : "") + place.arrival.label + " · " + place.location.short)
                    } icon: {
                        Image(systemName: i == 0 ? "location.fill" : place.arrival.glyph)
                    }
                }
                .disabled(i == 0)
            }
        }
        Divider()
        Button(keepable > 1 ? "Keep the Last \(keepable) as a Code Path" : "Keep as a Code Path") { ws.keepTrailAsCodePath() }
            .disabled(keepable < 2)
    }
}
