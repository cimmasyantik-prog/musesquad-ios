import SwiftUI
import LocalAuthentication
import UIKit

@main
struct MuseSquadApp: App {
    @StateObject private var store = AppStore()
    @StateObject private var region = RegionOtomatis()
    init() {
        let tampilan = UITabBarAppearance()
        tampilan.configureWithOpaqueBackground()
        tampilan.backgroundColor = UIColor(red: 0.06, green: 0.06, blue: 0.11, alpha: 1)
        tampilan.shadowColor = UIColor.white.withAlphaComponent(0.08)
        for item in [tampilan.stackedLayoutAppearance, tampilan.inlineLayoutAppearance, tampilan.compactInlineLayoutAppearance] {
            item.normal.iconColor = UIColor.white.withAlphaComponent(0.55)
            item.normal.titleTextAttributes = [.foregroundColor: UIColor.white.withAlphaComponent(0.55), .font: UIFont.systemFont(ofSize: 10, weight: .medium)]
            item.selected.iconColor = UIColor(red: 0.62, green: 0.52, blue: 1.0, alpha: 1)
            item.selected.titleTextAttributes = [.foregroundColor: UIColor(red: 0.62, green: 0.52, blue: 1.0, alpha: 1), .font: UIFont.systemFont(ofSize: 10, weight: .semibold)]
        }
        UITabBar.appearance().standardAppearance = tampilan
        UITabBar.appearance().scrollEdgeAppearance = tampilan
        let nav = UINavigationBarAppearance()
        nav.configureWithTransparentBackground()
        nav.titleTextAttributes = [.foregroundColor: UIColor.white, .font: UIFont.systemFont(ofSize: 17, weight: .semibold)]
        nav.largeTitleTextAttributes = [.foregroundColor: UIColor.white, .font: UIFont.systemFont(ofSize: 28, weight: .bold)]
        UINavigationBar.appearance().standardAppearance = nav
        UINavigationBar.appearance().scrollEdgeAppearance = nav
        UINavigationBar.appearance().compactAppearance = nav
    }
    var body: some Scene {
        WindowGroup {
            if store.terkunci {
                KunciView().environmentObject(store)
            } else {
                TabView {
                    AkunView().tabItem { Label("Akun", systemImage: "person.3.fill") }
                    TalkView().tabItem { Label("Talk", systemImage: "bubble.left.and.bubble.right.fill") }
                    LainnyaView().tabItem { Label("Lainnya", systemImage: "square.grid.2x2.fill") }
                }
                .environmentObject(store).environmentObject(region)
                .tint(Color(red: 0.55, green: 0.45, blue: 1.0))
                .preferredColorScheme(.dark)
            }
        }
    }
}

struct KunciView: View {
    @EnvironmentObject var store: AppStore
    @State private var pin = ""
    @State private var pesan = ""
    var body: some View {
        ZStack {
            LatarElegan().environmentObject(store)
            VStack(spacing: 18) {
                Image(systemName: "lock.shield.fill").font(.system(size: 54)).foregroundColor(.white)
                Text("MuseSquad Terkunci").font(.title2.bold()).foregroundColor(.white)
                SecureField("PIN", text: $pin).keyboardType(.numberPad)
                    .textFieldStyle(.roundedBorder).frame(maxWidth: 220)
                Button("Buka dengan PIN") {
                    if pin == UserDefaults.standard.string(forKey: "ms.pin") { store.terkunci = false }
                    else { pesan = "PIN salah" }
                }.buttonStyle(.borderedProminent)
                Button("Buka dengan Face ID / Touch ID") { biometrik() }.buttonStyle(.bordered)
                if !pesan.isEmpty { Text(pesan).foregroundColor(.yellow) }
            }.padding()
        }
        .preferredColorScheme(.dark)
    }
    func biometrik() {
        let ctx = LAContext()
        var err: NSError?
        if ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &err) {
            ctx.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: "Buka MuseSquad") { ok, _ in
                DispatchQueue.main.async { if ok { store.terkunci = false } }
            }
        } else { pesan = "Biometrik tidak tersedia, pakai PIN" }
    }
}
