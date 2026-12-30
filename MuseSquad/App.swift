import SwiftUI
import LocalAuthentication
import UIKit
import WebKit


// Keyboard selalu bisa diturunkan: ketuk di luar kolom, tombol Selesai,
// gulir layar, dan sesudah aksi simpan/kirim.
func tutupKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}
final class PenutupKeyboard: NSObject, UIGestureRecognizerDelegate {
    static let bersama = PenutupKeyboard()
    private weak var jendela: UIWindow?
    func pasang() {
        DispatchQueue.main.async {
            guard let w = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene }).flatMap({ $0.windows })
                .first(where: { $0.isKeyWindow }) ?? UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene }).flatMap({ $0.windows }).first,
                  self.jendela !== w else { return }
            self.jendela = w
            let ketuk = UITapGestureRecognizer(target: self, action: #selector(self.ketukDiLuar))
            ketuk.cancelsTouchesInView = false
            ketuk.delegate = self
            w.addGestureRecognizer(ketuk)
        }
    }
    @objc private func ketukDiLuar() { tutupKeyboard() }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        var v = touch.view
        while let kini = v {
            // Jangan ganggu ketukan di kolom isian dan di halaman web sesi.
            if kini is UITextField || kini is UITextView || kini is WKWebView { return false }
            v = kini.superview
        }
        return true
    }
}
extension View {
    func tombolSelesaiKeyboard() -> some View {
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Selesai") { tutupKeyboard() }
            }
        }
        .onAppear { PenutupKeyboard.bersama.pasang() }
    }
}

@main
struct MuseSquadApp: App {
    @StateObject private var store = AppStore()
    @StateObject private var region = RegionOtomatis()
    @State private var tabDipilih = 0
    @State private var tampilTutorialSign = false
    @Environment(\.scenePhase) private var faseAplikasi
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
            if ProcessInfo.processInfo.arguments.contains("-ujiFotoUpload") {
                UjiFotoUploadView()
            } else if ProcessInfo.processInfo.arguments.contains("-ujiTalk") {
                UjiTalkView()
            } else if ProcessInfo.processInfo.arguments.contains("-ujiGantiSesi") {
                UjiGantiSesiView()
            } else if CatatUji.aktif {
                UjiOAuthView()
            } else if store.terkunci {
                KunciView().environmentObject(store)
            } else {
                TabView(selection: $tabDipilih) {
                    AkunView().tabItem { Label("Akun", systemImage: "person.3.fill") }.tag(0)
                    TalkView().tabItem { Label("Talk", systemImage: "bubble.left.and.bubble.right.fill") }.tag(1)
                    LainnyaView().tabItem { Label("Lainnya", systemImage: "square.grid.2x2.fill") }.tag(2)
                }
                .environmentObject(store).environmentObject(region)
                .tint(Color(red: 0.55, green: 0.45, blue: 1.0))
                .preferredColorScheme(.dark)
                .onAppear {
                    NotifikasiLokal.bersama.mintaIzin()
                    PengingatSign.catatDanJadwalkan()
                }
                .sheet(isPresented: $tampilTutorialSign) { TutorialSignView() }
                .onReceive(NotificationCenter.default.publisher(for: PengingatSign.namaBukaTutorial)) { _ in
                    tampilTutorialSign = true
                }
                .onReceive(NotificationCenter.default.publisher(for: NotifikasiLokal.namaBukaAkun)) { _ in
                    tabDipilih = 0
                }
                .onChange(of: faseAplikasi) { fase in
                    if fase == .active {
                        NotifikasiLokal.bersama.bersihkanBadge()
                        PengingatSign.catatDanJadwalkan()
                    }
                }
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
                    tutupKeyboard()
                    if pin == UserDefaults.standard.string(forKey: "ms.pin") { store.terkunci = false }
                    else { pesan = "PIN salah" }
                }.buttonStyle(.borderedProminent)
                Button("Buka dengan Face ID / Touch ID") { biometrik() }.buttonStyle(.bordered)
                if !pesan.isEmpty { Text(pesan).foregroundColor(.yellow) }
            }.padding()
        }
        .preferredColorScheme(.dark)
        .tombolSelesaiKeyboard()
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


/// Layar uji OAuth khusus simulator (argumen -ujiOAuth <mode>):
/// mereproduksi tiga jalur hubungkan Gmail — navigasi langsung ke
/// accounts.google.com, redirect server ke Google, dan popup
/// window.open — memakai sesi webview + cegatan yang sama persis
/// dengan sesi akun asli, supaya screenshot simulator membuktikan
/// lembar login aman tampil, bukan layar putih.
struct UjiOAuthView: View {
    @StateObject private var sesi = SesiWeb(Akun(nama: "UjiOAuth"))
    var mode: String {
        let a = ProcessInfo.processInfo.arguments
        if let i = a.firstIndex(of: "-ujiOAuth"), i + 1 < a.count { return a[i + 1] }
        return "langsung"
    }
    static let urlGoogle = URL(string: "https://accounts.google.com/o/oauth2/v2/auth?client_id=uji.apps.googleusercontent.com&redirect_uri=https://muse.ai/callback&response_type=code&scope=https://www.googleapis.com/auth/gmail.readonly&state=uji")!

