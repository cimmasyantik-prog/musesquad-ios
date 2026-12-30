import SwiftUI
import WebKit
import UniformTypeIdentifiers
import LocalAuthentication
import PhotosUI

struct LatarElegan: View {
    @EnvironmentObject var store: AppStore
    var body: some View {
        ZStack {
            Color(red: 0.05, green: 0.05, blue: 0.10).ignoresSafeArea()
            Circle().fill(store.tema.warna[0].opacity(0.35)).frame(width: 340).blur(radius: 90)
                .offset(x: -130, y: -280)
            Circle().fill(store.tema.warna[1].opacity(0.28)).frame(width: 300).blur(radius: 90)
                .offset(x: 150, y: 300)
        }
    }
}
struct Kartu<Isi: View>: View {
    @ViewBuilder var isi: Isi
    var body: some View {
        isi.padding(14)
            .background(Color.white.opacity(0.07))
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.10)))
            .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
    }
}
/// Avatar akun: foto MANUAL pilihan pengguna (v1.0.26, lembar
/// Edit Akun) paling utama; di bawahnya foto profil asli Muse
/// akun itu dari cache per akun (v1.0.24) bila sudah terbaca;
/// belum ada keduanya / gagal muat = huruf awal nama manual,
/// tidak dikarang. Dipakai daftar akun, dropdown Ganti Sesi,
/// pill header sesi, avatar Talk, dan daftar Cek Token, jadi
/// foto manual langsung tampil di semuanya. Nama manual tetap
/// label utama di semua tempat pemakaian.
struct AvatarAkun: View {
    @EnvironmentObject var store: AppStore
    let nama: String
    var akun: Akun?
    var ukuran: CGFloat = 44
    /// Pratinjau lembar Edit Akun: foto pilihan yang belum
    /// disimpan mengalahkan semuanya; abaikanFotoManual untuk
    /// pratinjau sesudah "Hapus Foto Manual" dipilih.
    var fotoOverride: Data?
    var abaikanFotoManual = false
    init(nama: String, ukuran: CGFloat = 44) {
        self.nama = nama; self.akun = nil; self.ukuran = ukuran
    }
    init(akun: Akun, ukuran: CGFloat = 44,
         fotoOverride: Data? = nil, abaikanFotoManual: Bool = false) {
        self.nama = akun.nama; self.akun = akun; self.ukuran = ukuran
        self.fotoOverride = fotoOverride
        self.abaikanFotoManual = abaikanFotoManual
    }
    private static let cacheGambar = NSCache<NSString, UIImage>()
    private var gambarProfil: UIImage? {
        let data: Data?
        if let fotoOverride = fotoOverride {
            data = fotoOverride
        } else if let akun = akun, !abaikanFotoManual,
                  let manual = store.fotoManual(akun) {
            data = manual
        } else if let akun = akun {
            data = store.profil(akun)?.fotoData
        } else {
            data = nil
        }
        guard let data = data else { return nil }
        let kunci = "\(akun?.id.uuidString ?? nama)-\(data.count)-\(data.hashValue)" as NSString
        if let ada = Self.cacheGambar.object(forKey: kunci) { return ada }
        guard let gambar = UIImage(data: data) else { return nil }
        Self.cacheGambar.setObject(gambar, forKey: kunci)
        return gambar
    }
    private var urlProfil: URL? {
        // URL cadangan hanya bila tidak ada foto manual/pratinjau
        // dan byte foto otomatis pun tidak ada.
        guard gambarProfil == nil, fotoOverride == nil,
              abaikanFotoManual || akun.flatMap({ store.fotoManual($0) }) == nil,
              let akun = akun,
              let profil = store.profil(akun),
              ProfilMuse.urlFotoLayak(profil.fotoUrl) else { return nil }
        return URL(string: profil.fotoUrl)
    }
    var body: some View {
        ZStack {
            Circle().fill(store.tema.gradien)
            Text(String(nama.prefix(1)).uppercased())
                .font(.system(size: ukuran * 0.42, weight: .bold))
                .foregroundColor(.white)
            if let gambar = gambarProfil {
                Image(uiImage: gambar).resizable().scaledToFill()
            } else if let url = urlProfil {
                AsyncImage(url: url) { fase in
                    if let gambar = fase.image {
                        gambar.resizable().scaledToFill()
                    }
                }
            }
        }
        .frame(width: ukuran, height: ukuran)
        .clipShape(Circle())
    }
}
struct StripRegion: View {
    @EnvironmentObject var region: RegionOtomatis
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "globe").font(.system(size: 20)).foregroundColor(.green)
            VStack(alignment: .leading, spacing: 2) {
                Text("Region: \(region.kodeNegara.isEmpty ? "" : region.kodeNegara + " · ")\(region.negara)")
                    .font(.subheadline.weight(.semibold)).foregroundColor(.white).lineLimit(1)
                Text(region.terdeteksi ? "\(region.zonaWaktu) · \(region.bahasa)" : "Mengikuti jaringan HP…")
                    .font(.caption).foregroundColor(.white.opacity(0.6)).lineLimit(1)
            }
            Spacer(minLength: 4)
            Button { region.perbarui(paksa: true) } label: {
                Image(systemName: "arrow.clockwise").font(.system(size: 14, weight: .semibold)).foregroundColor(.white.opacity(0.8))
                    .frame(width: 32, height: 32).background(Color.white.opacity(0.08)).clipShape(Circle())
            }
        }
    }
}

