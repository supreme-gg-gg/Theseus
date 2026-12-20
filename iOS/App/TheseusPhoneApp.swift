import SwiftUI

@main
struct TheseusPhoneApp: App {
    @StateObject private var app = PhoneModel()

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environmentObject(app)
                .fullScreenCover(isPresented: Binding(get: { app.live != nil }, set: { _ in })) {
                    if let s = app.live {
                        LiveView(session: s).environmentObject(app)
                            .alert(app.liveNotice?.title ?? "", isPresented: Binding(get: { app.liveNotice != nil }, set: { if !$0 { app.liveNotice = nil } })) {
                                Button("OK") { app.liveNotice = nil }
                            } message: { Text(app.liveNotice?.text ?? "") }
                    }
                }
                // A .theseus file from AirDrop or Files.
                .onOpenURL { app.receive($0) }
                .alert(app.notice?.title ?? "", isPresented: Binding(get: { app.notice != nil }, set: { if !$0 { app.notice = nil } })) {
                    Button("OK") { app.notice = nil }
                } message: { Text(app.notice?.text ?? "") }
                .sheet(isPresented: $app.showSettings) {
                    SettingsView().environmentObject(app)
                }
        }
    }
}
