import SwiftUI

@main
struct AIShieldApp: App {
    @StateObject private var history: HistoryStore
    @StateObject private var engine: ScanEngine
    @StateObject private var watcher = NetworkWatcher()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let store = HistoryStore()
        _history = StateObject(wrappedValue: store)
        _engine = StateObject(wrappedValue: ScanEngine(history: store))
        BackgroundScanner.register()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(engine)
                .environmentObject(history)
                .environmentObject(watcher)
                .task {
                    watcher.start(engine: engine)
                    _ = await AlertService.shared.requestAuthorization()
                    if engine.latest == nil { await engine.runFullScan() }
                }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                BackgroundScanner.schedule()
            case .active:
                history.reload()
                engine.syncFromHistory()
            default:
                break
            }
        }
    }
}