struct AkunView: View {
    @EnvironmentObject var store: AppStore
    @State private var tambah = false
    @State private var namaBaru = ""
    @State private var emailBaru = ""
    @State private var jalur: [UUID] = []
    /// Edit nama akun (v1.0.23): tombol pensil terlihat di tiap
    /// kartu + tekan lama kartu. Dulu nama akun tidak bisa diubah
    /// sama sekali di iOS (fungsi gantiNama ada, tombolnya tidak).
    @State private var akunDiedit: Akun?
    func mulaiEdit(_ akun: Akun) { akunDiedit = akun }
    var body: some View {
        NavigationStack(path: $jalur) {
            ZStack {
                LatarElegan()
                ScrollView {
                    VStack(spacing: 12) {
                        Kartu { StripRegion() }
                        if store.akunList.isEmpty {
                            Kartu {
                                VStack(spacing: 8) {
                                    Image(systemName: "person.3.fill").font(.largeTitle).foregroundColor(.white.opacity(0.7))
                                    Text("Belum ada akun").font(.headline).foregroundColor(.white)
                                    Text("Ketuk + untuk menambah akun Muse pertama. Tiap akun sesinya terisolasi, tidak tercampur.")
                                        .font(.subheadline).foregroundColor(.white.opacity(0.65)).multilineTextAlignment(.center)
                                }.frame(maxWidth: .infinity)
                            }
                        }
                        ForEach(store.akunList) { akun in
                            HStack(spacing: 8) {
                                NavigationLink(value: akun.id) {
                                    Kartu {
                                        HStack(spacing: 14) {
                                            AvatarAkun(akun: akun)
                                            VStack(alignment: .leading, spacing: 3) {
                                                Text(akun.nama).font(.headline).foregroundColor(.white)
                                                if let sub = store.sublabelProfil(akun) {
                                                    Text(sub).font(.caption)
                                                        .foregroundColor(.white.opacity(0.75))
                                                        .lineLimit(1)
                                                }
                                                Text(akun.email.isEmpty ? "Ketuk untuk buka sesi" : akun.email)
                                                    .font(.caption).foregroundColor(.white.opacity(0.6))
                                                if !akun.tokenInfo.isEmpty {
                                                    Text(akun.tokenInfo).font(.caption2).foregroundColor(.green).lineLimit(2)
                                                }
                                            }
                                            Spacer()
                                            Image(systemName: "chevron.right").foregroundColor(.white.opacity(0.4))
                                        }
                                    }
                                }
                                .contextMenu {
                                    Button { mulaiEdit(akun) } label: {
                                        Label("Edit Akun (nama + foto)", systemImage: "pencil")
                                    }
                                    Button(role: .destructive) { store.hapus(akun) } label: { Label("Hapus akun", systemImage: "trash") }
                                }
                                // Tombol Edit Nama yang terlihat (bukan
                                // hanya tekan lama): ketuk pensil =
                                // edit nama akun ini, tidak membuka sesi.
                                Button { mulaiEdit(akun) } label: {
                                    VStack(spacing: 3) {
                                        Image(systemName: "pencil")
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundColor(.white)
                                            .frame(width: 42, height: 42)
                                            .background(Color.white.opacity(0.09))
                                            .clipShape(Circle())
                                        Text("Edit").font(.caption2)
                                            .foregroundColor(.white.opacity(0.65))
                                    }
                                    .frame(width: 50)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Edit akun \(akun.nama), nama dan foto")
                            }
                        }
                    }.padding()
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .tombolSelesaiKeyboard()
            .navigationTitle("MuseSquad")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                Button { tambah = true } label: { Image(systemName: "plus.circle.fill").font(.title3) }
            }
            .navigationDestination(for: UUID.self) { id in
                if let akun = store.akunList.first(where: { $0.id == id }) {
                    SesiAkunView(akunAwal: akun)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: NotifikasiLokal.namaBukaAkun)) { n in
                if let s = n.userInfo?["akunId"] as? String, let id = UUID(uuidString: s),
                   store.akunList.contains(where: { $0.id == id }) {
                    jalur = [id]
                }
            }
            .alert("Tambah Akun", isPresented: $tambah) {
                TextField("Nama akun", text: $namaBaru)
                TextField("Email (opsional)", text: $emailBaru)
                Button("Batal", role: .cancel) {}
                Button("Tambah") {
                    if !namaBaru.trimmingCharacters(in: .whitespaces).isEmpty {
                        _ = store.tambah(nama: namaBaru, email: emailBaru); namaBaru = ""; emailBaru = ""
                    }
                }
            }
            .sheet(item: $akunDiedit) { akun in
                LembarEditNamaAkun(akun: akun) { _ in akunDiedit = nil }
            }
        }
    }
}

/// Lembar Edit Akun (v1.0.23 nama, v1.0.26 foto manual), dipakai
/// daftar akun (pensil Edit + tekan lama kartu) + dropdown
/// Ganti Sesi (pensil). Nama ditolak (kosong/cadangan/sama akun
/// lain): lembar tetap terbuka + alasan tampil, bukan hilang
/// diam-diam, dan foto pilihan pun belum diterapkan. Foto
/// manual: pilih dari galeri atau file, ganti, atau hapus
/// kembali ke foto Profil Muse otomatis / huruf awal; baru
/// tersimpan permanen per akun saat Simpan ditekan, Batal =
/// tidak ada yang berubah.
struct LembarEditNamaAkun: View {
    @EnvironmentObject var store: AppStore
    let akun: Akun
    let selesai: (Akun?) -> Void
    @State private var namaEdit: String
    @State private var emailEdit: String
    @State private var galatEdit = ""
    /// Foto manual pilihan baru (sudah dikecilkan), belum disimpan.
    @State private var fotoPilihan: Data?
    /// Pengguna memilih menghapus foto manual yang tersimpan.
    @State private var hapusFotoDipilih = false
    @State private var itemGaleri: PhotosPickerItem?
    @State private var galeriTerbuka = false
    @State private var fileTerbuka = false
    @State private var memuatFoto = false
    init(akun: Akun, selesai: @escaping (Akun?) -> Void) {
        self.akun = akun; self.selesai = selesai
        _namaEdit = State(initialValue: akun.nama)
        _emailEdit = State(initialValue: akun.email)
    }
    private var adaFotoManualTersimpan: Bool {
        store.fotoManual(akun) != nil
    }
    private var adaFotoManualTampil: Bool {
        fotoPilihan != nil
            || (adaFotoManualTersimpan && !hapusFotoDipilih)
    }
    private func terimaFoto(_ data: Data?, namaFile: String? = nil) {
        memuatFoto = false
        // Hanya gambar sungguhan yang ter-decode penuh boleh jadi
        // foto profil. File .md/teks/dokumen ditolak dengan pesan
        // jelas dan foto lama TIDAK berubah (fotoPilihan lama pun
        // tidak disentuh).
        guard let data = data, ProfilMuse.dataGambarSah(data),
              let kecil = ProfilMuse.kecilkanFotoManual(data) else {
            galatEdit = namaFile.map {
                "\($0) itu bukan file gambar — foto tidak diganti. Pilih foto JPG/PNG."
            } ?? "Itu bukan gambar — foto tidak diganti. Pilih foto JPG/PNG."
            return
        }
        fotoPilihan = kecil
        hapusFotoDipilih = false
        galatEdit = ""
    }
    var body: some View {
        ScrollView {
        VStack(alignment: .leading, spacing: 14) {
            Text("Edit Akun").font(.title3.bold()).foregroundColor(.white)
            Text("Nama + foto tersimpan permanen dan langsung dipakai di daftar akun, dropdown Ganti Sesi, header sesi, avatar Talk, dan Cek Token. Nama baru juga jadi @nama di Talk (mis. @NamaBaru).")
                .font(.subheadline).foregroundColor(.white.opacity(0.65))
            // Foto akun: pratinjau besar + tambah/ganti dari
            // galeri atau file + hapus foto manual. Foto manual
            // utama di atas foto Profil Muse otomatis.
            HStack(alignment: .center, spacing: 14) {
                AvatarAkun(akun: akun, ukuran: 72,
                           fotoOverride: fotoPilihan,
                           abaikanFotoManual: hapusFotoDipilih)
                VStack(alignment: .leading, spacing: 8) {
                    Button {
                        galeriTerbuka = true
                    } label: {
                        Label(adaFotoManualTampil ? "Ganti Foto" : "Tambah Foto",
                              systemImage: "photo.on.rectangle")
                            .font(.subheadline.weight(.semibold))
                    }
                    .disabled(memuatFoto)
                    Button {
                        fileTerbuka = true
                    } label: {
                        Label("Pilih dari File", systemImage: "folder")
                            .font(.subheadline.weight(.semibold))
                    }
                    .disabled(memuatFoto)
                    if adaFotoManualTampil {
                        Button(role: .destructive) {
                            fotoPilihan = nil
                            hapusFotoDipilih = adaFotoManualTersimpan
                            galatEdit = ""
                        } label: {
                            Label("Hapus Foto Manual", systemImage: "trash")
                                .font(.subheadline.weight(.semibold))
                        }
                    }
                    if memuatFoto {
                        HStack(spacing: 6) {
                            ProgressView().tint(.white)
                            Text("Memuat foto…").font(.caption)
                                .foregroundColor(.white.opacity(0.65))
                        }
                    }
                }
                Spacer(minLength: 4)
            }
            Text(adaFotoManualTampil
                 ? "Foto manual ini yang tampil, mengalahkan foto Profil Muse otomatis. Hapus foto manual untuk kembali ke foto Profil Muse / huruf awal."
                 : "Belum ada foto manual — yang tampil foto Profil Muse otomatis bila sudah terbaca, kalau belum huruf awal nama. Tambahkan foto sendiri bila profil otomatis tidak terbaca.")
                .font(.caption).foregroundColor(.white.opacity(0.65))
            // Profil asli Muse akun ini (v1.0.24): nama manual di
            // atas tetap utama; profil Muse hanya sublabel bila beda.
            HStack(spacing: 10) {
                AvatarAkun(akun: akun, ukuran: 36, abaikanFotoManual: true)
                if let profil = store.profil(akun),
                   !ProfilMuse.bersihNama(profil.nama, sumber: "connected").isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Profil Muse: \(ProfilMuse.bersihNama(profil.nama, sumber: "connected"))")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.white).lineLimit(1)
                        Text("Terbaca dari sesi akun ini · \(profil.diperbarui.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption).foregroundColor(.white.opacity(0.6))
                    }
                } else {
                    Text("Profil Muse belum terbaca — buka sesi akun ini sekali untuk menyegarkan foto + nama profilnya, atau tambahkan foto manual di atas.")
                        .font(.caption).foregroundColor(.white.opacity(0.65))
                }
                Spacer(minLength: 4)
            }
            TextField("Nama akun", text: $namaEdit)
                .padding(12).background(Color.white.opacity(0.09))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .foregroundColor(.white)
                .autocorrectionDisabled()
            TextField("Email (opsional, hanya label)", text: $emailEdit)
                .padding(12).background(Color.white.opacity(0.09))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .foregroundColor(.white)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .keyboardType(.emailAddress)
            if !galatEdit.isEmpty {
                Text(galatEdit).font(.footnote).foregroundColor(.red)
            }
            HStack(spacing: 12) {
                Button("Batal") { selesai(nil) }
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(Color.white.opacity(0.09))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .foregroundColor(.white)
                Button("Simpan") {
                    if let galat = store.gantiNama(akun, namaEdit, email: emailEdit) {
                        galatEdit = galat
                    } else {
                        if let fotoPilihan = fotoPilihan {
                            store.aturFotoManual(akun, dataKecil: fotoPilihan)
                        } else if hapusFotoDipilih {
                            store.hapusFotoManual(akun)
                        }
                        selesai(store.akunList.first(where: { $0.id == akun.id }))
                    }
                }
                .frame(maxWidth: .infinity).padding(.vertical, 12)
                .background(store.tema.gradien)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .foregroundColor(.white)
                .font(.headline)
            }
        }
        .padding(20)
        }
        .background(Color(red: 0.06, green: 0.06, blue: 0.11).ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .photosPicker(isPresented: $galeriTerbuka,
                      selection: $itemGaleri, matching: .images)
        .onChange(of: itemGaleri) { item in
            guard let item = item else { return }
            // Galeri hanya gambar: tipe item wajib UTType gambar,
            // isinya tetap divalidasi decode di terimaFoto.
            let tipeItem = item.supportedContentTypes.first
            guard ProfilMuse.tipeGambarSah(tipeItem) else {
                galatEdit = "Itu bukan gambar — foto tidak diganti. Pilih foto JPG/PNG."
                itemGaleri = nil
                return
            }
            memuatFoto = true
            Task {
                let data = try? await item.loadTransferable(type: Data.self)
                await MainActor.run {
                    terimaFoto(data ?? nil)
                    itemGaleri = nil
                }
            }
        }
        .fileImporter(isPresented: $fileTerbuka,
                      allowedContentTypes: [.item]) { hasil in
            switch hasil {
            case .success(let url):
                // File apa pun boleh dipilih supaya file bukan
                // gambar (.md/teks/dokumen) ditolak dengan pesan
                // jelas, bukan diam-diam terpasang: UTType wajib
                // gambar DAN isi wajib ter-decode (terimaFoto).
                let ut = UTType(filenameExtension: url.pathExtension)
                guard ProfilMuse.tipeGambarSah(ut) else {
                    galatEdit = "\(url.lastPathComponent) itu bukan file gambar — foto tidak diganti. Pilih foto JPG/PNG."
                    return
                }
                memuatFoto = true
                let akses = url.startAccessingSecurityScopedResource()
                let data = try? Data(contentsOf: url)
                if akses { url.stopAccessingSecurityScopedResource() }
                terimaFoto(data, namaFile: url.lastPathComponent)
            case .failure:
                galatEdit = "File foto tidak bisa dibuka — coba file lain"
            }
        }
    }
}

/// Pill header akun aktif; mengobservasi SesiWeb-nya supaya
/// titik status + label berubah mengikuti probe koneksi
/// (Bekerja kuning, Menyambung ulang kuning, Terputus merah).
struct PillAkunAktif: View {
    @EnvironmentObject var store: AppStore
    let akun: Akun
    @ObservedObject var sesi: SesiWeb
    let dropdownTerbuka: Bool
    let gradien: LinearGradient
    let statusCadangan: String
    let ketuk: () -> Void
    var status: String {
        sesi.statusKoneksi.isEmpty ? statusCadangan : sesi.statusKoneksi
    }
    /// Subjudul pill: status + sublabel Profil Muse bila beda dari
    /// nama manual (nama manual tetap judul pill).
    var subjudulPill: String {
        let dasar = sesi.statusKoneksi.isEmpty
            ? "Sesi aktif" : sesi.statusKoneksi
        if let sub = store.sublabelProfil(akun) {
            return "\(dasar) · \(sub) · ketuk untuk ganti"
        }
        return "\(dasar) · ketuk untuk ganti"
    }
    var warna: Color {
        switch status {
        case "Menjawab di Talk", "Mengirim…", "Bekerja",
             "Menyambung ulang…": return .yellow
        case "Sesi habis", "Gagal", "Terputus",
             "Terputus (offline)": return .red
        case "Terhubung": return .green
        default: return .gray
        }
    }
    var body: some View {
        Button(action: ketuk) {
            HStack(spacing: 9) {
                ZStack(alignment: .bottomTrailing) {
                    AvatarAkun(akun: akun, ukuran: 34)
                    Circle().fill(warna)
                        .frame(width: 10, height: 10)
                        .overlay(Circle().stroke(
                            Color(red: 0.06, green: 0.06, blue: 0.11),
                            lineWidth: 2))
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(akun.nama)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white).lineLimit(1)
                    Text(subjudulPill)
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.65))
                        .lineLimit(1)
                }
                Spacer(minLength: 2)
                Image(systemName: dropdownTerbuka
                    ? "chevron.up" : "chevron.down")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.white.opacity(0.85))
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(dropdownTerbuka
                ? AnyShapeStyle(gradien)
                : AnyShapeStyle(Color.white.opacity(0.08)))
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct SesiAkunView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var region: RegionOtomatis
    @Environment(\.dismiss) private var tutup
    @State private var akunAktif: Akun
    /// Akun yang sesinya pernah dibuka di layar ini: webview-nya
    /// tetap bertumpuk hidup di belakang sesi aktif (v1.0.16),
    /// tidak dilepas/dibekukan saat ganti sesi.
    @State private var dibukaIds: [UUID]
    @Environment(\.scenePhase) private var faseAplikasi
    @State private var dropdownTerbuka = false
    @State private var tambah = false
    @State private var namaBaru = ""
    @State private var emailBaru = ""
    @State private var akunDiedit: Akun?
    init(akunAwal: Akun) {
        _akunAktif = State(initialValue: akunAwal)
        _dibukaIds = State(initialValue: [akunAwal.id])
    }
    /// Ganti sesi: sesi lama tetap hidup di belakang, sesi tujuan
    /// dibangunkan+diprobe supaya langsung tampil kerja.
    func gantiKe(_ akun: Akun) {
        if !dibukaIds.contains(akun.id) { dibukaIds.append(akun.id) }
        akunAktif = akun
        store.tandaiDibuka(akun)
        for id in dibukaIds {
            if let a = store.akunList.first(where: { $0.id == id }) {
                SesiWeb.untuk(a).aktifTampil = (id == akun.id)
            }
        }
        SesiWeb.untuk(akun).koordinator?.bangunkanSesi(alasan: "ganti-sesi")
    }
    var body: some View {
        ZStack(alignment: .top) {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Button { tutup() } label: {
                        Image(systemName: "chevron.left").font(.system(size: 15, weight: .semibold)).foregroundColor(.white)
                            .frame(width: 34, height: 34).background(Color.white.opacity(0.08)).clipShape(Circle())
                    }
                    // Pill akun aktif: ketuk membuka dropdown ganti
                    // sesi. Subview mengobservasi sesi aktif supaya
                    // titik + label status ikut probe koneksi.
                    PillAkunAktif(akun: akunAktif,
                                  sesi: SesiWeb.untuk(akunAktif),
                                  dropdownTerbuka: dropdownTerbuka,
                                  gradien: store.tema.gradien,
                                  statusCadangan: store.statusTampil(akunAktif)) {
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) {
                            dropdownTerbuka.toggle()
                        }
                    }
                    // Refresh di header aplikasi, BUKAN melayang di atas halaman
                    // web — tidak menutupi ikon call muse.ai kanan atas.
                    // Lampiran native: pemilih Foto/File/Kamera yang
                    // menyuntikkan berkas ke sesi akun ini (pemilih file
                    // bawaan webview sering mentok di muse.ai).
                    Button {
                        SesiWeb.untuk(akunAktif).koordinator?.tampilkanPilihanUnggahan(accept: "", multiple: true)
                    } label: {
                        Image(systemName: "paperclip").font(.system(size: 14, weight: .semibold)).foregroundColor(.white)
                            .frame(width: 34, height: 34).background(Color.white.opacity(0.08)).clipShape(Circle())
                    }
                    .accessibilityLabel("Lampirkan file atau foto")
                    Button { SesiWeb.untuk(akunAktif).webView?.reload() } label: {
                        Image(systemName: "arrow.clockwise").font(.system(size: 14, weight: .semibold)).foregroundColor(.white)
                            .frame(width: 34, height: 34).background(Color.white.opacity(0.08)).clipShape(Circle())
                    }
                    .accessibilityLabel("Muat ulang sesi")
                }
                .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 6)
                HStack(spacing: 6) {
                    Image(systemName: "globe").font(.system(size: 11)).foregroundColor(.green)
                    Text("\(region.kodeNegara) \(region.negara) · \(region.zonaWaktu) · \(region.bahasa)")
                        .font(.system(size: 11)).foregroundColor(.white.opacity(0.65)).lineLimit(1)
                    Spacer(minLength: 4)
                }
                .padding(.horizontal, 14).padding(.bottom, 8)
                .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.5) }
                // Semua sesi yang pernah dibuka bertumpuk: aktif
                // di depan (buram menutup), latar tetap hidup di
                // belakangnya — websocket/timer tidak dibekukan,
                // ketikan/progres utuh, kembali langsung kerja.
                ZStack {
                    ForEach(dibukaIds, id: \.self) { id in
                        if let akun = store.akunList.first(where: { $0.id == id }) {
                            SesiIsiView(akun: akun, aktif: id == akunAktif.id)
                                .zIndex(id == akunAktif.id ? 2 : 1)
                                .allowsHitTesting(id == akunAktif.id)
                                .accessibilityHidden(id != akunAktif.id)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Color(red: 0.06, green: 0.06, blue: 0.11))
            if dropdownTerbuka {
                Color.black.opacity(0.45).ignoresSafeArea()
                    .onTapGesture { withAnimation { dropdownTerbuka = false } }
                kartuDropdown
                    .padding(.horizontal, 12).padding(.top, 104)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .background(Color(red: 0.06, green: 0.06, blue: 0.11).ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            store.tandaiDibuka(akunAktif); region.perbarui()
            SesiWeb.untuk(akunAktif).aktifTampil = true
            SesiWeb.untuk(akunAktif).koordinator?.bangunkanSesi(alasan: "buka-sesi")
        }
        .onChange(of: faseAplikasi) { fase in
            // Kembali ke aplikasi: sesi aktif dibangunkan+diprobe.
            if fase == .active {
                SesiWeb.untuk(akunAktif).koordinator?.bangunkanSesi(alasan: "kembali-ke-aplikasi")
            }
        }
        .onReceive(NotificationCenter.default.publisher(
            for: Notification.Name("ms.ujiGantiSesi"))) { notif in
            // Khusus uji simulator: ganti sesi terprogram.
            guard CatatUji.aktif,
                  let id = notif.object as? UUID,
                  let akun = store.akunList.first(where: { $0.id == id })
            else { return }
            gantiKe(akun)
        }
        .alert("Tambah Akun", isPresented: $tambah) {
            TextField("Nama akun", text: $namaBaru)
            TextField("Email (opsional)", text: $emailBaru)
            Button("Batal", role: .cancel) {}
            Button("Tambah") {
                if !namaBaru.trimmingCharacters(in: .whitespaces).isEmpty {
                    gantiKe(store.tambah(nama: namaBaru, email: emailBaru))
                    namaBaru = ""; emailBaru = ""
                }
            }
        }
        .sheet(item: $akunDiedit) { akun in
            LembarEditNamaAkun(akun: akun) { segar in
                // Header pill sesi aktif ikut nama baru.
                if let segar = segar, segar.id == akunAktif.id {
                    akunAktif = segar
                    _ = SesiWeb.untuk(segar)
                }
                akunDiedit = nil
            }
        }
    }
    func warnaStatus(_ s: String) -> Color {
        switch s {
        case "Menjawab di Talk", "Mengirim…", "Bekerja",
             "Menyambung ulang…": return .yellow
        case "Sesi habis", "Gagal", "Terputus",
             "Terputus (offline)": return .red
        case "Terhubung": return .green
        default: return .gray
        }
    }
    var kartuDropdown: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("GANTI SESI · \(store.akunList.count) akun")
                .font(.caption2.weight(.bold)).foregroundColor(.white.opacity(0.55))
                .padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 4)
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(store.akunList) { akun in
                      HStack(spacing: 2) {
                        Button {
                            withAnimation { dropdownTerbuka = false }
                            if akun.id != akunAktif.id {
                                gantiKe(akun)
                            }
                        } label: {
                            HStack(spacing: 11) {
                                ZStack(alignment: .bottomTrailing) {
                                    AvatarAkun(akun: akun, ukuran: 38)
                                    Circle().fill(warnaStatus(store.statusTampil(akun)))
                                        .frame(width: 10, height: 10)
                                        .overlay(Circle().stroke(Color(red: 0.10, green: 0.10, blue: 0.16), lineWidth: 2))
                                }
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(akun.nama).font(.subheadline.weight(.semibold)).foregroundColor(.white).lineLimit(1)
                                    if let sub = store.sublabelProfil(akun) {
                                        Text(sub).font(.caption2)
                                            .foregroundColor(.white.opacity(0.75))
                                            .lineLimit(1)
                                    }
                                    Text(akun.id == akunAktif.id ? "Aktif sekarang" : store.statusTampil(akun))
                                        .font(.caption).foregroundColor(.white.opacity(0.6)).lineLimit(1)
                                }
                                Spacer()
                                if akun.id == akunAktif.id {
                                    Image(systemName: "checkmark").font(.subheadline.weight(.bold)).foregroundColor(.green)
                                }
                            }
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(akun.id == akunAktif.id ? Color.white.opacity(0.09) : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                        // Edit nama langsung dari dropdown sesi.
                        Button {
                            withAnimation { dropdownTerbuka = false }
                            akunDiedit = akun
                        } label: {
                            Image(systemName: "pencil")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.white.opacity(0.85))
                                .frame(width: 36, height: 36)
                                .background(Color.white.opacity(0.08))
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Edit akun \(akun.nama), nama dan foto")
                        .padding(.trailing, 8)
                      }
                    }
                }
            }
            .frame(maxHeight: 320)
            Divider().background(Color.white.opacity(0.1)).padding(.horizontal, 12)
            Button {
                withAnimation { dropdownTerbuka = false }
                tambah = true
            } label: {
                HStack(spacing: 11) {
                    Image(systemName: "plus.circle.fill").font(.title3).foregroundColor(.white.opacity(0.85))
                        .frame(width: 38, height: 38)
                    Text("Tambah akun").font(.subheadline.weight(.semibold)).foregroundColor(.white)
                    Spacer()
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
            }
            .buttonStyle(.plain)
            .padding(.bottom, 6)
        }
        .background(Color(red: 0.10, green: 0.10, blue: 0.16).opacity(0.98))
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.white.opacity(0.12)))
        .shadow(color: .black.opacity(0.5), radius: 22, y: 10)
    }
}

