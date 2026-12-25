import Foundation
import UIKit
import UserNotifications

/// Notifikasi lokal: banner meluncur di luar aplikasi (seperti banner CCTV)
/// saat sesi/Talk selesai menjawab, cek token/unduhan selesai, atau sesi habis.
/// Batas jujur: aplikasi tertutup total tidak bisa mendeteksi balasan server
/// tanpa push APNs akun pengembang Apple berbayar — notifikasi ini bekerja
/// selama aplikasi masih jalan di latar.
final class NotifikasiLokal: NSObject, UNUserNotificationCenterDelegate {
    static let bersama = NotifikasiLokal()
    static let namaBukaAkun = Notification.Name("ms.bukaAkunDariNotifikasi")
    private var jumlahBadge = 0

    func pasang() {
        UNUserNotificationCenter.current().delegate = self
    }
    func mintaIzin() {
        pasang()
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }
    func statusIzin(_ cb: @escaping (UNAuthorizationStatus) -> Void) {
        UNUserNotificationCenter.current().getNotificationSettings { s in
            DispatchQueue.main.async { cb(s.authorizationStatus) }
        }
    }
    /// Kirim banner. Hanya saat aplikasi tidak di depan, supaya tidak
    /// mengganggu saat pengguna sedang melihat layarnya sendiri.
    func kirim(judul: String, isi: String, akunId: UUID? = nil, paksa: Bool = false) {
        DispatchQueue.main.async {
            if !paksa && UIApplication.shared.applicationState == .active { return }
            let konten = UNMutableNotificationContent()
            konten.title = judul
            konten.body = String(isi.prefix(180))
            konten.sound = .default
            self.jumlahBadge += 1
            konten.badge = NSNumber(value: self.jumlahBadge)
            if let id = akunId { konten.userInfo = ["akunId": id.uuidString] }
            let req = UNNotificationRequest(identifier: UUID().uuidString, content: konten, trigger: nil)
            UNUserNotificationCenter.current().add(req)
        }
    }
    func bersihkanBadge() {
        jumlahBadge = 0
        UNUserNotificationCenter.current().setBadgeCount(0)
    }
    // Banner tetap tampil walau aplikasi di depan (mis. notifikasi uji).
    func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification,
                                withCompletionHandler h: @escaping (UNNotificationPresentationOptions) -> Void) {
        h([.banner, .sound, .badge])
    }
    // Ketuk notifikasi -> buka akun terkait.
    func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse,
                                withCompletionHandler h: @escaping () -> Void) {
        if let s = r.notification.request.content.userInfo["akunId"] as? String {
            NotificationCenter.default.post(name: Self.namaBukaAkun, object: nil, userInfo: ["akunId": s])
        }
        bersihkanBadge()
        h()
    }
}
