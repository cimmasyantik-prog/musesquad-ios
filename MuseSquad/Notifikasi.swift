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
    /// Banner + suara HANYA saat aplikasi di latar/luar. Di dalam aplikasi
    /// banner tidak tampil (menghalangi header, bukti IMG_1365) — cukup
    /// badge yang bertambah. willPresent menegakkan aturan yang sama untuk
    /// notifikasi terjadwal yang jatuh tempo sesudah pengguna kembali masuk.
    /// `jedaDetik` untuk Kirim Uji: beri waktu keluar aplikasi dulu.
    func kirim(judul: String, isi: String, akunId: UUID? = nil, jedaDetik: TimeInterval = 0) {
        DispatchQueue.main.async {
            let diDalamAplikasi = UIApplication.shared.applicationState == .active
            let konten = UNMutableNotificationContent()
            konten.title = judul
            konten.body = String(isi.prefix(180))
            // Tanpa jeda dan sedang di dalam aplikasi: jangan bunyikan suara.
            // Dengan jeda (uji), suara tetap dipasang — willPresent yang
            // memutuskan saat jatuh tempo, tergantung posisi pengguna.
            if !diDalamAplikasi || jedaDetik > 0 { konten.sound = .default }
            self.jumlahBadge += 1
            konten.badge = NSNumber(value: self.jumlahBadge)
            if let id = akunId { konten.userInfo = ["akunId": id.uuidString] }
            let trigger: UNNotificationTrigger? = jedaDetik > 0
                ? UNTimeIntervalNotificationTrigger(timeInterval: jedaDetik, repeats: false)
                : nil
            let req = UNNotificationRequest(identifier: UUID().uuidString, content: konten, trigger: trigger)
            UNUserNotificationCenter.current().add(req)
        }
    }
    func bersihkanBadge() {
        jumlahBadge = 0
        UNUserNotificationCenter.current().setBadgeCount(0)
    }
    // Di dalam aplikasi: tanpa banner, tanpa suara, tanpa daftar — badge saja.
    // Di luar aplikasi (latar): banner meluncur + suara + badge.
    func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification,
                                withCompletionHandler h: @escaping (UNNotificationPresentationOptions) -> Void) {
        if UIApplication.shared.applicationState == .active {
            h([.badge])
        } else {
            h([.banner, .sound, .badge])
        }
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