/// Isi sesi satu akun (webview + banner unduhan). Dibuat ulang tiap ganti akun
/// lewat .id(akun.id) supaya sesi tidak tercampur.
struct SesiIsiView: View {
    @EnvironmentObject var store: AppStore
    let akun: Akun
    /// Hanya sesi depan yang boleh menampilkan sheet/dialog/kartu.
    var aktif: Bool = true
    @StateObject private var sesi: SesiWeb
    @State private var sudahLaporHabis = false
    init(akun: Akun, aktif: Bool = true) {
        self.akun = akun; self.aktif = aktif
        _sesi = StateObject(wrappedValue: SesiWeb.untuk(akun))
    }
    var body: some View {
        ZStack(alignment: .topTrailing) {
            WebAkunView(sesi: sesi)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .bottom) {
                    VStack(spacing: 8) {
                    if aktif && !sesi.pesanKoneksi.isEmpty {
                        HStack(spacing: 10) {
                            Image(systemName: sesi.pesanKoneksi.contains("terputus")
                                    ? "wifi.slash" : "arrow.triangle.2.circlepath")
                                .foregroundColor(sesi.pesanKoneksi.contains("terputus")
                                    ? .red : .yellow)
                            Text(sesi.pesanKoneksi).font(.footnote)
                                .foregroundColor(.white).lineLimit(2)
                            Spacer(minLength: 4)
                            Button { sesi.pesanKoneksi = "" } label: {
                                Image(systemName: "xmark").font(.caption.weight(.bold))
                                    .foregroundColor(.white.opacity(0.7))
                            }
                        }
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(Color.black.opacity(0.82))
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .padding(.horizontal, 12)
                    }
                    if !sesi.statusUnggahan.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 10) {
                                Image(systemName: sesi.unggahanGagal ? "xmark.circle.fill" : "arrow.up.circle.fill")
                                    .foregroundColor(sesi.unggahanGagal ? .red : .green)
                                Text(sesi.statusUnggahan).font(.footnote).foregroundColor(.white).lineLimit(4)
                                Spacer(minLength: 4)
                                if sesi.unggahanGagal {
                                    Button("Coba lagi") { sesi.koordinator?.cobaLagiUnggahan() }
                                        .font(.footnote.weight(.semibold))
                                }
                                Button { sesi.statusUnggahan = "" } label: {
                                    Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundColor(.white.opacity(0.7))
                                }
                            }
                            if sesi.progresUnggahan >= 0 && sesi.progresUnggahan < 100 {
                                ProgressView(value: sesi.progresUnggahan / 100).tint(.green)
                            }
                        }
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(Color.black.opacity(0.82))
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .padding(.horizontal, 12)
                    }
                    if !sesi.statusUnduhan.isEmpty {
                        HStack(spacing: 10) {
                            Image(systemName: sesi.statusUnduhan.hasPrefix("Gagal") ? "xmark.circle.fill" : "arrow.down.circle.fill")
                                .foregroundColor(sesi.statusUnduhan.hasPrefix("Gagal") ? .red : .green)
                            Text(sesi.statusUnduhan).font(.footnote).foregroundColor(.white).lineLimit(2)
                            Spacer(minLength: 4)
                            if sesi.berkasUnduhan != nil && sesi.statusUnduhan.hasPrefix("Unduhan selesai") {
                                Button("Buka/Bagikan") { sesi.tampilBagikan = true }
                                    .font(.footnote.weight(.semibold))
                            }
                            Button { sesi.statusUnduhan = "" } label: {
                                Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundColor(.white.opacity(0.7))
                            }
                        }
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(Color.black.opacity(0.82))
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .padding(.horizontal, 12)
                    }
                    }
                    .padding(.bottom, 10)
                }
                .sheet(isPresented: Binding(
                    get: { aktif && sesi.tampilBagikan },
                    set: { sesi.tampilBagikan = $0 })) {
                    if let b = sesi.berkasUnduhan { BagikanView(url: b) }
                }
            VStack(spacing: 0) {
                if sesi.memuat {
                    ProgressView(value: max(0.05, sesi.progresMuat)).tint(.green)
                        .background(Color.white.opacity(0.15))
                    HStack(spacing: 8) {
                        ProgressView().tint(.white).scaleEffect(0.7)
                        Text("Memuat sesi… kalau VPN lambat ini bisa lama, gambar dimuat bertahap dari cache")
                            .font(.caption).foregroundColor(.white.opacity(0.85)).lineLimit(2)
                        Spacer()
                    }
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(Color.black.opacity(0.72))
                }
                Spacer()
            }
        }
        .overlay {
            // Halaman luar putih/mentok (mis. OAuth Google di webview
            // tertanam): alasan jujur + pilihan, bukan putih diam.
            if aktif, let alasan = sesi.gagalHalaman {
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.title).foregroundColor(.yellow)
                    Text("Halaman belum tampil").font(.headline).foregroundColor(.white)
                    Text(alasan).font(.footnote).foregroundColor(.white.opacity(0.85))
                        .multilineTextAlignment(.center)
                    if !sesi.logNavigasi.isEmpty {
                        Text(sesi.logNavigasi.joined(separator: "\n"))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(.white.opacity(0.6))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if let url = sesi.urlOAuthTerakhir {
                        Button {
                            sesi.koordinator?.luncurkanLoginAman(url)
                        } label: {
                            Text("Login aman (disarankan)").font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity).padding(.vertical, 10)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    HStack(spacing: 10) {
                        Button("Coba lagi") {
                            sesi.gagalHalaman = nil
                            sesi.webView?.reload()
                        }
                        .buttonStyle(.bordered)
                        Button("Kembali ke Muse") {
                            sesi.gagalHalaman = nil
                            if let k = sesi.koordinator { k.kembaliKeMuse() }
                            else { sesi.webView?.load(permintaanRegion(sesi.urlMuseTerakhir ?? AppStore.urlMuse)) }
                        }
                        .buttonStyle(.bordered)
                        // Tutup kartu tanpa muat ulang: halaman di
                        // belakang yang sebenarnya sudah menjawab
                        // langsung terlihat lagi.
                        Button("Tutup") { sesi.gagalHalaman = nil }
                            .buttonStyle(.bordered)
                    }
                    .foregroundColor(.white)
                }
                .padding(20)
                .background(Color(red: 0.10, green: 0.10, blue: 0.16).opacity(0.97))
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.white.opacity(0.14)))
                .shadow(color: .black.opacity(0.5), radius: 22, y: 10)
                .padding(.horizontal, 24)
            }
        }
        .overlay(alignment: .topLeading) {
            // Halaman luar (tautan Threads, OAuth, dsb.) di webview
            // utama ATAU popup anak: tombol ini benar-benar kembali
            // ke sesi Muse (tutup popup / lompat riwayat / muat URL
            // Muse terakhir). Tampil selama host bukan muse.ai,
            // TIDAK bergantung riwayat bisa-kembali — popup tanpa
            // riwayat dulu membuat pengguna terkunci di halaman luar.
            if aktif && !sesi.hostSaatIni.isEmpty && !sesi.hostSaatIni.hasSuffix("muse.ai") {
                Button {
                    if let k = sesi.koordinator { k.kembaliKeMuse() }
                    else { sesi.webView?.load(permintaanRegion(sesi.urlMuseTerakhir ?? AppStore.urlMuse)) }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.left").font(.caption.weight(.bold))
                        Text("Kembali ke Muse").font(.footnote.weight(.semibold))
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background(Color.black.opacity(0.85)).clipShape(Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.35)))
                    .shadow(color: .black.opacity(0.45), radius: 8, y: 2)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .padding(.leading, 12).padding(.top, 10)
                .zIndex(10)
            }
        }
        .confirmationDialog("Tautan aplikasi luar",
                            isPresented: Binding(get: { aktif && sesi.tautanLuar != nil },
                                                 set: { if !$0 { sesi.tautanLuar = nil } }),
                            titleVisibility: .visible) {
            Button("Tetap di sesi ini", role: .cancel) { sesi.tautanLuar = nil }
            Button("Buka aplikasi iPhone") {
                if let u = sesi.tautanLuar { UIApplication.shared.open(u) }
                sesi.tautanLuar = nil
            }
        } message: {
            Text("Halaman meminta membuka aplikasi lain di iPhone (\(sesi.tautanLuar?.scheme ?? "")://). Menghubungkan Gmail/Google Kalender bisa selesai di dalam sesi ini tanpa keluar. Buka aplikasi iPhone hanya kalau memang Bos mau.")
        }
        .sheet(item: Binding(get: { aktif ? sesi.gambarDiketuk.map { GambarKirim(src: $0) } : nil },
                             set: { if $0 == nil { sesi.gambarDiketuk = nil } })) { g in
            PenampilGambar(src: g.src, akun: akun)
        }
        .onChange(of: sesi.sesiHabis) { habis in
            if habis && !sudahLaporHabis {
                sudahLaporHabis = true
                store.setStatusSesi(akun, "Sesi habis")
                NotifikasiLokal.bersama.kirim(judul: akun.nama, isi: "Sesi habis — buka untuk login ulang", akunId: akun.id)
            } else if !habis {
                store.setStatusSesi(akun, "Terhubung")
            }
        }
    }
}