    /// Muat halaman lokal uji dengan percobaan ulang: navigasi muse.ai
    /// awal bisa menimpa loadHTMLString (race terbukti di log), jadi
    /// periksa penanda halaman dan muat ulang sampai benar-benar tampil.
    func muatLokalUji(_ wv: WKWebView, html: String, base: URL, penanda: String,
                      sisa: Int = 8, selesai: @escaping () -> Void) {
        wv.stopLoading()
        wv.loadHTMLString(html, baseURL: base)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            wv.evaluateJavaScript("(document.body?document.body.innerText:'')") { hasil, _ in
                if ((hasil as? String) ?? "").contains(penanda) {
                    CatatUji.tulis("uji halaman lokal tampil penanda=\(penanda)")
                    selesai()
                } else if sisa > 0 {
                    CatatUji.tulis("uji halaman lokal belum tampil, muat ulang sisa=\(sisa)")
                    muatLokalUji(wv, html: html, base: base, penanda: penanda, sisa: sisa - 1, selesai: selesai)
                } else {
                    CatatUji.tulis("uji halaman lokal GAGAL tampil penanda=\(penanda)")
                    selesai()
                }
            }
        }
    }
    var body: some View {
        ZStack(alignment: .top) {
            WebAkunView(sesi: sesi).frame(maxWidth: .infinity, maxHeight: .infinity)
            Text("UJI OAUTH mode=\(mode) gagal=\(sesi.gagalHalaman ?? "-")")
                .font(.caption2).foregroundColor(.yellow)
                .padding(6).background(Color.black.opacity(0.8))
        }
        .onAppear {
            CatatUji.tulis("uji mulai mode=\(mode)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
                guard let wv = sesi.webView else { CatatUji.tulis("webview nil"); return }
                switch mode {
                case "redirect":
                    // Server lokal runner membalas 302 ke Google, meniru
                    // redirect server muse.ai -> accounts.google.com.
                    wv.load(URLRequest(url: URL(string: "http://127.0.0.1:8765/redirect")!))
                case "popup-blank":
                    // Alur connect asli yang diduga: window.open about:blank
                    // lalu JS mengisi location ke Google + postMessage.
                    wv.stopLoading()
                    wv.loadHTMLString("<html><body style='background:#111;color:#fff'><h1>Halaman connect</h1><script>var p=window.open('about:blank','_blank');setTimeout(function(){if(p){p.location='\(Self.urlGoogle.absoluteString)'}else{document.body.innerHTML+='<p>POPUP NULL</p>'}},800)</script></body></html>",
                                      baseURL: URL(string: "https://muse.ai/"))
                case "akun-asli":
                    // Login akun uji muse14 (OTP dari inbox tmail, tidak
                    // dicetak) lalu ketuk kartu Hubungkan Gmail asli.
                    UjiAkunAsli.jalankan(wv)
                case "notifikasi":
                    // Bukti notifikasi: izin + uji terjadwal + deteksi
                    // balasan sesi langsung (polling native + penjaga
                    // latar) pada halaman lokal berisi prompt+balasan.
                    NotifikasiLokal.bersama.mintaIzin { ok in
                        CatatUji.tulis("uji notifikasi izin ok=\(ok)")
                        NotifikasiLokal.bersama.statusRinci { teks, _ in
                            CatatUji.tulis("uji notifikasi status: \(teks)")
                        }
                    }
                    NotifikasiLokal.bersama.kirim(judul: "UjiOAuth",
                        isi: "Banner uji notifikasi — tahan untuk Balas",
                        akunId: sesi.akun.id, jedaDetik: 6)
                    muatLokalUji(wv,
                        html: "<html><body style='background:#111;color:#fff'><main><p>halo uji notifikasi</p><p>Siap Bos, ini balasan uji yang cukup panjang untuk terdeteksi stabil oleh pemantau native.</p></main></body></html>",
                        base: URL(string: "https://muse.ai/")!, penanda: "halo uji notifikasi") {
                        sesi.koordinator?.mulaiPantauBalasan(prompt: "halo uji notifikasi")
                    }
                case "unggahan":
                    // Bukti unggahan: halaman lokal dgn input file,
                    // berkas 600 KB disuntik berpotongan, halaman
                    // mengunggah FormData ke server lokal runner.
                    muatLokalUji(wv,
                        html: "<html><body style='background:#111;color:#fff'><h1>Uji unggahan</h1><input type=file id=f><p id=st>menunggu</p><script>document.getElementById('f').addEventListener('change',function(e){var berkas=e.target.files[0];document.getElementById('st').textContent='berkas:'+berkas.name+':'+berkas.size;var fd=new FormData();fd.append('file',berkas);fetch('/upload',{method:'POST',body:fd}).then(function(r){document.getElementById('st').textContent+=' upload-http:'+r.status;});});</script></body></html>",
                        base: URL(string: "http://127.0.0.1:8765/")!, penanda: "Uji unggahan") {
                        let data = Data(repeating: 65, count: 600 * 1024)
                        sesi.koordinator?.suntikBerkas(nama: "uji-unggahan.txt", tipe: "text/plain", data: data)
                    }
                case "connect-asli":
                    wv.load(URLRequest(url: URL(string: "https://muse.ai/")!))
                case "popup":
                    wv.stopLoading()
                    wv.loadHTMLString("<html><body style='background:#111;color:#fff'><h1>Halaman connect contoh</h1><script>setTimeout(function(){window.open('\(Self.urlGoogle.absoluteString)','_blank')},800)</script></body></html>",
                                      baseURL: nil)
                default:
                    wv.load(URLRequest(url: Self.urlGoogle))
                }
                CatatUji.tulis("uji navigasi dipicu mode=\(mode)")
            }
        }
    }
}

