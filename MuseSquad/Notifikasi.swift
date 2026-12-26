import Foundation
import UIKit
import UserNotifications
import AVFoundation

/// Notifikasi lokal: banner meluncur di luar aplikasi (seperti banner CCTV)
/// saat sesi/Talk selesai menjawab, cek token/unduhan selesai, atau sesi habis.
/// Batas jujur: aplikasi tertutup total tidak bisa mendeteksi balasan server
/// tanpa push APNs akun pengembang Apple berbayar — notifikasi ini bekerja
/// selama aplikasi masih jalan di latar.

/// Penjaga latar: iOS membekukan aplikasi beberapa detik sesudah keluar
/// (tidak ada mode latar), sehingga timer JS deteksi balasan di webview
/// mati dan banner tidak pernah terkirim — akar "notifikasi tidak bisa"
/// v1.0.14. Selama ada balasan yang ditunggu (sesi langsung, Talk, balas
/// dari notifikasi), aplikasi dijaga tetap hidup di latar dengan audio
/// senyap (mode latar audio) + tugas latar; berhenti sendiri begitu
/// balasan terdeteksi atau batas 10 menit habis, jadi tidak menguras
/// baterai terus-menerus. Aplikasi ditutup total (geser buang) tetap
/// tidak bisa: itu butuh push server Apple berbayar.
final class PenjagaLatar {
    static let bersama = PenjagaLatar()
    private var kunciAktif: Set<String> = []
    private var pemutar: AVAudioPlayer?
    private var tugas: UIBackgroundTaskIdentifier = .invalid
    private var batas: [String: DispatchWorkItem] = [:]

    func mulai(_ kunci: String, maksDetik: Double = 600) {
        DispatchQueue.main.async {
            self.batas[kunci]?.cancel()
            let kerja = DispatchWorkItem { [weak self] in self?.selesai(kunci) }
            self.batas[kunci] = kerja
            DispatchQueue.main.asyncAfter(deadline: .now() + maksDetik, execute: kerja)
            let baru = self.kunciAktif.insert(kunci).inserted
            if baru { CatatUji.tulis("penjaga-latar mulai \(kunci) aktif=\(self.kunciAktif.count)") }
            self.nyalakan()
        }
    }
    func selesai(_ kunci: String) {
        DispatchQueue.main.async {
            self.batas.removeValue(forKey: kunci)?.cancel()
            guard self.kunciAktif.remove(kunci) != nil else { return }
            CatatUji.tulis("penjaga-latar selesai \(kunci) aktif=\(self.kunciAktif.count)")
            if self.kunciAktif.isEmpty { self.matikan() }
        }
    }
    private func nyalakan() {
        if tugas == .invalid {
            tugas = UIApplication.shared.beginBackgroundTask(withName: "musesquad-menunggu-balasan") { [weak self] in
                guard let self, self.tugas != .invalid else { return }
                UIApplication.shared.endBackgroundTask(self.tugas); self.tugas = .invalid
            }
        }
        guard pemutar == nil else { return }
        do {
            let sesiAudio = AVAudioSession.sharedInstance()
            try sesiAudio.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try sesiAudio.setActive(true)
            let p = try AVAudioPlayer(data: Self.wavSenyap())
            p.numberOfLoops = -1
            p.volume = 0.01
            p.play()
            pemutar = p
            CatatUji.tulis("penjaga-latar audio senyap jalan=\(p.isPlaying)")
        } catch {
            CatatUji.tulis("penjaga-latar audio gagal: \(error.localizedDescription)")
        }
    }
    private func matikan() {
        pemutar?.stop(); pemutar = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        if tugas != .invalid { UIApplication.shared.endBackgroundTask(tugas); tugas = .invalid }
    }
    /// WAV 1 detik 8 kHz nyaris senyap (amplitudo 1 LSB), dibuat di kode
    /// supaya tidak perlu berkas audio di bundel.
    private static func wavSenyap() -> Data {
        let laju = 8000, sampel = laju
        var d = Data()
        func teks(_ t: String) { d.append(Data(t.utf8)) }
        func u32(_ v: UInt32) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 4)) }
        func u16(_ v: UInt16) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 2)) }
        teks("RIFF"); u32(UInt32(36 + sampel * 2)); teks("WAVE")
        teks("fmt "); u32(16); u16(1); u16(1); u32(UInt32(laju)); u32(UInt32(laju * 2)); u16(2); u16(16)
        teks("data"); u32(UInt32(sampel * 2))
        for i in 0..<sampel { u16(i % 2 == 0 ? 1 : 0xFFFF) }
        return d
    }
}

final class NotifikasiLokal: NSObject, UNUserNotificationCenterDelegate {
    static let bersama = NotifikasiLokal()
    static let namaBukaAkun = Notification.Name("ms.bukaAkunDariNotifikasi")
    static let kategoriBalas = "ms.balas"
    static let aksiBalas = "ms.balas.kirim"
    private var jumlahBadge = 0
    private var mesinBalas: [MesinTalk] = []