struct TalkView: View {
    @EnvironmentObject var store: AppStore
    @State private var teks = ""
    /// Jumlah batch Talk yang sedang jalan (ikon jam pasir). Tidak ada
    /// antrean: pesan baru dan Coba lagi langsung jalan paralel walau
    /// batch sebelumnya masih menjawab.
    @State private var batchJalan = 0
    @State private var tanyaHapusRiwayat = false
    /// Mesin Talk yang sedang jalan, satu per akun (paralel @semua):
    /// dipegang sampai akunnya selesai, lalu dilepas.
    @State private var mesinAktif: [MesinTalk] = []
    var body: some View {
        NavigationStack {
            ZStack {
                LatarElegan()
                VStack(spacing: 10) {
                    ScrollViewReader { pembaca in
                        ScrollView {
                            LazyVStack(spacing: 10) {
                                ForEach(store.pesan) { p in gelembung(p).id(p.id) }
                            }.padding()
                        }
                        .scrollDismissesKeyboard(.interactively)
                        .onChange(of: store.pesan.count) { _ in
                            if let last = store.pesan.last { withAnimation { pembaca.scrollTo(last.id, anchor: .bottom) } }
                        }
                    }
                    HStack(spacing: 10) {
                        TextField("Tulis pesan… @semua atau @NamaAkun", text: $teks, axis: .vertical)
                            .lineLimit(1...4).padding(12)
                            .background(Color.white.opacity(0.09)).clipShape(RoundedRectangle(cornerRadius: 18))
                            .foregroundColor(.white)
                        Button { kirim() } label: {
                            Image(systemName: batchJalan > 0 ? "hourglass" : "paperplane.fill")
                                .foregroundColor(.white).frame(width: 46, height: 46)
                                .background(store.tema.gradien).clipShape(Circle())
                        }.disabled(teks.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }.padding(.horizontal).padding(.bottom, 8)
                }
            }
            .tombolSelesaiKeyboard()
            .navigationTitle("Talk / Grup")
            .navigationBarTitleDisplayMode(.inline)
            // Bilah judul buram (v1.0.18): penampilan global transparan
            // membuat teks gelembung yang tergulir menimpa judul
            // "Talk / Grup" (bukti video Bos). Di Talk bilahnya pekat.
            .toolbarBackground(Color(red: 0.05, green: 0.05, blue: 0.10), for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .destructive) { tanyaHapusRiwayat = true } label: {
                        Image(systemName: "trash")
                    }
                    .disabled(store.pesan.isEmpty)
                    .accessibilityLabel("Hapus Riwayat Talk")
                }
            }
            .confirmationDialog("Hapus seluruh riwayat Talk?",
                                isPresented: $tanyaHapusRiwayat, titleVisibility: .visible) {
                Button("Hapus Riwayat", role: .destructive) {
                    store.hapusRiwayatTalk()
                }
                Button("Batal", role: .cancel) {}
            } message: {
                Text("Semua gelembung Talk dihapus dari aplikasi ini. Percakapan di akun Muse tidak ikut terhapus.")
            }
        }
    }
    @ViewBuilder func gelembung(_ p: PesanTalk) -> some View {
        // Akun pemilik gelembung (per akunId, cadangan nama):
        // avatar foto profil Muse + sublabelnya ikut akun itu,
        // label utama tetap nama manual pengirim.
        let akunPesan = store.akunList.first(where: { $0.id == p.akunId })
            ?? store.akunList.first(where: { $0.nama == p.pengirim })
        HStack(alignment: .top, spacing: 8) {
            if p.dariSaya { Spacer(minLength: 40) }
            if !p.dariSaya {
                if let akunPesan = akunPesan {
                    AvatarAkun(akun: akunPesan, ukuran: 34)
                } else {
                    AvatarAkun(nama: p.pengirim, ukuran: 34)
                }
            }
            VStack(alignment: p.dariSaya ? .trailing : .leading, spacing: 4) {
                Text("\(p.pengirim) · \(p.status)").font(.caption2).foregroundColor(.white.opacity(0.55))
                if !p.dariSaya, let akunPesan = akunPesan,
                   let sub = store.sublabelProfil(akunPesan) {
                    Text(sub).font(.caption2).foregroundColor(.white.opacity(0.75))
                }
                Text(p.teks).foregroundColor(.white).padding(12)
                    .background(p.dariSaya ? AnyShapeStyle(store.tema.gradien) : AnyShapeStyle(Color.white.opacity(0.09)))
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                if p.status == "gagal", p.promptAsal != nil {
                    Button("Coba lagi") { cobaLagi(p) }
                        .font(.caption.weight(.semibold)).foregroundColor(.yellow)
                }
            }
            if !p.dariSaya { Spacer(minLength: 40) }
        }
    }
    func target() -> [Akun] {
        let t = teks.lowercased()
        if t.contains("@semua") || !t.contains("@") { return store.akunList }
        return store.akunList.filter { t.contains("@" + $0.nama.lowercased()) }
    }
    func kirim() {
        tutupKeyboard()
        let prompt = teks; let tujuan = target()
        guard !tujuan.isEmpty else { return }
        teks = ""
        store.tambahPesan(PesanTalk(pengirim: "Saya", teks: prompt, dariSaya: true))
        // Paralel, bukan antre/kunci: selagi balasan ditunggu pengguna
        // tetap bisa menulis + mengirim pesan berikut (langsung jalan
        // juga), menggulir, ganti tab/sesi. Gelembung SEMUA akun dibuat
        // di muka berstatus "mengirim": tidak ada akun yang diam
        // hilang; tiap akun berakhir selesai/gagal+alasan+Coba lagi.
        var ids: [UUID] = []
        for akun in tujuan {
            let id = UUID(); ids.append(id)
            store.pesan.append(PesanTalk(id: id, pengirim: akun.nama,
                teks: "Membangunkan sesi \(akun.nama)…", status: "mengirim",
                promptAsal: prompt, akunId: akun.id))
        }
        store.simpan()
        kirimParalel(tujuan, prompt: prompt, ids: ids)
    }
    func cobaLagi(_ p: PesanTalk) {
        guard let prompt = p.promptAsal,
              let akun = store.akunList.first(where: { $0.id == p.akunId })
                ?? store.akunList.first(where: { $0.nama == p.pengirim })
        else { return }
        store.perbaruiPesan(id: p.id, teks: "Membangunkan sesi \(akun.nama)…", status: "mengirim")
        kirimParalel([akun], prompt: prompt, ids: [p.id])
    }
    /// @semua PARALEL (v1.0.20): tiap akun mesin+webview+batas waktu
    /// sendiri, dimulai berjenjang 1,0 detik supaya muatan halaman
    /// tidak menghantam UI/memory sekaligus. Dulu berurutan: akun
    /// lambat/gagal menghabiskan 150 detiknya sendiri lalu akun
    /// berikut baru mulai — screenshot Bos "3 gagal, 1 mengirim,
    /// 1 mengantre". Sekarang semua benar-benar dikirim bersamaan,
    /// status jujur per gelembung, satu akun lambat tidak
    /// menggagalkan/menahan yang lain.
    func kirimParalel(_ tujuan: [Akun], prompt: String, ids: [UUID]) {
        var sisa = tujuan.count
        if sisa == 0 { return }
        batchJalan += 1
        for (indeks, akun) in tujuan.enumerated() {
            let id = ids[indeks]
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(indeks) * 1.0) {
                store.perbaruiPesan(id: id, teks: "Membangunkan sesi \(akun.nama)…", status: "mengirim")
                store.setStatusSesi(akun, "Menjawab di Talk")
                let mesin = MesinTalk()
                mesinAktif.append(mesin)
                mesin.kirim(akun: akun, prompt: prompt, progres: { sebagian in
                    DispatchQueue.main.async { store.perbaruiPesan(id: id, teks: sebagian, status: "menjawab") }
                }, status: { teksStatus in
                    // Status fase tampil di gelembung (status "menjawab"
                    // tidak ditulis ke disk, UI tidak terbebani).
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
                        mesinAktif.removeAll { $0 === mesin }
                        sisa -= 1
                        if sisa <= 0 { batchJalan = max(0, batchJalan - 1) }
                    }
                }
            }
        }
    }
}


