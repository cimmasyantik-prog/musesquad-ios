import SwiftUI
import UIKit
import UniformTypeIdentifiers
import ImageIO

/// Profil asli akun Muse (v1.0.24): nama + foto profil dibaca dari
/// halaman muse.ai di webview SESI AKUN ITU SENDIRI (data store
/// per akun, WKWebsiteDataStore(forIdentifier:)), disimpan cache
/// lokal per akun, disegarkan saat sesi dibuka/dibangunkan, lalu
/// ditampilkan di daftar akun, dropdown Ganti Sesi, header sesi,
/// dan avatar + label Talk. Selaras Android v1.7.11 / Windows
/// v1.3.3: nama edit manual pengguna tetap yang utama, nama profil
/// Muse tampil sebagai sublabel "Profil Muse: …" hanya bila beda;
/// foto/nama belum terbaca = huruf awal seperti sebelumnya, jujur
/// tidak dikarang dan tidak pernah mengambil profil akun lain.
/// Ekstraksi hanya membaca DOM + fetch gambar profil di dalam
/// halaman sesi itu; tidak menyentuh kata sandi/OTP/cookie.
struct ProfilAkun: Codable, Equatable {
    var nama: String = ""
    /// Foto profil kecil (JPEG maks 160px) hasil ambil di dalam
    /// halaman sesi akun itu sendiri.
    var fotoData: Data?
    /// Cadangan bila ambil byte foto di dalam sesi gagal: URL https
    /// foto profil; gambar yang gagal dimuat jatuh ke huruf awal.
    var fotoUrl: String = ""
    var diperbarui: Date = Date()
    /// Foto manual pilihan pengguna di lembar Edit Akun (v1.0.26):
    /// JPEG persegi maks 512px, tersimpan permanen per akun di
    /// cache yang sama, dan UTAMA di atas foto profil Muse
    /// otomatis. Dihapus pengguna = kembali ke foto profil Muse
    /// otomatis, atau huruf awal bila itu pun belum terbaca.
    /// Optional supaya cache lama (tanpa kunci ini) tetap terbaca.
    var fotoManualData: Data?
    var fotoManualDiperbarui: Date?
    var kosong: Bool {
        nama.isEmpty && fotoData == nil && fotoUrl.isEmpty
            && fotoManualData == nil
    }
}

enum ProfilMuse {
    /// Notifikasi hasil baca profil dari koordinator sesi ke
    /// AppStore: userInfo akunId (UUID), nama, fotoData (Data?),
    /// fotoUrl. Akun tujuan wajib ada di akunList penerima.
    static let namaTerbaca = Notification.Name("ms.profilTerbaca")

    /// Kata UI generik yang bukan nama profil (selaras Android).
    private static let generik: Set<String> = [
        "settings", "pengaturan", "profile", "profil", "account",
        "akun", "menu", "home", "beranda", "new chat", "chat baru",
        "search", "cari", "feed", "goals", "tujuan", "connected",
        "terhubung", "free plan", "paket gratis", "power plan",
        "maximum plan", "paket power", "paket maximum", "upgrade",
        "log out", "logout", "sign out", "keluar", "help",
        "bantuan", "notifications", "notifikasi", "muse logo",
        "account settings", "profile settings", "pengaturan akun",
        "pengaturan profil", "my profile", "profil saya",
        "your profile", "edit profile", "edit profil",
        "logo", "avatar", "user", "pengguna", "member", "anggota",
        "call", "invite", "undang", "chats", "ideas", "memory",
        "memori", "history", "riwayat", "message", "pesan",
        "close", "tutup", "back", "kembali", "today", "yesterday",
        "tomorrow", "hari ini", "kemarin", "besok", "scheduled task",
        "scheduled tasks", "tugas terjadwal", "download apps",
        "get the muse app", "search memory", "cari memori",
        "sign in", "log in", "masuk", "try again", "coba lagi"
    ]

