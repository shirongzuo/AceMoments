import SwiftUI

@main
struct AceMomentsApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .preferredColorScheme(.dark)
                .tint(Theme.courtGreen)
        }
    }
}

enum Theme {
    static let courtGreen = Color(red: 0.30, green: 0.72, blue: 0.23)
    static let opticYellow = Color(red: 0.87, green: 1.0, blue: 0.31)
    static let background = Color(red: 0.06, green: 0.09, blue: 0.07)
    static let card = Color(red: 0.11, green: 0.15, blue: 0.12)
    static let cardLight = Color(red: 0.16, green: 0.21, blue: 0.17)
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        TabView {
            HomeView()
                .tabItem { Label("回合", systemImage: "tennisball") }
            LibraryView()
                .tabItem { Label("收藏库", systemImage: "bookmark.fill") }
        }
        .fullScreenCover(isPresented: Binding(
            get: { model.isWorking },
            set: { if !$0 { model.cancelAnalysis() } }
        )) {
            ProcessingView()
        }
        .alert("出错了", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}