struct GambarKirim: Identifiable { var id: String { String(src.prefix(200)) }; let src: String }

/// Penampil gambar ketuk: progres unduh, ulang kalau gagal, simpan/bagikan.
/// Gambar besar/blob ditangani; tidak pernah layar hitam tanpa status.
struct PenampilGambar: View {
    let src: String
    let akun: Akun
    @Environment(\.dismiss) private var tutup
    @State private var gambar: UIImage?
    @State private var progres: Double = 0
    @State private var status = "Mengunduh gambar…"
    @State private var gagal = false
    @State private var bagikan: BerkasKirim?
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let g = gambar {
                ScrollView([.horizontal, .vertical]) {
                    Image(uiImage: g).resizable().scaledToFit()
                        .frame(maxWidth: UIScreen.main.bounds.width)
                }
            } else {
                VStack(spacing: 14) {
                    if gagal {
                        Image(systemName: "photo.badge.exclamationmark").font(.largeTitle).foregroundColor(.yellow)
                    } else {
                        ProgressView(value: progres).tint(.green).frame(width: 220)
                    }
                    Text(status).font(.subheadline).foregroundColor(.white.opacity(0.85))
                        .multilineTextAlignment(.center).padding(.horizontal)
                    if gagal {
                        Button("Coba Lagi") { unduh() }.buttonStyle(.borderedProminent)
                    }
                }
            }
            VStack {
                HStack {
                    Button { tutup() } label: {
                        Image(systemName: "xmark").foregroundColor(.white)
                            .frame(width: 36, height: 36).background(Color.white.opacity(0.15)).clipShape(Circle())
                    }
                    Spacer()
                    if gambar != nil {
                        Button { simpanBagikan() } label: {
                            Label("Simpan/Bagikan", systemImage: "square.and.arrow.up")
                                .font(.subheadline.weight(.semibold)).foregroundColor(.white)
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .background(Color.white.opacity(0.15)).clipShape(Capsule())
                        }
                    }
                }.padding()
                Spacer()
            }
        }
        .onAppear { unduh() }
        .sheet(item: $bagikan) { b in BagikanView(url: b.url) }
    }
    func simpanBagikan() {
        guard let g = gambar, let data = g.jpegData(compressionQuality: 0.92) else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("gambar-\(Int(Date().timeIntervalSince1970)).jpg")
        try? data.write(to: url); bagikan = BerkasKirim(url: url)
    }
    func unduh() {
        gagal = false; progres = 0.05; status = "Mengunduh gambar…"
        if src.hasPrefix("data:") {
            if let koma = src.firstIndex(of: ","),
               let data = Data(base64Encoded: String(src[src.index(after: koma)...])),
               let g = UIImage(data: data) {
                gambar = g; progres = 1; status = ""
            } else { gagal = true; status = "Gambar data tidak terbaca" }
            return
        }
        guard let url = URL(string: src) else { gagal = true; status = "Tautan gambar tidak valid"; return }
        // Cookie sesi akun ikut supaya gambar terlindungi login tetap terbuka.
        WKWebsiteDataStore(forIdentifier: akun.id).httpCookieStore.getAllCookies { cookies in
            var req = URLRequest(url: url); req.timeoutInterval = 60
            let relevan = cookies.filter { c in (url.host ?? "").hasSuffix(c.domain.hasPrefix(".") ? String(c.domain.dropFirst()) : c.domain) }
            if !relevan.isEmpty {
                req.setValue(relevan.map { "\($0.name)=\($0.value)" }.joined(separator: "; "), forHTTPHeaderField: "Cookie")
            }
            let tugas = URLSession.shared.downloadTask(with: req) { tmp, _, err in
                DispatchQueue.main.async {
                    if let tmp = tmp, err == nil, let data = try? Data(contentsOf: tmp), let g = UIImage(data: data) {
                        gambar = g; progres = 1; status = ""
                    } else {
                        gagal = true
                        status = "Gagal mengunduh gambar: \(err?.localizedDescription ?? "jaringan/VPN lambat")"
                    }
                }
            }
            tugas.resume()
            // Progres kasar dari byte diterima (tanpa delegate terpisah).
            Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { t in
                if gambar != nil || gagal { t.invalidate(); return }
                let terima = tugas.countOfBytesReceived
                let total = tugas.countOfBytesExpectedToReceive
                if total > 0 { progres = min(0.98, Double(terima) / Double(total)) }
                else if terima > 0 { status = "Mengunduh gambar… \(terima / 1024) KB" }
            }
        }
    }
}
