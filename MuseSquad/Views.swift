import SwiftUI
import WebKit
import UniformTypeIdentifiers
import LocalAuthentication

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
struct AvatarAkun: View {
    @EnvironmentObject var store: AppStore
    let nama: String; var ukuran: CGFloat = 44
    var body: some View {
        Circle().fill(store.tema.gradien).frame(width: ukuran, height: ukuran)
            .overlay(Text(String(nama.prefix(1)).uppercased()).font(.system(size: ukuran * 0.42, weight: .bold)).foregroundColor(.white))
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
            Button { region.perbarui() } label: {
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
    var body: some View {
        NavigationStack {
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
                            NavigationLink { SesiAkunView(akun: akun) } label: {
                                Kartu {
                                    HStack(spacing: 14) {
                                        AvatarAkun(nama: akun.nama)
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(akun.nama).font(.headline).foregroundColor(.white)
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
                                Button(role: .destructive) { store.hapus(akun) } label: { Label("Hapus akun", systemImage: "trash") }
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
        }
    }
}

struct SesiAkunView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var region: RegionOtomatis
    @Environment(\.dismiss) private var tutup
    let akun: Akun
    @StateObject private var sesi: SesiWeb
    init(akun: Akun) { self.akun = akun; _sesi = StateObject(wrappedValue: SesiWeb(akun)) }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button { tutup() } label: {
                    Image(systemName: "chevron.left").font(.system(size: 16, weight: .semibold)).foregroundColor(.white)
                        .frame(width: 34, height: 34).background(Color.white.opacity(0.08)).clipShape(Circle())
                }
                AvatarAkun(nama: akun.nama, ukuran: 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text(akun.nama).font(.system(size: 16, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                    Text("\(region.kodeNegara) \(region.negara) · \(region.zonaWaktu) · \(region.bahasa)")
                        .font(.system(size: 11)).foregroundColor(.white.opacity(0.6)).lineLimit(1)
                }
                Spacer(minLength: 4)
                if sesi.memuat { ProgressView().tint(.white).scaleEffect(0.8) }
                Button { sesi.webView?.reload() } label: {
                    Image(systemName: "arrow.clockwise").font(.system(size: 14, weight: .semibold)).foregroundColor(.white.opacity(0.85))
                        .frame(width: 34, height: 34).background(Color.white.opacity(0.08)).clipShape(Circle())
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Color(red: 0.06, green: 0.06, blue: 0.11))
            .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.5) }
            WebAkunView(sesi: sesi)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .bottom) {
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
                        .padding(.horizontal, 12).padding(.bottom, 10)
                    }
                }
                .sheet(isPresented: $sesi.tampilBagikan) {
                    if let b = sesi.berkasUnduhan { BagikanView(url: b) }
                }
        }
        .background(Color(red: 0.06, green: 0.06, blue: 0.11).ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { store.tandaiDibuka(akun); region.perbarui() }
    }
}

struct TalkView: View {
    @EnvironmentObject var store: AppStore
    @State private var teks = ""
    @State private var mengirim = false
    private let mesin = MesinTalk()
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
                            Image(systemName: mengirim ? "hourglass" : "paperplane.fill")
                                .foregroundColor(.white).frame(width: 46, height: 46)
                                .background(store.tema.gradien).clipShape(Circle())
                        }.disabled(mengirim || teks.isEmpty)
                    }.padding(.horizontal).padding(.bottom, 8)
                }
            }
            .tombolSelesaiKeyboard()
            .navigationTitle("Talk / Grup")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
    @ViewBuilder func gelembung(_ p: PesanTalk) -> some View {
        HStack(alignment: .top, spacing: 8) {
            if p.dariSaya { Spacer(minLength: 40) }
            if !p.dariSaya { AvatarAkun(nama: p.pengirim, ukuran: 34) }
            VStack(alignment: p.dariSaya ? .trailing : .leading, spacing: 4) {
                Text("\(p.pengirim) · \(p.status)").font(.caption2).foregroundColor(.white.opacity(0.55))
                Text(p.teks).foregroundColor(.white).padding(12)
                    .background(p.dariSaya ? AnyShapeStyle(store.tema.gradien) : AnyShapeStyle(Color.white.opacity(0.09)))
                    .clipShape(RoundedRectangle(cornerRadius: 18))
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
        teks = ""; mengirim = true
        store.tambahPesan(PesanTalk(pengirim: "Saya", teks: prompt, dariSaya: true))
        kirimBerurutan(tujuan, prompt: prompt, indeks: 0)
    }
    func kirimBerurutan(_ tujuan: [Akun], prompt: String, indeks: Int) {
        if indeks >= tujuan.count { mengirim = false; return }
        let akun = tujuan[indeks]
        let id = UUID()
        store.pesan.append(PesanTalk(id: id, pengirim: akun.nama, teks: "Mengirim…", status: "mengirim"))
        store.simpan()
        mesin.kirim(akun: akun, prompt: prompt, progres: { sebagian in
            DispatchQueue.main.async { store.perbaruiPesan(id: id, teks: sebagian, status: "menjawab") }
        }) { hasil in
            DispatchQueue.main.async {
                switch hasil {
                case .success(let t): store.perbaruiPesan(id: id, teks: t, status: "selesai")
                case .failure(let e): store.perbaruiPesan(id: id, teks: "Gagal: \(e.localizedDescription)", status: "gagal")
                }
                kirimBerurutan(tujuan, prompt: prompt, indeks: indeks + 1)
            }
        }
    }
}