/// Otomasi uji akun asli di simulator: login muse14@kosanta.web.id
/// (OTP dibaca dari inbox tmail, TIDAK pernah dicatat), lalu ketuk
/// elemen Gmail/Hubungkan di halaman Muse asli dan catat navigasinya.
enum UjiAkunAsli {
    static func jalankan(_ wv: WKWebView) {
        let mulai = Date().timeIntervalSince1970
        CatatUji.tulis("akun-asli mulai")
        func js(_ kode: String, _ selesai: ((Any?) -> Void)? = nil) {
            wv.evaluateJavaScript(kode) { hasil, _ in selesai?(hasil) }
        }
        // 1) Isi email + Lanjut (React native setter), diulang karena
        // halaman bisa selesai dimuat sesudah isian pertama terhapus.
        for jedaEmail in [0.0, 3.0, 6.0, 10.0] {
          DispatchQueue.main.asyncAfter(deadline: .now() + jedaEmail) {
        js("""
        (function(){var i=document.querySelector('input[type=email],input[placeholder*=mail i],input[placeholder*=ponsel i],input[type=text]');
        if(!i)return 'input-tidak-ada'; if(i.value){var b2=[...document.querySelectorAll('button')].find(x=>/lanjut|continue/i.test(x.innerText));
        if(b2 && !/kode|verifikasi/i.test(document.body.innerText)){b2.click();return 'klik-lanjut-ulang'} return 'sudah-terisi'}
        var set=Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype,'value').set;
        set.call(i,'muse14@kosanta.web.id');
        i.dispatchEvent(new Event('input',{bubbles:true}));i.dispatchEvent(new Event('change',{bubbles:true}));
        var b=[...document.querySelectorAll('button')].find(x=>/lanjut|continue/i.test(x.innerText));
        if(b){b.click();return 'email-terkirim'} return 'tombol-tidak-ada'})()
        """) { CatatUji.tulis("akun-asli email: \($0 ?? "-")") }
          }
        }
        // 2) Poll inbox tmail untuk OTP terbaru sesudah mulai.
        func poll(_ sisa: Int) {
            guard sisa > 0 else { CatatUji.tulis("akun-asli OTP tidak datang"); return }
            let url = URL(string: "https://tmail.kosanta.web.id/api/mailbox/muse14%40kosanta.web.id/api/inbox")!
            URLSession.shared.dataTask(with: url) { data, _, _ in
                var kode: String?
                if let data, let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
                    let baru = arr.filter { (($0["time"] as? NSNumber)?.doubleValue ?? 0) > mulai - 5 }
                        .sorted { (($0["time"] as? NSNumber)?.doubleValue ?? 0) > (($1["time"] as? NSNumber)?.doubleValue ?? 0) }
                    for m in baru {
                        if let c = m["code"] as? String, c.count >= 4 { kode = c; break }
                        if let b = m["body"] as? String,
                           let r = b.range(of: "\\b\\d{6}\\b", options: .regularExpression) {
                            kode = String(b[r]); break
                        }
                    }
                }
                DispatchQueue.main.async {
                    guard let kode else {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { poll(sisa - 1) }
                        return
                    }
                    CatatUji.tulis("akun-asli OTP diterima (tidak dicetak)")
                    // 3) Isi OTP: kotak per digit atau satu kolom.
                    js("""
                    (function(){var kode='\(kode)';
                    var inputs=[...document.querySelectorAll('input')].filter(i=>i.offsetParent!==null);
                    var set=Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype,'value').set;
                    if(inputs.length>=kode.length && inputs.every(i=>(i.maxLength||99)<=2)){
                      inputs.slice(0,kode.length).forEach((i,idx)=>{set.call(i,kode[idx]);
                        i.dispatchEvent(new Event('input',{bubbles:true}));});
                    } else if(inputs.length){
                      set.call(inputs[0],kode);
                      inputs[0].dispatchEvent(new Event('input',{bubbles:true}));
                    } else return 'otp-input-tidak-ada';
                    var b=[...document.querySelectorAll('button')].find(x=>/verifikasi|lanjut|masuk|verify|continue/i.test(x.innerText));
                    if(b)b.click();
                    return 'otp-terisi inputs='+inputs.length})()
                    """) { CatatUji.tulis("akun-asli otp: \($0 ?? "-")") }
                    // 4) Tunggu masuk, catat halaman, ketuk Gmail/Hubungkan.
                    for jeda in [12.0, 22.0, 34.0, 48.0, 64.0, 82.0, 100.0] {
                        DispatchQueue.main.asyncAfter(deadline: .now() + jeda) {
                            js("[...document.querySelectorAll('button,a,[role=button]')].map(e=>((e.getAttribute('aria-label')||'')+'|'+(e.innerText||'').trim().slice(0,40))).filter(x=>x.length>1).slice(0,40).join(' ;; ')") {
                                CatatUji.tulis("akun-asli tombol: \(String(describing: $0 ?? "-").prefix(600))")
                            }
                            js("(document.body?document.body.innerText:'').slice(0,300).replace(/\\s+/g,' ')") {
                                CatatUji.tulis("akun-asli halaman: \(String(describing: $0 ?? "-").prefix(220))")
                            }
                            js("""
                            (function(){var els=[...document.querySelectorAll('button,a,[role=button]')];
                            var g=els.find(e=>/^(hubungkan|connect)$/i.test((e.innerText||'').trim())) || (!window.__ujiPengaturan && els.find(e=>/^(pengaturan|settings)$/i.test((e.getAttribute('aria-label')||'').trim()))) || els.find(e=>/^gmail$/i.test((e.innerText||'').trim())) ||
                                  els.find(e=>/jelajahi semua|explore all/i.test(e.innerText||'')) ||
                                  els.find(e=>/hubungkan aplikasi|connect.*app/i.test(e.innerText||'') && (e.innerText||'').length<120) ||
                                  els.find(e=>/^(pengaturan|settings)$/i.test((e.innerText||'').trim())) ||
                                  [...document.querySelectorAll('div,li,span')].find(e=>/^(pengaturan|settings)$/i.test((e.innerText||'').trim()) && e.children.length===0) ||
                                  [...document.querySelectorAll('div,span,button')].find(e=>/hubungkan untuk melihat konektor/i.test(e.innerText||'') && e.children.length===0) ||
                                  els.find(e=>/konektor|connector|hubungkan/i.test((e.innerText||'')+' '+(e.getAttribute('aria-label')||'')) && (e.innerText||'').length<120) ||
                                  document.querySelector('button[aria-label*=obrolan i],button[aria-label*=menu i]');
                            if(g && /^gmail$/i.test((g.innerText||'').trim())){
                              var row=g; for(var k=0;k<6&&row;k++){var hb=[...(row.querySelectorAll?row.querySelectorAll('button,a,[role=button]'):[])].find(e=>/hubungkan|connect/i.test(e.innerText||''));
                                if(hb){hb.click();return 'klik-hubungkan-gmail'} row=row.parentElement;}
                              g.click();return 'klik-label-gmail'}
                            if(g){if(/pengaturan|settings/i.test(g.getAttribute('aria-label')||''))window.__ujiPengaturan=1;g.click();return 'klik: '+g.tagName+'|'+(g.getAttribute('aria-label')||'')+'|'+(g.innerText||'').slice(0,80)}
                            return 'gmail-tidak-ditemukan'})()
                            """) { CatatUji.tulis("akun-asli \($0 ?? "-")") }
                        }
                    }
                }
            }.resume()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { poll(24) }
    }
}


