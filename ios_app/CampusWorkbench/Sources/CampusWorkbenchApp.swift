import SwiftUI

@main
struct CampusWorkbenchApp: App {
    @StateObject private var model = SessionModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .tint(Palette.accent)
        }
    }
}

/// Chooses between the native connection screen and the signed-in workbench shell.
struct RootView: View {
    @EnvironmentObject private var model: SessionModel

    private var isReady: Bool {
        model.phase == .ready && model.address != nil
    }

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()
            if isReady {
                MainShellView()
                    .transition(.opacity)
            } else {
                ConnectionView()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: model.phase)
        .task { await model.bootstrap() }
        .sheet(item: $model.sharedFile) { file in
            ActivitySheet(item: file)
                .presentationDetents([.medium, .large])
        }
        .alert("操作未完成", isPresented: Binding(
            get: { model.error != nil },
            set: { if !$0 { model.error = nil } }
        )) {
            Button("知道了", role: .cancel) { model.error = nil }
        } message: {
            Text(model.error ?? "")
        }
    }
}
