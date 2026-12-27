import SwiftUI
import UIKit
import WebKit
import UniformTypeIdentifiers
import LocalAuthentication

struct BerkasKirim: Identifiable { let id = UUID(); let url: URL }
struct BagikanView: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

enum SesiTransfer {
    static func ekspor(store: AppStore, akunDipilih: [Akun], password: String, selesai: @escaping (Result<URL, Error>) -> Void) {
        var hasil: [[String: Any]] = []
        let grup = DispatchGroup()
        for akun in akunDipilih {
            grup.enter()
            WKWebsiteDataStore(forIdentifier: akun.id).httpCookieStore.getAllCookies { cookies in
                let relevan = cookies.filter { c in
                    ["muse.ai", "meta.com", "facebook.com", "instagram.com"].contains { c.domain.contains($0) }
                }
                let daftar: [[String: Any]] = relevan.map { c in
                    var o: [String: Any] = ["name": c.name, "value": c.value, "domain": c.domain,
                        "path": c.path, "secure": c.isSecure, "httpOnly": c.isHTTPOnly]
                    if let exp = c.expiresDate { o["expirationDate"] = exp.timeIntervalSince1970 }
                    return o
                }
                hasil.append(["name": akun.nama, "email": akun.email, "cookies": daftar])
                grup.leave()
            }
        }
        grup.notify(queue: .main) {
            do {
                let plain = try JSONSerialization.data(withJSONObject: ["exportedFrom": "ios", "accounts": hasil])
                let berkas = try SesiCrypto.enkripsi(plaintext: plain, password: password)
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("musesquad-sesi.musesession")
                try berkas.write(to: url)
                selesai(.success(url))
            } catch { selesai(.failure(error)) }
        }
    }
    static func impor(store: AppStore, berkas: Data, password: String, selesai: @escaping (Result<Int, Error>) -> Void) {
        do {
            let plain = try SesiCrypto.dekripsi(berkas: berkas, password: password)
            guard let obj = try JSONSerialization.jsonObject(with: plain) as? [String: Any],
                  let accounts = obj["accounts"] as? [[String: Any]] else {
                throw NSError(domain: "Sesi", code: 4, userInfo: [NSLocalizedDescriptionKey: "Isi berkas sesi tidak valid"])
            }
            var jumlah = 0
            for a in accounts {
                let nama = (a["name"] as? String) ?? "Akun Pindahan"
                let email = (a["email"] as? String) ?? ""
                let akun = store.akunList.first(where: { $0.nama == nama }) ?? store.tambah(nama: nama, email: email)
                let storeCookies = WKWebsiteDataStore(forIdentifier: akun.id).httpCookieStore
                for c in (a["cookies"] as? [[String: Any]]) ?? [] {
                    var props: [HTTPCookiePropertyKey: Any] = [
                        .name: c["name"] as? String ?? "", .value: c["value"] as? String ?? "",
                        .domain: c["domain"] as? String ?? "", .path: c["path"] as? String ?? "/"]
                    if (c["secure"] as? Bool) == true { props[.secure] = "TRUE" }
                    if let exp = c["expirationDate"] as? Double { props[.expires] = Date(timeIntervalSince1970: exp) }
                    if let cookie = HTTPCookie(properties: props) { storeCookies.setCookie(cookie) }
                }
                jumlah += 1
            }
            selesai(.success(jumlah))
        } catch { selesai(.failure(error)) }
    }
}