    func pasang() {
        UNUserNotificationCenter.current().delegate = self
        // Balas langsung dari banner: tahan/geser notifikasi, ketik, kirim
        // ke akun terkait tanpa membuka aplikasi.
        let balas = UNTextInputNotificationAction(
            identifier: Self.aksiBalas, title: "Balas", options: [],
            textInputButtonTitle: "Kirim", textInputPlaceholder: "Tulis balasan…")
        let kategori = UNNotificationCategory(identifier: Self.kategoriBalas,
                                              actions: [balas], intentIdentifiers: [], options: [])
        UNUserNotificationCenter.current().setNotificationCategories([kategori])
    }
    func mintaIzin(_ selesai: ((Bool) -> Void)? = nil) {
        pasang()
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { ok, err in
            CatatUji.tulis("izin notifikasi ok=\(ok) err=\(err?.localizedDescription ?? "-")")
            if let selesai { DispatchQueue.main.async { selesai(ok) } }
        }
    }
    /// Status rinci untuk kartu Notifikasi: bukan cuma izin, tapi juga
    /// banner/suara/badge di Pengaturan iPhone (banner bisa dimatikan
    /// terpisah di sana walau izin aktif — banner lalu tidak meluncur).
    func statusRinci(_ cb: @escaping (String, UNAuthorizationStatus) -> Void) {
        UNUserNotificationCenter.current().getNotificationSettings { s in
            DispatchQueue.main.async {
                let teks: String
                switch s.authorizationStatus {
                case .authorized, .provisional, .ephemeral:
                    var bagian = ["Izin notifikasi: aktif"]
                    if s.alertSetting != .enabled { bagian.append("banner MATI di Pengaturan iPhone") }
                    if s.soundSetting != .enabled { bagian.append("suara mati") }
                    if s.badgeSetting != .enabled { bagian.append("badge mati") }
                    if s.alertSetting == .enabled { bagian.append("banner menyala") }
                    teks = bagian.joined(separator: " · ")
                case .denied:
                    teks = "Izin notifikasi: DITOLAK — ketuk Aktifkan untuk membuka Pengaturan iPhone > MuseSquad > Notifikasi, nyalakan Izinkan Notifikasi + Banner"
                default:
                    teks = "Izin notifikasi: belum diminta — ketuk Aktifkan Notifikasi"
                }
                cb(teks, s.authorizationStatus)
            }
        }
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
            if let id = akunId {
                konten.userInfo = ["akunId": id.uuidString]
                konten.categoryIdentifier = Self.kategoriBalas
            }
            let trigger: UNNotificationTrigger? = jedaDetik > 0
                ? UNTimeIntervalNotificationTrigger(timeInterval: jedaDetik, repeats: false)
                : nil
            let req = UNNotificationRequest(identifier: UUID().uuidString, content: konten, trigger: trigger)
            CatatUji.tulis("notifikasi kirim judul=\(judul) jeda=\(jedaDetik) state=\(UIApplication.shared.applicationState.rawValue)")
            UNUserNotificationCenter.current().add(req) { err in
                if let err { CatatUji.tulis("notifikasi GAGAL antre: \(err.localizedDescription)") }
            }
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
    // Ketuk notifikasi -> buka akun terkait. Aksi Balas -> kirim teks ke
    // akun itu lewat mesin Talk di latar (region VPN + bahasa id-ID tetap
    // dari buatWebView/permintaanRegion), lalu notifikasi susulan di luar
    // aplikasi berisi balasan akun atau alasan gagalnya.
    func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse,
                                withCompletionHandler h: @escaping () -> Void) {
        if r.notification.request.content.userInfo["signUlang"] != nil,
           r.actionIdentifier == UNNotificationDefaultActionIdentifier {
            NotificationCenter.default.post(name: PengingatSign.namaBukaTutorial, object: nil)
            bersihkanBadge(); h(); return
        }
        let akunIdStr = r.notification.request.content.userInfo["akunId"] as? String
        if r.actionIdentifier == Self.aksiBalas,
           let teks = (r as? UNTextInputNotificationResponse)?.userText
               .trimmingCharacters(in: .whitespacesAndNewlines), !teks.isEmpty,
           let s = akunIdStr, let id = UUID(uuidString: s) {
            balasDariNotifikasi(akunId: id, teks: teks)
        } else if let s = akunIdStr, r.actionIdentifier == UNNotificationDefaultActionIdentifier {
            NotificationCenter.default.post(name: Self.namaBukaAkun, object: nil, userInfo: ["akunId": s])
        }
        bersihkanBadge()
        h()
    }
    private func balasDariNotifikasi(akunId: UUID, teks: String) {
        let daftar = (UserDefaults.standard.data(forKey: "ms.akun"))
            .flatMap { try? JSONDecoder().decode([Akun].self, from: $0) } ?? []
        guard let akun = daftar.first(where: { $0.id == akunId }) else {
            kirim(judul: "MuseSquad", isi: "Balasan gagal: akun tidak ditemukan")
            return
        }
        let mesin = MesinTalk()
        mesinBalas.append(mesin)
        PenjagaLatar.bersama.mulai("balas-notifikasi-\(akun.id.uuidString)")
        mesin.kirim(akun: akun, prompt: teks, progres: { _ in }) { [weak self] hasil in
            guard let self else { return }
            PenjagaLatar.bersama.selesai("balas-notifikasi-\(akun.id.uuidString)")
            self.mesinBalas.removeAll { $0 === mesin }
            switch hasil {
            case .success(let t):
                self.kirim(judul: akun.nama, isi: t, akunId: akun.id)
            case .failure(let e):
                self.kirim(judul: akun.nama, isi: "Balasan gagal terkirim: \(e.localizedDescription)", akunId: akun.id)
            }
        }
    }
}