    /// Bersihkan nama profil terbaca: spasi dinormalkan, keterangan
    /// foto dibuang ("Foto profil X", "X's avatar"), nama generik /
    /// email / URL / terlalu panjang ditolak jadi "". "Muse" hanya
    /// diterima dari baris sidebar di atas Connected/Terhubung
    /// (nama profil bawaan memang bisa "Muse"; dari alt/aria itu
    /// logo), selaras Windows.
    static func bersihNama(_ mentah: String, sumber: String) -> String {
        var n = mentah.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }.joined(separator: " ")
        let pola: [(String, String)] = [
            (#"(?i)^(foto profil|profile picture|profile photo|gambar profil|avatar)\s+(of|dari)?\s*[:\-]?\s*"#, ""),
            (#"(?i)\s*['’]s\s+(avatar|profile picture|profile photo|foto profil)$"#, ""),
            (#"(?i)\s*[-·|]\s*(profile|profil|settings|pengaturan|account|akun)$"#, ""),
            (#"^[\s·|\-:,]+|[\s·|\-:,]+$"#, "")
        ]
        for (p, g) in pola {
            n = n.replacingOccurrences(of: p, with: g, options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
        }
        if n.isEmpty || n.count > 60 { return "" }
        if namaSepertiBerkas(n) { return "" }
        if n.contains("@") || n.contains("/") || n.contains("\\")
            || n.lowercased().hasPrefix("http") { return "" }
        if n.range(of: #"^[0-9\s\-+.()]+$"#, options: .regularExpression) != nil { return "" }
        if n.range(of: #"^\d+\s+(scheduled|tugas)"#, options: [.regularExpression, .caseInsensitive]) != nil { return "" }
        let rendah = n.lowercased()
        if generik.contains(rendah) { return "" }
        if rendah == "muse" && sumber != "connected" { return "" }
        return n
    }

    /// Nama yang sebenarnya nama berkas ("SKILL.md", "foto.jpg",
    /// "laporan akhir.pdf"): BUKAN nama profil. Ini akar bug
    /// v1.0.26 di iPhone Bos: ikon lampiran SKILL.md di chat
    /// terbaca sebagai foto profil + sublabel "Profil Muse:
    /// SKILL.md". Nama orang tidak berakhiran ekstensi berkas.
    static func namaSepertiBerkas(_ nama: String) -> Bool {
        let n = nama.trimmingCharacters(in: .whitespacesAndNewlines)
        if n.isEmpty { return false }
        let ekstensi = "md|markdown|txt|text|pdf|doc|docx|xls|xlsx|ppt|pptx|csv|json|xml|zip|rar|7z|png|jpg|jpeg|gif|webp|heic|heif|avif|svg|bmp|tiff|mp4|mov|mp3|wav|m4a|ipa|apk|dmg|exe|html|htm"
        if n.range(of: "(?i)\\.(" + ekstensi + ")$",
                   options: .regularExpression) != nil { return true }
        // Satu token "sesuatu.sesuatu" tanpa spasi = nama berkas.
        if !n.contains(" "),
           n.range(of: "^[^\\s.]+\\.[A-Za-z0-9]{1,6}$",
                   options: .regularExpression) != nil { return true }
        return false
    }

    /// Data benar-benar gambar yang bisa di-decode penuh (bukan
    /// sekadar header): file .md/teks/dokumen/rusak = false.
    /// ImageIO memaksa decode piksel, UIImage(data:) saja bisa
    /// lolos untuk data setengah rusak.
    static func dataGambarSah(_ data: Data) -> Bool {
        guard !data.isEmpty, data.count <= 40_000_000,
              let sumber = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(sumber) > 0,
              let tipe = CGImageSourceGetType(sumber) as String?,
              let ut = UTType(tipe), ut.conforms(to: .image),
              CGImageSourceCreateImageAtIndex(sumber, 0, nil) != nil
        else { return false }
        return true
    }

    /// Tipe file pilihan pengguna benar-benar gambar (UTType).
    static func tipeGambarSah(_ ut: UTType?) -> Bool {
        guard let ut = ut else { return false }
        return ut.conforms(to: .image)
    }

    /// Bersihkan cache profil rusak yang sudah tersimpan (v1.0.27):
    /// nama seperti berkas = pasangan nama+foto otomatis itu hasil
    /// salah ambil lampiran chat, dua-duanya dibuang (ikon MD
    /// ter-decode sebagai JPEG sah, jadi cek decode saja tidak
    /// cukup); foto otomatis/manual yang tidak ter-decode dibuang;
    /// URL foto bukan gambar dibuang. Foto manual yang sah dan
    /// profil otomatis yang sah tidak disentuh. Dipanggil saat
    /// cache dimuat, jadi akun Bos kembali normal (huruf awal /
    /// profil segar berikutnya) tanpa utak-atik manual.
    static func bersihkanProfilRusak(_ profil: ProfilAkun) -> ProfilAkun {
        var p = profil
        if namaSepertiBerkas(p.nama)
            || (!p.nama.isEmpty
                && bersihNama(p.nama, sumber: "connected").isEmpty) {
            p.nama = ""
            p.fotoData = nil
            p.fotoUrl = ""
        }
        if let foto = p.fotoData, !dataGambarSah(foto) { p.fotoData = nil }
        if let manual = p.fotoManualData, !dataGambarSah(manual) {
            p.fotoManualData = nil
            p.fotoManualDiperbarui = nil
        }
        if !p.fotoUrl.isEmpty && !urlFotoLayak(p.fotoUrl) { p.fotoUrl = "" }
        return p
    }

    /// URL foto layak disimpan: https saja, wajar panjangnya.
    static func urlFotoLayak(_ url: String) -> Bool {
        let u = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard u.hasPrefix("https://") && u.count <= 2048
            && !u.contains(" ") && !u.contains("\n")
            && !u.contains("\"") && !u.contains("<") && !u.contains(">")
        else { return false }
        // Jalur URL berakhiran ekstensi bukan-gambar (.md/.txt/
        // .pdf/.svg dst) bukan foto profil, titik. Tanpa ekstensi
        // (CDN avatar) boleh: AsyncImage hanya menampilkan yang
        // benar-benar ter-decode, gagal = huruf awal.
        let jalur = u.split(separator: "?").first.map(String.init) ?? u
        if let titik = jalur.lastIndex(of: "."),
           !jalur[titik...].contains("/") {
            let ext = jalur[jalur.index(after: titik)...].lowercased()
            let gambar: Set<String> = ["jpg", "jpeg", "png", "gif",
                                       "webp", "heic", "heif", "avif", "bmp"]
            if ext.count <= 5 && !gambar.contains(ext) { return false }
        }
        return true
    }

    /// Sublabel nama profil Muse: hanya bila terbaca dan BEDA dari
    /// nama edit manual (yang tetap utama). Sama/kosong = nil.
    static func sublabel(namaManual: String, profil: ProfilAkun?) -> String? {
        guard let profil = profil else { return nil }
        let nama = bersihNama(profil.nama, sumber: "connected")
        if nama.isEmpty { return nil }
        let manual = namaManual.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }.joined(separator: " ")
        if nama.lowercased() == manual.lowercased() { return nil }
        return "Profil Muse: \(nama)"
    }

    /// Kecilkan foto profil jadi JPEG maks 160px supaya cache per
    /// akun ringan; bukan gambar / terlalu besar = nil jujur.
    static func kecilkanFoto(_ data: Data) -> Data? {
        guard data.count <= 1_500_000, dataGambarSah(data),
              let img = UIImage(data: data) else { return nil }
        let sisi: CGFloat = 160
        let skala = min(1, sisi / max(img.size.width, img.size.height))
        let ukuran = CGSize(width: max(1, img.size.width * skala),
                            height: max(1, img.size.height * skala))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let kecil = UIGraphicsImageRenderer(size: ukuran, format: format).image { _ in
            img.draw(in: CGRect(origin: .zero, size: ukuran))
        }
        for mutu: CGFloat in [0.82, 0.65, 0.5] {
            if let jpeg = kecil.jpegData(compressionQuality: mutu),
               jpeg.count <= 140_000 {
                return jpeg
            }
        }
        return nil
    }

    /// Kecilkan foto manual pilihan pengguna (galeri/file) jadi
    /// JPEG persegi maks 512px, potong tengah: foto HP belasan MB
    /// tidak membebani cache per akun. Bukan gambar / kegedean
    /// tidak masuk akal = nil jujur, pemanggil menampilkan alasan.
    static func kecilkanFotoManual(_ data: Data) -> Data? {
        guard data.count <= 40_000_000, dataGambarSah(data),
              let img = UIImage(data: data),
              img.size.width > 0, img.size.height > 0 else { return nil }
        let sisi = min(512, min(img.size.width, img.size.height))
        let ukuran = CGSize(width: sisi, height: sisi)
        let skala = max(sisi / img.size.width, sisi / img.size.height)
        let gambarUkuran = CGSize(width: img.size.width * skala,
                                  height: img.size.height * skala)
        let asal = CGPoint(x: (sisi - gambarUkuran.width) / 2,
                           y: (sisi - gambarUkuran.height) / 2)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let kecil = UIGraphicsImageRenderer(size: ukuran, format: format).image { _ in
            img.draw(in: CGRect(origin: asal, size: gambarUkuran))
        }
        for mutu: CGFloat in [0.85, 0.7, 0.55, 0.4] {
            if let jpeg = kecil.jpegData(compressionQuality: mutu),
               jpeg.count <= 300_000 {
                return jpeg
            }
        }
        return nil
    }

    /// JS ekstraksi profil dari DOM halaman sesi ini saja.
    /// Mengembalikan JSON string {nama, sumber, foto} atau "" bila
    /// tidak terbukti. Halaman login (path login/auth / kolom kata
    /// sandi) tidak pernah menghasilkan profil.
    ///
    /// Nama, urutan bukti (selaras Windows + Android):
    /// 1) baris sidebar tepat di atas "Connected"/"Terhubung"
    ///    (innerText; laci sidebar HP yang tersembunyi dicoba juga
    ///    lewat textContent khusus aside/nav/sidebar);
    /// 2) nama di sekitar avatar terpilih (alt/aria/teks wadah);
    /// 3) aria-label tombol profil/akun.
    /// Foto: img kecil persegi terlihat dinilai konteksnya
    /// (profil/akun +40, sidebar +30, nama dekat +25, URL avatar
    /// +15, area chat utama -50, logo/favicon ditolak), ambang 35.
    /// Foto sekaligus dicoba diambil DI DALAM halaman ini (fetch
    /// credentials sesi akun ini) menjadi data URL di
    /// window.__msProfilData; Swift mem-poll-nya, URL https hanya
    /// cadangan. Tidak ada profil meyakinkan = kosong, tampilan
    /// jatuh ke huruf awal.
    static let kodeBacaProfil = #"""
    (function(){try{
    if(location.hostname.indexOf('muse.ai')<0)return '';
    if(/\/login|\/auth/.test(location.pathname))return '';
    if(document.querySelector('input[type=password]'))return '';
    var BAD=['settings','pengaturan','profile','profil','account','akun','menu','home','beranda','new chat','chat baru','search','cari','feed','goals','tujuan','connected','terhubung','free plan','paket gratis','power plan','maximum plan','paket power','paket maximum','upgrade','log out','logout','sign out','keluar','help','bantuan','notifications','notifikasi','muse logo','account settings','profile settings','pengaturan akun','pengaturan profil','my profile','profil saya','your profile','edit profile','edit profil','logo','avatar','user','pengguna','member','anggota','call','invite','undang','chats','ideas','memory','memori','history','riwayat','message','pesan','close','tutup','back','kembali','today','yesterday','tomorrow','hari ini','kemarin','besok','scheduled task','scheduled tasks','tugas terjadwal','download apps','get the muse app','search memory','cari memori','sign in','log in','masuk','try again','coba lagi'];
    function clean(s){if(!s)return '';
    var n=(''+s).replace(/\s+/g,' ').trim();
    n=n.replace(/^(foto profil|profile picture|profile photo|gambar profil|avatar)\s+(of|dari)?\s*[:\-]?\s*/i,'');
    n=n.replace(/\s*['\u2019]s\s+(avatar|profile picture|profile photo|foto profil)$/i,'');
    n=n.replace(/\s*[-\u00b7|]\s*(profile|profil|settings|pengaturan|account|akun)$/i,'');
    n=n.replace(/^[\s\u00b7|\-:,]+|[\s\u00b7|\-:,]+$/g,'').trim();
    if(!n||n.length>60)return '';
    if(n.indexOf('@')>=0||n.indexOf('/')>=0)return '';
    if(/\.(md|markdown|txt|text|pdf|doc|docx|xls|xlsx|ppt|pptx|csv|json|xml|zip|rar|7z|png|jpg|jpeg|gif|webp|heic|heif|avif|svg|bmp|tiff|mp4|mov|mp3|wav|m4a|ipa|apk|dmg|exe|html|htm)$/i.test(n))return '';
    if(n.indexOf(' ')<0&&/^[^\s.]+\.[A-Za-z0-9]{1,6}$/.test(n))return '';
    if(/^[0-9\s\-+.()]+$/.test(n))return '';
    if(/^\d+\s+(scheduled|tugas)/i.test(n))return '';
    if(BAD.indexOf(n.toLowerCase())>=0)return '';
    return n;}
    function namaConnected(){
    var wadah=document.querySelectorAll('aside,nav,[class*="sidebar" i],[class*="side-bar" i]');
    for(var mode=0;mode<2;mode++){
    for(var w=0;w<wadah.length;w++){
    var teks=mode===0?(wadah[w].innerText||''):(wadah[w].textContent||'');
    var baris=teks.split('\n').map(function(b){return b.replace(/\s+/g,' ').trim();}).filter(Boolean);
    for(var i=1;i<baris.length;i++){
    if(/^(connected|terhubung)$/i.test(baris[i])){
    var n=clean(baris[i-1]);
    if(n)return n;
    }}}}
    return '';}
    function ctxOf(el){var s='';var n=el;
    for(var i=0;i<6&&n;i++){
    s+=' '+((n.getAttribute&&((n.getAttribute('aria-label')||'')+' '+(n.getAttribute('title')||'')+' '+(n.getAttribute('data-testid')||'')))||'')+' '+(n.className&&n.className.baseVal!==undefined?n.className.baseVal:(n.className||''))+' '+(n.id||'');
    n=n.parentElement;}
    return s.toLowerCase();}
    function nameNear(img){
    var cands=[img.getAttribute('alt'),img.getAttribute('aria-label'),img.getAttribute('title')];
    var n=img;
    for(var i=0;i<4&&n;i++){
    if(n.getAttribute){var al=n.getAttribute('aria-label');
    if(al)cands.push(al.split(/[,\u00b7|]/)[0]);}
    var t=(n.innerText||n.textContent||'').trim();
    if(t&&t.length<=200){var lines=t.split('\n');
    for(var j=0;j<lines.length&&j<4;j++)cands.push(lines[j]);}
    n=n.parentElement;}
    for(var k=0;k<cands.length;k++){var c=clean(cands[k]);if(c)return c;}
    return '';}
    var best=null;
    var imgs=document.querySelectorAll('img');
    for(var i=0;i<imgs.length&&i<300;i++){var img=imgs[i];
    var src=img.currentSrc||img.src||'';
    if(!src||(src.indexOf('https://')!==0&&src.indexOf('data:image/')!==0))continue;
    if(/logo|favicon|sprite|placeholder|emoji|badge/i.test(src))continue;
    var altTeks=((img.getAttribute('alt')||'')+' '+(img.getAttribute('aria-label')||'')+' '+(img.getAttribute('title')||''));
    if(/\.(md|markdown|txt|pdf|docx?|xlsx?|pptx?|csv|zip|mp4|mp3)(\s|$)/i.test(altTeks))continue;
    if(/file|document|attachment|lampiran|berkas|doc-icon|filetype|file-icon/i.test(src+' '+altTeks))continue;
    if(img.closest('main,[role="main"],form,[class*="composer" i],[class*="message" i],[class*="attachment" i],[class*="lampiran" i],[data-testid*="message" i],[data-testid*="attachment" i],[contenteditable="true"]'))continue;
    var r=img.getBoundingClientRect();
    if(r.width<14||r.height<14||r.width>110||r.height>110)continue;
    var ratio=r.width/r.height;
    if(ratio<0.6||ratio>1.7)continue;
    var st=window.getComputedStyle(img);
    if(st.display==='none'||st.visibility==='hidden'||st.opacity==='0')continue;
    var score=10;
    var ctx=ctxOf(img);
    var strong=/profile|profil|account|akun|settings|pengaturan|avatar|user-menu|usermenu/.test(ctx);
    if(strong)score+=40;
    if(img.closest('nav,aside,[class*="sidebar" i],[class*="side-bar" i]'))score+=30;
    if(img.closest('header'))score+=10;
    var diSidebar=!!img.closest('nav,aside,[class*="sidebar" i],[class*="side-bar" i]');
    if(/avatar|profile|photo|user|picture/i.test(src))score+=15;
    var wadahTeks='';
    var wadah=img.closest('button,a,[role="button"],li,div');
    if(wadah)wadahTeks=(wadah.innerText||'').slice(0,200);
    var adaConnected=/connected|terhubung/i.test(wadahTeks);
    if(adaConnected)score+=50;
    var nm=nameNear(img);
    if(nm&&nm.toLowerCase()!=='muse')score+=25;
    else if(nm&&strong)score+=25;
    else nm='';
    var radius='';try{radius=st.borderRadius||'';}catch(e){}
    if(/50%|999|100%/.test(radius))score+=20;
    if(r.left<340||r.top<100)score+=5;
    if(!best||score>best.score)best={score:score,name:nm,photo:src,strong:strong,connected:adaConnected,sidebar:diSidebar};}
    var nama=namaConnected();var sumber=nama?'connected':'';
    var foto='';
    if(best&&best.score>=55&&(best.strong||best.connected||(best.sidebar&&best.name))){
    foto=best.photo;
    if(!nama&&best.name){nama=best.name;sumber='avatar';}}
    if(!nama){
    var btns=document.querySelectorAll('[aria-label*="profile" i],[aria-label*="profil" i],[aria-label*="account" i],[aria-label*="akun" i]');
    for(var b=0;b<btns.length;b++){
    var al2=btns[b].getAttribute('aria-label')||'';
    var nm2=clean(al2.split(/[,\u00b7|]/)[0]);
    if(nm2&&nm2.toLowerCase()!=='muse'){nama=nm2;sumber='aria';break;}}}
    if(!nama&&!foto)return '';
    window.__msProfilData='';
    var adaData=false;
    if(foto){
    if(foto.indexOf('data:image/')===0&&foto.indexOf('data:image/svg')!==0){
    if(foto.length<=900000){window.__msProfilData=foto;adaData=true;}
    foto='';
    }else{
    adaData=true;
    try{fetch(foto,{credentials:'include'})
    .then(function(resp){return resp.blob();})
    .then(function(blob){
    if(!blob||blob.size>700000||blob.type.indexOf('image/')!==0||blob.type.indexOf('svg')>=0)return;
    var fr=new FileReader();
    fr.onload=function(){window.__msProfilData=''+fr.result;};
    fr.readAsDataURL(blob);})
    .catch(function(){});}catch(e){}
    }}
    return JSON.stringify({nama:nama,sumber:sumber,foto:foto,data:adaData});
    }catch(e){return '';}})()
    """#

    /// Poll data foto hasil fetch di dalam halaman sesi itu.
    static let kodeDataFotoProfil =
        "(function(){try{return window.__msProfilData||'';}catch(e){return '';}})()"
}
