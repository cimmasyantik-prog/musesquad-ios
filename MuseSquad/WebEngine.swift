import SwiftUI
import WebKit

let skripGambar = """
(function(){
 if(window.__msGambar)return; window.__msGambar=true;
 function ringankan(){document.querySelectorAll('img').forEach(function(i){
   if(!i.loading)i.loading='lazy'; i.decoding='async';});}
 ringankan();
 new MutationObserver(ringankan).observe(document.documentElement,{childList:true,subtree:true});
 document.addEventListener('click',function(ev){
   var img=ev.target&&ev.target.closest?ev.target.closest('img'):null;
   if(!img||img.closest('a,button'))return;
   var src=img.currentSrc||img.src||'';
   if(!src||img.naturalWidth<80)return;
   ev.preventDefault(); ev.stopPropagation();
   function kirim(s){try{window.webkit.messageHandlers.gambar.postMessage({src:s,alt:img.alt||''});}catch(e){}}
   if(src.indexOf('blob:')===0){
     fetch(src).then(function(r){return r.blob();}).then(function(b){
       var fr=new FileReader(); fr.onload=function(){kirim(fr.result);}; fr.readAsDataURL(b);
     }).catch(function(){kirim(src);});
   } else kirim(src);
 },true);
})();
"""

let skripUnduhan = """
(function(){
 if(window.__msUnduh)return; window.__msUnduh=true;
 var blobs={};
 var buatAsli=URL.createObjectURL.bind(URL);
 var cabutAsli=URL.revokeObjectURL.bind(URL);
 URL.createObjectURL=function(o){var u=buatAsli(o); try{blobs[u]=o;}catch(e){} return u;};
 URL.revokeObjectURL=function(u){ setTimeout(function(){ try{cabutAsli(u);}catch(e){} delete blobs[u]; },180000); };
 function kirim(pesan){ try{window.webkit.messageHandlers.unduhan.postMessage(pesan);}catch(e){} }
 function b64(buf){var b=new Uint8Array(buf),s='',i;for(i=0;i<b.length;i+=32768){s+=String.fromCharCode.apply(null,b.subarray(i,i+32768));}return btoa(s);}
 function kirimBlob(blob,nama){
   var id='u'+Date.now()+'-'+Math.random().toString(36).slice(2,8);
   kirim({jenis:'mulai',id:id,nama:nama||'unduhan',mime:blob.type||'',ukuran:blob.size});
   var potong=262144,off=0;
   function lanjut(){
     if(off>=blob.size){kirim({jenis:'selesai',id:id});return;}
     var bagian=blob.slice(off,off+potong); off+=potong;
     bagian.arrayBuffer().then(function(buf){kirim({jenis:'potongan',id:id,data:b64(buf)});lanjut();})
       .catch(function(e){kirim({jenis:'gagal',id:id,alasan:String(e&&e.message||e)});});
   }
   lanjut();
 }
 window.__msKirimBlob=kirimBlob;
 document.addEventListener('click',function(ev){
   var a=ev.target&&ev.target.closest?ev.target.closest('a'):null;
   if(!a)return;
   var href=a.getAttribute('href')||'';
   var unduh=a.hasAttribute('download');
   if(href.indexOf('blob:')===0){
     ev.preventDefault(); ev.stopPropagation();
     var nama=a.getAttribute('download')||'unduhan';
     if(blobs[href]){kirimBlob(blobs[href],nama);return;}
     fetch(href).then(function(r){return r.blob();}).then(function(b){kirimBlob(b,nama);})
       .catch(function(e){kirim({jenis:'gagal',id:'x',alasan:'Blob tidak terbaca: '+(e&&e.message||e)});});
   } else if(href.indexOf('data:')===0&&unduh){
     ev.preventDefault(); ev.stopPropagation();
     var nama2=a.getAttribute('download')||'unduhan';
     fetch(href).then(function(r){return r.blob();}).then(function(b){kirimBlob(b,nama2);})
       .catch(function(e){kirim({jenis:'gagal',id:'x',alasan:'Data tidak terbaca: '+(e&&e.message||e)});});
   }
 },true);
})();
"""

