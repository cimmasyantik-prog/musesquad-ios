import SwiftUI
import WebKit

func buatWebView(akun: Akun) -> WKWebView {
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
    @Published var memuat = false
    @Published var bisaKembali = false
    weak var webView: WKWebView?
    init(_ a: Akun) { akun = a }
}

struct WebAkunView: UIViewRepresentable {
    @ObservedObject var sesi: SesiWeb
    func makeCoordinator() -> Koordinator { Koordinator(sesi) }
    func makeUIView(context: Context) -> WKWebView {
        let wv = buatWebView(akun: sesi.akun)
        wv.navigationDelegate = context.coordinator
        wv.uiDelegate = context.coordinator
        sesi.webView = wv
        wv.load(URLRequest(url: AppStore.urlMuse))
        return wv
    }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
    final class Koordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
        let sesi: SesiWeb
        init(_ s: SesiWeb) { sesi = s }
        func webView(_ w: WKWebView, didStartProvisionalNavigation n: WKNavigation!) { sesi.memuat = true }
        func webView(_ w: WKWebView, didFinish n: WKNavigation!) { sesi.memuat = false; sesi.bisaKembali = w.canGoBack }
        func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: Error) { sesi.memuat = false }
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
            let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Unduhan", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            completionHandler(dir.appendingPathComponent(suggestedFilename))
        }
        func downloadDidFinish(_ d: WKDownload) {}
        func download(_ d: WKDownload, didFailWithError e: Error, resumeData: Data?) {}
    }
}

/// Mesin Talk: web view tersembunyi per akun, kirim prompt, baca balasan.
final class MesinTalk: NSObject, WKNavigationDelegate {
    private var webView: WKWebView?
    private var selesaiMuat: (() -> Void)?
    func kirim(akun: Akun, prompt: String, batasDetik: Double = 150, stabilPerlu: Int = 3, progres: @escaping (String) -> Void, selesai: @escaping (Result<String, Error>) -> Void) {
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
