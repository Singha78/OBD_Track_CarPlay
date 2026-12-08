import SwiftUI

struct RootTabView: View {
    @EnvironmentObject var appState: AppState
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            ChronoDashboardView()
                .tabItem {
                    Label("Chrono", systemImage: "stopwatch.fill")
                }
                .tag(0)

            OBDDashboardView()
                .tabItem {
                    Label("OBD-II", systemImage: "gauge.with.dots.needle.67percent")
                }
                .tag(1)

            TracksView()
                .tabItem {
                    Label("Circuits", systemImage: "map.fill")
                }
                .tag(2)

            HistoryView()
                .tabItem {
                    Label("Historique", systemImage: "clock.arrow.circlepath")
                }
                .tag(3)

            SettingsView()
                .tabItem {
                    Label("Réglages", systemImage: "gearshape.fill")
                }
                .tag(4)
        }
        .tint(TrackTheme.accentRed)
    }
}