/// Layar uji ganti sesi khusus simulator (argumen -ujiGantiSesi):
/// dua sesi lokal (server runner 127.0.0.1:8765) dibuka bergantian
/// lewat SesiAkunView asli. Bukti terprogram di log:
/// 1) sesi latar tetap visible + timer jalan selagi sesi lain aktif,
/// 2) ketikan utuh sesudah kembali,
/// 3) sesi terputus tanpa draf disambung ulang lembut otomatis
///    (muatan ke-2 sehat) tanpa refresh manual,
/// 4) sesi terputus DENGAN ketikan tidak dimuat ulang paksa +
///    pesan "ketikanmu aman".
struct UjiGantiSesiView: View {
    @StateObject private var storeUji: AppStore
    @StateObject private var regionUji = RegionOtomatis()
    private let akunA: Akun
    private let akunB: Akun
    init() {
        let store = AppStore()
        store.akunList = []
        store.terkunci = false
        let a = store.tambah(nama: "UjiA")
        let b = store.tambah(nama: "UjiB")
        akunA = a; akunB = b
        SesiWeb.urlAwalUji[a.id] = URL(string: "http://127.0.0.1:8765/uji-a")!
        SesiWeb.urlAwalUji[b.id] = URL(string: "http://127.0.0.1:8765/uji-b")!
        _storeUji = StateObject(wrappedValue: store)
    }
    @State private var tampilSesi = true
    var body: some View {
        Group {
            if tampilSesi {
                SesiAkunView(akunAwal: akunA)
            } else {
                VStack { Text("Layar lain (sesi ditinggal)") }
            }
        }
            .environmentObject(storeUji)
            .environmentObject(regionUji)
            .preferredColorScheme(.dark)
            .onAppear { jalankanUji() }
    }
    private func js(_ akun: Akun, _ kode: String, _ selesai: @escaping (String) -> Void) {
        guard let wv = SesiWeb.untuk(akun).webView else { selesai(""); return }
        wv.evaluateJavaScript(kode) { hasil, _ in
            selesai((hasil as? String) ?? "\(hasil ?? "")")
        }
    }
    private func ganti(_ akun: Akun) {
        NotificationCenter.default.post(
            name: Notification.Name("ms.ujiGantiSesi"), object: akun.id)
    }
    private func jalankanUji() {
        CatatUji.tulis("UJI-GANTI mulai")
        // t+8: A termuat, isi ketikan, catat tick.
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
            self.js(self.akunA, """
            (function(){var ta=document.querySelector('textarea');
            if(ta){ta.value='ketikan uji jangan hilang';
            ta.dispatchEvent(new Event('input',{bubbles:true}));}
            return 'tick='+(window.__tick||0)+' muatan='+(window.__muatan||0);})()
            """) { CatatUji.tulis("UJI-GANTI A awal \($0)") }
        }
        // t+9: ganti ke B (A jadi latar; B termuat terputus).
        DispatchQueue.main.asyncAfter(deadline: .now() + 9) {
            CatatUji.tulis("UJI-GANTI ganti ke B")
            self.ganti(self.akunB)
        }
        // t+14 dan t+18: A di latar harus visible + tick maju.
        var tickLatar1 = -1
        DispatchQueue.main.asyncAfter(deadline: .now() + 14) {
            self.js(self.akunA,
                "'vis='+document.visibilityState+' tick='+(window.__tick||0)") { hasil in
                CatatUji.tulis("UJI-GANTI A latar1 \(hasil)")
                if let r = hasil.range(of: "tick=") {
                    tickLatar1 = Int(hasil[r.upperBound...]) ?? -1
                }
                if hasil.contains("vis=visible") {
                    CatatUji.tulis("UJI-GANTI PASS sesi-latar-visible")
                } else {
                    CatatUji.tulis("UJI-GANTI FAIL sesi-latar-visible \(hasil)")
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 18) {
            self.js(self.akunA, "'tick='+(window.__tick||0)") { hasil in
                let tick2 = Int(hasil.replacingOccurrences(of: "tick=", with: "")) ?? -1
                CatatUji.tulis("UJI-GANTI A latar2 tick=\(tick2) sebelumnya=\(tickLatar1)")
                if tickLatar1 >= 0 && tick2 > tickLatar1 {
                    CatatUji.tulis("UJI-GANTI PASS timer-latar-jalan")
                } else {
                    CatatUji.tulis("UJI-GANTI FAIL timer-latar-jalan")
                }
            }
        }
        // t+19: kembali ke A; t+21 ketikan harus utuh.
        DispatchQueue.main.asyncAfter(deadline: .now() + 19) {
            CatatUji.tulis("UJI-GANTI kembali ke A")
            self.ganti(self.akunA)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 21) {
            self.js(self.akunA,
                "(document.querySelector('textarea')||{}).value||''") { hasil in
                if hasil.contains("ketikan uji jangan hilang") {
                    CatatUji.tulis("UJI-GANTI PASS ketikan-utuh")
                } else {
                    CatatUji.tulis("UJI-GANTI FAIL ketikan-utuh [\(hasil)]")
                }
            }
            // B harus sudah disambung ulang lembut otomatis
            // (muatan ke-2 sehat) selagi di latar.
            self.js(self.akunB,
                "'muatan='+(window.__muatan||0)+' teks='+(document.body?document.body.innerText.slice(0,80):'')") { hasil in
                CatatUji.tulis("UJI-GANTI B \(hasil)")
                if hasil.contains("muatan=2") && hasil.contains("sehat") {
                    CatatUji.tulis("UJI-GANTI PASS sambung-lembut-otomatis")
                } else {
                    CatatUji.tulis("UJI-GANTI FAIL sambung-lembut-otomatis")
                }
            }
        }
        // t+22: A dibuat terputus DENGAN ketikan -> tidak boleh
        // dimuat ulang paksa; pesan ketikan aman harus tampil.
        DispatchQueue.main.asyncAfter(deadline: .now() + 22) {
            self.js(self.akunA, """
            (function(){var d=document.createElement('div');
            d.textContent='Tidak terhubung';document.body.appendChild(d);
            return 'muatan='+(window.__muatan||0);})()
            """) { CatatUji.tulis("UJI-GANTI A dibuat terputus \($0)") }
            SesiWeb.untuk(self.akunA).koordinator?.bangunkanSesi(alasan: "uji-tahan-draf")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) {
            self.js(self.akunA,
                "'muatan='+(window.__muatan||0)+' draf='+((document.querySelector('textarea')||{}).value||'')") { hasil in
                let pesan = SesiWeb.untuk(self.akunA).pesanKoneksi
                CatatUji.tulis("UJI-GANTI A tahan \(hasil) pesan=[\(pesan)]")
                if hasil.contains("muatan=1")
                    && hasil.contains("ketikan uji jangan hilang")
                    && pesan.contains("ketikanmu aman") {
                    CatatUji.tulis("UJI-GANTI PASS tahan-draf-tidak-reload")
                } else {
                    CatatUji.tulis("UJI-GANTI FAIL tahan-draf-tidak-reload")
                }
                // Tinggalkan layar sesi (dismantle): webview harus tetap
                // hidup menempel di jendela, tick jalan, kembali tanpa
                // reload (muatan tetap) + ketikan utuh.
                var tickTinggal = -1
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    self.tampilSesi = false
                    CatatUji.tulis("UJI-GANTI tinggalkan layar sesi")
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                    self.js(self.akunA, "'tick='+(window.__tick||0)+' vis='+document.visibilityState") { hasil in
                        CatatUji.tulis("UJI-GANTI A ditinggal1 \(hasil)")
                        if let r = hasil.range(of: "tick=") {
                            tickTinggal = Int(hasil[r.upperBound...].split(separator: " ").first ?? "") ?? -1
                        }
                    }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
                    self.js(self.akunA, "'tick='+(window.__tick||0)") { hasil in
                        let tick2 = Int(hasil.replacingOccurrences(of: "tick=", with: "")) ?? -1
                        CatatUji.tulis("UJI-GANTI A ditinggal2 tick=\(tick2) sebelumnya=\(tickTinggal)")
                        CatatUji.tulis("UJI-GANTI \(tickTinggal >= 0 && tick2 > tickTinggal ? "PASS" : "FAIL") sesi-ditinggal-hidup")
                    }
                    self.tampilSesi = true
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 11) {
                    self.js(self.akunA, "'muatan='+(window.__muatan||0)+' draf='+((document.querySelector('textarea')||{}).value||'')") { hasil in
                        CatatUji.tulis("UJI-GANTI A kembali \(hasil)")
                        let ok = hasil.contains("muatan=1") && hasil.contains("ketikan uji jangan hilang")
                        CatatUji.tulis("UJI-GANTI \(ok ? "PASS" : "FAIL") kembali-tanpa-refresh")
                        CatatUji.tulis("UJI-GANTI SELESAI")
                    }
                }
            }
        }
    }
}