func buatWebView(akun: Akun, handlerUnduhan: WKScriptMessageHandler? = nil) -> WKWebView {
    let cfg = WKWebViewConfiguration()
    cfg.websiteDataStore = WKWebsiteDataStore(forIdentifier: akun.id)
    cfg.allowsInlineMediaPlayback = true
    let sembunyiBanner = WKUserScript(source: """
    (function(){function bersihkan(){
      document.querySelectorAll('a[href*="apps.apple.com"],a[href*="play.google.com"]').forEach(function(a){
        var el=a; for(var i=0;i<5&&el.parentElement;i++){ el=el.parentElement;
          if(el.getBoundingClientRect().height>0&&el.getBoundingClientRect().height<140){ el.style.display='none'; break; } }
      });
      document.querySelectorAll('div,section,aside').forEach(function(el){
        var t=(el.innerText||'').trim();
        if(t.length<90&&/(Dapatkan di App|Get it on|Open in the app|Buka di aplikasi|Unduh aplikasi)/i.test(t)
           &&el.getBoundingClientRect().height<140){ el.style.display='none'; }
      });
    }
    bersihkan();
    new MutationObserver(bersihkan).observe(document.documentElement,{childList:true,subtree:true});
    setTimeout(bersihkan,800); setTimeout(bersihkan,2500);})();
    """, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
    cfg.userContentController.addUserScript(sembunyiBanner)
    if let h = handlerUnduhan {
        cfg.userContentController.add(h, name: "unduhan")
        cfg.userContentController.add(h, name: "gambar")
        cfg.userContentController.addUserScript(WKUserScript(source: skripGambar, injectionTime: .atDocumentEnd, forMainFrameOnly: false))
        cfg.userContentController.addUserScript(WKUserScript(source: skripUnduhan, injectionTime: .atDocumentStart, forMainFrameOnly: false))
    }
    let wv = WKWebView(frame: .zero, configuration: cfg)
    wv.isOpaque = true
    wv.backgroundColor = UIColor(red: 0.06, green: 0.06, blue: 0.11, alpha: 1)
    wv.scrollView.backgroundColor = wv.backgroundColor
    wv.scrollView.contentInsetAdjustmentBehavior = .never
    wv.allowsBackForwardNavigationGestures = true
    return wv
}

final class SesiWeb: ObservableObject {
    let akun: Akun
    /// Cache per akun: ganti sesi lewat dropdown tidak memuat ulang halaman
    /// (penting saat VPN lambat) dan cache gambar persisten per data store.
    private static var cache: [UUID: SesiWeb] = [:]
    static func untuk(_ akun: Akun) -> SesiWeb {
        if let ada = cache[akun.id] { return ada }
        let baru = SesiWeb(akun); cache[akun.id] = baru; return baru
    }
    @Published var memuat = false
    @Published var progresMuat: Double = 0
    @Published var gambarDiketuk: String?
    @Published var bisaKembali = false
    @Published var statusUnduhan = ""
    @Published var berkasUnduhan: URL?
    @Published var tampilBagikan = false
    @Published var sesiHabis = false
    weak var webView: WKWebView?
    init(_ a: Akun) { akun = a }
}

struct WebAkunView: UIViewRepresentable {
    @ObservedObject var sesi: SesiWeb
    func makeCoordinator() -> Koordinator { Koordinator(sesi) }
    func makeUIView(context: Context) -> WKWebView {
        if let lama = sesi.webView {
            lama.removeFromSuperview()
            lama.navigationDelegate = context.coordinator
            lama.uiDelegate = context.coordinator
            return lama
        }
        let wv = buatWebView(akun: sesi.akun, handlerUnduhan: context.coordinator)
        wv.navigationDelegate = context.coordinator
        wv.uiDelegate = context.coordinator
        sesi.webView = wv
        wv.load(URLRequest(url: AppStore.urlMuse))
        return wv
    }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
    final class Koordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate, WKScriptMessageHandler {
        private var rakitan: [String: (nama: String, handle: FileHandle, url: URL, terima: Int, total: Int)] = [:]
        private var namaUnduhan: [ObjectIdentifier: String] = [:]
        static func folderUnduhan() -> URL {
            let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Unduhan", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            return dir
        }
        static func namaAman(_ mentah: String) -> String {
            var n = mentah.components(separatedBy: "/").last ?? "unduhan"
            n = n.removingPercentEncoding ?? n
            let buang = CharacterSet(charactersIn: "\\/:*?\"<>|")
            n = n.components(separatedBy: buang).joined(separator: "_")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if n.isEmpty || n == "." || n == ".." { n = "unduhan" }
            return String(n.prefix(120))
        }
        static func tujuanUnik(_ nama: String) -> URL {
            let dir = folderUnduhan(); let aman = namaAman(nama)
            var url = dir.appendingPathComponent(aman)
            if !FileManager.default.fileExists(atPath: url.path) { return url }
            let ext = url.pathExtension
            let dasar = ext.isEmpty ? aman : String(aman.dropLast(ext.count + 1))
            var i = 1
            repeat {
                url = dir.appendingPathComponent(ext.isEmpty ? "\(dasar) (\(i))" : "\(dasar) (\(i)).\(ext)")
                i += 1
            } while FileManager.default.fileExists(atPath: url.path)
            return url
        }
        private func lapor(_ teks: String, berkas: URL? = nil) {
            DispatchQueue.main.async {
                self.sesi.statusUnduhan = teks
                if let b = berkas { self.sesi.berkasUnduhan = b }
            }
        }
        func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
            if m.name == "gambar" {
                if let d = m.body as? [String: Any], let src = d["src"] as? String {
                    DispatchQueue.main.async { self.sesi.gambarDiketuk = src }
                }
                return
            }
            guard let d = m.body as? [String: Any], let jenis = d["jenis"] as? String else { return }
            let id = (d["id"] as? String) ?? "x"
            switch jenis {
            case "mulai":
                let nama = (d["nama"] as? String) ?? "unduhan"
                let total = (d["ukuran"] as? NSNumber)?.intValue ?? 0
                let url = Self.tujuanUnik(nama)
                FileManager.default.createFile(atPath: url.path, contents: nil)
                guard let h = try? FileHandle(forWritingTo: url) else {
                    lapor("Gagal mengunduh \(nama): folder Unduhan tidak bisa ditulis"); return
                }
                rakitan[id] = (nama, h, url, 0, total)
                lapor("Mengunduh \(nama)…")
            case "potongan":
                guard var r = rakitan[id], let b64 = d["data"] as? String,
                      let data = Data(base64Encoded: b64) else { return }
                r.handle.write(data); r.terima += data.count; rakitan[id] = r
                if r.total > 0 { lapor("Mengunduh \(r.nama)… \(min(100, r.terima * 100 / r.total))%") }
            case "selesai":
                guard let r = rakitan.removeValue(forKey: id) else { return }
                try? r.handle.close()
                lapor("Unduhan selesai: \(r.url.lastPathComponent)", berkas: r.url)
                NotifikasiLokal.bersama.kirim(judul: sesi.akun.nama, isi: "Unduhan selesai: \(r.url.lastPathComponent)", akunId: sesi.akun.id)
            case "gagal":
                if let r = rakitan.removeValue(forKey: id) { try? r.handle.close(); try? FileManager.default.removeItem(at: r.url) }
                lapor("Gagal mengunduh: \((d["alasan"] as? String) ?? "alasan tidak diketahui")")
            default: break
            }
        }
        func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if a.shouldPerformDownload { decisionHandler(.download); return }
            if let skema = a.request.url?.scheme?.lowercased(), skema == "blob" || skema == "data" {
                // Blob/data ditangkap skrip document-start; navigasi langsung tidak bisa diunduh WebKit.
                decisionHandler(.cancel); return
            }
            decisionHandler(.allow)
        }
        func webView(_ w: WKWebView, decidePolicyFor r: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            let lampiran = (r.response as? HTTPURLResponse)?
                .value(forHTTPHeaderField: "Content-Disposition")?.lowercased().contains("attachment") ?? false
            if !r.canShowMIMEType || lampiran { decisionHandler(.download) } else { decisionHandler(.allow) }
        }
        let sesi: SesiWeb
        init(_ s: SesiWeb) { sesi = s }
        func webView(_ w: WKWebView, didStartProvisionalNavigation n: WKNavigation!) {
            sesi.memuat = true; sesi.progresMuat = 0.08
        }
        func webView(_ w: WKWebView, didCommit n: WKNavigation!) { sesi.progresMuat = 0.55 }
        func webView(_ w: WKWebView, didFinish n: WKNavigation!) {
            sesi.memuat = false; sesi.progresMuat = 1; sesi.bisaKembali = w.canGoBack
            let u = (w.url?.absoluteString ?? "").lowercased()
            sesi.sesiHabis = u.contains("login") || u.contains("sign-in") || u.contains("signin")
        }
        func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: Error) {
            sesi.memuat = false; sesi.progresMuat = 0
            sesi.statusUnduhan = "Gagal memuat halaman: \(e.localizedDescription) — ketuk muat ulang"
        }
        func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) {
            sesi.memuat = false; sesi.progresMuat = 0
            sesi.statusUnduhan = "Gagal memuat halaman: \(e.localizedDescription) — ketuk muat ulang"
        }
        func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures f: WKWindowFeatures) -> WKWebView? {
            if a.targetFrame == nil, let u = a.request.url { w.load(URLRequest(url: u)) }
            return nil
        }
        func webView(_ w: WKWebView, navigationResponse r: WKNavigationResponse, didBecome download: WKDownload) {
            download.delegate = self
        }
        func webView(_ w: WKWebView, navigationAction a: WKNavigationAction, didBecome download: WKDownload) {
            download.delegate = self
        }
        func download(_ d: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
            let url = Self.tujuanUnik(suggestedFilename)
            namaUnduhan[ObjectIdentifier(d)] = url.lastPathComponent
            lapor("Mengunduh \(url.lastPathComponent)…")
            completionHandler(url)
        }
        func downloadDidFinish(_ d: WKDownload) {
            let nama = namaUnduhan.removeValue(forKey: ObjectIdentifier(d)) ?? "berkas"
            lapor("Unduhan selesai: \(nama)",
                  berkas: Self.folderUnduhan().appendingPathComponent(nama))
            NotifikasiLokal.bersama.kirim(judul: sesi.akun.nama, isi: "Unduhan selesai: \(nama)", akunId: sesi.akun.id)
        }
        func download(_ d: WKDownload, didFailWithError e: Error, resumeData: Data?) {
            let nama = namaUnduhan.removeValue(forKey: ObjectIdentifier(d)) ?? "berkas"
            lapor("Gagal mengunduh \(nama): \(e.localizedDescription)")
        }
    }
}

