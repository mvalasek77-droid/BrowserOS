import SwiftUI

struct RootView: View {
    var body: some View {
        TabView {
            DashboardView()
                .tabItem { Label("Scan", systemImage: "shield.lefthalf.filled") }
            MessageScannerView()
                .tabItem { Label("Check Message", systemImage: "text.bubble") }
            HistoryView()
                .tabItem { Label("History", systemImage: "clock.arrow.circlepath") }
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
        }
    }
}