/// Layar uji Talk khusus simulator (argumen -ujiTalk): kirim lewat
/// MesinTalk asli ke server lokal runner, lalu buktikan terukur:
/// 1) sentuhan di tengah layar TIDAK tertahan webview Talk tersembunyi
///    (hitTest bukan WKWebView) selagi menunggu balasan,
/// 2) thread UI tetap berdenyut (jeda timer 100ms terburuk < 500ms),
/// 3) balasan tetap masuk.
struct UjiTalkView: View {
    @StateObject private var storeUji: AppStore
    private let akunList: [Akun]
    @State private var status = "menyiapkan"
    init() {
        let store = AppStore(); store.akunList = []; store.terkunci = false
        let a = store.tambah(nama: "UjiTalkA")
        let b = store.tambah(nama: "UjiTalkB")
        let c = store.tambah(nama: "UjiTalkC")
        let d = store.tambah(nama: "UjiTalkD")
        akunList = [a, b, c, d]
        SesiWeb.urlAwalUji[a.id] = URL(string: "http://127.0.0.1:8766/uji-talk")!
        SesiWeb.urlAwalUji[b.id] = URL(string: "http://127.0.0.1:8766/uji-login")!
        SesiWeb.urlAwalUji[c.id] = URL(string: "http://127.0.0.1:8766/uji-talk")!
        SesiWeb.urlAwalUji[d.id] = URL(string: "http://127.0.0.1:8766/uji-editable")!
        _storeUji = StateObject(wrappedValue: store)
    }
    var body: some View {
        VStack(spacing: 16) {
            Text("Uji Talk").font(.title2.bold())
            Text(status).multilineTextAlignment(.center)
            Button("Tombol Uji Sentuh") { status = "tombol bisa diketuk" }
                .buttonStyle(.borderedProminent)
        }.padding().preferredColorScheme(.dark)
        .onAppear { jalankan() }
    }
    private func jalankan() {
        CatatUji.tulis("UJI-TALK mulai")
        var denyut = 0; var jedaTerburuk = 0.0; var terakhir = Date()
        let timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
            let kini = Date(); jedaTerburuk = max(jedaTerburuk, kini.timeIntervalSince(terakhir))
            terakhir = kini; denyut += 1
        }
        let mulai = Date()
        // @semua PARALEL: 4 akun bersamaan (berjenjang 1,0 dtk), B
        // belum login, D composer contenteditable (editor muse.ai),
        // A/C textarea balasan tertunda 9 dtk. Semua harus berakhir,
        // A/C/D menjawab, B gagal login jelas, dan total jauh di
        // bawah waktu berurutan (4 x ~17 dtk).
        var hasilAkun: [String] = []
        var sisa = akunList.count
        for (i, akun) in akunList.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 1.0) {
                MesinTalk().kirim(akun: akun, prompt: "halo uji talk", progres: { _ in }) { hasil in
                    switch hasil {
                    case .success(let teks): hasilAkun.append("sukses \(akun.nama) \(teks.prefix(40))")
                    case .failure(let e): hasilAkun.append("gagal \(akun.nama) \(e.localizedDescription)")
                    }
                    CatatUji.tulis("UJI-TALK akun\(i) \(hasilAkun.last ?? "")")
                    sisa -= 1
                    if sisa <= 0 {
                        timer.invalidate()
                        let lama = Date().timeIntervalSince(mulai)
                        let balasan = hasilAkun.filter { $0.hasPrefix("sukses") }.count
                        let gagalLogin = hasilAkun.contains { $0.contains("Belum login") }
                        let editable = hasilAkun.contains { $0.hasPrefix("sukses UjiTalkD") }
                        CatatUji.tulis("UJI-TALK \(balasan == 3 ? "PASS" : "FAIL") balasan-masuk jumlah=\(balasan) lama=\(String(format: "%.1f", lama))s")
                        CatatUji.tulis("UJI-TALK \(gagalLogin ? "PASS" : "FAIL") gagal-login-jelas")
                        CatatUji.tulis("UJI-TALK \(editable ? "PASS" : "FAIL") contenteditable-masuk")
                        CatatUji.tulis("UJI-TALK \(hasilAkun.count == 4 ? "PASS" : "FAIL") semua-akun-berakhir jumlah=\(hasilAkun.count)")
                        CatatUji.tulis("UJI-TALK \(lama < 40 ? "PASS" : "FAIL") paralel-cepat lama=\(String(format: "%.1f", lama))s")
                        CatatUji.tulis("UJI-TALK \(jedaTerburuk < 0.5 ? "PASS" : "FAIL") ui-berdenyut denyut=\(denyut) jedaTerburukMs=\(Int(jedaTerburuk * 1000))")
                        CatatUji.tulis("UJI-TALK SELESAI")
                        status = "selesai"
                    }
                }
            }
        }
        // Selagi menunggu (halaman termuat + balasan tertunda server):
        // titik tengah layar harus mengenai UI aplikasi, bukan webview Talk.
        for tunda in [6.0, 10.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + tunda) {
                guard let win = UIApplication.shared.connectedScenes
                    .compactMap({ $0 as? UIWindowScene }).first?.windows.first else { return }
                let titik = CGPoint(x: win.bounds.midX, y: win.bounds.midY)
                let kena = win.hitTest(titik, with: nil)
                var v: UIView? = kena; var webview = false
                while let kini = v { if kini is WKWebView { webview = true }; v = kini.superview }
                CatatUji.tulis("UJI-TALK \(webview ? "FAIL" : "PASS") sentuh-bebas t=\(Int(tunda)) kena=\(String(describing: type(of: kena)))")
            }
        }
    }
}