/// Mesin Talk: web view tersembunyi per akun, kirim prompt, baca balasan.
final class MesinTalk: NSObject, WKNavigationDelegate {
    private var webView: WKWebView?
    private var selesaiMuat: (() -> Void)?
    func kirim(akun: Akun, prompt: String, batasDetik: Double = 150, stabilPerlu: Int = 3, progres: @escaping (String) -> Void, selesai: @escaping (Result<String, Error>) -> Void) {
        var tugasLatar: UIBackgroundTaskIdentifier = .invalid
        tugasLatar = UIApplication.shared.beginBackgroundTask(withName: "talk-\(akun.nama)") {
            if tugasLatar != .invalid { UIApplication.shared.endBackgroundTask(tugasLatar); tugasLatar = .invalid }
        }
        let selesaiAsli = selesai
        let selesai: (Result<String, Error>) -> Void = { hasil in
            selesaiAsli(hasil)
            if tugasLatar != .invalid { UIApplication.shared.endBackgroundTask(tugasLatar); tugasLatar = .invalid }
        }
        DispatchQueue.main.async {
            let wv = buatWebView(akun: akun)
            wv.frame = CGRect(x: 0, y: 0, width: 390, height: 700)
            wv.alpha = 0.02
            wv.navigationDelegate = self
            self.webView = wv
            if let win = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first?.windows.first {
                win.addSubview(wv)
            }
            var sudah = false
            self.selesaiMuat = {
                if sudah { return }; sudah = true
                self.jalankan(wv: wv, prompt: prompt, batasDetik: batasDetik, stabilPerlu: stabilPerlu, progres: progres, selesai: selesai)
            }
            wv.load(URLRequest(url: AppStore.urlMuse))
            DispatchQueue.main.asyncAfter(deadline: .now() + 25) { self.selesaiMuat?() }
        }
    }
    func webView(_ w: WKWebView, didFinish n: WKNavigation!) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.selesaiMuat?() }
    }
    private func js(_ wv: WKWebView, _ kode: String, _ cb: @escaping (Any?) -> Void) {
        wv.evaluateJavaScript(kode) { hasil, _ in cb(hasil) }
    }
    private func jalankan(wv: WKWebView, prompt: String, batasDetik: Double, stabilPerlu: Int, progres: @escaping (String) -> Void, selesai: @escaping (Result<String, Error>) -> Void) {
        let promptJSON = (try? JSONSerialization.data(withJSONObject: [prompt])).flatMap { String(data: $0, encoding: .utf8) } ?? "[\"\"]"
        let kode = """
        (function(){var p=\(promptJSON)[0];
        var ta=document.querySelector('textarea')||document.querySelector('[contenteditable=\"true\"]');
        if(!ta)return 'TIDAK_ADA_COMPOSER';
        ta.focus();
        if(ta.tagName==='TEXTAREA'){var s=Object.getOwnPropertyDescriptor(window.HTMLTextAreaElement.prototype,'value').set;s.call(ta,p);}
        else{ta.textContent=p;}
        ta.dispatchEvent(new Event('input',{bubbles:true}));
        ta.dispatchEvent(new Event('change',{bubbles:true}));
        return 'TERISI';})()
        """
        js(wv, kode) { hasil in
            guard (hasil as? String) == "TERISI" else {
                self.bersihkan(wv)
                selesai(.failure(NSError(domain: "Talk", code: 2, userInfo: [NSLocalizedDescriptionKey: "Composer tidak ditemukan — akun mungkin belum login"])))
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                let klik = """
                (function(){var bs=[...document.querySelectorAll('button')];
                var b=bs.find(x=>/send|kirim/i.test(x.getAttribute('aria-label')||x.textContent||''));
                if(b&&!b.disabled){b.click();return 'KLIK';}
                var ta=document.querySelector('textarea');
                if(ta){ta.dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',code:'Enter',keyCode:13,bubbles:true}));return 'ENTER';}
                return 'GAGAL';})()
                """
                self.js(wv, klik) { _ in
                    self.tungguBalasan(wv: wv, prompt: prompt, percobaan: 0, maksPercobaan: max(10, Int(batasDetik / 2)), stabilPerlu: stabilPerlu, terakhir: "", stabil: 0, progres: progres, selesai: selesai)
                }
            }
        }
    }
    private func tungguBalasan(wv: WKWebView, prompt: String, percobaan: Int, maksPercobaan: Int, stabilPerlu: Int, terakhir: String, stabil: Int, progres: @escaping (String) -> Void, selesai: @escaping (Result<String, Error>) -> Void) {
        if percobaan > maksPercobaan {
            bersihkan(wv)
            if terakhir.isEmpty {
                selesai(.failure(NSError(domain: "Talk", code: 3, userInfo: [NSLocalizedDescriptionKey: "Tidak terbaca dalam batas waktu — coba lagi atau buka sesi akun"])))
            } else { selesai(.success(terakhir)) }
            return
        }
        let promptJSON = (try? JSONSerialization.data(withJSONObject: [prompt])).flatMap { String(data: $0, encoding: .utf8) } ?? "[\"\"]"
        let kode = """
        (function(){var p=\(promptJSON)[0];
        var main=document.querySelector('main')||document.body;
        var t=main.innerText||'';
        var i=t.lastIndexOf(p);
        if(i<0)return '';
        var s=t.substring(i+p.length);
        var buang=['Message','Pesan','Chats','Call','Invite','Connected','scheduled task','See all','Yesterday','Today','Search memory'];
        s=s.split('\\n').filter(function(l){var x=l.trim();if(!x)return false;
          for(var k=0;k<buang.length;k++){if(x===buang[k]||x.indexOf('scheduled task')>=0)return false;}
          return true;}).join('\\n').trim();
        if(/thinking|berpikir/i.test(s)&&s.length<40)return '';
        return s;})()
        """
        js(wv, kode) { hasil in
            let teks = (hasil as? String) ?? ""
            if !teks.isEmpty { progres(teks) }
            let stabilBaru = (!teks.isEmpty && teks == terakhir) ? stabil + 1 : 0
            if stabilBaru >= stabilPerlu {
                self.bersihkan(wv); selesai(.success(teks)); return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                self.tungguBalasan(wv: wv, prompt: prompt, percobaan: percobaan + 1, maksPercobaan: maksPercobaan, stabilPerlu: stabilPerlu,
                                   terakhir: teks.isEmpty ? terakhir : teks, stabil: stabilBaru,
                                   progres: progres, selesai: selesai)
            }
        }
    }
    private func bersihkan(_ wv: WKWebView) {
        DispatchQueue.main.async { wv.removeFromSuperview(); if self.webView === wv { self.webView = nil } }
    }
    func cekToken(akun: Akun, selesai: @escaping (String) -> Void) {
        var sudah = false
        let tuntaskan: (String) -> Void = { teks in
            DispatchQueue.main.async { if !sudah { sudah = true; selesai(teks) } }
        }
        // Batas jujur 90 detik: lewat itu status gagal jelas, bukan muter terus.
        DispatchQueue.main.asyncAfter(deadline: .now() + 90) {
            tuntaskan("Tidak terbaca dalam 90 detik — coba lagi atau buka sesi akun untuk melihat Usage")
        }
        kirim(akun: akun,
              prompt: "Sebutkan Usage saya saat ini format ringkas persis: Mingguan X% terpakai · sisa token Y · reset Z. Tanpa kalimat lain.",
              batasDetik: 80, stabilPerlu: 2, progres: { _ in }) { hasil in
            switch hasil {
            case .success(let t):
                let ringkas = t.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
                tuntaskan(String(ringkas.prefix(160)))
            case .failure:
                tuntaskan("Tidak terbaca — buka sesi akun untuk melihat Usage")
            }
        }
    }
}
