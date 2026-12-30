import SwiftUI
import UIKit
import WebKit
import Network
import LocalAuthentication
import CryptoKit
import CommonCrypto

struct Akun: Identifiable, Codable, Equatable, Hashable {
    var id: UUID = UUID()
    var nama: String
    var email: String = ""
    var dibuat: Date = Date()
    var terakhirDibuka: Date?
    var tokenInfo: String = ""
}

struct PesanTalk: Identifiable, Codable {
    var id: UUID = UUID()
    var pengirim: String
    var teks: String
    var waktu: Date = Date()
    var status: String = "selesai"
    var dariSaya: Bool = false
    /// Untuk Coba lagi per akun sesudah gagal (@semua tidak diam hilang).
    var promptAsal: String?
    var akunId: UUID?
}

/// Saringan terakhir teks balasan Talk (v1.0.18): buang sisa kode halaman
/// yang pernah tercampur ke gelembung (TURBOPACK/script/nonce panjang dari
/// textContent halaman). Ekstraksi utama sudah hanya membaca gelembung
/// balasan terakhir di WebEngine; ini pengaman kedua + membersihkan
/// riwayat lama yang sudah tersimpan kotor. Baris prosa biasa tidak disentuh.
func bersihkanTeksBalasanTalk(_ teks: String) -> String {
    var hasil: [String] = []
    for barisMentah in teks.components(separatedBy: "\n") {
        var baris = barisMentah.trimmingCharacters(in: .whitespaces)
        if baris.isEmpty { continue }
        let rendah = baris.lowercased()
        // Baris dump script halaman dibuang per baris (bentuk kode
        // wajib): dulu "break" membuang SELURUH balasan asli yang
        // kebetulan menyebut Turbopack/nonce dalam prosa, dan balasan
        // sesudah satu baris dump tidak pernah tampil.
        let bentukKode = baris.contains("{") || baris.contains("}")
            || baris.contains("=") || baris.contains(";")
            || baris.contains("/_next/") || baris.count > 110
        if bentukKode && (rendah.contains("turbopack") || rendah.contains("__next_f")
            || rendah.contains("__next_data__") || rendah.contains("webpackchunk")
            || rendah.contains("static/chunks") || rendah.contains("self.__")) {
            continue
        }
        // Buang token nonce/hash panjang yang menempel di baris prosa.
        baris = baris.replacingOccurrences(
            of: #"(?i)\bnonce\s*[=:]\s*"?[A-Za-z0-9+/=_-]{12,}"?"#,
            with: "", options: .regularExpression)
        baris = baris.replacingOccurrences(
            of: #"\b[A-Za-z0-9+/=_-]{64,}\b"#,
            with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        if baris.isEmpty { continue }
        // Baris token/hash murni tanpa spasi (nonce, sidik chunk, dsb).
        if baris.range(of: #"^[A-Za-z0-9+/=_-]{40,}$"#, options: .regularExpression) != nil { continue }
        // Baris kode minified panjang: nyaris tanpa spasi + penuh ;{}.
        let spasi = baris.filter { $0 == " " }.count
        if baris.count > 160 && Double(spasi) / Double(baris.count) < 0.08
            && (baris.contains(";") || baris.contains("{")) { continue }
        hasil.append(baris)
    }
    return hasil.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
}

/// Ekstraksi balasan Talk v1.0.22 dari innerText halaman (bukan walker
/// DOM berat v1.0.21 yang meng-clone gelembung + getComputedStyle tiap
/// leluhur tiap 1,2 detik x 5 akun paralel — evaluateJavaScript lewat
/// batas 6 detik / halaman jank, hasil nil, status nyangkut
/// "Terkirim — menunggu balasan… 60 detik" padahal sesi sudah menjawab).
/// innerText tidak memuat script/style/TURBOPACK. Tiga jalur:
/// 1) Baris sesudah kemunculan prompt (semua kemunculan dinilai dari
///    terakhir; judul chat = prompt sesudah balasan ditolak karena
///    tidak ada baris BARU sesudahnya, kandidat gelembung asli dipakai).
/// 2) Selisih baris terhadap baseline sebelum kirim (multiset: baris
///    jawaban yang sama dengan jawaban lama tetap terhitung baru bila
///    kemunculannya bertambah) — gelembung prompt tervirtualisasi
///    keluar halaman pun balasan tetap terbaca.
/// 3) terimaTanpaExcess (sudah lama + indikator bekerja hilang):
///    kandidat sesudah prompt terakhir diterima apa adanya sesudah
///    saringan sidebar/label — balasan yang sudah tampil di sesi
///    tidak ditunggu sampai batas waktu hanya karena barisnya sama
///    dengan baseline / kemunculan lama tervirtualisasi keluar.
/// wajibPrompt dipakai cek silang webview sesi: chat lain yang tidak
/// memuat prompt ini tidak boleh diangkat jadi balasan.
func ekstrakBalasanTalk(halaman: String, baseline: String, prompt: String,
                        terimaTanpaExcess: Bool = false,
                        wajibPrompt: Bool = false) -> String {
    let promptBersih = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !promptBersih.isEmpty else { return "" }
    let baris = halaman.components(separatedBy: "\n")
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty }
    guard !baris.isEmpty else { return "" }
    var hitungBaseline: [String: Int] = [:]
    for b in baseline.components(separatedBy: "\n") {
        let t = b.trimmingCharacters(in: .whitespaces)
        if !t.isEmpty { hitungBaseline[t, default: 0] += 1 }
    }
    let adaBaseline = !hitungBaseline.isEmpty
    var terlihat: [String: Int] = [:]
    var excess: [Bool] = []
    for b in baris {
        terlihat[b, default: 0] += 1
        excess.append(!adaBaseline || terlihat[b]! > (hitungBaseline[b] ?? 0))
    }
    let labelUI: Set<String> = ["Message", "Pesan", "Chats", "Call", "Invite",
        "Connected", "Terhubung", "See all", "Yesterday", "Today", "Tomorrow",
        "Kemarin", "Hari ini", "Besok", "Search memory", "Cari memori",
        "Search chats", "Cari chat", "Copy", "Salin", "Retry", "Coba lagi",
        "New chat", "Chat baru", "New side chat", "Side chat baru",
        "Feed", "Goals", "Muse", "Muse", "Scheduled", "Terjadwal",
        "Pinned", "Disematkan", "Recent", "Terbaru", "History", "Riwayat"]
    func kekuatanSidebar(_ b: String) -> Int {
        let t = b.lowercased()
        if t == "connected" || t == "terhubung" || t == "search memory"
            || t == "cari memori" || t == "search chats" || t == "cari chat"
            || t.contains("agentic feature tour") || t == "feature tour"
            || t.range(of: #"^\d+ scheduled tasks?$"#, options: .regularExpression) != nil
            || t.range(of: #"^\d+ tugas terjadwal$"#, options: .regularExpression) != nil {
            return 2
        }
        if labelUI.contains(b) { return 1 }
        return 0
    }
    func barisLayak(_ b: String) -> Bool {
        if labelUI.contains(b) || b == promptBersih { return false }
        let t = b.lowercased()
        if t.range(of: #"^(thinking|berpikir|working on it|sedang bekerja|menjawab)[.…\s]*$"#,
                   options: .regularExpression) != nil { return false }
        if t.hasPrefix("message muse") || t.hasPrefix("kirim pesan")
            || t.hasPrefix("tulis pesan") { return false }
        return true
    }
    // Potong ekor sidebar: klaster penanda kuat/lemah dalam 9 baris.
    func potongSidebar(_ idx: [Int]) -> [Int] {
        for (pos, i) in idx.enumerated() where kekuatanSidebar(baris[i]) > 0 {
            var kuat = 0, lemah = 0, lihat = 0
            for j in idx[pos...] where lihat < 9 {
                lihat += 1
                let k = kekuatanSidebar(baris[j])
                if k == 2 { kuat += 1 } else if k == 1 { lemah += 1 }
            }
            if kuat >= 2 || (kuat >= 1 && lemah >= 2) || lemah >= 4 {
                return Array(idx[..<pos])
            }
        }
        return idx
    }
    func saring(_ idx: [Int], hanyaExcess: Bool) -> String {
        let terpotong = potongSidebar(idx)
        let hasil = terpotong
            .filter { barisLayak(baris[$0]) && (!hanyaExcess || excess[$0]) }
            .map { baris[$0] }
        return bersihkanTeksBalasanTalk(hasil.joined(separator: "\n"))
    }
    // Kemunculan prompt dalam teks gabungan (prompt panjang yang
    // terbungkus beberapa baris innerText tetap ketemu), dipetakan
    // ke baris tempat kemunculan itu berakhir.
    let gabung = baris.joined(separator: " ").lowercased()
    let promptNorm = promptBersih.lowercased()
        .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    var awalBaris: [Int] = []
    var posisi = 0
    for b in baris { awalBaris.append(posisi); posisi += b.count + 1 }
    var akhirPrompt: [Int] = []
    if !promptNorm.isEmpty {
        var dari = gabung.startIndex
        while let r = gabung.range(of: promptNorm, range: dari..<gabung.endIndex) {
            let akhir = gabung.distance(from: gabung.startIndex, to: r.upperBound)
            var barisAkhir = baris.count - 1
            for i in baris.indices where awalBaris[i] < akhir { barisAkhir = i }
            if !akhirPrompt.contains(barisAkhir) { akhirPrompt.append(barisAkhir) }
            dari = gabung.index(after: r.lowerBound)
        }
    }
    for i in akhirPrompt.reversed() where i + 1 < baris.count {
        let kandidat = Array((i + 1)..<baris.count)
        let baru = saring(kandidat, hanyaExcess: true)
        if !baru.isEmpty { return baru }
    }
    if terimaTanpaExcess {
        for i in akhirPrompt.reversed() where i + 1 < baris.count {
            let kandidat = saring(Array((i + 1)..<baris.count), hanyaExcess: false)
            if !kandidat.isEmpty { return kandidat }
        }
    }
    if !wajibPrompt && adaBaseline {
        return saring(Array(baris.indices), hanyaExcess: true)
    }
    return ""
}

enum Tema: String, CaseIterable, Codable {
    case ungu = "Ungu Elegan"
    case biru = "Biru Malam"
    case teal = "Teal Segar"
    case gelap = "Hitam Premium"
    var warna: [Color] {
        switch self {
        case .ungu: return [Color(red:0.45,green:0.30,blue:0.95), Color(red:0.25,green:0.45,blue:1.0)]
        case .biru: return [Color(red:0.10,green:0.35,blue:0.95), Color(red:0.10,green:0.70,blue:0.95)]
        case .teal: return [Color(red:0.0,green:0.65,blue:0.60), Color(red:0.15,green:0.80,blue:0.45)]
        case .gelap: return [Color(red:0.16,green:0.16,blue:0.22), Color(red:0.35,green:0.30,blue:0.55)]
        }
    }
    var gradien: LinearGradient { LinearGradient(colors: warna, startPoint: .topLeading, endPoint: .bottomTrailing) }
}

/// Potret region jaringan yang dipakai tampilan DAN halaman web sesi.
/// Tanpa ini tampilan bisa Belanda (dari IP VPN) sedangkan halaman
/// muse.ai membaca zona perangkat (Asia/Makassar) lewat Intl/Date.
struct RegionSnapshot: Equatable {
    var kode: String
    var zona: String
    var bahasa: String
    var kunci: String { "\(kode)|\(zona)|\(bahasa)" }
    var localeBCP47: String { "id-ID" }
    /// Bahasa halaman DIKUNCI Indonesia (id-ID) walau region/zona mengikuti
    /// VPN (mis. Belanda): UI muse.ai tetap Indonesia, bukan Belanda.
    var daftarBahasa: [String] { ["id-ID", "id", "en"] }
    var acceptLanguage: String {
        let d = daftarBahasa
        return d.enumerated().map { i, b in i == 0 ? b : "\(b);q=0.\(10 - i)" }.joined(separator: ",")
    }
}

final class RegionOtomatis: ObservableObject {
    @Published var negara: String = "Mendeteksi jaringan…"
    @Published var kodeNegara: String = ""
    @Published var zonaWaktu: String = ""
    @Published var bahasa: String = ""
    @Published var terdeteksi = false
    static let namaBerubah = Notification.Name("ms.regionBerubah")
    /// Region terakhir terdeteksi, tersimpan supaya halaman sesi langsung
    /// memakai zona/bahasa yang benar sejak muatan pertama; diperbarui
    /// (dan sesi dimuat ulang) begitu deteksi jaringan berubah.
    private(set) static var terkini: RegionSnapshot? = {
        let d = UserDefaults.standard
        guard let kode = d.string(forKey: "ms.region.kode"),
              let zona = d.string(forKey: "ms.region.zona"),
              let bahasa = d.string(forKey: "ms.region.bahasa"),
              !kode.isEmpty, !zona.isEmpty, !bahasa.isEmpty else { return nil }
        return RegionSnapshot(kode: kode, zona: zona, bahasa: "id_ID")
    }()
    private let monitor = NWPathMonitor()
    private let antre = DispatchQueue(label: "region.monitor")
    private var cekTerakhir: Date?
    private var sedangCek = false
    /// Negara jaringan -> (zona waktu ibu kota, bahasa setempat). Selaras, tidak dicampur perangkat.
    static let peta: [String: (String, String)] = [
        "NL": ("Europe/Amsterdam", "nl_NL"),
        "ID": ("Asia/Jakarta", "id_ID"),
        "US": ("America/New_York", "en_US"),
        "SG": ("Asia/Singapore", "en_SG"),
        "MY": ("Asia/Kuala_Lumpur", "ms_MY"),
        "JP": ("Asia/Tokyo", "ja_JP"),
        "KR": ("Asia/Seoul", "ko_KR"),
        "CN": ("Asia/Shanghai", "zh_CN"),
        "HK": ("Asia/Hong_Kong", "zh_HK"),
        "TW": ("Asia/Taipei", "zh_TW"),
        "GB": ("Europe/London", "en_GB"),
        "DE": ("Europe/Berlin", "de_DE"),
        "FR": ("Europe/Paris", "fr_FR"),
        "ES": ("Europe/Madrid", "es_ES"),
        "IT": ("Europe/Rome", "it_IT"),
        "PT": ("Europe/Lisbon", "pt_PT"),
        "BE": ("Europe/Brussels", "nl_BE"),
        "CH": ("Europe/Zurich", "de_CH"),
        "AT": ("Europe/Vienna", "de_AT"),
        "SE": ("Europe/Stockholm", "sv_SE"),
        "NO": ("Europe/Oslo", "nb_NO"),
        "DK": ("Europe/Copenhagen", "da_DK"),
        "FI": ("Europe/Helsinki", "fi_FI"),
        "IE": ("Europe/Dublin", "en_IE"),
        "PL": ("Europe/Warsaw", "pl_PL"),
        "CZ": ("Europe/Prague", "cs_CZ"),
        "HU": ("Europe/Budapest", "hu_HU"),
        "GR": ("Europe/Athens", "el_GR"),
        "TR": ("Europe/Istanbul", "tr_TR"),
        "RU": ("Europe/Moscow", "ru_RU"),
        "UA": ("Europe/Kyiv", "uk_UA"),
        "RO": ("Europe/Bucharest", "ro_RO"),
        "BG": ("Europe/Sofia", "bg_BG"),
        "HR": ("Europe/Zagreb", "hr_HR"),
        "SK": ("Europe/Bratislava", "sk_SK"),
        "SI": ("Europe/Ljubljana", "sl_SI"),
        "EE": ("Europe/Tallinn", "et_EE"),
        "LV": ("Europe/Riga", "lv_LV"),
        "LT": ("Europe/Vilnius", "lt_LT"),
        "AU": ("Australia/Sydney", "en_AU"),
        "NZ": ("Pacific/Auckland", "en_NZ"),
        "CA": ("America/Toronto", "en_CA"),
        "MX": ("America/Mexico_City", "es_MX"),
        "BR": ("America/Sao_Paulo", "pt_BR"),
        "AR": ("America/Argentina/Buenos_Aires", "es_AR"),
        "CL": ("America/Santiago", "es_CL"),
        "CO": ("America/Bogota", "es_CO"),
        "PE": ("America/Lima", "es_PE"),
        "IN": ("Asia/Kolkata", "hi_IN"),
        "PK": ("Asia/Karachi", "ur_PK"),
        "BD": ("Asia/Dhaka", "bn_BD"),
        "TH": ("Asia/Bangkok", "th_TH"),
        "VN": ("Asia/Ho_Chi_Minh", "vi_VN"),
        "PH": ("Asia/Manila", "fil_PH"),
        "MM": ("Asia/Yangon", "my_MM"),
        "KH": ("Asia/Phnom_Penh", "km_KH"),
        "LA": ("Asia/Vientiane", "lo_LA"),
        "BN": ("Asia/Brunei", "ms_BN"),
        "AE": ("Asia/Dubai", "ar_AE"),
        "SA": ("Asia/Riyadh", "ar_SA"),
        "QA": ("Asia/Qatar", "ar_QA"),
        "KW": ("Asia/Kuwait", "ar_KW"),
        "IL": ("Asia/Jerusalem", "he_IL"),
        "EG": ("Africa/Cairo", "ar_EG"),
        "ZA": ("Africa/Johannesburg", "en_ZA"),
        "NG": ("Africa/Lagos", "en_NG"),
        "KE": ("Africa/Nairobi", "en_KE"),
        "MA": ("Africa/Casablanca", "ar_MA"),
        "DZ": ("Africa/Algiers", "ar_DZ"),
        "TN": ("Africa/Tunis", "ar_TN"),
        "GH": ("Africa/Accra", "en_GH"),
        "ET": ("Africa/Addis_Ababa", "am_ET"),
        "IR": ("Asia/Tehran", "fa_IR"),
        "IQ": ("Asia/Baghdad", "ar_IQ"),
        "AF": ("Asia/Kabul", "fa_AF"),
        "NP": ("Asia/Kathmandu", "ne_NP"),
        "LK": ("Asia/Colombo", "si_LK"),
        "KZ": ("Asia/Almaty", "kk_KZ"),
        "UZ": ("Asia/Tashkent", "uz_UZ"),
        "MN": ("Asia/Ulaanbaatar", "mn_MN"),
        "IS": ("Atlantic/Reykjavik", "is_IS"),
        "LU": ("Europe/Luxembourg", "fr_LU"),
        "MT": ("Europe/Malta", "mt_MT"),
        "CY": ("Asia/Nicosia", "el_CY")
    ]
    static func selaras(kode: String) -> (zona: String, bahasa: String)? {
        guard let m = peta[kode.uppercased()] else { return nil }
        return (m.0, m.1)
    }
    init() {
        if let s = Self.terkini {
            kodeNegara = s.kode; zonaWaktu = s.zona; bahasa = s.bahasa
            negara = Locale(identifier: "id_ID").localizedString(forRegionCode: s.kode) ?? s.kode
            terdeteksi = true
        }
        // Ringan di jaringan/VPN: TIDAK ada polling berkala. Cek hanya saat
        // jaringan berubah, aplikasi kembali ke depan, atau tombol manual.
        monitor.pathUpdateHandler = { [weak self] _ in
            DispatchQueue.main.async { self?.perbarui(paksa: true) }
        }
        monitor.start(queue: antre)
        perbarui(paksa: true)
        NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            self?.perbarui()
        }
    }
    func perbarui(paksa: Bool = false) {
        // Cache 2 menit: panggilan beruntun dari banyak layar tidak jadi
        // banyak permintaan jaringan. paksa = jaringan berubah/manual.
        if sedangCek { return }
        if !paksa, let t = cekTerakhir, Date().timeIntervalSince(t) < 120 { return }
        guard let url = URL(string: "https://api.country.is/") else { return }
        sedangCek = true; cekTerakhir = Date()
        var req = URLRequest(url: url); req.cachePolicy = .reloadIgnoringLocalCacheData; req.timeoutInterval = 6
        URLSession.shared.dataTask(with: req) { [weak self] data, _, _ in
            DispatchQueue.main.async { self?.sedangCek = false }
            guard let data = data,
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let kode = (obj["country"] as? String)?.uppercased() else { return }
            DispatchQueue.main.async {
                guard let self else { return }
                self.kodeNegara = kode
                self.negara = Locale(identifier: "id_ID").localizedString(forRegionCode: kode) ?? kode
                if let m = Self.selaras(kode: kode) {
                    self.zonaWaktu = m.zona
                } else {
                    self.zonaWaktu = TimeZone.current.identifier
                }
                // Region+zona ikut VPN, bahasa halaman tetap Indonesia.
                self.bahasa = "id_ID"
                self.terdeteksi = true
                let potret = RegionSnapshot(kode: kode, zona: self.zonaWaktu, bahasa: self.bahasa)
                if Self.terkini != potret {
                    Self.terkini = potret
                    let d = UserDefaults.standard
                    d.set(kode, forKey: "ms.region.kode")
                    d.set(potret.zona, forKey: "ms.region.zona")
                    d.set(potret.bahasa, forKey: "ms.region.bahasa")
                    // Sesi yang terbuka memasang ulang skrip region lalu
                    // memuat ulang supaya Intl/Date ikut region baru.
                    NotificationCenter.default.post(name: Self.namaBerubah, object: nil)
                }
            }
        }.resume()
    }
    var ringkas: String { "\(kodeNegara) \(negara) · \(zonaWaktu) · \(bahasa)" }
}

final class AppStore: ObservableObject {
    @Published var akunList: [Akun] = []
    @Published var pesan: [PesanTalk] = []
    @Published var tema: Tema = .ungu
    @Published var pinAktif: Bool = false
    @Published var terkunci: Bool = false
    /// Status sesi per akun untuk dropdown: menjawab / terhubung / sesi habis / gagal.
    @Published var statusSesi: [UUID: String] = [:]
    /// Cache profil asli Muse per akun (v1.0.24), kunci = id akun:
    /// foto + nama profil dari sesi akun itu sendiri, tidak pernah
    /// dicampur antar akun. Terpisah dari ms.akun supaya foto tidak
    /// ikut ter-encode tiap simpan riwayat Talk.
    @Published var profilCache: [UUID: ProfilAkun] = [:]
    func profil(_ a: Akun) -> ProfilAkun? { profilCache[a.id] }
    /// "Profil Muse: …" bila nama profil terbaca dan beda dari
    /// nama edit manual (yang tetap utama); selain itu nil.
    func sublabelProfil(_ a: Akun) -> String? {
        ProfilMuse.sublabel(namaManual: a.nama, profil: profilCache[a.id])
    }
    /// Foto manual akun ini (v1.0.26), utama di atas foto profil
    /// Muse otomatis di AvatarAkun; nil = belum pernah ditambah /
    /// sudah dihapus pengguna.
    func fotoManual(_ a: Akun) -> Data? { profilCache[a.id]?.fotoManualData }
    /// Simpan/ganti foto manual (sudah dikecilkan pemanggil lewat
    /// ProfilMuse.kecilkanFotoManual) permanen per akun. Profil
    /// otomatis yang sudah terbaca tidak ikut terhapus.
    func aturFotoManual(_ a: Akun, dataKecil: Data) {
        // Pertahanan terakhir: data bukan gambar ter-decode
        // (.md/teks/dokumen/rusak) tidak pernah jadi foto manual.
        guard akunList.contains(where: { $0.id == a.id }),
              ProfilMuse.dataGambarSah(dataKecil) else { return }
        var baru = profilCache[a.id] ?? ProfilAkun()
        baru.fotoManualData = dataKecil
        baru.fotoManualDiperbarui = Date()
        profilCache[a.id] = baru
        simpanProfil()
    }
    /// Hapus foto manual: tampilan kembali ke foto profil Muse
    /// otomatis, atau huruf awal bila belum terbaca. Cache profil
    /// otomatisnya sendiri tetap disimpan.
    func hapusFotoManual(_ a: Akun) {
        guard var baru = profilCache[a.id],
              baru.fotoManualData != nil else { return }
        baru.fotoManualData = nil
        baru.fotoManualDiperbarui = nil
        if baru.kosong {
            profilCache.removeValue(forKey: a.id)
        } else {
            profilCache[a.id] = baru
        }
        simpanProfil()
    }
    /// Gabung hasil baca profil segar ke cache akun itu: yang baru
    /// kosong tidak menghapus yang lama (halaman belum selesai
    /// dimuat bukan bukti profil hilang). Akun yang sudah tidak ada
    /// ditolak. Hanya berubah = hanya itu yang disimpan.
    func perbaruiProfil(akunId: UUID, nama: String, sumber: String,
                        fotoData: Data?, fotoUrl: String) {
        guard akunList.contains(where: { $0.id == akunId }) else { return }
        // Nama seperti berkas = hasil salah ambil lampiran chat
        // (ikon SKILL.md, v1.0.26): tolak SELURUH hasil bacaan
        // itu, fotonya pun jangan disimpan sendirian.
        if ProfilMuse.namaSepertiBerkas(nama) { return }
        let namaBersih = ProfilMuse.bersihNama(nama, sumber: sumber)
        let fotoKecil = fotoData.flatMap { ProfilMuse.kecilkanFoto($0) }
        let urlLayak = ProfilMuse.urlFotoLayak(fotoUrl)
            ? fotoUrl.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        if namaBersih.isEmpty && fotoKecil == nil && urlLayak.isEmpty { return }
        var baru = profilCache[akunId] ?? ProfilAkun()
        var berubah = false
        if !namaBersih.isEmpty && baru.nama != namaBersih {
            baru.nama = namaBersih; berubah = true
        }
        if let fotoKecil = fotoKecil, baru.fotoData != fotoKecil {
            baru.fotoData = fotoKecil; berubah = true
        }
        if !urlLayak.isEmpty && baru.fotoUrl != urlLayak {
            baru.fotoUrl = urlLayak; berubah = true
        }
        guard berubah else { return }
        baru.diperbarui = Date()
        profilCache[akunId] = baru
        simpanProfil()
    }
    private func simpanProfil() {
        let salinan = Dictionary(uniqueKeysWithValues:
            profilCache.map { ($0.key.uuidString, $0.value) })
        Self.antreSimpan.async {
            if let x = try? JSONEncoder().encode(salinan) {
                UserDefaults.standard.set(x, forKey: "ms.profil")
            }
        }
    }
    func setStatusSesi(_ a: Akun, _ s: String) { statusSesi[a.id] = s }
    func statusTampil(_ a: Akun) -> String {
        // Status probe halaman sesi hidup paling jujur; status
        // tersimpan hanya cadangan (Talk/sesi habis).
        // Kerja Talk yang sedang jalan paling jujur: jangan tertutup
        // status probe sesi ("Terhubung") selagi akun menjawab di Talk.
        if let s = statusSesi[a.id], s == "Menjawab di Talk" || s == "Mengirim…" { return s }
        if let s = SesiWeb.statusCache(a.id) { return s }
        if let s = statusSesi[a.id] { return s }
        return a.terakhirDibuka != nil ? "Terakhir dibuka" : "Belum dibuka"
    }
    static let urlMuse = URL(string: "https://muse.ai")!
    init() {
        muat(); terkunci = pinAktif
        // Hasil baca profil dari webview sesi akun itu sendiri
        // (koordinator WebEngine) masuk ke cache per akun di sini.
        NotificationCenter.default.addObserver(
            forName: ProfilMuse.namaTerbaca, object: nil, queue: .main) { [weak self] n in
            guard let self = self,
                  let akunId = n.userInfo?["akunId"] as? UUID else { return }
            self.perbaruiProfil(
                akunId: akunId,
                nama: n.userInfo?["nama"] as? String ?? "",
                sumber: n.userInfo?["sumber"] as? String ?? "",
                fotoData: n.userInfo?["fotoData"] as? Data,
                fotoUrl: n.userInfo?["fotoUrl"] as? String ?? "")
        }
    }
    private static let antreSimpan = DispatchQueue(label: "ms.simpan", qos: .utility)
    func simpan() {
        // Encode + tulis disk di latar (antre serial, urutan terjaga):
        // riwayat Talk panjang tidak lagi membebani thread UI tiap simpan.
        let akun = akunList, psn = pesan, t = tema.rawValue, pin = pinAktif
        Self.antreSimpan.async {
            let d = UserDefaults.standard
            if let x = try? JSONEncoder().encode(akun) { d.set(x, forKey: "ms.akun") }
            if let x = try? JSONEncoder().encode(psn) { d.set(x, forKey: "ms.pesan") }
            d.set(t, forKey: "ms.tema")
            d.set(pin, forKey: "ms.pinAktif")
        }
    }
    func muat() {
        let d = UserDefaults.standard
        if let x = d.data(forKey: "ms.akun"), let v = try? JSONDecoder().decode([Akun].self, from: x) { akunList = v }
        if let x = d.data(forKey: "ms.pesan"), let v = try? JSONDecoder().decode([PesanTalk].self, from: x) {
            // Riwayat lama yang tercampur kode halaman dibersihkan saat dimuat.
            pesan = v.map { p in
                var q = p
                if !q.dariSaya && q.status == "selesai" {
                    let bersih = bersihkanTeksBalasanTalk(q.teks)
                    if !bersih.isEmpty { q.teks = bersih }
                }
                return q
            }
        }
        if let t = d.string(forKey: "ms.tema"), let v = Tema(rawValue: t) { tema = v }
        pinAktif = d.bool(forKey: "ms.pinAktif")
        if let x = d.data(forKey: "ms.profil"),
           let v = try? JSONDecoder().decode([String: ProfilAkun].self, from: x) {
            // Hanya cache akun yang masih ada; sisanya dibuang.
            // Cache rusak lama (nama/foto hasil salah ambil
            // lampiran SKILL.md, foto bukan gambar) dibersihkan
            // di sini saat aplikasi dibuka (v1.0.27), lalu hasil
            // bersihnya disimpan balik supaya tidak kembali.
            let ids = Set(akunList.map { $0.id })
            var adaDibersihkan = false
            profilCache = Dictionary(uniqueKeysWithValues: v.compactMap { k, p in
                guard let id = UUID(uuidString: k), ids.contains(id)
                else { return nil }
                let bersih = ProfilMuse.bersihkanProfilRusak(p)
                if bersih != p { adaDibersihkan = true }
                guard !bersih.kosong else { return nil }
                return (id, bersih)
            })
            if adaDibersihkan { simpanProfil() }
        }
    }
    func tambah(nama: String, email: String = "") -> Akun {
        let a = Akun(nama: nama, email: email); akunList.append(a); simpan(); return a
    }
    func hapus(_ a: Akun) {
        akunList.removeAll { $0.id == a.id }; simpan()
        if profilCache.removeValue(forKey: a.id) != nil { simpanProfil() }
        WKWebsiteDataStore(forIdentifier: a.id).removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast) {}
    }
    /// Nama akun dinormalkan: spasi/tab/baris berlebih jadi satu spasi.
    static func normalNama(_ nama: String) -> String {
        nama.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }.joined(separator: " ")
    }
    /// Ganti nama (+email label) akun, tersimpan permanen (v1.0.23:
    /// tombol pensil Edit Nama + tekan lama kartu akun; dulu fungsi
    /// ini ada tapi tidak ada tombolnya sama sekali). Mengembalikan
    /// nil bila berhasil, atau pesan kesalahan bila ditolak (kosong /
    /// nama cadangan Talk / sama dengan akun lain) — penolakan tidak
    /// mengubah apa pun. Label Talk ikut nama baru: pengirim
    /// gelembung lama akun ini (per akunId, atau gelembung lama tanpa
    /// akunId yang pengirimnya nama lama dan tidak ambigu) ditulis
    /// ulang, jadi gelembung + Coba lagi memakai nama baru; @nama di
    /// Talk membaca akunList segar tiap kirim.
    @discardableResult
    func gantiNama(_ a: Akun, _ namaMentah: String, email: String? = nil) -> String? {
        let nama = Self.normalNama(namaMentah)
        if nama.isEmpty { return "Nama akun belum diisi" }
        if nama.count > 60 { return "Nama akun terlalu panjang (maks 60 huruf)" }
        let rapat = nama.replacingOccurrences(of: " ", with: "").lowercased()
        if ["saya", "anda", "sistem", "semua", "all"].contains(rapat) {
            return "Nama \"\(nama)\" dipakai Talk (@semua/Saya/Sistem), pilih nama lain"
        }
        guard let i = akunList.firstIndex(where: { $0.id == a.id }) else {
            return "Akun sudah tidak ada"
        }
        if akunList.contains(where: { $0.id != a.id
            && Self.normalNama($0.nama).lowercased() == nama.lowercased() }) {
            return "Nama \"\(nama)\" sudah dipakai akun lain"
        }
        let namaLama = akunList[i].nama
        akunList[i].nama = nama
        if let email = email {
            akunList[i].email = email.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if namaLama != nama {
            let lamaAmbigu = akunList.contains {
                $0.id != a.id && $0.nama == namaLama
            }
            for j in pesan.indices where !pesan[j].dariSaya {
                let milikSaya = pesan[j].akunId == a.id
                    || (pesan[j].akunId == nil && !lamaAmbigu
                        && pesan[j].pengirim == namaLama)
                if milikSaya {
                    pesan[j].pengirim = nama
                    if pesan[j].akunId == nil { pesan[j].akunId = a.id }
                }
            }
        }
        simpan()
        return nil
    }
    func tandaiDibuka(_ a: Akun) {
        if let i = akunList.firstIndex(where: { $0.id == a.id }) { akunList[i].terakhirDibuka = Date(); simpan() }
    }
    func setToken(_ a: Akun, _ info: String) {
        if let i = akunList.firstIndex(where: { $0.id == a.id }) { akunList[i].tokenInfo = info; simpan() }
    }
    func tambahPesan(_ p: PesanTalk) { pesan.append(p); simpan() }
    /// Hapus seluruh riwayat Talk (tombol tong sampah + konfirmasi di TalkView).
    func hapusRiwayatTalk() { pesan.removeAll(); simpan() }
    func perbaruiPesan(id: UUID, teks: String, status: String) {
        guard let i = pesan.firstIndex(where: { $0.id == id }) else { return }
        // Progres sebagian yang sama tidak memicu render ulang; progres
        // "menjawab" tidak ditulis ke disk (hanya hasil akhir/gagal),
        // jadi polling balasan tidak meng-encode seluruh riwayat berulang.
        if pesan[i].teks == teks && pesan[i].status == status { return }
        pesan[i].teks = teks; pesan[i].status = status
        if status != "menjawab" { simpan() }
    }
}