/// Layar uji khusus simulator v1.0.27 (argumen -ujiFotoUpload):
/// 1) logika foto profil — .md/teks ditolak, JPG/PNG diterima,
///    cache rusak SKILL.md dibersihkan, foto manual sah utuh;
/// 2) ekstraksi profil di halaman berisi lampiran SKILL.md —
///    tidak boleh jadi nama/foto profil, avatar sidebar asli
///    tetap terbaca;
/// 3) antre upload 3 file dengan file tengah ditolak server —
///    file 1+3 terpasang berurutan, ringkasan 2 dari 3 + gagal
///    per file. Kartu akun + status tampil untuk screenshot QC.
struct UjiFotoUploadView: View {
    @StateObject private var store = AppStore()
    @StateObject private var region = RegionOtomatis()
    @StateObject private var sesi = SesiWeb(Akun(nama: "Asisten"))
    @State private var akunUji: Akun?
    @State private var barisLog: [String] = []
    func catat(_ teks: String) {
        CatatUji.tulis(teks)
        barisLog.append(teks)
    }
    func gambarUji(warna: UIColor, png: Bool) -> Data {
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let img = UIGraphicsImageRenderer(size: CGSize(width: 80, height: 80),
                                          format: format).image { ctx in
            warna.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 80, height: 80))
        }
        return png ? (img.pngData() ?? Data())
                   : (img.jpegData(compressionQuality: 0.9) ?? Data())
    }
    func ujiLogikaFoto() {
        let md = Data("# SKILL\nisi berkas markdown".utf8)
        let jpg = gambarUji(warna: .systemBlue, png: false)
        let png = gambarUji(warna: .systemGreen, png: true)
        catat("UJI-FOTO \(ProfilMuse.kecilkanFotoManual(md) == nil && !ProfilMuse.dataGambarSah(md) ? "PASS" : "FAIL") md-ditolak")
        catat("UJI-FOTO \(ProfilMuse.kecilkanFotoManual(jpg) != nil ? "PASS" : "FAIL") jpg-diterima")
        catat("UJI-FOTO \(ProfilMuse.kecilkanFotoManual(png) != nil ? "PASS" : "FAIL") png-diterima")
        catat("UJI-FOTO \(ProfilMuse.namaSepertiBerkas("SKILL.md") && ProfilMuse.bersihNama("SKILL.md", sumber: "connected").isEmpty ? "PASS" : "FAIL") nama-skillmd-ditolak")
        catat("UJI-FOTO \(!ProfilMuse.urlFotoLayak("https://contoh.id/SKILL.md") && ProfilMuse.urlFotoLayak("https://contoh.id/avatar.png") ? "PASS" : "FAIL") url-bukan-gambar-ditolak")
        // Cache rusak persis kasus Bos: nama SKILL.md + ikon MD
        // (JPEG sah) sebagai foto otomatis + foto manual rusak.
        var rusak = ProfilAkun()
        rusak.nama = "SKILL.md"; rusak.fotoData = jpg
        rusak.fotoUrl = "https://contoh.id/SKILL.md"
        rusak.fotoManualData = md
        let bersih = ProfilMuse.bersihkanProfilRusak(rusak)
        catat("UJI-FOTO \(bersih.nama.isEmpty && bersih.fotoData == nil && bersih.fotoUrl.isEmpty && bersih.fotoManualData == nil && bersih.kosong ? "PASS" : "FAIL") cache-rusak-dibersihkan")
        var sah = ProfilAkun()
        sah.nama = "Asisten"; sah.fotoManualData = jpg
        let sahBersih = ProfilMuse.bersihkanProfilRusak(sah)
        catat("UJI-FOTO \(sahBersih.nama == "Asisten" && sahBersih.fotoManualData == jpg ? "PASS" : "FAIL") profil-sah-utuh")
        // Kartu akun screenshot: akun Asisten dengan cache rusak
        // yang sudah dibersihkan saat muat -> huruf awal, tanpa
        // sublabel SKILL.md, tanpa ikon MD.
        let akun = Akun(nama: "Asisten")
        store.akunList = [akun]
        if !bersih.kosong { store.profilCache[akun.id] = bersih }
        akunUji = akun
    }
    func muatHalaman(_ wv: WKWebView, html: String, base: URL,
                     penanda: String, sisa: Int = 8,
                     selesai: @escaping () -> Void) {
        wv.stopLoading()
        wv.loadHTMLString(html, baseURL: base)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            wv.evaluateJavaScript("(document.body?document.body.innerText:'')") { hasil, _ in
                if ((hasil as? String) ?? "").contains(penanda) {
                    selesai()
                } else if sisa > 0 {
                    muatHalaman(wv, html: html, base: base, penanda: penanda,
                                sisa: sisa - 1, selesai: selesai)
                } else {
                    catat("UJI halaman lokal GAGAL tampil penanda=\(penanda)")
                    selesai()
                }
            }
        }
    }
    func ujiEkstraksiLaluUpload(_ wv: WKWebView) {
        // Halaman 1: hanya lampiran SKILL.md di main/composer,
        // tanpa profil sidebar -> ekstraksi wajib kosong.
        let lampiran = "<div class='attachment'><img id=ikon width=36 height=36 style='border-radius:50%'><span>SKILL.md</span><button aria-label='Remove attachment SKILL.md'>x</button></div>"
        let buatIkon = "<script>var c=document.createElement('canvas');c.width=72;c.height=72;var x=c.getContext('2d');x.fillStyle='#888';x.fillRect(0,0,72,72);x.fillStyle='#fff';x.font='bold 28px sans-serif';x.fillText('MD',10,46);document.getElementById('ikon').src=c.toDataURL('image/png');</script>"
        let html1 = "<html><body style='background:#111;color:#fff'><main><p>file untuk Bos</p>\(lampiran)</main><div class='composer'><textarea></textarea></div>\(buatIkon)</body></html>"
        muatHalaman(wv, html: html1, base: URL(string: "https://muse.ai/")!,
                    penanda: "SKILL.md") {
            wv.evaluateJavaScript(ProfilMuse.kodeBacaProfil) { hasil, _ in
                let r = (hasil as? String) ?? "?"
                catat("UJI-FOTO \(r.isEmpty ? "PASS" : "FAIL") lampiran-skillmd-bukan-profil hasil=[\(r.prefix(120))]")
                ujiAvatarAsli(wv, lampiran: lampiran, buatIkon: buatIkon)
            }
        }
    }
    func ujiAvatarAsli(_ wv: WKWebView, lampiran: String, buatIkon: String) {
        // Halaman 2: avatar sidebar asli Asisten/Connected PLUS
        // lampiran SKILL.md di main -> yang terbaca Asisten.
        let html2 = "<html><body style='background:#111;color:#fff'><aside><div><img id=ava width=40 height=40 style='border-radius:50%'><div>Asisten</div><div>Connected</div></div></aside><main><p>file untuk Bos</p>\(lampiran)</main><script>var c=document.createElement('canvas');c.width=80;c.height=80;var x=c.getContext('2d');x.fillStyle='#36c';x.fillRect(0,0,80,80);document.getElementById('ava').src=c.toDataURL('image/png');</script>\(buatIkon)</body></html>"
        muatHalaman(wv, html: html2, base: URL(string: "https://muse.ai/")!,
                    penanda: "Connected") {
            wv.evaluateJavaScript(ProfilMuse.kodeBacaProfil) { hasil, _ in
                let r = (hasil as? String) ?? "?"
                catat("UJI-FOTO \(r.contains("Asisten") && !r.contains("SKILL") ? "PASS" : "FAIL") avatar-sidebar-terbaca hasil=[\(r.prefix(120))]")
                ujiAntreUpload(wv)
            }
        }
    }
    func ujiAntreUpload(_ wv: WKWebView) {
        // Composer uji: tiap change menambah chip lampiran +
        // tombol Remove attachment, lalu fetch upload ke server
        // lokal runner; file bernama gagal-* ditolak server 500
        // dan chip-nya dicabut (meniru muse.ai menolak file).
        let html = """
        <html><body style='background:#111;color:#fff;font-family:sans-serif'>
        <h2>Composer uji upload banyak file</h2>
        <div id=wadah><div id=chips></div>
        <textarea placeholder='Message' style='width:320px;height:44px'></textarea>
        <input type=file id=f multiple></div>
        <p id=st>menunggu</p>
        <script>
        document.getElementById('f').addEventListener('change',function(e){
          var berkas=e.target.files[0]; if(!berkas)return;
          var chip=document.createElement('span'); chip.className='chip';
          chip.textContent=berkas.name+' ';
          var b=document.createElement('button');
          b.setAttribute('aria-label','Remove attachment '+berkas.name);
          b.textContent='x'; chip.appendChild(b);
          document.getElementById('chips').appendChild(chip);
          var fd=new FormData(); fd.append('file',berkas);
          var url=berkas.name.indexOf('gagal')===0?'/upload-gagal':'/upload';
          fetch(url,{method:'POST',body:fd}).then(function(r){
            document.getElementById('st').textContent+=' '+berkas.name+':'+r.status;
            if(!r.ok)chip.remove();
          });
        });
        </script></body></html>
        """
        muatHalaman(wv, html: html, base: URL(string: "http://127.0.0.1:8767/")!,
                    penanda: "Composer uji") {
            catat("UJI-UPLOAD mulai antre 3 file")
            sesi.koordinator?.antrekanBerkas([
                ("satu.txt", "text/plain", Data(repeating: 65, count: 300 * 1024)),
                ("gagal-dua.txt", "text/plain", Data("ditolak server".utf8)),
                ("tiga.txt", "text/plain", Data("file ketiga".utf8))
            ])
            pantauAntre(wv, sisa: 60)
        }
    }
    func pantauAntre(_ wv: WKWebView, sisa: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            if sesi.statusUnggahan.hasPrefix("Selesai:") {
                wv.evaluateJavaScript("document.getElementById('chips').innerText") { hasil, _ in
                    let chips = ((hasil as? String) ?? "")
                        .replacingOccurrences(of: "\n", with: " ")
                    let urutBenar = chips.contains("satu.txt")
                        && chips.contains("tiga.txt")
                        && !chips.contains("gagal-dua")
                        && (chips.range(of: "satu.txt")!.lowerBound
                            < chips.range(of: "tiga.txt")!.lowerBound)
                    catat("UJI-UPLOAD \(urutBenar ? "PASS" : "FAIL") semua-terkirim-berurutan chips=[\(chips)]")
                    catat("UJI-UPLOAD \(sesi.statusUnggahan.contains("2 dari 3") && sesi.statusUnggahan.contains("gagal-dua.txt") ? "PASS" : "FAIL") ringkasan-per-file status=[\(sesi.statusUnggahan)]")
                    catat("UJI-FOTO-UPLOAD SELESAI")
                }
            } else if sisa > 0 {
                pantauAntre(wv, sisa: sisa - 1)
            } else {
                catat("UJI-UPLOAD FAIL antre-tidak-selesai status=[\(sesi.statusUnggahan)]")
                catat("UJI-FOTO-UPLOAD SELESAI")
            }
        }
    }
    var body: some View {
        VStack(spacing: 10) {
            Text("UJI FOTO + UPLOAD v1.0.27").font(.headline).foregroundColor(.yellow)
            if let akun = akunUji {
                Kartu {
                    HStack(spacing: 14) {
                        AvatarAkun(akun: akun)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(akun.nama).font(.headline).foregroundColor(.white)
                            if let sub = store.sublabelProfil(akun) {
                                Text(sub).font(.caption).foregroundColor(.white.opacity(0.75))
                            }
                            Text("Ketuk untuk buka sesi").font(.caption)
                                .foregroundColor(.white.opacity(0.6))
                        }
                        Spacer()
                    }
                }.environmentObject(store)
            }
            if !sesi.statusUnggahan.isEmpty {
                Text(sesi.statusUnggahan).font(.footnote).foregroundColor(.white)
                    .padding(10).background(Color.black.opacity(0.8))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            WebAkunView(sesi: sesi).frame(maxWidth: .infinity, maxHeight: .infinity)
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(barisLog, id: \.self) {
                        Text($0).font(.caption2).foregroundColor(.green)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.frame(height: 150)
        }
        .padding(10)
        .background(Color(red: 0.06, green: 0.06, blue: 0.11).ignoresSafeArea())
        .environmentObject(store).environmentObject(region)
        .onAppear {
            ujiLogikaFoto()
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
                guard let wv = sesi.webView else {
                    catat("UJI webview nil"); return
                }
                ujiEkstraksiLaluUpload(wv)
            }
        }
    }
}
