import SwiftUI

// Home shortcut to the existing progress screen (Settings' "شوف تقدمك" row, which pushes the same
// Lamis/StatsView.swift). UX audit: users liked that screen but rarely found it inside Settings.
// Self-contained the same way Wahj/AccountMenu.swift's SettingsButton is, so Home
// (Lujain/lujainbgview.swift) only gains one more view beside it in the existing header overlay.
struct ProgressShortcutButton: View {
    @SceneStorage("wahj.progressOpen") private var isOpen = false

    var body: some View {
        Button {
            isOpen = true
        } label: {
            Image(systemName: "chart.bar.fill")
                .font(.title3)
                .foregroundStyle(Theme.pink)
                .frame(width: 44, height: 44)
                .background(WahjGlass(shape: Circle()))
        }
        .accessibilityLabel(byGender(
            male: String(localized: "شوف تقدمك"),
            female: String(localized: "شوفي تقدمك")
        ))
        .navigationDestination(isPresented: $isOpen) {
            StatsView()
        }
    }
}