struct LainnyaView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var region: RegionOtomatis
    @State private var password = ""
    @State private var status = ""
    @State private var bagikan: BerkasKirim?
    @State private var pilihImpor = false
    @State private var broadcast = ""
    @State private var rantai = ""
    @State private var skill = ""
    @State private var pinBaru = ""
    @State private var cekTokenJalan: Set<UUID> = []
    @State private var infoPembaruan = ""
    @State private var urlPembaruan = ""
    @State private var versiPembaruan = ""
    @State private var cekPembaruanJalan = false
    @State private var statusNotifikasi = "Memeriksa izin notifikasi…"
    @State private var tampilTutorialSign = false
    @State private var statusSign = PengingatSign.statusTeks
    var body: some View {
        NavigationStack {
            ZStack {
                LatarElegan()
                ScrollView {
                    VStack(spacing: 12) {
                        Kartu { VStack(alignment: .leading, spacing: 10) {
                            Text("Region & Waktu").font(.headline).foregroundColor(.white)
                            StripRegion()
                            Text("Negara dan zona waktu mengikuti IP keluar jaringan HP ini, termasuk VPN HP sendiri (mis. VPN Belanda = Europe/Amsterdam). Bahasa halaman tetap Indonesia (id-ID) walau region Belanda. Semua sesi terbuka dan Talk ikut region VPN aktif dan dimuat ulang otomatis saat VPN/jaringan ganti negara. Negara IP tetap dari VPN HP; region akun di server Muse tidak berubah.")
                                .font(.caption).foregroundColor(.white.opacity(0.6))
                        } }
                        Kartu { VStack(alignment: .leading, spacing: 10) {
                            Text("Pindah Sesi").font(.headline).foregroundColor(.white)
                            Text("Berkas .musesession terenkripsi kata sandi, kompatibel Windows dan Android. Berkas ini setara kunci akun — hapus sesudah dipindah.")
                                .font(.caption).foregroundColor(.white.opacity(0.6))
                            SecureField("Kata sandi berkas", text: $password).textFieldStyle(.roundedBorder)
                            HStack {
                                Button("Ekspor Sesi") { ekspor() }.buttonStyle(.borderedProminent)
                                Button("Impor Sesi") { pilihImpor = true }.buttonStyle(.bordered)
                            }
                        } }
                        Kartu { VStack(alignment: .leading, spacing: 10) {
                            Text("Broadcast").font(.headline).foregroundColor(.white)
                            TextField("Pesan untuk semua akun", text: $broadcast, axis: .vertical).lineLimit(2...4).textFieldStyle(.roundedBorder)
                            Button("Kirim ke Semua Akun") { kirimSemua(prompt: broadcast, label: "Broadcast") }.buttonStyle(.borderedProminent)
                        } }
                        Kartu { VStack(alignment: .leading, spacing: 10) {
                            Text("Rantai Tugas").font(.headline).foregroundColor(.white)
                            Text("Satu langkah per baris. Tulis {{sebelumnya}} untuk meneruskan balasan langkah sebelumnya. Akun bergantian tiap langkah.")
                                .font(.caption).foregroundColor(.white.opacity(0.6))
                            TextField("Langkah 1\nLangkah 2 {{sebelumnya}}", text: $rantai, axis: .vertical).lineLimit(3...6).textFieldStyle(.roundedBorder)
                            Button("Jalankan Rantai") { jalankanRantai() }.buttonStyle(.borderedProminent)
                        } }
                        Kartu { VStack(alignment: .leading, spacing: 10) {
                            Text("Transfer Skill").font(.headline).foregroundColor(.white)
                            TextField("Tempel teks skill di sini", text: $skill, axis: .vertical).lineLimit(3...6).textFieldStyle(.roundedBorder)
                            Button("Kirim Skill ke Semua Akun") {
                                kirimSemua(prompt: "Simpan skill berikut sebagai instruksi tetapmu:\n\n" + skill, label: "Transfer Skill")
                            }.buttonStyle(.borderedProminent)
                        } }
                        Kartu { VStack(alignment: .leading, spacing: 10) {
                            Text("Cek Token").font(.headline).foregroundColor(.white)
                            ForEach(store.akunList) { akun in
                                HStack {
                                    AvatarAkun(akun: akun, ukuran: 32)
                                    VStack(alignment: .leading) {
                                        Text(akun.nama).foregroundColor(.white).font(.subheadline.bold())
                                        if let sub = store.sublabelProfil(akun) {
                                            Text(sub).font(.caption2)
                                                .foregroundColor(.white.opacity(0.75))
                                                .lineLimit(1)
                                        }
                                        Text(akun.tokenInfo.isEmpty ? "Belum dicek" : akun.tokenInfo)
                                            .font(.caption).foregroundColor(.white.opacity(0.6)).lineLimit(2)
                                    }
                                    Spacer()
                                    if cekTokenJalan.contains(akun.id) {
                                        HStack(spacing: 6) {
                                            ProgressView().tint(.white).scaleEffect(0.8)
                                            Text("Mengecek…").font(.caption).foregroundColor(.white.opacity(0.7))
                                        }
                                    } else {
                                        Button("Cek") {
                                            cekTokenJalan.insert(akun.id)
                                            status = "Mengecek token \(akun.nama)…"
                                            MesinTalk().cekToken(akun: akun) { info in
                                                DispatchQueue.main.async {
                                                    cekTokenJalan.remove(akun.id)
                                                    store.setToken(akun, info)
                                                    status = info.hasPrefix("Tidak terbaca")
                                                        ? "Cek token \(akun.nama) gagal — bisa dicoba lagi"
                                                        : "Cek token \(akun.nama) selesai"
                                                    NotifikasiLokal.bersama.kirim(judul: akun.nama,
                                                        isi: info.hasPrefix("Tidak terbaca") ? "Cek token gagal — bisa dicoba lagi" : "Cek token selesai: \(info)",
                                                        akunId: akun.id)
                                                }
                                            }
                                        }.buttonStyle(.bordered)
                                    }
                                }
                            }
                        } }
                        Kartu { VStack(alignment: .leading, spacing: 10) {
                            Text("Tema").font(.headline).foregroundColor(.white)
                            ForEach(Tema.allCases, id: \.self) { t in
                                Button {
                                    store.tema = t; store.simpan()
                                } label: {
                                    HStack {
                                        Circle().fill(t.gradien).frame(width: 26, height: 26)
                                        Text(t.rawValue).foregroundColor(.white)
                                        Spacer()
                                        if store.tema == t { Image(systemName: "checkmark").foregroundColor(.green) }
                                    }
                                }
                            }
                        } }
                        Kartu { VStack(alignment: .leading, spacing: 10) {
                            Text("Kunci Aplikasi").font(.headline).foregroundColor(.white)
                            Toggle("PIN / Face ID saat dibuka", isOn: $store.pinAktif)
                                .foregroundColor(.white)
                                .onChange(of: store.pinAktif) { _ in store.simpan() }
                            SecureField("PIN baru (angka)", text: $pinBaru).keyboardType(.numberPad).textFieldStyle(.roundedBorder)
                            Button("Simpan PIN") {
                                tutupKeyboard()
                                if pinBaru.count >= 4 {
                                    UserDefaults.standard.set(pinBaru, forKey: "ms.pin")
                                    store.pinAktif = true; store.simpan(); status = "PIN tersimpan"; pinBaru = ""
                                } else { status = "PIN minimal 4 angka" }
                            }.buttonStyle(.bordered)
                        } }
                        Kartu { VStack(alignment: .leading, spacing: 10) {
                            Text("Notifikasi").font(.headline).foregroundColor(.white)
                            Text(statusNotifikasi).font(.caption).foregroundColor(.white.opacity(0.7))
                            HStack {
                                Button("Aktifkan Notifikasi") {
                                    // Izin sudah ditolak: permintaan izin
                                    // tidak akan tampil lagi, satu-satunya
                                    // jalan Pengaturan iPhone — buka langsung.
                                    NotifikasiLokal.bersama.statusIzin { st in
                                        if st == .denied {
                                            if let u = URL(string: UIApplication.openSettingsURLString) {
                                                UIApplication.shared.open(u)
                                            }
                                        } else {
                                            NotifikasiLokal.bersama.mintaIzin { _ in perbaruiStatusNotifikasi() }
                                        }
                                    }
                                }.buttonStyle(.borderedProminent)
                                Button("Kirim Uji") {
                                    NotifikasiLokal.bersama.statusRinci { teks, st in
                                        statusNotifikasi = teks
                                        if st == .denied || st == .notDetermined {
                                            status = "Izin notifikasi belum aktif — ketuk Aktifkan Notifikasi dulu, uji tidak akan muncul"
                                        } else {
                                            NotifikasiLokal.bersama.kirim(judul: store.akunList.first?.nama ?? "MuseSquad", isi: "Notifikasi banner bekerja — tahan banner ini untuk Balas langsung", akunId: store.akunList.first?.id, jedaDetik: 8)
                                            status = "Uji dijadwalkan 8 detik — keluar dari aplikasi sekarang, banner muncul di luar"
                                        }
                                    }
                                }.buttonStyle(.bordered)
                            }
                            Text("Banner hanya muncul di luar aplikasi saat sesi/Talk selesai menjawab, cek token atau unduhan selesai, atau sesi habis — selama aplikasi masih jalan di latar (dijaga hidup selagi menunggu balasan, maks 10 menit; jangan geser-buang aplikasinya). Di dalam aplikasi banner tidak tampil. Kirim Uji memberi jeda 8 detik supaya sempat keluar aplikasi. Ketuk banner membuka akunnya; tahan atau geser banner lalu pilih Balas untuk membalas langsung tanpa membuka aplikasi, balasannya masuk sebagai notifikasi susulan. Kalau aplikasi ditutup total, dia tidak bisa tahu ada balasan: itu butuh notifikasi server Apple berbayar.")
                                .font(.caption).foregroundColor(.white.opacity(0.6))
                        } }
                        Kartu { VStack(alignment: .leading, spacing: 10) {
                            Text("Sign Ulang (7 Hari)").font(.headline).foregroundColor(.white)
                            Text(statusSign).font(.caption).foregroundColor(.white.opacity(0.85))
                            HStack {
                                Button("Lihat Tutorial Sign Ulang") { tampilTutorialSign = true }
                                    .buttonStyle(.borderedProminent)
                                Button("Sudah Sign Ulang Hari Ini") {
                                    PengingatSign.tandaiSudahSignUlang()
                                    statusSign = PengingatSign.statusTeks
                                    status = "Masa sign dihitung ulang 7 hari dari sekarang"
                                }.buttonStyle(.bordered)
                            }
                            Text("Notifikasi pengingat muncul hari ke-5 dan ke-6 sebelum masa sign habis; ketuk notifikasinya untuk membuka tutorial Sideloadly langkah demi langkah.")
                                .font(.caption).foregroundColor(.white.opacity(0.6))
                        } }
                        Kartu { VStack(alignment: .leading, spacing: 10) {
                            Text("Pembaruan").font(.headline).foregroundColor(.white)
                            Text("Versi terpasang: \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?")")
                                .font(.caption).foregroundColor(.white.opacity(0.6))
                            if !infoPembaruan.isEmpty {
                                Text(infoPembaruan).font(.caption).foregroundColor(.white.opacity(0.85))
                            }
                            HStack {
                                Button(cekPembaruanJalan ? "Mengecek…" : "Cek Pembaruan") { cekPembaruan() }
                                    .buttonStyle(.borderedProminent).disabled(cekPembaruanJalan)
                                if !urlPembaruan.isEmpty {
                                    Button("Unduh .ipa") { unduhPembaruan() }.buttonStyle(.bordered)
                                }
                            }
                            Text("Apple tidak mengizinkan aplikasi sideload memasang dirinya sendiri. Sesudah .ipa terunduh, ketuk Bagikan lalu pasang menimpa lewat Sideloadly/AltStore di laptop — akun dan data aman.")
                                .font(.caption).foregroundColor(.white.opacity(0.6))
                        } }
                        Kartu { VStack(alignment: .leading, spacing: 10) {
                            Text("Backup & Unduhan").font(.headline).foregroundColor(.white)
                            Text("Backup daftar akun dan riwayat Talk terenkripsi kata sandi di atas. Unduhan dari sesi tersimpan di folder Unduhan aplikasi.")
                                .font(.caption).foregroundColor(.white.opacity(0.6))
                            Button("Ekspor Backup") { eksporBackup() }.buttonStyle(.borderedProminent)
                        } }
                        if !status.isEmpty {
                            Text(status).font(.subheadline).foregroundColor(.yellow)
                        }
                    }.padding()
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .tombolSelesaiKeyboard()
            .onAppear {
                perbaruiStatusNotifikasi()
                PengingatSign.catatDanJadwalkan()
                statusSign = PengingatSign.statusTeks
            }
            .sheet(isPresented: $tampilTutorialSign) { TutorialSignView() }
            .navigationTitle("Lainnya")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $bagikan) { b in BagikanView(url: b.url) }
            .fileImporter(isPresented: $pilihImpor, allowedContentTypes: [.data]) { hasil in
                switch hasil {
                case .success(let url):
                    let akses = url.startAccessingSecurityScopedResource()
                    defer { if akses { url.stopAccessingSecurityScopedResource() } }
                    if let data = try? Data(contentsOf: url) {
                        SesiTransfer.impor(store: store, berkas: data, password: password) { r in
                            switch r {
                            case .success(let n): status = "\(n) akun sesi berhasil dipindah"
                            case .failure(let e): status = "Impor gagal: \(e.localizedDescription)"
                            }
                        }
                    }
                case .failure(let e): status = "Impor gagal: \(e.localizedDescription)"
                }
            }
        }
    }
    func perbaruiStatusNotifikasi() {
        NotifikasiLokal.bersama.statusRinci { teks, _ in statusNotifikasi = teks }
    }
    func cekPembaruan() {
        cekPembaruanJalan = true; infoPembaruan = "Mengecek versi terbaru…"
        let url = URL(string: "https://raw.githubusercontent.com/cimmasyantik-prog/musesquad-ios/main/version-ios.json")!
        URLSession.shared.dataTask(with: url) { data, _, err in
            DispatchQueue.main.async {
                cekPembaruanJalan = false
                guard let data = data, err == nil,
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let versi = obj["version"] as? String else {
                    infoPembaruan = "Gagal mengecek: \(err?.localizedDescription ?? "manifest tidak terbaca")"; return
                }
                let catatan = (obj["notes"] as? String) ?? ""
                let terpasang = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
                if versi.compare(terpasang, options: .numeric) == .orderedDescending {
                    versiPembaruan = versi
                    urlPembaruan = (obj["ipaUrl"] as? String) ?? ""
                    infoPembaruan = "Versi baru \(versi) tersedia. \(catatan)"
                } else {
                    urlPembaruan = ""
                    infoPembaruan = "Sudah versi terbaru (\(terpasang))."
                }
            }
        }.resume()
    }
    func unduhPembaruan() {
        guard let url = URL(string: urlPembaruan) else { infoPembaruan = "Tautan .ipa belum tersedia di manifest"; return }
        infoPembaruan = "Mengunduh MuseSquad v\(versiPembaruan)…"
        URLSession.shared.downloadTask(with: url) { tmp, _, err in
            DispatchQueue.main.async {
                guard let tmp = tmp, err == nil else {
                    infoPembaruan = "Gagal mengunduh pembaruan: \(err?.localizedDescription ?? "tidak diketahui")"; return
                }
                let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                    .appendingPathComponent("Unduhan", isDirectory: true)
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let tujuan = dir.appendingPathComponent("MuseSquad-v\(versiPembaruan)-unsigned.ipa")
                try? FileManager.default.removeItem(at: tujuan)
                do {
                    try FileManager.default.moveItem(at: tmp, to: tujuan)
                    infoPembaruan = "Terunduh: \(tujuan.lastPathComponent). Ketuk Bagikan, kirim ke laptop, pasang menimpa lewat Sideloadly/AltStore."
                    bagikan = BerkasKirim(url: tujuan)
                } catch { infoPembaruan = "Gagal menyimpan pembaruan: \(error.localizedDescription)" }
            }
        }.resume()
    }
    func ekspor() {
        tutupKeyboard()
        guard password.count >= 4 else { status = "Isi kata sandi berkas dulu (min. 4)"; return }
        SesiTransfer.ekspor(store: store, akunDipilih: store.akunList, password: password) { r in
            switch r {
            case .success(let url): bagikan = BerkasKirim(url: url); status = "Berkas sesi siap dibagikan"
            case .failure(let e): status = "Ekspor gagal: \(e.localizedDescription)"
            }
        }
    }
    func eksporBackup() {
        tutupKeyboard()
        guard password.count >= 4 else { status = "Isi kata sandi berkas dulu (min. 4)"; return }
        do {
            let obj: [String: Any] = ["akun": store.akunList.map { ["nama": $0.nama, "email": $0.email] },
                                      "pesan": store.pesan.map { ["pengirim": $0.pengirim, "teks": $0.teks] }]
            let plain = try JSONSerialization.data(withJSONObject: obj)
            let berkas = try SesiCrypto.enkripsi(plaintext: plain, password: password)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("musesquad-backup.musesession")
            try berkas.write(to: url); bagikan = BerkasKirim(url: url)
        } catch { status = "Backup gagal: \(error.localizedDescription)" }
    }
    func kirimSemua(prompt: String, label: String) {
        tutupKeyboard()
        guard !prompt.isEmpty, !store.akunList.isEmpty else { status = "Isi pesan dan pastikan ada akun"; return }
        store.tambahPesan(PesanTalk(pengirim: "Saya", teks: "[\(label)] " + prompt, dariSaya: true))
        let ids = store.akunList.map { akun -> UUID in
            let id = UUID()
            store.pesan.append(PesanTalk(id: id, pengirim: akun.nama, teks: "Membangunkan sesi \(akun.nama)…",
                status: "mengirim", promptAsal: prompt, akunId: akun.id))
            return id
        }
        store.simpan()
        kirimKe(store.akunList, prompt: prompt, ids: ids)
        status = "\(label) dikirim, balasan tampil di Talk"
    }
    /// Broadcast/Transfer Skill paralel seperti Talk @semua: tiap
    /// akun mesin sendiri berjenjang 1,0 detik, batas waktu sendiri.
    func kirimKe(_ tujuan: [Akun], prompt: String, ids: [UUID]) {
        for (indeks, akun) in tujuan.enumerated() {
            let id = ids[indeks]
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(indeks) * 1.0) {
                store.perbaruiPesan(id: id, teks: "Membangunkan sesi \(akun.nama)…", status: "mengirim")
                store.setStatusSesi(akun, "Menjawab di Talk")
                MesinTalk().kirim(akun: akun, prompt: prompt, progres: { sebagian in
                    DispatchQueue.main.async { store.perbaruiPesan(id: id, teks: sebagian, status: "menjawab") }
                }, status: { teksStatus in
                    DispatchQueue.main.async { store.perbaruiPesan(id: id, teks: teksStatus, status: "menjawab") }
                }) { hasil in
                    DispatchQueue.main.async {
                        switch hasil {
                        case .success(let t):
                            store.perbaruiPesan(id: id, teks: t, status: "selesai")
                            store.setStatusSesi(akun, "Terhubung")
                            NotifikasiLokal.bersama.kirim(judul: akun.nama, isi: t, akunId: akun.id)
                        case .failure(let e):
                            store.perbaruiPesan(id: id, teks: "Gagal: \(e.localizedDescription)", status: "gagal")
                            store.setStatusSesi(akun, "Gagal")
                            NotifikasiLokal.bersama.kirim(judul: akun.nama, isi: "Gagal menjawab: \(e.localizedDescription)", akunId: akun.id)
                        }
                    }
                }
            }
        }
    }
    func jalankanRantai() {
        tutupKeyboard()
        let langkah = rantai.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
        guard !langkah.isEmpty, !store.akunList.isEmpty else { status = "Isi langkah dan pastikan ada akun"; return }
        status = "Rantai berjalan, hasil tampil di Talk"
        langkahRantai(langkah, indeks: 0, sebelumnya: "")
    }
    func langkahRantai(_ langkah: [String], indeks: Int, sebelumnya: String) {
        if indeks >= langkah.count { status = "Rantai selesai"; return }
        let akun = store.akunList[indeks % store.akunList.count]
        let prompt = langkah[indeks].replacingOccurrences(of: "{{sebelumnya}}", with: sebelumnya)
        let id = UUID()
        store.tambahPesan(PesanTalk(pengirim: "Saya", teks: "[Rantai \(indeks + 1)] " + prompt, dariSaya: true))
        store.pesan.append(PesanTalk(id: id, pengirim: akun.nama, teks: "Mengirim…", status: "mengirim", promptAsal: prompt, akunId: akun.id)); store.simpan()
        store.setStatusSesi(akun, "Menjawab di Talk")
        MesinTalk().kirim(akun: akun, prompt: prompt, progres: { s in
            DispatchQueue.main.async { store.perbaruiPesan(id: id, teks: s, status: "menjawab") }
        }) { hasil in
            DispatchQueue.main.async {
                switch hasil {
                case .success(let t):
                    store.perbaruiPesan(id: id, teks: t, status: "selesai")
                    store.setStatusSesi(akun, "Terhubung")
                    NotifikasiLokal.bersama.kirim(judul: akun.nama, isi: t, akunId: akun.id)
                    langkahRantai(langkah, indeks: indeks + 1, sebelumnya: t)
                case .failure(let e):
                    store.perbaruiPesan(id: id, teks: "Gagal: \(e.localizedDescription)", status: "gagal")
                    store.setStatusSesi(akun, "Gagal")
                    NotifikasiLokal.bersama.kirim(judul: akun.nama, isi: "Rantai berhenti: \(e.localizedDescription)", akunId: akun.id)
                    status = "Rantai berhenti di langkah \(indeks + 1)"
                }
            }
        }
    }
}
