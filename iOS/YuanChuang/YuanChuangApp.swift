import SwiftUI

@main
struct YuanChuangApp: App {
    @StateObject private var store = SessionStore()

    var body: some Scene {
        WindowGroup {
            RootView(store: store)
        }
    }
}

struct RootView: View {
    @ObservedObject var store: SessionStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var showSplash: Bool = !ProcessInfo.processInfo.arguments.contains("-skipSplash")

    var body: some View {
        ZStack {
            Group {
                if store.isShowingWorkspace {
                    WorkspaceView(store: store)
                        .transition(.opacity)
                } else {
                    PairingView(store: store)
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.25), value: store.isShowingWorkspace)

            if showSplash {
                SplashView {
                    withAnimation(.easeOut(duration: 0.3)) {
                        showSplash = false
                    }
                }
                .zIndex(10)
                .transition(.opacity)
            }
        }
        .onAppear {
            store.bootstrapIfNeeded()
        }
        .onChange(of: scenePhase) { _, newPhase in
            store.handleScenePhase(newPhase)
        }
    }
}
