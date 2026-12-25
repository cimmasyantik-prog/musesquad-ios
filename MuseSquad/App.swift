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
            if CatatUji.aktif {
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
                .onAppear { NotifikasiLokal.bersama.mintaIzin() }
                .onReceive(NotificationCenter.default.publisher(for: NotifikasiLokal.namaBukaAkun)) { _ in
                    tabDipilih = 0
                }
                .onChange(of: faseAplikasi) { fase in
                    if fase == .active { NotifikasiLokal.bersama.bersihkanBadge() }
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
