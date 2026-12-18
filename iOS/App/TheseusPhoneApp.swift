import SwiftUI

@main
struct TheseusPhoneApp: App {
    @StateObject private var app = PhoneModel()

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environmentObject(app)
                .fullScreenCover(isPresented: Binding(get: { app.live != nil }, set: { _ in })) {
                    if let s = app.live { LiveView(session: s).environmentObject(app) }
                }
                .sheet(isPresented: $app.showSettings) {
                    SettingsView().environmentObject(app)
                }
        }
    }
}