// MARK: - Kripto format .musesession (kompatibel Windows/Android)
enum SesiCrypto {
    static func kunci(password: String, salt: Data, iterasi: Int) -> SymmetricKey {
        var out = Data(count: 32)
        let pw = Array(password.utf8)
        _ = out.withUnsafeMutableBytes { buf in
            salt.withUnsafeBytes { sbuf in
                CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), pw, pw.count,
                    sbuf.baseAddress?.assumingMemoryBound(to: UInt8.self), salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(iterasi),
                    buf.baseAddress?.assumingMemoryBound(to: UInt8.self), 32)
            }
        }
        return SymmetricKey(data: out)
    }
    static func enkripsi(plaintext: Data, password: String) throws -> Data {
        let salt = Data((0..<16).map { _ in UInt8.random(in: 0...255) })
        let key = kunci(password: password, salt: salt, iterasi: 310000)
        let sealed = try AES.GCM.seal(plaintext, using: key)
        let data = sealed.ciphertext + sealed.tag
        let obj: [String: Any] = ["format": "musesquad-session", "version": 1,
            "created": ISO8601DateFormatter().string(from: Date()),
            "kdf": "PBKDF2-SHA256", "iterations": 310000,
            "salt": salt.base64EncodedString(), "iv": Data(sealed.nonce).base64EncodedString(),
            "cipher": "AES-256-GCM", "data": data.base64EncodedString()]
        return try JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted])
    }
    static func dekripsi(berkas: Data, password: String) throws -> Data {
        guard let obj = try JSONSerialization.jsonObject(with: berkas) as? [String: Any],
              obj["format"] as? String == "musesquad-session",
              let saltB = obj["salt"] as? String, let salt = Data(base64Encoded: saltB),
              let ivB = obj["iv"] as? String, let iv = Data(base64Encoded: ivB),
              let dataB = obj["data"] as? String, let data = Data(base64Encoded: dataB),
              data.count > 16 else { throw NSError(domain: "MuseSquad", code: 1, userInfo: [NSLocalizedDescriptionKey: "Berkas bukan .musesession yang valid"]) }
        let iterasi = (obj["iterations"] as? Int) ?? 310000
        let key = kunci(password: password, salt: salt, iterasi: iterasi)
        let nonce = try AES.GCM.Nonce(data: iv)
        let box = try AES.GCM.SealedBox(nonce: nonce, ciphertext: data.dropLast(16), tag: data.suffix(16))
        return try AES.GCM.open(box, using: key)
    }
}
