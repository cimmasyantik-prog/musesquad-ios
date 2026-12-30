import SwiftUI
import WebKit
import AuthenticationServices
import SafariServices
import PhotosUI
import UniformTypeIdentifiers

/// Pencatat bukti uji OAuth di simulator (aktif hanya dengan argumen
/// peluncuran -ujiOAuth). Menulis peristiwa cegatan/login aman ke
/// Documents/uji-oauth.log supaya bisa ditarik dan diperiksa terukur.
enum CatatUji {
    static var aktif: Bool { ProcessInfo.processInfo.arguments.contains("-ujiOAuth") || ProcessInfo.processInfo.arguments.contains("-ujiGantiSesi") || ProcessInfo.processInfo.arguments.contains("-ujiTalk") || ProcessInfo.processInfo.arguments.contains("-ujiFotoUpload") }
    static func tulis(_ teks: String) {
        guard aktif else { return }
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let berkas = dir.appendingPathComponent("uji-oauth.log")
        let baris = "\(Date()) \(teks)\n"
        if let h = try? FileHandle(forWritingTo: berkas) {
            h.seekToEndOfFile(); h.write(Data(baris.utf8)); try? h.close()
        } else { try? baris.write(to: berkas, atomically: true, encoding: .utf8) }
        NSLog("[UjiOAuth] %@", teks)
    }
}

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


/// Deteksi balasan sesi langsung (bukan Talk): saat pengguna mengirim pesan
/// di sesi, pantau teks sesudah prompt-nya; begitu balasan tumbuh lalu stabil
/// dan tombol berhenti hilang, laporkan ke native untuk banner notifikasi.
/// Tanpa ini notifikasi hanya datang dari Talk/cek token/unduhan, bukan dari
/// sesi yang sedang menjawab — penyebab "notifikasi tidak ada masuk".
let skripBalasan = """
(function(){
 if(window.__msBalasan)return; window.__msBalasan=true;
 var pantau=null;
 function teksComposer(){
   var ta=document.querySelector('textarea')||document.querySelector('[contenteditable="true"]');
   if(!ta)return '';
   return (ta.value!==undefined?ta.value:ta.innerText||'').trim();
 }
 window.__msAmbilBalasan=function(prompt){
   var main=document.querySelector('main')||document.body;
   var t=main.innerText||'';
   var i=t.lastIndexOf(prompt);
   if(i<0)return JSON.stringify({teks:'',berhenti:false});
   var s=t.substring(i+prompt.length);
   var buang=['Message','Pesan','Chatbericht','Chats','Call','Invite','Connected','See all','Yesterday','Today','Search memory'];
   s=s.split('\n').filter(function(l){var x=l.trim();if(!x)return false;
     for(var k=0;k<buang.length;k++){if(x===buang[k]||x.indexOf('scheduled task')>=0)return false;}
     return true;}).join('\n').trim();
   var berhenti=[...document.querySelectorAll('button')].some(function(b){
     return /stop|berhenti/i.test(b.getAttribute('aria-label')||'');});
   return JSON.stringify({teks:s.slice(0,300),berhenti:berhenti});
 };
 function mulai(prompt){
   if(!prompt||prompt.length<2)return;
   // Beri tahu native SEGERA: native menyalakan penjaga latar (iOS
   // membekukan aplikasi di latar, timer JS ini ikut mati) dan memolling
   // __msAmbilBalasan dari native tiap 3 detik.
   try{window.webkit.messageHandlers.balasan.postMessage({jenis:'mulai',prompt:prompt});}catch(e){}
   if(pantau)clearInterval(pantau.timer);
   var keadaan={prompt:prompt,terakhir:'',stabil:0,awal:Date.now()};
   keadaan.timer=setInterval(function(){
     if(Date.now()-keadaan.awal>600000){clearInterval(keadaan.timer);pantau=null;return;}
     var main=document.querySelector('main')||document.body;
     var t=main.innerText||'';
     var i=t.lastIndexOf(keadaan.prompt);
     if(i<0)return;
     var s=t.substring(i+keadaan.prompt.length);
     var buang=['Message','Pesan','Chatbericht','Chats','Call','Invite','Connected','See all','Yesterday','Today','Search memory'];
     s=s.split('\\n').filter(function(l){var x=l.trim();if(!x)return false;
       for(var k=0;k<buang.length;k++){if(x===buang[k]||x.indexOf('scheduled task')>=0)return false;}
       return true;}).join('\\n').trim();
     var berhenti=[...document.querySelectorAll('button')].some(function(b){
       return /stop|berhenti/i.test(b.getAttribute('aria-label')||'');});
     if(s.length<10||berhenti||/thinking|berpikir/i.test(s)&&s.length<40){keadaan.stabil=0;return;}
     if(s===keadaan.terakhir){keadaan.stabil++;}
     else{keadaan.terakhir=s;keadaan.stabil=0;}
     if(keadaan.stabil>=3){
       clearInterval(keadaan.timer);pantau=null;
       try{window.webkit.messageHandlers.balasan.postMessage({jenis:'selesai',teks:s.slice(0,300)});}catch(e){}
     }
   },1500);
   pantau=keadaan;
 }
 document.addEventListener('keydown',function(ev){
   if(ev.key==='Enter'&&!ev.shiftKey){
     var ta=ev.target;
     if(ta&&(ta.tagName==='TEXTAREA'||ta.isContentEditable))mulai(teksComposer());
   }
 },true);
 document.addEventListener('click',function(ev){
   var b=ev.target&&ev.target.closest?ev.target.closest('button'):null;
   if(!b)return;
   if(/send|kirim/i.test(b.getAttribute('aria-label')||''))mulai(teksComposer());
 },true);
})();
"""


/// Unggahan lampiran: WKWebView tidak mendukung showOpenFilePicker dan
/// pemilih file bawaannya sering tidak muncul/mentok di halaman muse.ai
/// ("upload file susah sekali terkirim"). Klik input file dan panggilan
/// showOpenFilePicker dialihkan ke pemilih native (Foto/File/Kamera);
/// berkas pilihan disuntikkan balik sebagai File sungguhan berpotongan
/// (file besar tidak jadi satu string raksasa). Progres/gagal unggahan
/// XHR+fetch dilaporkan ke native untuk status + Coba lagi.
let skripUnggahan = """
(function(){
 if(window.__msUnggahan)return; window.__msUnggahan=true;
 var inputTerakhir=null, resolverPicker=null, suntik=null;
 function lapor(p){try{window.webkit.messageHandlers.unggahan.postMessage(p);}catch(e){}}
 document.addEventListener('click',function(ev){
   var t=ev.target;
   if(t&&t.tagName==='INPUT'&&t.type==='file'){
     ev.preventDefault(); ev.stopPropagation();
     inputTerakhir=t;
     lapor({jenis:'pilih',accept:t.accept||'',multiple:!!t.multiple});
   }
 },true);
 window.showOpenFilePicker=function(opts){
   return new Promise(function(resolve,reject){
     resolverPicker={resolve:resolve,reject:reject};
     lapor({jenis:'pilih',accept:'',multiple:!!(opts&&opts.multiple)});
   });
 };
 window.__msMulaiSuntik=function(nama,tipe){suntik={nama:nama,tipe:tipe||'application/octet-stream',bagian:[]};};
 window.__msPotonganSuntik=function(b64){
   if(!suntik)return;
   var bin=atob(b64), arr=new Uint8Array(bin.length);
   for(var i=0;i<bin.length;i++)arr[i]=bin.charCodeAt(i);
   suntik.bagian.push(arr);
 };
 window.__msSelesaiSuntik=function(){
   if(!suntik)return 'tidak-ada-suntikan';
   var berkas=new File(suntik.bagian,suntik.nama,{type:suntik.tipe,lastModified:Date.now()});
   suntik=null;
   if(resolverPicker){
     var r=resolverPicker; resolverPicker=null;
     r.resolve([{kind:'file',name:berkas.name,getFile:function(){return Promise.resolve(berkas);}}]);
     return 'picker-selesai';
   }
   var input=inputTerakhir||document.querySelector('input[type=file]');
   try{
     var dt=new DataTransfer(); dt.items.add(berkas);
     if(input){
       input.files=dt.files;
       input.dispatchEvent(new Event('input',{bubbles:true}));
       input.dispatchEvent(new Event('change',{bubbles:true}));
       return 'tersuntik:'+berkas.name+':'+berkas.size;
     }
     // Jalur showOpenFilePicker berkas ke-2 dst: resolver picker
     // sudah dipakai berkas pertama dan tidak ada input file.
     // Tempel ke composer (chat menerima paste file), jangan
     // buang berkas sisanya diam-diam.
     var comp=document.querySelector('[contenteditable="true"],textarea');
     if(comp){
       comp.focus();
       var ev=new ClipboardEvent('paste',{bubbles:true,cancelable:true,clipboardData:dt});
       comp.dispatchEvent(ev);
       return 'tersuntik-tempel:'+berkas.name+':'+berkas.size;
     }
     return 'input-tidak-ada';
   }catch(e){return 'gagal-set-files:'+e.message;}
 };
 // Jumlah lampiran yang SUDAH terpasang di composer (tombol hapus
 // lampiran di sekitar kolom ketik), bukti halaman menerima satu
 // berkas sebelum berkas antre berikutnya disuntikkan. Lampiran
 // di riwayat chat tidak ikut dihitung (di luar wadah composer).
 window.__msHitungLampiran=function(){
   try{
     var comp=document.querySelector('[contenteditable="true"],textarea');
     var wadah=comp, naik=0;
     while(wadah&&naik<7&&wadah.parentElement){wadah=wadah.parentElement;naik++;}
     var akar=wadah||document;
     var n=0, btns=akar.querySelectorAll('button[aria-label]');
     for(var i=0;i<btns.length;i++){
       var ra=(btns[i].getAttribute('aria-label')||'').toLowerCase();
       if(ra.indexOf('remove attachment')>=0||ra.indexOf('hapus lampiran')>=0
          ||ra.indexOf('remove file')>=0||ra.indexOf('hapus berkas')>=0)n++;
     }
     return n;
   }catch(e){return -1;}
 };
 window.__msBatalSuntik=function(){
   suntik=null;
   if(resolverPicker){var r=resolverPicker;resolverPicker=null;
     try{r.reject(new DOMException('Dibatalkan','AbortError'));}catch(e){r.reject(new Error('Dibatalkan'));}}
 };
 function urlUnggahan(u){return /upload|attachment|media|files?\\b|unggah/i.test(String(u||''));}
 var openAsli=XMLHttpRequest.prototype.open, sendAsli=XMLHttpRequest.prototype.send;
 XMLHttpRequest.prototype.open=function(m,u){this.__msUrl=u;return openAsli.apply(this,arguments);};
 XMLHttpRequest.prototype.send=function(body){
   var xhr=this, pantau=(body instanceof FormData)||urlUnggahan(xhr.__msUrl);
   if(pantau){
     lapor({jenis:'progres',persen:0});
     try{xhr.upload.addEventListener('progress',function(ev){
       if(ev.lengthComputable)lapor({jenis:'progres',persen:Math.round(ev.loaded*100/ev.total)});
     });}catch(e){}
     xhr.addEventListener('load',function(){
       if(xhr.status>=200&&xhr.status<300)lapor({jenis:'selesai'});
       else lapor({jenis:'gagal',alasan:'Server menolak unggahan (HTTP '+xhr.status+')'});
     });
     xhr.addEventListener('error',function(){lapor({jenis:'gagal',alasan:'Jaringan putus saat mengunggah — periksa VPN/koneksi'});});
     xhr.addEventListener('timeout',function(){lapor({jenis:'gagal',alasan:'Unggahan kehabisan waktu — jaringan/VPN lambat'});});
   }
   return sendAsli.apply(this,arguments);
 };
 if(window.fetch){
   var fetchAsli=window.fetch.bind(window);
   window.fetch=function(input,init){
     var url=(typeof input==='string')?input:(input&&input.url);
     var pantau=(init&&init.body instanceof FormData)||urlUnggahan(url);
     if(pantau)lapor({jenis:'progres',persen:-1});
     var janji=fetchAsli(input,init);
     if(pantau){
       janji.then(function(r){
         if(r.ok)lapor({jenis:'selesai'});
         else lapor({jenis:'gagal',alasan:'Server menolak unggahan (HTTP '+r.status+')'});
       }).catch(function(e){lapor({jenis:'gagal',alasan:'Jaringan putus saat mengunggah: '+e.message});});
     }
     return janji;
   };
 }
})();
"""


/// Probe koneksi sesi: bekerja (tombol berhenti), banner
/// terputus/menyambung (elemen kecil saja supaya isi chat yang
/// membahas "terputus" tidak ikut), panjang ketikan composer,
/// lampiran terpasang, online, visibilitas halaman.
let skripProbeKoneksi = """
(function(){try{
 var working=false;
 var btns=document.querySelectorAll('button');
 for(var i=0;i<btns.length;i++){
  var al=(btns[i].getAttribute('aria-label')||'').toLowerCase();
  if(al.indexOf('stop')>=0||al.indexOf('berhenti')>=0){working=true;break;}}
 var disc=false,recon=false;
 var reDisc=/tidak terhubung|koneksi terputus|terputus dari|disconnected|connection lost|you are offline|anda offline|sedang offline|something went wrong/i;
 var reRecon=/reconnecting|menyambung(kan)? ulang|menghubungkan ulang/i;
 var els=document.querySelectorAll('div,span,p,[role=alert],[role=status]');
 for(var j=0;j<els.length;j++){
  var t=(els[j].textContent||'').trim(); if(els[j].children.length>2)continue;
  if(!t||t.length>140)continue;
  if(reDisc.test(t))disc=true;
  else if(reRecon.test(t))recon=true;
  if(disc&&recon)break;}
 var draft=0;
 var tas=document.querySelectorAll('textarea,[contenteditable="true"]');
 for(var k=0;k<tas.length;k++){
  var v=tas[k].value!==undefined?tas[k].value:(tas[k].innerText||'');
  draft=Math.max(draft,(v||'').trim().length);}
 var att=false;
 var fis=document.querySelectorAll('input[type=file]');
 for(var m=0;m<fis.length;m++){if(fis[m].files&&fis[m].files.length>0)att=true;}
 if(!att){var rm=document.querySelectorAll('button[aria-label]');
  for(var n=0;n<rm.length;n++){
   var ra=(rm[n].getAttribute('aria-label')||'').toLowerCase();
   if(ra.indexOf('remove attachment')>=0||ra.indexOf('hapus lampiran')>=0){att=true;break;}}}
 return JSON.stringify({vis:document.visibilityState||'',
  online:navigator.onLine!==false,working:working,
  disconnected:disc,reconnecting:recon,draft:draft,attachment:att});
}catch(e){return '';}})()
"""

/// Bangunkan halaman: peristiwa yang didengarkan klien web untuk
/// menyambung ulang websocket-nya + klik tombol sambung-ulang
/// halaman sendiri bila ada. Tidak menyentuh composer/ketikan.
let skripBangunkan = """
(function(){try{
 try{document.dispatchEvent(new Event('visibilitychange'));}catch(e){}
 try{window.dispatchEvent(new Event('focus'));}catch(e){}
 try{window.dispatchEvent(new Event('online'));}catch(e){}
 try{window.dispatchEvent(new PageTransitionEvent('pageshow'));}
 catch(e){try{window.dispatchEvent(new Event('pageshow'));}catch(e2){}}
 var btns=document.querySelectorAll('button,a');
 for(var i=0;i<btns.length;i++){
  var t=((btns[i].textContent||'')+' '+(btns[i].getAttribute('aria-label')||'')).trim().toLowerCase();
  if(t.length<=40&&/reconnect|sambung(kan)? ulang|hubungkan ulang/.test(t)){btns[i].click();break;}}
 return 'bangun';
}catch(e){return '';}})()
"""

/// Keputusan bangun sesi (cermin SessionWakeLogic Android):
/// muat ulang lembut HANYA terbukti terputus sesudah dibangunkan
/// berulang DAN tanpa ketikan/lampiran/unggahan/bekerja.
enum KeputusanBangun {
    case sehat, bangunkan, muatUlang, tahanDraf, tahanOffline, tidakDiketahui
    var labelStatus: String {
        switch self {
        case .sehat: return "Terhubung"
        case .bangunkan, .muatUlang, .tidakDiketahui: return "Menyambung ulang…"
        case .tahanOffline: return "Terputus (offline)"
        case .tahanDraf: return "Terputus"
        }
    }
}
struct HasilProbe {
    var valid = false
    var online = true
    var working = false
    var disconnected = false
    var reconnecting = false
    var draft = 0
    var attachment = false
    var vis = ""
    static func urai(_ mentah: Any?) -> HasilProbe {
        var h = HasilProbe()
        guard let teks = mentah as? String,
              let data = teks.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return h }
        h.valid = true
        h.online = (obj["online"] as? Bool) ?? true
        h.working = (obj["working"] as? Bool) ?? false
        h.disconnected = (obj["disconnected"] as? Bool) ?? false
        h.reconnecting = (obj["reconnecting"] as? Bool) ?? false
        h.draft = (obj["draft"] as? NSNumber)?.intValue ?? 0
        h.attachment = (obj["attachment"] as? Bool) ?? false
        h.vis = (obj["vis"] as? String) ?? ""
        return h
    }
    func keputusan(percobaan: Int, baruReload: Bool, unggahanBerjalan: Bool) -> KeputusanBangun {
        if !valid { return .tidakDiketahui }
        if working { return .sehat }
        if !disconnected && !reconnecting { return .sehat }
        if !online { return .tahanOffline }
        if draft > 0 || attachment || unggahanBerjalan {
            return percobaan < 2 ? .bangunkan : .tahanDraf
        }
        if percobaan < 2 { return .bangunkan }
        if baruReload { return .tahanDraf }
        return .muatUlang
    }
    var amanDimuatUlang: Bool {
        valid && !working && draft == 0 && !attachment
    }
}

/// Skrip region document-start: halaman membaca zona waktu/bahasa region
/// jaringan (mis. Europe/Amsterdam + nl-NL saat VPN Belanda), bukan zona
/// perangkat (Asia/Makassar). Menimpa Intl.DateTimeFormat (resolvedOptions
/// timeZone+locale), Intl lain (locale bawaan), Date.getTimezoneOffset,
/// Date.toLocale*/toString, navigator.language/languages, dan menambah
/// Accept-Language pada fetch/XHR ke asal yang sama / muse.ai.
/// Batas jujur: ini mengubah yang dibaca halaman di perangkat; negara IP
/// tetap dari VPN jaringan HP, dan region akun di server Muse tidak berubah.
func skripRegion() -> String? {
    guard let r = RegionOtomatis.terkini else { return nil }
    func json(_ nilai: Any) -> String {
        (try? JSONSerialization.data(withJSONObject: [nilai]))
            .flatMap { String(data: $0, encoding: .utf8) }
            .map { String($0.dropFirst().dropLast()) } ?? "\"\""
    }
    return """
    (function(){
     var TZ=\(json(r.zona)), LOCALE=\(json(r.localeBCP47)), BAHASA=\(json(r.daftarBahasa)), ACCEPT=\(json(r.acceptLanguage));
     var kunci=TZ+"|"+LOCALE;
     if(window.__msRegionKunci===kunci)return; window.__msRegionKunci=kunci;
     var OrigDTF=Intl.DateTimeFormat;
     function DTF(locales,options){
       if(!(this instanceof DTF))return new DTF(locales,options);
       options=Object.assign({},options);
       if(!options.timeZone)options.timeZone=TZ;
       if(locales===undefined)locales=LOCALE;
       return new OrigDTF(locales,options);
     }
     DTF.prototype=OrigDTF.prototype;
     if(OrigDTF.supportedLocalesOf)DTF.supportedLocalesOf=OrigDTF.supportedLocalesOf.bind(OrigDTF);
     try{Object.defineProperty(Intl,"DateTimeFormat",{value:DTF,writable:true,configurable:true});}catch(e){Intl.DateTimeFormat=DTF;}
     ["NumberFormat","Collator","PluralRules","RelativeTimeFormat","ListFormat","DisplayNames","Segmenter"].forEach(function(nama){
       var Orig=Intl[nama]; if(!Orig)return;
       function Bungkus(locales,options){
         if(!(this instanceof Bungkus))return new Bungkus(locales,options);
         if(locales===undefined)locales=LOCALE;
         return new Orig(locales,options);
       }
       Bungkus.prototype=Orig.prototype;
       if(Orig.supportedLocalesOf)Bungkus.supportedLocalesOf=Orig.supportedLocalesOf.bind(Orig);
       try{Object.defineProperty(Intl,nama,{value:Bungkus,writable:true,configurable:true});}catch(e){Intl[nama]=Bungkus;}
     });
     var fmtBagian=new OrigDTF("en-US",{timeZone:TZ,year:"numeric",month:"2-digit",day:"2-digit",hour:"2-digit",minute:"2-digit",second:"2-digit",hourCycle:"h23"});
     function offsetTimur(tanggal){
       var p={}; fmtBagian.formatToParts(tanggal).forEach(function(x){p[x.type]=x.value;});
       var dinding=Date.UTC(+p.year,+p.month-1,+p.day,+p.hour%24,+p.minute,+p.second);
       return Math.round((dinding-Math.floor(tanggal.getTime()/1000)*1000)/60000);
     }
     Date.prototype.getTimezoneOffset=function(){
       if(isNaN(this.getTime()))return NaN;
       return -offsetTimur(this);
     };
     ["toLocaleString","toLocaleDateString","toLocaleTimeString"].forEach(function(nama){
       var asli=Date.prototype[nama];
       Date.prototype[nama]=function(locales,options){
         options=Object.assign({},options);
         if(!options.timeZone)options.timeZone=TZ;
         if(locales===undefined)locales=LOCALE;
         return asli.call(this,locales,options);
       };
     });
     function namaZona(tanggal){
       try{
         var p=new OrigDTF("en-US",{timeZone:TZ,timeZoneName:"long"}).formatToParts(tanggal);
         for(var i=0;i<p.length;i++)if(p[i].type==="timeZoneName")return p[i].value;
       }catch(e){}
       return TZ;
     }
     function gmt(tanggal){
       var o=offsetTimur(tanggal), tanda=o<0?"-":"+", a=Math.abs(o);
       function dua(x){return (x<10?"0":"")+x;}
       return "GMT"+tanda+dua(Math.floor(a/60))+dua(a%60);
     }
     Date.prototype.toDateString=function(){
       if(isNaN(this.getTime()))return "Invalid Date";
       return new OrigDTF("en-US",{timeZone:TZ,weekday:"short",month:"short",day:"2-digit",year:"numeric"}).format(this).replace(/,/g,"");
     };
     Date.prototype.toTimeString=function(){
       if(isNaN(this.getTime()))return "Invalid Date";
       var jam=new OrigDTF("en-GB",{timeZone:TZ,hour:"2-digit",minute:"2-digit",second:"2-digit",hourCycle:"h23"}).format(this);
       return jam+" "+gmt(this)+" ("+namaZona(this)+")";
     };
     Date.prototype.toString=function(){
       if(isNaN(this.getTime()))return "Invalid Date";
       return this.toDateString()+" "+this.toTimeString();
     };
     try{
       Object.defineProperty(Navigator.prototype,"language",{get:function(){return LOCALE;},configurable:true});
       Object.defineProperty(Navigator.prototype,"languages",{get:function(){return Object.freeze(BAHASA.slice());},configurable:true});
     }catch(e){
       try{Object.defineProperty(navigator,"language",{get:function(){return LOCALE;},configurable:true});}catch(e2){}
       try{Object.defineProperty(navigator,"languages",{get:function(){return Object.freeze(BAHASA.slice());},configurable:true});}catch(e3){}
     }
     function pasangLang(){try{if(document.documentElement)document.documentElement.lang=LOCALE;}catch(e){}}
     pasangLang();
     document.addEventListener("DOMContentLoaded",pasangLang);
     if(window.fetch){
       var fetchAsli=window.fetch.bind(window);
       window.fetch=function(input,init){
         try{
           var mentah=(typeof input==="string")?input:(input&&input.url);
           var url=new URL(mentah,location.href);
           if(url.origin===location.origin||/(^|\\.)muse\\.ai$/.test(url.hostname)){
             init=Object.assign({},init);
             var h=new Headers(init.headers||((typeof input!=="string"&&input)?input.headers:undefined));
             if(!h.has("Accept-Language"))h.set("Accept-Language",ACCEPT);
             init.headers=h;
           }
         }catch(e){}
         return fetchAsli(input,init);
       };
     }
     if(window.XMLHttpRequest){
       var openAsli=XMLHttpRequest.prototype.open, sendAsli=XMLHttpRequest.prototype.send;
       XMLHttpRequest.prototype.open=function(metode,url){
         this.__msUrl=url;
         return openAsli.apply(this,arguments);
       };
       XMLHttpRequest.prototype.send=function(){
         try{
           var url=new URL(this.__msUrl,location.href);
           if(url.origin===location.origin||/(^|\\.)muse\\.ai$/.test(url.hostname))
             this.setRequestHeader("Accept-Language",ACCEPT);
         }catch(e){}
         return sendAsli.apply(this,arguments);
       };
     }
    })();
    """
}

/// Permintaan muatan dengan Accept-Language region jaringan.
func permintaanRegion(_ url: URL) -> URLRequest {
    var req = URLRequest(url: url)
    if let r = RegionOtomatis.terkini {
        req.setValue(r.acceptLanguage, forHTTPHeaderField: "Accept-Language")
    }
    return req
}

/// Pasang semua skrip pengguna (region paling dulu, document-start).
/// Dipanggil ulang saat region berubah sebelum sesi dimuat ulang.
func pasangSemuaSkrip(_ ucc: WKUserContentController, adaHandler: Bool) {
    ucc.removeAllUserScripts()
    if let s = skripRegion() {
        ucc.addUserScript(WKUserScript(source: s, injectionTime: .atDocumentStart, forMainFrameOnly: false))
    }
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
    ucc.addUserScript(sembunyiBanner)
    if adaHandler {
        ucc.addUserScript(WKUserScript(source: skripGambar, injectionTime: .atDocumentEnd, forMainFrameOnly: false))
        ucc.addUserScript(WKUserScript(source: skripUnduhan, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        ucc.addUserScript(WKUserScript(source: skripBalasan, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        ucc.addUserScript(WKUserScript(source: skripUnggahan, injectionTime: .atDocumentStart, forMainFrameOnly: true))
    }
}

func buatWebView(akun: Akun, handlerUnduhan: WKScriptMessageHandler? = nil) -> WKWebView {
    let cfg = WKWebViewConfiguration()
    cfg.websiteDataStore = WKWebsiteDataStore(forIdentifier: akun.id)
    cfg.allowsInlineMediaPlayback = true
    cfg.preferences.javaScriptCanOpenWindowsAutomatically = true
    if let h = handlerUnduhan {
        cfg.userContentController.add(h, name: "unduhan")
        cfg.userContentController.add(h, name: "gambar")
        cfg.userContentController.add(h, name: "balasan")
        cfg.userContentController.add(h, name: "unggahan")
    }
    pasangSemuaSkrip(cfg.userContentController, adaHandler: handlerUnduhan != nil)
    let wv = WKWebView(frame: .zero, configuration: cfg)
    // UA Safari penuh: tanpa token Safari/ Google menolak OAuth di
    // WKWebView (disallowed_useragent -> putih). Dengan ini alur
    // konektor tetap di popup data store sesi akun ini, jadi cookie
    // sesi Muse, state OAuth, dan postMessage ke opener tidak hilang
    // seperti saat dilempar ke lembar ephemeral (v1.0.13: Google
    // selesai tapi MuseSquad tetap belum terhubung).
    wv.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
    wv.isOpaque = true
    wv.backgroundColor = UIColor(red: 0.06, green: 0.06, blue: 0.11, alpha: 1)
    wv.scrollView.backgroundColor = wv.backgroundColor
    wv.scrollView.contentInsetAdjustmentBehavior = .never
    wv.allowsBackForwardNavigationGestures = true
    return wv
}

final class SesiWeb: ObservableObject {
    /// Snapshot akun sesi ini; diperbarui di untuk(_:) supaya sesudah
    /// Edit Nama (v1.0.23) notifikasi/status sesi memakai nama baru,
    /// bukan nama lama saat sesi pertama dibuat.
    private(set) var akun: Akun
    /// Cache per akun: ganti sesi lewat dropdown tidak memuat ulang halaman
    /// (penting saat VPN lambat) dan cache gambar persisten per data store.
    /// WebView dipegang KUAT (v1.0.16): dulu weak + view dilepas dari
    /// hierarki saat ganti sesi, jadi halaman/websocket sesi sebelumnya
    /// dibekukan/dibuang dan kembali tampil "tidak konek" sampai refresh
    /// manual. Sekarang sesi yang pernah dibuka tetap bertumpuk hidup di
    /// belakang sesi aktif; cache dibatasi LRU 6 dan yang sedang bekerja
    /// tidak dibuang.
    private static var cache: [UUID: SesiWeb] = [:]
    private static var urutanPakai: [UUID] = []
    private static var pengamatRegion: NSObjectProtocol?
    /// URL awal khusus uji simulator ganti sesi (server lokal runner).
    static var urlAwalUji: [UUID: URL] = [:]
    static func untuk(_ akun: Akun) -> SesiWeb {
        pasangPengamatRegion()
        if let ada = cache[akun.id] {
            if ada.akun != akun { ada.akun = akun }
            urutanPakai.removeAll { $0 == akun.id }
            urutanPakai.append(akun.id)
            return ada
        }
        let baru = SesiWeb(akun); cache[akun.id] = baru
        urutanPakai.append(akun.id)
        pangkasCache(kecuali: akun.id)
        return baru
    }
    /// Status koneksi terakhir sesi ini tanpa membuat sesi baru
    /// (untuk dropdown ganti sesi).
    static func statusCache(_ id: UUID) -> String? {
        guard let s = cache[id], !s.statusKoneksi.isEmpty else { return nil }
        return s.statusKoneksi
    }
    /// Bangunkan webview sesi akun ini bila sudah ada di cache
    /// (dipanggil MesinTalk sebelum kirim): websocket sesi latar yang
    /// dibekukan iOS disambung ulang lebih dulu, bukan langsung
    /// dihitung gagal. Belum pernah dibuka = tidak membuat sesi baru.
    static func bangunkanCache(_ id: UUID) {
        cache[id]?.koordinator?.bangunkanSesi(alasan: "talk")
    }
    /// Webview sesi akun ini bila sudah pernah dibuka (cek silang
    /// Talk v1.0.22: balasan yang sudah tampil di sesi diambil dari
    /// sini bila webview Talk sendiri belum membacanya). Tidak
    /// membuat sesi baru.
    static func webViewCache(_ id: UUID) -> WKWebView? {
        cache[id]?.webView
    }
    private static func pangkasCache(kecuali keepId: UUID) {
        while cache.count > 6 {
            guard let korbanId = urutanPakai.first(where: { id in
                id != keepId && cache[id]?.bekerja != true
                    && cache[id]?.aktifTampil != true
            }), let korban = cache.removeValue(forKey: korbanId) else { return }
            urutanPakai.removeAll { $0 == korbanId }
            korban.webView?.stopLoading()
            korban.webView?.removeFromSuperview()
            korban.webView = nil
            korban.koordinator = nil
        }
    }
    /// Setiap sesi ikut region VPN aktif: saat negara VPN berubah, SEMUA
    /// webview sesi di cache (tampil maupun tidak) dipasang ulang skrip
    /// region-nya dan dimuat ulang. Sesi yang belum pernah dibuka memakai
    /// region terkini saat pertama dibuat; Talk memakai region aktif saat
    /// kirim. Pengecekan regionDiterapkan mencegah muat ulang dobel.
    private static func pasangPengamatRegion() {
        guard pengamatRegion == nil else { return }
        pengamatRegion = NotificationCenter.default.addObserver(
            forName: RegionOtomatis.namaBerubah, object: nil, queue: .main) { _ in
            // Region berubah: sesi dibangunkan+diprobe, bukan
            // dimuat ulang paksa — ketikan/progres sesi latar
            // tidak boleh hilang; yang tidak aman ditunda
            // sampai sesi itu dibuka lagi (lihat bangunkanSesi).
            for sesi in cache.values {
                sesi.koordinator?.bangunkanSesi(alasan: "region-berubah")
            }
        }
    }
    @Published var memuat = false
    @Published var progresMuat: Double = 0
    @Published var gambarDiketuk: String?
    @Published var bisaKembali = false
    @Published var statusUnduhan = ""
    @Published var statusUnggahan = ""
    @Published var unggahanGagal = false
    @Published var progresUnggahan: Double = -1
    @Published var berkasUnduhan: URL?
    @Published var tampilBagikan = false
    @Published var sesiHabis = false
    /// Status koneksi jujur dari probe halaman: Terhubung /
    /// Bekerja / Menyambung ulang… / Terputus (offline).
    @Published var statusKoneksi = ""
    /// Pesan strip koneksi (menyambung ulang / ketikan aman).
    @Published var pesanKoneksi = ""
    /// Sesi sedang menjawab (pantau balasan/probe): jangan dibuang.
    var bekerja = false
    /// Sesi sedang tampil di depan (diatur SesiAkunView).
    var aktifTampil = false
    /// Tautan skema aplikasi luar (mis. googlegmail://, tel:) yang ditahan:
    /// ditampilkan sebagai pilihan jujur di dalam aplikasi, tidak langsung
    /// melempar pengguna keluar ke aplikasi iPhone/Safari.
    @Published var tautanLuar: URL?
    /// Host halaman sesi saat ini, untuk tombol kembali ke Muse sesudah
    /// menghubungkan Gmail/Kalender/OAuth di webview yang sama.
    @Published var hostSaatIni = ""
    /// Halaman luar (mis. OAuth Google) putih/mentok: alasan jujur +
    /// pilihan Login aman / Coba lagi / Kembali ke Muse, bukan layar
    /// putih diam seperti bukti IMG_1368.
    @Published var gagalHalaman: String?
    /// Log navigasi terakhir (host+path saja) untuk diagnosis layar
    /// putih connect: tampil di kartu gagal supaya alur aslinya terlihat.
    @Published var logNavigasi: [String] = []
    /// URL OAuth terakhir yang dicegat, untuk tombol Login aman.
    var urlOAuthTerakhir: URL?
    /// URL muse.ai terakhir sesi ini (termasuk jalur chat SPA),
    /// dicatat sebelum navigasi/popup keluar: tombol Kembali ke
    /// Muse memuat ini bila riwayat webview tidak bisa kembali
    /// (mis. redirect/replace menghapus entri Muse dari back list).
    var urlMuseTerakhir: URL?
    var koordinator: WebAkunView.Koordinator?
    /// Kunci region yang skripnya sudah terpasang di webview ini.
    var regionDiterapkan: String?
    /// Kuat: sesi latar tetap hidup walau tidak tampil.
    var webView: WKWebView?
    init(_ a: Akun) { akun = a }
}

struct WebAkunView: UIViewRepresentable {
    @ObservedObject var sesi: SesiWeb
    func makeCoordinator() -> Koordinator { Koordinator(sesi) }
    func makeUIView(context: Context) -> WKWebView {
        if let lama = sesi.webView {
            lama.alpha = 1; lama.isUserInteractionEnabled = true
            // Sesi yang sama dipakai lagi apa adanya: TIDAK dilepas
            // dari hierarki dan TIDAK dimuat ulang di sini. Region
            // basi/terputus ditangani bangunkanSesi sesudah probe
            // (ketikan/progres tidak hilang).
            lama.navigationDelegate = context.coordinator
            lama.uiDelegate = context.coordinator
            if sesi.koordinator == nil { sesi.koordinator = context.coordinator }
            return lama
        }
        let wv = buatWebView(akun: sesi.akun, handlerUnduhan: context.coordinator)
        wv.navigationDelegate = context.coordinator
        wv.uiDelegate = context.coordinator
        sesi.koordinator = context.coordinator
        sesi.webView = wv
        sesi.regionDiterapkan = RegionOtomatis.terkini?.kunci
        if let urlUji = SesiWeb.urlAwalUji[sesi.akun.id] {
            wv.load(URLRequest(url: urlUji))
        } else {
            wv.load(permintaanRegion(SesiWeb.urlAwalUji[sesi.akun.id] ?? AppStore.urlMuse))
        }
        return wv
    }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
    /// Layar sesi ditinggal (kembali ke daftar akun / pindah tab):
    /// webview JANGAN dilepas dari jendela — WKWebView lepas dibekukan
    /// WebKit (timer/websocket mati, kembali tampil "terputus").
    /// Tetap menempel paling belakang jendela, nyaris tak terlihat,
    /// tanpa sentuh; ping latar menjaga + menyambung ulang bila putus.
    /// Dipakai lagi: alpha/sentuh dipulihkan di makeUIView.
    static func dismantleUIView(_ uiView: WKWebView, coordinator: Koordinator) {
        let sesi = coordinator.sesi
        sesi.aktifTampil = false
        uiView.isUserInteractionEnabled = false
        uiView.alpha = 0.02
        if let win = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene }).first?.windows.first {
            uiView.frame = win.bounds
            win.insertSubview(uiView, at: 0)
        }
        coordinator.mulaiPingLatar()
    }
    final class Koordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate, WKScriptMessageHandler, ASWebAuthenticationPresentationContextProviding, PHPickerViewControllerDelegate, UIDocumentPickerDelegate, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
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
        // MARK: - OAuth aplikasi luar lewat ASWebAuthenticationSession
        //
        // Diagnosis layar putih Gmail (IMG_1368): Google menolak OAuth di
        // webview tertanam (kebijakan disallowed_useragent) — accounts.
        // google.com di WKWebView berhenti di halaman putih/kosong, bukan
        // jaringan VPN yang salah. Jalur resmi Apple untuk ini adalah
        // ASWebAuthenticationSession (lembar browser sistem, bukan aplikasi
        // Gmail): Google menerimanya, dan ephemeral berarti cookie login
        // tidak dibagi ke Safari/akun lain — tiap akun mulai bersih dan
        // koneksi tersimpan di akun Muse pemilik sesi ini di server.
        private var sesiAuth: ASWebAuthenticationSession?
        /// URL konektor Muse asal (sebelum redirect ke Google), untuk
        /// fallback lembar aman: alur utuh diulang di dalam lembar itu
        /// (login Muse + Google satu cookie jar) supaya callback/state
        /// konsisten, bukan cuma URL Google tanpa sesi Muse.
        private var urlConnectTerakhir: URL?
        private var fallbackSudah = false
        private var popupWebViews: [WKWebView] = []
        func tutupPopup(_ w: WKWebView) {
            guard popupWebViews.contains(where: { $0 === w }) else { return }
            popupWebViews.removeAll { $0 === w }
            w.removeFromSuperview()
            if popupWebViews.isEmpty { segarkanHostDariUtama() }
        }
        /// Host/tombol kembali mengikuti webview utama (dipakai
        /// sesudah popup ditutup: host popup lama tidak boleh basi
        /// menempel di atas halaman Muse).
        func segarkanHostDariUtama() {
            sesi.hostSaatIni = sesi.webView?.url?.host?.lowercased() ?? ""
            sesi.bisaKembali = sesi.webView?.canGoBack ?? false
        }
        /// Tombol Kembali ke Muse (v1.0.25). Akar bug lama: tautan
        /// luar (mis. Threads) terbuka sebagai popup webview anak
        /// menutupi sesi, tetapi tombol memanggil goBack() di
        /// webview UTAMA yang tertutup popup — tidak ada yang
        /// bergerak di layar. Sekarang: popup ditutup semua (sesi
        /// Muse di bawahnya utuh, tanpa muat ulang); tanpa popup,
        /// lompat langsung ke entri muse.ai terakhir di riwayat;
        /// riwayat tidak punya Muse (redirect/replace) = muat
        /// URL Muse terakhir sesi ini.
        func kembaliKeMuse() {
            sesi.gagalHalaman = nil
            if !popupWebViews.isEmpty {
                for p in popupWebViews { p.stopLoading(); p.removeFromSuperview() }
                popupWebViews.removeAll()
                segarkanHostDariUtama()
                catatNav("kembali-ke-muse popup ditutup")
                // Webview utama ternyata juga di halaman luar:
                // lanjutkan kembali dalam ketukan yang sama.
                if !sesi.hostSaatIni.isEmpty, !sesi.hostSaatIni.hasSuffix("muse.ai") {
                    kembaliKeMuse()
                }
                return
            }
            guard let w = sesi.webView else { return }
            if (w.url?.host?.lowercased() ?? "").hasSuffix("muse.ai") {
                segarkanHostDariUtama(); return
            }
            if let item = w.backForwardList.backList.last(where: {
                ($0.url.host?.lowercased() ?? "").hasSuffix("muse.ai")
            }) {
                catatNav("kembali-ke-muse riwayat \(item.url.path)")
                w.go(to: item)
                return
            }
            let tujuan = sesi.urlMuseTerakhir ?? AppStore.urlMuse
            catatNav("kembali-ke-muse muat \(tujuan.path)")
            w.load(permintaanRegion(tujuan))
        }
        func catatNav(_ teks: String) {
            CatatUji.tulis(teks)
            DispatchQueue.main.async {
                self.sesi.logNavigasi = Array((self.sesi.logNavigasi + [teks]).suffix(8))
            }
        }
        private var tokenPutih = 0
        static func urlOAuth(_ url: URL) -> Bool {
            let host = url.host?.lowercased() ?? ""
            if host.isEmpty || host.hasSuffix("muse.ai") { return false }
            let hostOAuth = ["accounts.google.com", "login.microsoftonline.com",
                             "login.live.com", "appleid.apple.com",
                             "auth.atlassian.com", "login.salesforce.com"]
            if hostOAuth.contains(host) { return true }
            let path = url.path.lowercased()
            let query = url.query?.lowercased() ?? ""
            let jalurOAuth = path.contains("oauth") || path.contains("/authorize")
            let parameterOAuth = query.contains("client_id") || query.contains("redirect_uri")
            return jalurOAuth && parameterOAuth
        }
        func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
            sesi.webView?.window
                ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                    .flatMap { $0.windows }.first { $0.isKeyWindow }
                ?? ASPresentationAnchor()
        }
        /// Buka OAuth di lembar login aman sistem (ephemeral per akun).
        /// Selesai/dibatalkan: sesi Muse dimuat ulang supaya status
        /// terhubungnya terbaca, callback kembali ke sesi asal ini.
        func luncurkanLoginAman(_ url: URL) {
            sesi.urlOAuthTerakhir = url
            sesi.gagalHalaman = nil
            let auth = ASWebAuthenticationSession(url: url, callbackURLScheme: "musesquad") { [weak self] _, error in
                guard let self else { return }
                self.sesiAuth = nil
                // Redirect akhir OAuth muse.ai terjadi di dalam lembar ini;
                // pengguna menutupnya sesudah halaman Muse tampil, atau
                // membatalkan. Dua-duanya: muat ulang sesi asal.
                // Muat ulang halaman sesi asal (bukan beranda) berulang
                // supaya status konektor terbaca sesudah callback.
                if let wv = self.sesi.webView {
                    wv.reload()
                    for jeda in [2.0, 5.0, 10.0] {
                        DispatchQueue.main.asyncAfter(deadline: .now() + jeda) { wv.reload() }
                    }
                }
                if let e = error as? ASWebAuthenticationSessionError, e.code != .canceledLogin {
                    self.sesi.statusUnduhan = "Login aman berhenti: \(e.localizedDescription) — coba lagi dari kartu Hubungkan"
                } else if error == nil {
                    self.sesi.statusUnduhan = "Kembali ke sesi \(self.sesi.akun.nama) — periksa status hubungannya"
                }
            }
            auth.presentationContextProvider = self
            // Ephemeral: tidak memakai/menyimpan cookie Safari, jadi login
            // Google akun A tidak bocor ke sesi akun B.
            auth.prefersEphemeralWebBrowserSession = true
            sesiAuth = auth
            let mulai = auth.start()
            CatatUji.tulis("loginAman start=\(mulai) url=\(url.host ?? "?")\(url.path)")
            if !mulai {
                // Jangkar presentasi bisa belum siap sesaat sesudah navigasi
                // dicegat; coba sekali lagi sebelum menyerah jujur.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                    guard let self, self.sesiAuth === auth else { return }
                    let mulai2 = auth.start()
                    CatatUji.tulis("loginAman start-ulang=\(mulai2)")
                    if !mulai2 {
                        self.sesiAuth = nil
                        // Jalur lain: SFSafariViewController di dalam aplikasi.
                        self.catatNav("loginAman gagal, fallback Safari")
                        let safari = SFSafariViewController(url: url)
                        self.presentationAnchor(for: auth).rootViewController?
                            .present(safari, animated: true)
                    }
                }
            }
        }
        /// Pengawas halaman putih v1.0.22: timeout 25 detik TIDAK lagi
        /// langsung jadi kartu gagal. Akar screenshot Bos sesi Cerita
        /// Rupiah/Rumah Loker "Halaman luar tidak tampil muse.ai
        /// timeout 25 detik" menutupi halaman yang sudah menjawab:
        /// SPA muse.ai bisa tidak memicu didFinish (streaming/
        /// navigasi internal) sehingga sesi.memuat nyangkut true,
        /// lalu kartu timeout menimpa halaman sehat. Sekarang lewat
        /// 25 detik isi halaman DIPROBE dulu: ada teks/composer/
        /// indikator bekerja = sehat, kartu tidak tampil dan memuat
        /// dimatikan. Kartu hanya bila benar-benar kosong; JS tidak
        /// menjawab (proses web mati) = muat ulang pemulihan, bukan
        /// kartu menutupi halaman.
        private func awasiHalamanPutih(_ w: WKWebView) {
            tokenPutih += 1
            let token = tokenPutih
            let urlAwal = w.url
            let host = urlAwal?.host?.lowercased() ?? "about"
            DispatchQueue.main.asyncAfter(deadline: .now() + 25) { [weak self] in
                guard let self, self.tokenPutih == token, self.sesi.memuat else { return }
                self.probeIsiHalaman(w) { sehat, kosong in
                    guard self.tokenPutih == token else { return }
                    if sehat {
                        self.sesi.memuat = false; self.sesi.progresMuat = 1
                        self.sesi.gagalHalaman = nil
                        self.catatNav("timeout-palsu dicegah, halaman sehat \(host)")
                        return
                    }
                    if kosong {
                        self.sesi.memuat = false
                        self.catatNav("putih-timeout-kosong \(host)\(urlAwal?.path ?? "")")
                        self.sesi.gagalHalaman = "Halaman \(host) tidak selesai dimuat dalam 25 detik dan tampil kosong (jaringan/VPN lambat atau halaman menolak webview tertanam)."
                        return
                    }
                    // JS tidak menjawab: proses web mungkin mati.
                    // Pulihkan dengan muat ulang, jangan vonis gagal.
                    self.sesi.memuat = false
                    self.catatNav("timeout-js-diam, muat ulang pemulihan \(host)")
                    if w === self.sesi.webView { self.pulihkanProsesWeb(w) }
                }
            }
        }
        /// Probe isi halaman: sehat = ada teks berarti / composer /
        /// indikator bekerja; kosong = innerText nyaris nol;
        /// keduanya false = JS tidak menjawab dalam batas.
        private func probeIsiHalaman(_ w: WKWebView, _ cb: @escaping (Bool, Bool) -> Void) {
            var terpanggil = false
            let sekali: (Bool, Bool) -> Void = { sehat, kosong in
                DispatchQueue.main.async {
                    guard !terpanggil else { return }; terpanggil = true
                    cb(sehat, kosong)
                }
            }
            let kode = """
            (function(){var t=(document.body?document.body.innerText:'')||'';
            var comp=document.querySelector('textarea,[contenteditable="true"],[role="textbox"]');
            return JSON.stringify({panjang:t.trim().length,composer:!!comp,
              siap:document.readyState});})()
            """
            w.evaluateJavaScript(kode) { hasil, _ in
                if let s = hasil as? String, let d = s.data(using: .utf8),
                   let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
                    let panjang = (o["panjang"] as? NSNumber)?.intValue ?? 0
                    let composer = (o["composer"] as? Bool) ?? false
                    sekali(panjang >= 50 || composer, panjang < 5 && !composer)
                } else { sekali(false, false) }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { sekali(false, false) }
        }
        private func periksaIsiHalaman(_ w: WKWebView) {
            let host = w.url?.host?.lowercased() ?? "about"
            let jalur = w.url?.path.lowercased() ?? ""
            let halamanConnect = jalur.contains("connect") || jalur.contains("oauth") || jalur.contains("gmail") || jalur.contains("calendar")
            let urlAwal = w.url
            // Dua kali periksa berjeda: SPA yang render lambat tidak
            // divonis putih; halaman sehat menyembunyikan kartu lama.
            for (percobaan, jeda) in [(0, halamanConnect ? 8.0 : 4.0), (1, halamanConnect ? 16.0 : 10.0)] {
                DispatchQueue.main.asyncAfter(deadline: .now() + jeda) { [weak self] in
                    guard let self, w.url == urlAwal, !self.sesi.memuat else { return }
                    self.probeIsiHalaman(w) { sehat, kosong in
                        guard w.url == urlAwal else { return }
                        if sehat {
                            if self.sesi.gagalHalaman != nil {
                                self.sesi.gagalHalaman = nil
                                self.catatNav("kartu gagal disembunyikan, halaman sehat \(host)")
                            }
                            return
                        }
                        if kosong && percobaan == 1 {
                            self.catatNav("putih-kosong \(host)\(jalur)")
                            self.sesi.gagalHalaman = "Halaman \(host) tampil putih/kosong. Penyedia login seperti Google menolak OAuth di webview tertanam; pakai Login aman supaya dibuka di lembar browser sistem."
                        }
                    }
                }
            }
        }
        /// Pemulihan proses web yang mati (crash sesi beberapa akun
        /// laporan Bos): dulu webContentProcessDidTerminate tidak
        /// ditangani sama sekali, halaman crash/putih mentok.
        /// Sekarang dimuat ulang otomatis berthrottle, kartu gagal
        /// dibersihkan, status jujur menyambung ulang.
        private var terakhirPulihProses = Date.distantPast
        func pulihkanProsesWeb(_ w: WKWebView) {
            sesi.gagalHalaman = nil
            sesi.memuat = true; sesi.progresMuat = 0.08
            sesi.statusKoneksi = "Menyambung ulang…"
            if sesi.aktifTampil {
                sesi.pesanKoneksi = "Sesi \(sesi.akun.nama) dimuat ulang otomatis sesudah halaman berhenti…"
            }
            catatNav("proses web mati, muat ulang pemulihan")
            let jeda = max(0, 3 - Date().timeIntervalSince(terakhirPulihProses))
            terakhirPulihProses = Date()
            DispatchQueue.main.asyncAfter(deadline: .now() + jeda) { [weak self] in
                guard let self, let wv = self.sesi.webView else { return }
                if wv.url?.scheme?.hasPrefix("http") == true {
                    wv.reload()
                } else {
                    wv.load(permintaanRegion(AppStore.urlMuse))
                }
            }
        }

        // MARK: - Pantau balasan sesi langsung dari native
        // Timer JS di webview mati saat aplikasi di latar (dibekukan iOS),
        // jadi native yang memolling isi halaman tiap 3 detik selagi
        // PenjagaLatar menjaga aplikasi hidup. Begitu balasan tumbuh,
        // stabil 3x baca, dan tombol berhenti hilang: banner dikirim
        // (tampil hanya di luar aplikasi, aturan willPresent).
        private var promptPantau: String?
        private var teksPantauTerakhir = ""
        private var stabilPantau = 0
        private var tokenPantau = 0
        private var sudahKirimBalasan = false
        func mulaiPantauBalasan(prompt: String) {
            sesi.bekerja = true
            sesi.statusKoneksi = "Bekerja"
            tokenPantau += 1
            let token = tokenPantau
            promptPantau = prompt; teksPantauTerakhir = ""; stabilPantau = 0; sudahKirimBalasan = false
            PenjagaLatar.bersama.mulai("sesi-\(sesi.akun.id.uuidString)")
            CatatUji.tulis("pantau balasan mulai akun=\(sesi.akun.nama)")
            pollBalasan(token: token, sisa: 200)
        }
        private func pollBalasan(token: Int, sisa: Int) {
            guard token == tokenPantau, let prompt = promptPantau else { return }
            if sisa <= 0 { selesaiPantauBalasan(teks: nil); return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                guard let self, token == self.tokenPantau, let wv = self.sesi.webView else { return }
                let promptJSON = (try? JSONSerialization.data(withJSONObject: [prompt]))
                    .flatMap { String(data: $0, encoding: .utf8) } ?? "[\"\"]"
                wv.evaluateJavaScript("window.__msAmbilBalasan ? window.__msAmbilBalasan(\(promptJSON)[0]) : ''") { hasil, _ in
                    guard token == self.tokenPantau else { return }
                    var teks = ""; var berhenti = false
                    if let str = hasil as? String, let data = str.data(using: .utf8),
                       let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                        teks = (obj["teks"] as? String) ?? ""
                        berhenti = (obj["berhenti"] as? Bool) ?? false
                    }
                    let berpikir = teks.range(of: "thinking|berpikir", options: [.regularExpression, .caseInsensitive]) != nil && teks.count < 40
                    if teks.count >= 10 {
                        // Balasan terbaca di sesi: kartu gagal/timeout
                        // basi disembunyikan, halaman tidak ditutupi.
                        self.sesi.gagalHalaman = nil; self.sesi.memuat = false
                    }
                    if teks.count >= 10, !berhenti, !berpikir {
                        if teks == self.teksPantauTerakhir { self.stabilPantau += 1 }
                        else { self.teksPantauTerakhir = teks; self.stabilPantau = 0 }
                        if self.stabilPantau >= 3 {
                            self.selesaiPantauBalasan(teks: teks); return
                        }
                    } else { self.stabilPantau = 0 }
                    self.pollBalasan(token: token, sisa: sisa - 1)
                }
            }
        }
        func selesaiPantauBalasan(teks: String?) {
            sesi.bekerja = false
            if sesi.statusKoneksi == "Bekerja" { sesi.statusKoneksi = "Terhubung" }
            tokenPantau += 1
            promptPantau = nil
            PenjagaLatar.bersama.selesai("sesi-\(sesi.akun.id.uuidString)")
            if let teks, !teks.isEmpty, !sudahKirimBalasan {
                sudahKirimBalasan = true
                CatatUji.tulis("pantau balasan selesai akun=\(sesi.akun.nama) panjang=\(teks.count)")
                NotifikasiLokal.bersama.kirim(judul: sesi.akun.nama, isi: teks, akunId: sesi.akun.id)
            }
        }


        // MARK: - Bangun sesi sesudah ganti sesi / kembali
        // Akar "sesi sebelumnya kelihatan tidak konek, refresh
        // baru kerja": webview sesi latar dilepas/dibekukan,
        // websocket muse.ai putus, dan saat kembali tidak ada
        // yang membangunkan/memeriksa halamannya. Sekarang sesi
        // tetap bertumpuk hidup (Views), dibangunkan+diprobe
        // berjenjang saat dibuka lagi, diping berkala di latar,
        // dan muat ulang lembut otomatis HANYA bila terbukti
        // terputus + tanpa ketikan/lampiran/unggahan/bekerja.
        private var tokenBangun = 0
        private var terakhirReloadBangun: Date?
        private var rentetPutus = 0
        private var pingBerjalan = false
        var unggahanBerjalan: Bool {
            sesi.progresUnggahan >= 0 && sesi.progresUnggahan < 100
                && (sesi.statusUnggahan.contains("Mengunggah")
                    || sesi.statusUnggahan.contains("Menyiapkan"))
        }
        func bangunkanSesi(alasan: String) {
            guard let wv = sesi.webView, let url = wv.url,
                  url.scheme?.hasPrefix("http") == true else { return }
            tokenBangun += 1
            let token = tokenBangun
            for (i, jeda) in [0.0, 1.8, 4.5].enumerated() {
                DispatchQueue.main.asyncAfter(deadline: .now() + jeda) { [weak self] in
                    guard let self, token == self.tokenBangun,
                          let wv = self.sesi.webView else { return }
                    wv.evaluateJavaScript(skripBangunkan)
                    wv.evaluateJavaScript(skripProbeKoneksi) { [weak self] hasil, _ in
                        guard let self, token == self.tokenBangun else { return }
                        self.tanganiProbe(HasilProbe.urai(hasil),
                                          percobaan: i, alasan: alasan)
                    }
                }
            }
            mulaiPingLatar()
            // Sesi dibuka/dibangunkan: segarkan profil Muse akun
            // ini dari halamannya sendiri (v1.0.24, throttle di
            // jadwalBacaProfil supaya tidak membebani halaman).
            jadwalBacaProfil(jeda: 3)
        }
        // MARK: - Profil Muse akun ini (v1.0.24)
        // Dibaca HANYA dari webview sesi utama akun ini (bukan
        // popup konektor/OAuth, bukan sesi akun lain), disimpan
        // cache per akun lewat notifikasi ke AppStore. Percobaan
        // dibatasi: belum lengkap paling cepat 45 detik sekali
        // (laci sidebar HP yang baru dibuka tetap tertangkap lewat
        // probe sehat/ping latar), sudah lengkap (nama+foto)
        // disegarkan paling cepat 10 menit sekali.
        private var terakhirCobaProfil: Date?
        private var terakhirProfilLengkap: Date?
        private var tokenProfil = 0
        func jadwalBacaProfil(jeda: Double = 2.5, paksaCoba: Bool = false) {
            if let lengkap = terakhirProfilLengkap,
               Date().timeIntervalSince(lengkap) < 600 { return }
            if !paksaCoba, let coba = terakhirCobaProfil,
               Date().timeIntervalSince(coba) < 45 { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + jeda) { [weak self] in
                guard let self = self, let wv = self.sesi.webView,
                      let url = wv.url,
                      (url.host?.lowercased() ?? "").hasSuffix("muse.ai"),
                      !url.path.lowercased().contains("login"),
                      !url.path.lowercased().contains("auth") else { return }
                if let lengkap = self.terakhirProfilLengkap,
                   Date().timeIntervalSince(lengkap) < 600 { return }
                if !paksaCoba, let coba = self.terakhirCobaProfil,
                   Date().timeIntervalSince(coba) < 45 { return }
                self.terakhirCobaProfil = Date()
                self.tokenProfil += 1
                let token = self.tokenProfil
                let akunId = self.sesi.akun.id
                wv.evaluateJavaScript(ProfilMuse.kodeBacaProfil) { [weak self] hasil, _ in
                    guard let self = self, token == self.tokenProfil,
                          let teks = hasil as? String, !teks.isEmpty,
                          let data = teks.data(using: .utf8),
                          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
                    else { return }
                    let nama = obj["nama"] as? String ?? ""
                    let sumber = obj["sumber"] as? String ?? ""
                    let fotoUrl = obj["foto"] as? String ?? ""
                    let adaData = obj["data"] as? Bool ?? false
                    if nama.isEmpty && fotoUrl.isEmpty && !adaData { return }
                    if adaData {
                        self.pollDataFotoProfil(token: token, akunId: akunId,
                            nama: nama, sumber: sumber, fotoUrl: fotoUrl,
                            jeda: [0.8, 2.0, 4.0])
                    } else {
                        self.kirimProfil(akunId: akunId, nama: nama,
                            sumber: sumber, fotoData: nil, fotoUrl: fotoUrl)
                    }
                }
            }
        }
        private func pollDataFotoProfil(token: Int, akunId: UUID,
                                        nama: String, sumber: String,
                                        fotoUrl: String, jeda: [Double]) {
            guard let pertama = jeda.first else {
                // Byte foto tidak terbaca di dalam sesi: URL https
                // jadi cadangan, gagal muat = huruf awal.
                kirimProfil(akunId: akunId, nama: nama, sumber: sumber,
                            fotoData: nil, fotoUrl: fotoUrl)
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + pertama) { [weak self] in
                guard let self = self, token == self.tokenProfil,
                      let wv = self.sesi.webView else { return }
                wv.evaluateJavaScript(ProfilMuse.kodeDataFotoProfil) { [weak self] hasil, _ in
                    guard let self = self, token == self.tokenProfil else { return }
                    let teks = hasil as? String ?? ""
                    if teks.hasPrefix("data:image/"),
                       let koma = teks.firstIndex(of: ","),
                       let data = Data(base64Encoded: String(teks[teks.index(after: koma)...])),
                       !data.isEmpty {
                        self.kirimProfil(akunId: akunId, nama: nama,
                            sumber: sumber, fotoData: data, fotoUrl: fotoUrl)
                    } else {
                        self.pollDataFotoProfil(token: token, akunId: akunId,
                            nama: nama, sumber: sumber, fotoUrl: fotoUrl,
                            jeda: Array(jeda.dropFirst()))
                    }
                }
            }
        }
        private func kirimProfil(akunId: UUID, nama: String, sumber: String,
                                 fotoData: Data?, fotoUrl: String) {
            let namaBersih = ProfilMuse.bersihNama(nama, sumber: sumber)
            let adaFoto = fotoData != nil || ProfilMuse.urlFotoLayak(fotoUrl)
            if namaBersih.isEmpty && !adaFoto { return }
            if !namaBersih.isEmpty && adaFoto {
                terakhirProfilLengkap = Date()
            }
            CatatUji.tulis("profil terbaca akun=\(sesi.akun.nama) nama=\(namaBersih.isEmpty ? "-" : namaBersih) foto=\(fotoData != nil ? "data" : (adaFoto ? "url" : "-"))")
            var info: [String: Any] = ["akunId": akunId, "nama": nama,
                                       "sumber": sumber, "fotoUrl": fotoUrl]
            if let fotoData = fotoData { info["fotoData"] = fotoData }
            NotificationCenter.default.post(
                name: ProfilMuse.namaTerbaca, object: nil, userInfo: info)
        }
        private func tanganiProbe(_ probe: HasilProbe, percobaan: Int, alasan: String) {
            if probe.working {
                jadwalBacaProfil(jeda: 1)
                sesi.bekerja = true
                rentetPutus = 0
                // Halaman terbukti hidup/menjawab: kartu timeout
                // palsu tidak boleh menutupinya.
                sesi.gagalHalaman = nil; sesi.memuat = false
                if sesi.statusKoneksi != "Bekerja" { sesi.statusKoneksi = "Bekerja" }
                return
            }
            let baruReload = terakhirReloadBangun.map {
                Date().timeIntervalSince($0) < 60
            } ?? false
            let keputusan = probe.keputusan(percobaan: percobaan,
                                            baruReload: baruReload,
                                            unggahanBerjalan: unggahanBerjalan)
            // Region basi: terapkan hanya bila aman dimuat ulang;
            // ada ketikan/progres = tunda jujur, jangan paksa.
            let regionBasi = sesi.regionDiterapkan != RegionOtomatis.terkini?.kunci
                && (sesi.webView?.url?.host?.lowercased() ?? "").hasSuffix("muse.ai")
            switch keputusan {
            case .sehat:
                rentetPutus = 0
                sesi.bekerja = false
                sesi.gagalHalaman = nil; sesi.memuat = false
                sesi.statusKoneksi = "Terhubung"
                jadwalBacaProfil(jeda: 1)
                sesi.pesanKoneksi = ""
                if regionBasi, probe.amanDimuatUlang, !unggahanBerjalan,
                   let wv = sesi.webView {
                    pasangSemuaSkrip(wv.configuration.userContentController, adaHandler: true)
                    sesi.regionDiterapkan = RegionOtomatis.terkini?.kunci
                    terakhirReloadBangun = Date()
                    CatatUji.tulis("region diterapkan sesudah probe aman akun=\(sesi.akun.nama)")
                    wv.load(permintaanRegion(wv.url ?? AppStore.urlMuse))
                } else if regionBasi {
                    sesi.pesanKoneksi = "Region jaringan berubah — diterapkan sesudah ketikan/progres sesi ini selesai"
                }
            case .bangunkan, .tidakDiketahui:
                sesi.statusKoneksi = keputusan.labelStatus
                if sesi.aktifTampil {
                    sesi.pesanKoneksi = "Menyambung ulang sesi \(sesi.akun.nama)…"
                }
            case .muatUlang:
                guard let wv = sesi.webView, let host = wv.url?.host?.lowercased(),
                      host.hasSuffix("muse.ai") || CatatUji.aktif else { return }
                sesi.statusKoneksi = keputusan.labelStatus
                if sesi.aktifTampil {
                    sesi.pesanKoneksi = "Menyambung ulang sesi \(sesi.akun.nama)…"
                }
                terakhirReloadBangun = Date()
                rentetPutus = 0
                CatatUji.tulis("sesi terputus terbukti, muat ulang lembut akun=\(sesi.akun.nama) alasan=\(alasan)")
                if regionBasi {
                    pasangSemuaSkrip(wv.configuration.userContentController, adaHandler: true)
                    sesi.regionDiterapkan = RegionOtomatis.terkini?.kunci
                }
                wv.reload()
            case .tahanDraf:
                sesi.statusKoneksi = keputusan.labelStatus
                if sesi.aktifTampil {
                    sesi.pesanKoneksi = "Sesi \(sesi.akun.nama) terputus — ketikanmu aman, ketuk ↻ bila siap"
                }
            case .tahanOffline:
                sesi.statusKoneksi = keputusan.labelStatus
                if sesi.aktifTampil {
                    sesi.pesanKoneksi = "Sesi \(sesi.akun.nama) terputus — perangkat offline, halaman tidak dimuat ulang"
                }
            }
        }
        /// Ping sesi latar tiap 25 detik selama aplikasi di depan:
        /// sentuh JS-nya, probe status jujur, sesi latar yang
        /// terbukti terputus berulang tanpa draf/progres
        /// disambung ulang lembut di latar. Aplikasi ke latar =
        /// iOS membekukan (batas jujur; PenjagaLatar hanya
        /// selagi menunggu balasan/unggahan), dibangunkan lagi
        /// saat aplikasi kembali aktif.
        func mulaiPingLatar() {
            guard !pingBerjalan else { return }
            pingBerjalan = true
            pingLatarBerikutnya()
        }
        private func pingLatarBerikutnya() {
            // 25 detik (sesuai komentar di atas; v1.0.21 berjalan
            // 12 detik x semua sesi cache = beban CPU/memori ikut
            // memicu crash proses web beberapa sesi).
            DispatchQueue.main.asyncAfter(deadline: .now() + 25) { [weak self] in
                guard let self else { return }
                if UIApplication.shared.applicationState == .active,
                   !self.sesi.aktifTampil, let wv = self.sesi.webView,
                   wv.url?.scheme?.hasPrefix("http") == true {
                    wv.evaluateJavaScript(skripBangunkan)
                    wv.evaluateJavaScript(skripProbeKoneksi) { [weak self] hasil, _ in
                        guard let self else { return }
                        let probe = HasilProbe.urai(hasil)
                        guard probe.valid else { return }
                        let putus = (probe.disconnected || probe.reconnecting)
                            && !probe.working && probe.online
                        self.rentetPutus = putus ? self.rentetPutus + 1 : 0
                        self.tanganiProbe(probe,
                                          percobaan: self.rentetPutus >= 2 ? 2 : 0,
                                          alasan: "ping-latar")
                    }
                }
                self.pingLatarBerikutnya()
            }
        }

        // MARK: - Pemilih lampiran native (Foto/File/Kamera)
        // Berkas disuntikkan ke webview SESI INI saja (data store akun
        // ini), berpotongan 256 KB supaya file besar tidak macet.
        private var berkasUnggahanTerakhir: (nama: String, tipe: String, data: Data)?
        // Antre upload banyak file (v1.0.27): dulu picker foto/file
        // hanya mengambil berkas PERTAMA (results.first/urls.first)
        // dan sisanya dibuang diam-diam. Sekarang semua berkas
        // terpilih masuk antre, disuntik satu per satu menunggu
        // lampiran sebelumnya muncul di composer, gagal satu tidak
        // membatalkan sisanya, dan ringkasan berhasil/gagal per
        // file tampil di akhir (Coba lagi = yang gagal saja).
        struct BerkasAntre { let nama: String; let tipe: String; let data: Data }
        private var antreUnggahan: [BerkasAntre] = []
        private var antreBerjalan = false
        private var antreTotal = 0
        private var antreSelesai = 0
        private var antreBerhasil: [String] = []
        private var antreGagal: [(berkas: BerkasAntre?, nama: String, alasan: String)] = []
        /// Alasan gagal unggahan XHR/fetch sejak suntikan terakhir,
        /// supaya menunggu lampiran tidak menggantung penuh.
        private var gagalSejakSuntik: String?
        /// Unggahan halaman untuk suntikan terakhir sudah mulai /
        /// sudah selesai (XHR/fetch): antre menunggu kepastian ini
        /// bila halaman mengunggah saat lampiran terpasang.
        private var progresSejakSuntik = false
        private var selesaiSejakSuntik = false
        private var pemilihFoto: PHPickerViewController?
        private var pemilihDokumen: UIDocumentPickerViewController?
        private var pemilihKamera: UIImagePickerController?
        private var presenterUnggahan: UIViewController? {
            var vc = sesi.webView?.window?.rootViewController
            while let atas = vc?.presentedViewController { vc = atas }
            return vc
        }
        func tampilkanPilihanUnggahan(accept: String, multiple: Bool) {
            DispatchQueue.main.async {
                guard let presenter = self.presenterUnggahan else { return }
                let lembar = UIAlertController(title: "Lampirkan ke sesi \(self.sesi.akun.nama)",
                                               message: "Bisa pilih banyak file sekaligus — diunggah satu per satu berurutan, kemajuannya tampil per file.",
                                               preferredStyle: .actionSheet)
                lembar.addAction(UIAlertAction(title: "Foto / Video", style: .default) { _ in
                    self.pilihFoto(multiple: multiple)
                })
                lembar.addAction(UIAlertAction(title: "File", style: .default) { _ in
                    self.pilihDokumen(multiple: multiple)
                })
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    lembar.addAction(UIAlertAction(title: "Kamera", style: .default) { _ in
                        self.pilihKamera()
                    })
                }
                lembar.addAction(UIAlertAction(title: "Batal", style: .cancel) { _ in
                    self.sesi.webView?.evaluateJavaScript("window.__msBatalSuntik && window.__msBatalSuntik()")
                })
                if let pop = lembar.popoverPresentationController, let wv = self.sesi.webView {
                    pop.sourceView = wv
                    pop.sourceRect = CGRect(x: wv.bounds.midX, y: wv.bounds.maxY - 60, width: 1, height: 1)
                }
                presenter.present(lembar, animated: true)
            }
        }
        func pilihFoto(multiple: Bool) {
            var cfg = PHPickerConfiguration(photoLibrary: .shared())
            cfg.filter = .any(of: [.images, .videos])
            cfg.selectionLimit = multiple ? 10 : 1
            let picker = PHPickerViewController(configuration: cfg)
            picker.delegate = self
            pemilihFoto = picker
            presenterUnggahan?.present(picker, animated: true)
        }
        func pilihDokumen(multiple: Bool) {
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
            picker.allowsMultipleSelection = multiple
            picker.delegate = self
            pemilihDokumen = picker
            presenterUnggahan?.present(picker, animated: true)
        }
        func pilihKamera() {
            let picker = UIImagePickerController()
            picker.sourceType = .camera
            picker.delegate = self
            pemilihKamera = picker
            presenterUnggahan?.present(picker, animated: true)
        }
        /// Masukkan berkas ke antre upload sesi ini. Antre yang
        /// sedang jalan tidak ditimpa: berkas baru menyusul di
        /// belakangnya. gagalAwal = berkas yang sudah gagal dibaca
        /// dari picker, tetap masuk ringkasan per file.
        func antrekanBerkas(_ daftar: [(nama: String, tipe: String, data: Data)],
                            gagalAwal: [(nama: String, alasan: String)] = []) {
            let baru = daftar.map { BerkasAntre(nama: $0.nama, tipe: $0.tipe, data: $0.data) }
            if !antreBerjalan {
                antreTotal = 0; antreSelesai = 0
                antreBerhasil = []; antreGagal = []
                antreBerjalan = true
                PenjagaLatar.bersama.mulai("unggahan-\(sesi.akun.id.uuidString)")
            }
            antreTotal += baru.count + gagalAwal.count
            for g in gagalAwal {
                antreGagal.append((nil, g.nama, g.alasan)); antreSelesai += 1
            }
            antreUnggahan.append(contentsOf: baru)
            sesi.unggahanGagal = false
            sesi.statusUnggahan = antreTotal > 1
                ? "Mengunggah \(antreTotal) file satu per satu berurutan…"
                : "Menyiapkan lampiran…"
            prosesAntreBerikutnya()
        }
        private func prosesAntreBerikutnya() {
            guard antreBerjalan else { return }
            guard !antreUnggahan.isEmpty else { selesaiAntre(); return }
            let berkas = antreUnggahan.removeFirst()
            let nomor = antreSelesai + 1
            suntikSatu(berkas, nomor: nomor) { [weak self] ok, alasan in
                guard let self = self else { return }
                self.antreSelesai += 1
                if ok {
                    self.antreBerhasil.append(berkas.nama)
                } else {
                    self.antreGagal.append((berkas, berkas.nama, alasan))
                }
                CatatUji.tulis("antre unggahan \(nomor)/\(self.antreTotal) \(berkas.nama) \(ok ? "PASS" : "GAGAL " + alasan)")
                self.prosesAntreBerikutnya()
            }
        }
        private func selesaiAntre() {
            antreBerjalan = false
            PenjagaLatar.bersama.selesai("unggahan-\(sesi.akun.id.uuidString)")
            sesi.progresUnggahan = antreGagal.isEmpty ? 100 : -1
            sesi.unggahanGagal = !antreGagal.isEmpty
            if antreTotal == 0 {
                sesi.statusUnggahan = "Tidak ada file terpilih"
                sesi.unggahanGagal = false
            } else if antreTotal <= 1 {
                sesi.statusUnggahan = antreGagal.isEmpty
                    ? "Lampiran \(antreBerhasil.first ?? "") terpasang — siap dikirim"
                    : "Gagal mengunggah \(antreGagal[0].nama): \(antreGagal[0].alasan) — Coba lagi"
            } else if antreGagal.isEmpty {
                sesi.statusUnggahan = "Selesai: \(antreBerhasil.count) dari \(antreTotal) file terpasang sebagai lampiran — siap dikirim"
            } else {
                let daftarGagal = antreGagal.map { "\($0.nama) (\($0.alasan))" }
                    .joined(separator: ", ")
                sesi.statusUnggahan = "Selesai: \(antreBerhasil.count) dari \(antreTotal) file terpasang. Gagal: \(daftarGagal). Ketuk Coba lagi untuk yang gagal saja."
            }
            CatatUji.tulis("antre unggahan SELESAI berhasil=\(antreBerhasil.count) gagal=\(antreGagal.count) total=\(antreTotal)")
        }
        /// Suntik SATU berkas berpotongan 256 KB, lalu tunggu
        /// lampirannya muncul di composer (jumlah tombol hapus
        /// lampiran bertambah) sebelum berkas antre berikutnya —
        /// muse.ai menerima satu berkas per suntikan, jadi
        /// suntikan bergantian ini yang membuat semua file masuk.
        /// Gagal unggahan dari halaman menghentikan tunggu lebih
        /// awal; batas tunggu 20 detik, lewat itu berkas dicatat
        /// gagal terkonfirmasi dan antre lanjut ke berikutnya.
        private func suntikSatu(_ berkas: BerkasAntre, nomor: Int,
                                selesai: @escaping (Bool, String) -> Void) {
            berkasUnggahanTerakhir = (berkas.nama, berkas.tipe, berkas.data)
            guard let wv = sesi.webView else {
                selesai(false, "sesi belum terbuka"); return
            }
            if berkas.data.count > 100 * 1024 * 1024 {
                selesai(false, "lebih dari 100 MB, terlalu besar untuk lampiran")
                return
            }
            gagalSejakSuntik = nil
            progresSejakSuntik = false
            selesaiSejakSuntik = false
            sesi.progresUnggahan = 0
            sesi.statusUnggahan = antreTotal > 1
                ? "(\(nomor)/\(antreTotal)) Menyiapkan \(berkas.nama)…"
                : "Menyiapkan \(berkas.nama) (\(berkas.data.count / 1024) KB)…"
            func jsonStr(_ t: String) -> String {
                (try? JSONSerialization.data(withJSONObject: [t]))
                    .flatMap { String(data: $0, encoding: .utf8) }
                    .map { String($0.dropFirst().dropLast()) } ?? "\"\""
            }
            // Jumlah lampiran sebelum suntik = garis dasar bukti.
            wv.evaluateJavaScript("window.__msHitungLampiran ? window.__msHitungLampiran() : -1") { hasil, _ in
                let dasar = (hasil as? NSNumber)?.intValue ?? -1
                wv.evaluateJavaScript("window.__msMulaiSuntik(\(jsonStr(berkas.nama)),\(jsonStr(berkas.tipe)))") { _, _ in
                    let ukuranPotong = 256 * 1024
                    var offset = 0
                    func kirimPotong() {
                        if offset >= berkas.data.count {
                            wv.evaluateJavaScript("window.__msSelesaiSuntik()") { hasil, err in
                                let r = (hasil as? String) ?? "gagal: \(err?.localizedDescription ?? "?")"
                                CatatUji.tulis("suntik berkas \(berkas.nama): \(r)")
                                DispatchQueue.main.async {
                                    if r.hasPrefix("tersuntik") || r == "picker-selesai" {
                                        self.sesi.statusUnggahan = self.antreTotal > 1
                                            ? "(\(nomor)/\(self.antreTotal)) Mengunggah \(berkas.nama)…"
                                            : "Lampiran \(berkas.nama) siap — mengunggah…"
                                        self.sesi.progresUnggahan = -1
                                        self.tungguLampiran(wv: wv, dasar: dasar,
                                                            nama: berkas.nama,
                                                            sisa: 40, selesai: selesai)
                                    } else {
                                        selesai(false, "halaman menolak lampiran (\(r)) — buka composer lalu Coba lagi")
                                    }
                                }
                            }
                            return
                        }
                        let akhir = min(offset + ukuranPotong, berkas.data.count)
                        let b64 = berkas.data.subdata(in: offset..<akhir).base64EncodedString()
                        offset = akhir
                        DispatchQueue.main.async {
                            self.sesi.progresUnggahan = Double(offset) * 100 / Double(max(1, berkas.data.count))
                            self.sesi.statusUnggahan = self.antreTotal > 1
                                ? "(\(nomor)/\(self.antreTotal)) Menyiapkan \(berkas.nama)… \(Int(self.sesi.progresUnggahan))%"
                                : "Menyiapkan \(berkas.nama)… \(Int(self.sesi.progresUnggahan))%"
                        }
                        wv.evaluateJavaScript("window.__msPotonganSuntik('\(b64)')") { _, _ in kirimPotong() }
                    }
                    kirimPotong()
                }
            }
        }
        /// Poll jumlah lampiran composer tiap 0,5 detik (maks
        /// `sisa` kali): bertambah = berkas diterima halaman.
        /// Garis dasar tidak terbaca (-1) = suntikan yang sudah
        /// diakui halaman dihitung berhasil tanpa tunggu.
        private func tungguLampiran(wv: WKWebView, dasar: Int, nama: String,
                                    sisa: Int, chipTunggu: Int = -1,
                                    selesai: @escaping (Bool, String) -> Void) {
            if dasar < 0 { selesai(true, ""); return }
            if let alasan = gagalSejakSuntik {
                selesai(false, alasan); return
            }
            wv.evaluateJavaScript("window.__msHitungLampiran ? window.__msHitungLampiran() : -1") { hasil, _ in
                let kini = (hasil as? NSNumber)?.intValue ?? -1
                DispatchQueue.main.async {
                    if let alasan = self.gagalSejakSuntik {
                        selesai(false, alasan); return
                    }
                    if kini > dasar {
                        // Lampiran terpasang. Bila halaman langsung
                        // mengunggah (progres terlihat), tunggu
                        // selesai/gagalnya supaya penolakan server
                        // tercatat per file ini, bukan menimpa
                        // ringkasan belakangan. Bila tidak ada
                        // unggahan dalam masa tenggang 3 detik,
                        // halaman mengunggah saat kirim: terpasang
                        // saja sudah cukup, lanjut berkas berikutnya.
                        if self.selesaiSejakSuntik {
                            selesai(true, ""); return
                        }
                        let tenggang = chipTunggu < 0 ? 6 : chipTunggu
                        if !self.progresSejakSuntik && tenggang <= 0 {
                            selesai(true, ""); return
                        }
                        if sisa <= 0 {
                            // Unggahan masih jalan lewat batas
                            // tunggu: lampiran sudah terpasang,
                            // jangan catat gagal palsu.
                            selesai(true, ""); return
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                            self.tungguLampiran(wv: wv, dasar: dasar, nama: nama,
                                                sisa: sisa - 1,
                                                chipTunggu: tenggang - 1,
                                                selesai: selesai)
                        }
                    } else if sisa <= 0 {
                        selesai(false, "lampiran tidak muncul di composer — periksa composer, lalu Coba lagi")
                    } else {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                            self.tungguLampiran(wv: wv, dasar: dasar, nama: nama,
                                                sisa: sisa - 1,
                                                chipTunggu: chipTunggu,
                                                selesai: selesai)
                        }
                    }
                }
            }
        }
        /// Kompatibilitas jalur satu berkas (kamera, uji): masuk
        /// antre yang sama, jadi tidak pernah menimpa antre jalan.
        func suntikBerkas(nama: String, tipe: String, data: Data) {
            antrekanBerkas([(nama, tipe, data)])
        }
        /// Coba lagi hanya berkas yang gagal di antre terakhir
        /// (yang berhasil tidak diunggah ulang/dobel).
        func cobaLagiUnggahan() {
            let gagal = antreGagal.compactMap { $0.berkas }
            if !gagal.isEmpty {
                antrekanBerkas(gagal.map { ($0.nama, $0.tipe, $0.data) })
                return
            }
            guard let b = berkasUnggahanTerakhir else {
                sesi.statusUnggahan = "Tidak ada berkas untuk dicoba lagi — pilih lampiran dulu"
                return
            }
            suntikBerkas(nama: b.nama, tipe: b.tipe, data: b.data)
        }
        // Kamera/mikrofon di halaman sesi (tombol suara/call muse.ai):
        // tanpa delegate ini WebKit menolak diam-diam.
        func webView(_ w: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                     initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                     decisionHandler: @escaping (WKPermissionDecision) -> Void) {
            decisionHandler(.grant)
        }
        func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
            if m.name == "balasan" {
                guard let d = m.body as? [String: Any] else { return }
                if (d["jenis"] as? String) == "mulai", let prompt = d["prompt"] as? String {
                    mulaiPantauBalasan(prompt: prompt)
                } else if let teks = d["teks"] as? String, !teks.isEmpty {
                    selesaiPantauBalasan(teks: teks)
                }
                return
            }
            if m.name == "gambar" {
                if let d = m.body as? [String: Any], let src = d["src"] as? String {
                    DispatchQueue.main.async { self.sesi.gambarDiketuk = src }
                }
                return
            }
            if m.name == "unggahan" {
                guard let d = m.body as? [String: Any], let jenis = d["jenis"] as? String else { return }
                switch jenis {
                case "pilih":
                    tampilkanPilihanUnggahan(accept: (d["accept"] as? String) ?? "",
                                             multiple: (d["multiple"] as? Bool) ?? false)
                case "progres":
                    if antreBerjalan { progresSejakSuntik = true }
                    let persen = (d["persen"] as? NSNumber)?.doubleValue ?? -1
                    DispatchQueue.main.async {
                        if !self.antreBerjalan {
                            self.sesi.unggahanGagal = false
                            self.sesi.statusUnggahan = persen >= 0
                                ? "Mengunggah lampiran… \(Int(persen))%"
                                : "Mengunggah lampiran…"
                        }
                        // Antre jalan: status per file milik antre,
                        // persen halaman hanya mengisi bilah progres.
                        if persen >= 0 { self.sesi.progresUnggahan = persen }
                    }
                    PenjagaLatar.bersama.mulai("unggahan-\(sesi.akun.id.uuidString)")
                case "selesai":
                    if antreBerjalan { selesaiSejakSuntik = true }
                    if !antreBerjalan {
                        DispatchQueue.main.async {
                            self.sesi.progresUnggahan = 100
                            self.sesi.statusUnggahan = "Lampiran terkirim"
                            self.sesi.unggahanGagal = false
                        }
                        PenjagaLatar.bersama.selesai("unggahan-\(sesi.akun.id.uuidString)")
                    }
                    CatatUji.tulis("unggahan selesai akun=\(sesi.akun.nama)")
                case "gagal":
                    let alasan = (d["alasan"] as? String) ?? "alasan tidak diketahui"
                    if antreBerjalan {
                        // Berkas antre yang sedang ditunggu dicatat
                        // gagal dengan alasan ini, antre lanjut ke
                        // berkas berikutnya (tidak membatalkan sisa).
                        gagalSejakSuntik = alasan
                    } else {
                        DispatchQueue.main.async {
                            self.sesi.statusUnggahan = "Gagal mengunggah: \(alasan)"
                            self.sesi.unggahanGagal = true
                        }
                        PenjagaLatar.bersama.selesai("unggahan-\(sesi.akun.id.uuidString)")
                    }
                    CatatUji.tulis("unggahan gagal: \(alasan)")
                default: break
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

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            picker.dismiss(animated: true); pemilihFoto = nil
            guard !results.isEmpty else {
                sesi.webView?.evaluateJavaScript("window.__msBatalSuntik && window.__msBatalSuntik()")
                return
            }
            // SEMUA foto/video terpilih diunggah berurutan (v1.0.27),
            // bukan cuma yang pertama. Dibaca semua dulu dengan
            // urutan pilihan terjaga; yang gagal dibaca masuk
            // ringkasan gagal per file, sisanya tetap jalan.
            sesi.statusUnggahan = "Membaca \(results.count) foto/video pilihan…"
            var terkumpul: [Int: (nama: String, tipe: String, data: Data)] = [:]
            var gagalBaca: [(nama: String, alasan: String)] = []
            var sisaBaca = results.count
            let capWaktu = Int(Date().timeIntervalSince1970)
            for (i, hasil) in results.enumerated() {
                let provider = hasil.itemProvider
                let tipeId = provider.registeredTypeIdentifiers.first ?? UTType.data.identifier
                let ut = UTType(tipeId)
                let nama = results.count > 1
                    ? "lampiran-\(capWaktu)-\(i + 1).\(ut?.preferredFilenameExtension ?? "bin")"
                    : "lampiran-\(capWaktu).\(ut?.preferredFilenameExtension ?? "bin")"
                let mime = ut?.preferredMIMEType ?? "application/octet-stream"
                provider.loadDataRepresentation(forTypeIdentifier: tipeId) { [weak self] data, err in
                    DispatchQueue.main.async {
                        guard let self = self else { return }
                        if let data = data {
                            terkumpul[i] = (nama, mime, data)
                        } else {
                            gagalBaca.append((nama, "gagal dibaca dari galeri: \(err?.localizedDescription ?? "tidak diketahui")"))
                        }
                        sisaBaca -= 1
                        if sisaBaca == 0 {
                            let urut = terkumpul.keys.sorted().compactMap { terkumpul[$0] }
                            self.antrekanBerkas(urut, gagalAwal: gagalBaca)
                        }
                    }
                }
            }
        }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            pemilihDokumen = nil
            guard !urls.isEmpty else { return }
            // SEMUA file terpilih masuk antre berurutan (v1.0.27),
            // bukan cuma urls.first. Yang gagal dibaca dicatat per
            // file di ringkasan, sisanya tetap diunggah.
            var daftar: [(nama: String, tipe: String, data: Data)] = []
            var gagalBaca: [(nama: String, alasan: String)] = []
            for url in urls {
                let akses = url.startAccessingSecurityScopedResource()
                defer { if akses { url.stopAccessingSecurityScopedResource() } }
                do {
                    let data = try Data(contentsOf: url)
                    let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
                    daftar.append((url.lastPathComponent, mime, data))
                } catch {
                    gagalBaca.append((url.lastPathComponent,
                                      "gagal dibaca: \(error.localizedDescription)"))
                }
            }
            antrekanBerkas(daftar, gagalAwal: gagalBaca)
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            pemilihDokumen = nil
            sesi.webView?.evaluateJavaScript("window.__msBatalSuntik && window.__msBatalSuntik()")
        }
        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            picker.dismiss(animated: true); pemilihKamera = nil
            if let img = info[.originalImage] as? UIImage, let data = img.jpegData(compressionQuality: 0.85) {
                suntikBerkas(nama: "kamera-\(Int(Date().timeIntervalSince1970)).jpg", tipe: "image/jpeg", data: data)
            } else {
                sesi.statusUnggahan = "Gagal mengambil foto kamera"
                sesi.unggahanGagal = true
            }
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            picker.dismiss(animated: true); pemilihKamera = nil
            sesi.webView?.evaluateJavaScript("window.__msBatalSuntik && window.__msBatalSuntik()")
        }
        func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if let u = a.request.url, a.targetFrame?.isMainFrame != false {
                catatNav("aksi \(u.host ?? u.scheme ?? "?")\(u.path)")
            }
            // Host teratas diperbarui sejak navigasi dimulai (bukan
            // menunggu didFinish): popup tautan luar yang lambat
            // dimuat tetap langsung menampilkan tombol Kembali ke
            // Muse, dan navigasi pulang ke muse.ai langsung
            // menyembunyikannya.
            if a.targetFrame?.isMainFrame == true,
               (popupWebViews.last ?? sesi.webView) === w,
               let host = a.request.url?.host?.lowercased(), !host.isEmpty,
               ["http", "https"].contains(a.request.url?.scheme?.lowercased() ?? "") {
                sesi.hostSaatIni = host
            }
            // about:blank di frame utama jangan menimpa sesi jadi putih:
            // popup connect ditangani webview anak di createWebView.
            if a.targetFrame?.isMainFrame == true, a.request.url?.absoluteString == "about:blank",
               a.navigationType == .linkActivated {
                catatNav("about:blank utama ditahan")
                decisionHandler(.cancel); return
            }
            if a.shouldPerformDownload { decisionHandler(.download); return }
            let skema = a.request.url?.scheme?.lowercased() ?? ""
            if skema == "blob" || skema == "data" {
                // Blob/data ditangkap skrip document-start; navigasi langsung tidak bisa diunduh WebKit.
                decisionHandler(.cancel); return
            }
            // Hubungkan aplikasi lain (Gmail/Google Kalender/OAuth) tetap di
            // webview sesi akun ini: semua http/https — termasuk universal
            // link mail.google.com/calendar.google.com/accounts.google.com —
            // dimuat di sini, tidak dilempar ke aplikasi iPhone/Safari.
            // Skema khusus aplikasi (googlegmail://, googlecalendar://,
            // tel:, mailto:, intent:, dst.) ditahan dan ditampilkan sebagai
            // pilihan jujur di dalam aplikasi.
            if !["http", "https", "about", ""].contains(skema) {
                decisionHandler(.cancel)
                if let u = a.request.url {
                    DispatchQueue.main.async { self.sesi.tautanLuar = u }
                }
                return
            }
            // Catat URL Muse sesi ini sebelum navigasi keluar di
            // frame utama (w.url masih halaman Muse saat ini,
            // termasuk jalur chat SPA): cadangan tombol Kembali
            // ke Muse bila riwayat tidak bisa kembali.
            if w === sesi.webView, a.targetFrame?.isMainFrame == true,
               let kini = w.url, (kini.host?.lowercased() ?? "").hasSuffix("muse.ai"),
               let tujuan = a.request.url,
               !(tujuan.host?.lowercased() ?? "").hasSuffix("muse.ai"),
               ["http", "https"].contains(tujuan.scheme?.lowercased() ?? "") {
                sesi.urlMuseTerakhir = kini
            }
            // Catat URL konektor Muse asal sebelum redirect provider.
            if let url = a.request.url, (url.host?.lowercased() ?? "").hasSuffix("muse.ai"),
               ["connect", "connector", "oauth"].contains(where: { url.path.lowercased().contains($0) }) {
                urlConnectTerakhir = url
                CatatUji.tulis("connect-asal \(url.path)")
            }
            // OAuth provider DIMUAT di popup webview sesi ini (UA Safari):
            // cookie sesi Muse + state + opener postMessage utuh, jadi
            // callback terbaca akun asal. Melempar ke lembar ephemeral
            // (v1.0.13) membuat Google selesai tapi tidak terhubung.
            if let url = a.request.url, Self.urlOAuth(url) {
                CatatUji.tulis("oauth-di-popup \(url.host ?? "?")\(url.path)")
            }
            // Navigasi utama GET: paksa Accept-Language region jaringan
            // (WebKit bawaan mengirim bahasa perangkat). POST tidak disentuh.
            if a.targetFrame?.isMainFrame == true,
               (a.request.httpMethod ?? "GET") == "GET",
               let url = a.request.url, ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
               let r = RegionOtomatis.terkini,
               a.request.value(forHTTPHeaderField: "Accept-Language") != r.acceptLanguage {
                var req = a.request
                req.setValue(r.acceptLanguage, forHTTPHeaderField: "Accept-Language")
                decisionHandler(.cancel)
                w.load(req)
                return
            }
            decisionHandler(.allow)
        }
        func webView(_ w: WKWebView, decidePolicyFor r: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            if r.isForMainFrame, let url = r.response.url, Self.urlOAuth(url) {
                CatatUji.tulis("oauth-respons-di-popup \(url.host ?? "?")\(url.path)")
            }
            let lampiran = (r.response as? HTTPURLResponse)?
                .value(forHTTPHeaderField: "Content-Disposition")?.lowercased().contains("attachment") ?? false
            if !r.canShowMIMEType || lampiran { decisionHandler(.download) } else { decisionHandler(.allow) }
        }
        let sesi: SesiWeb
        private var pengamatRegion: NSObjectProtocol?
        init(_ s: SesiWeb) {
            sesi = s
            super.init()
            // VPN/region berubah saat sesi terbuka: ganti skrip region dan
            // muat ulang sesi ini supaya Intl/Date/navigator ikut berubah.
            pengamatRegion = NotificationCenter.default.addObserver(
                forName: RegionOtomatis.namaBerubah, object: nil, queue: .main) { [weak self] _ in
                guard let self,
                      self.sesi.regionDiterapkan != RegionOtomatis.terkini?.kunci,
                      self.sesi.webView?.url?.scheme?.hasPrefix("http") == true,
                      !(self.sesi.webView?.url?.path.lowercased().contains("connect") ?? false) else { return }
                // Probe dulu: region diterapkan hanya bila aman
                // (tanpa ketikan/progres), bukan reload paksa.
                self.bangunkanSesi(alasan: "region-berubah")
            }
        }
        deinit {
            if let p = pengamatRegion { NotificationCenter.default.removeObserver(p) }
        }
        func webView(_ w: WKWebView, didStartProvisionalNavigation n: WKNavigation!) {
            sesi.memuat = true; sesi.progresMuat = 0.08
            if (w.url?.host?.lowercased() ?? "").hasSuffix("muse.ai") { sesi.gagalHalaman = nil }
            awasiHalamanPutih(w)
        }
        func webView(_ w: WKWebView, didCommit n: WKNavigation!) { sesi.progresMuat = 0.55 }
        func webView(_ w: WKWebView, didReceiveServerRedirectForProvisionalNavigation n: WKNavigation!) {
            CatatUji.tulis("redirect-server ke \(w.url?.host ?? "?")\(w.url?.path ?? "")")
            if let url = w.url, Self.urlOAuth(url) {
                CatatUji.tulis("oauth-redirect-di-popup \(url.host ?? "?")")
            }
        }
        func webViewWebContentProcessDidTerminate(_ w: WKWebView) {
            // Crash proses web sesi (memori, banyak webview paralel):
            // pulihkan otomatis, jangan tinggalkan halaman crash/
            // kartu gagal menutupi sesi.
            if w === sesi.webView {
                pulihkanProsesWeb(w)
            } else {
                catatNav("popup proses web mati, popup ditutup + sesi dimuat ulang")
                tutupPopup(w)
                if let wv = sesi.webView { pulihkanProsesWeb(wv) }
            }
        }
        func webView(_ w: WKWebView, didFinish n: WKNavigation!) {
            sesi.memuat = false; sesi.progresMuat = 1
            // Host/tombol kembali hanya dari webview TERATAS:
            // muatan selesai webview utama di bawah popup tidak
            // boleh menyembunyikan tombol Kembali ke Muse.
            let teratas = popupWebViews.last ?? sesi.webView
            if w === teratas {
                sesi.bisaKembali = w.canGoBack
                sesi.hostSaatIni = w.url?.host?.lowercased() ?? ""
            }
            if w === sesi.webView, let u = w.url,
               (u.host?.lowercased() ?? "").hasSuffix("muse.ai") {
                sesi.urlMuseTerakhir = u
            }
            // Halaman selesai dimuat = kartu timeout/putih lama basi,
            // sembunyikan (periksaIsiHalaman memasang lagi hanya bila
            // dua kali terbukti benar-benar kosong).
            if w === sesi.webView { sesi.gagalHalaman = nil }
            let u = (w.url?.absoluteString ?? "").lowercased()
            sesi.sesiHabis = u.contains("login") || u.contains("sign-in") || u.contains("signin")
            // Redirect server bisa lolos dari cegatan navigasi: kalau
            // halaman OAuth telanjur termuat di webview, pindahkan ke
            // lembar login aman dan kembalikan webview ke Muse.
            catatNav("selesai \(w.url?.host ?? w.url?.scheme ?? "?")\(w.url?.path ?? "")")
            if let url = w.url, Self.urlOAuth(url) {
                // Google masih menolak webview? Fallback: ulangi alur
                // utuh dari URL konektor Muse di lembar aman ephemeral
                // (login Muse + Google satu jar, callback konsisten).
                w.evaluateJavaScript("(document.body?document.body.innerText:'').slice(0,800)") { [weak self] hasil, _ in
                    guard let self else { return }
                    let teks = (hasil as? String ?? "").lowercased()
                    CatatUji.tulis("oauth-halaman \(url.host ?? "?") teks=\(teks.prefix(120))")
                    if !self.fallbackSudah,
                       teks.contains("disallowed_useragent") || teks.contains("may not be secure") || teks.contains("access blocked") {
                        self.fallbackSudah = true
                        let tujuan = self.urlConnectTerakhir ?? url
                        CatatUji.tulis("fallback-lembar-aman dari \(tujuan.host ?? "?")\(tujuan.path)")
                        self.tutupPopup(w)
                        self.sesi.statusUnduhan = "Google menolak di dalam sesi; lembar aman dibuka dari konektor Muse — masuk akun Muse ini lalu Google sampai selesai"
                        self.luncurkanLoginAman(tujuan)
                    }
                }
                return
            }
            // Popup callback kembali ke muse.ai: segarkan sesi asal
            // supaya status konektor terbaca tanpa tunggu popup ditutup.
            if w !== sesi.webView, (w.url?.host?.lowercased() ?? "").hasSuffix("muse.ai") {
                sesi.webView?.reload()
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.sesi.webView?.reload() }
            }
            periksaIsiHalaman(w)
            if w === sesi.webView {
                // Halaman selesai dimuat: pastikan koneksinya
                // hidup (banner terputus basi dibangunkan).
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                    self?.bangunkanSesi(alasan: "selesai-muat")
                }
                // Profil Muse akun ini disegarkan sesudah muatan
                // selesai (SPA butuh waktu menggambar sidebar/
                // avatar; percobaan berikut lewat probe sehat).
                if (w.url?.host?.lowercased() ?? "").hasSuffix("muse.ai") {
                    jadwalBacaProfil(jeda: 2.5, paksaCoba: true)
                    jadwalBacaProfil(jeda: 8)
                }
            }
        }
        func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: Error) {
            if (e as NSError).code == NSURLErrorCancelled || (e as NSError).code == 102 { return }
            sesi.memuat = false; sesi.progresMuat = 0
            sesi.statusUnduhan = "Gagal memuat halaman: \(e.localizedDescription) — ketuk muat ulang"
            if !(w.url?.host?.lowercased() ?? "").hasSuffix("muse.ai") {
                sesi.gagalHalaman = "Gagal memuat halaman luar: \(e.localizedDescription)"
            }
        }
        func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) {
            if (e as NSError).code == NSURLErrorCancelled || (e as NSError).code == 102 { return }
            sesi.memuat = false; sesi.progresMuat = 0
            sesi.statusUnduhan = "Gagal memuat halaman: \(e.localizedDescription) — ketuk muat ulang"
            if !(w.url?.host?.lowercased() ?? "").hasSuffix("muse.ai") {
                sesi.gagalHalaman = "Gagal memuat halaman luar: \(e.localizedDescription)"
            }
        }
        func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures f: WKWindowFeatures) -> WKWebView? {
            // Akar layar putih connect (IMG_1369): Muse membuka popup
            // connect (sering window.open('about:blank') lalu JS mengisi
            // location + menunggu postMessage). Mengembalikan nil membuat
            // popup gagal diam-diam dan halaman connect menunggu putih.
            // Sekarang popup = webview anak sungguhan, data store sama
            // dengan sesi akun ini, tampil sebagai overlay di atas sesi.
            let u = a.request.url
            if let kini = w.url, (kini.host?.lowercased() ?? "").hasSuffix("muse.ai") {
                sesi.urlMuseTerakhir = kini
            }
            catatNav("popup \(u?.host ?? u?.scheme ?? "kosong")\(u?.path ?? "")")
            if let u, (u.host?.lowercased() ?? "").hasSuffix("muse.ai") { urlConnectTerakhir = u }
            // Popup OAuth langsung: tetap webview anak sesi ini (di bawah),
            // bukan lembar ephemeral, supaya callback terikat akun asal.
            if let u, !["http", "https", "about", ""].contains(u.scheme?.lowercased() ?? "") {
                DispatchQueue.main.async { self.sesi.tautanLuar = u }
                return nil
            }
            c.preferences.javaScriptCanOpenWindowsAutomatically = true
            let anak = WKWebView(frame: w.bounds, configuration: c)
            anak.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
            anak.navigationDelegate = self
            anak.uiDelegate = self
            anak.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            anak.backgroundColor = UIColor(red: 0.06, green: 0.06, blue: 0.11, alpha: 1)
            popupWebViews.append(anak)
            w.addSubview(anak)
            return anak
        }
        func webViewDidClose(_ w: WKWebView) {
            catatNav("popup ditutup \(w.url?.host ?? "?")\(w.url?.path ?? "")")
            popupWebViews.removeAll { $0 === w }
            w.removeFromSuperview()
            if popupWebViews.isEmpty { segarkanHostDariUtama() }
            sesi.webView?.reload()
            for jeda in [2.0, 5.0] {
                DispatchQueue.main.asyncAfter(deadline: .now() + jeda) { [weak self] in self?.sesi.webView?.reload() }
            }
            sesi.statusUnduhan = "Popup konektor ditutup — status hubungannya dimuat ulang di sesi \(sesi.akun.nama)"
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

/// Alat JS bersama MesinTalk (cermin KODE_CARI_COMPOSER Windows yang
/// terbukti di muse.ai asli): composer dicari berstrategi + dinilai
/// (textarea/contenteditable/role=textbox, placeholder ID+EN, bukan
/// search/email/password), tombol kirim dicari dekat composer dan
/// menolak tombol lampiran/mikrofon/stop/menu/dsb.
let kodeAlatTalk = """
var labelBtn=function(b){return ((b.getAttribute('aria-label')||'')+' '+(b.getAttribute('title')||'')+' '+(b.innerText||b.textContent||'')).trim().replace(/\\s+/g,' ');};
var terlihatEl=function(el){if(!el||!el.getBoundingClientRect)return false;var r=el.getBoundingClientRect();var s=getComputedStyle(el);return r.width>0&&r.height>0&&s.display!=='none'&&s.visibility!=='hidden'&&parseFloat(s.opacity||'1')>0;};
var normT=function(x){return String(x||'').replace(/\\s+/g,' ').trim().toLowerCase();};
var cariComposer=function(){
  var cands=[].slice.call(document.querySelectorAll('textarea,[contenteditable="true"],[contenteditable=""],[role="textbox"],input[type="text"]'));
  var dinilai=[];
  for(var i=0;i<cands.length;i++){var el=cands[i];var r=el.getBoundingClientRect();
    var ph=((el.getAttribute('placeholder')||'')+' '+(el.getAttribute('data-placeholder')||'')+' '+(el.getAttribute('aria-label')||'')).toLowerCase();
    if(/search|cari|filter|email|password|kata sandi|otp|kode verifikasi/.test(ph))continue;
    if(el.type==='search'||el.type==='email'||el.type==='password')continue;
    if(!terlihatEl(el)||r.width<=80||r.height<=10)continue;
    var skor=0;
    if(/message|pesan|chat|tulis|type|ask|tanya|reply|balas/.test(ph))skor+=60;
    if(el.tagName==='TEXTAREA')skor+=25;
    if(el.isContentEditable)skor+=15;
    if(r.width>240)skor+=10;
    skor+=Math.min(30,Math.max(0,(r.bottom/Math.max(1,window.innerHeight))*30));
    dinilai.push({el:el,skor:skor,bottom:r.bottom});}
  dinilai.sort(function(a,b){return (b.skor-a.skor)||(b.bottom-a.bottom);});
  return dinilai.length?dinilai[0].el:null;};
var teksComposer=function(comp){if(!comp)return '';return (comp.tagName==='TEXTAREA'||comp.tagName==='INPUT')?(comp.value||''):(comp.innerText||comp.textContent||'');};
var cariTombolKirim=function(comp){
  var btns=[].slice.call(document.querySelectorAll('button,[role="button"]')).filter(terlihatEl);
  var buruk=/attach|lampirkan|mic|microphone|voice|suara|stop|berhenti|new chat|chat baru|new side|menu|settings|pengaturan|close|tutup|emoji|upload|unggah|tambah|add file|try again|coba lagi|retry|search|cari|profile|profil|account|akun|scheduled|jadwal|memory|memori|history|riwayat|invite|undang|call|panggil/i;
  var dekat=function(b){if(!comp)return 0;var rc=comp.getBoundingClientRect(),rb=b.getBoundingClientRect();
    return Math.abs((rb.top+rb.bottom)/2-(rc.top+rc.bottom)/2)+Math.max(0,rc.left-rb.right);};
  var pilih=btns.filter(function(b){return /\\b(send|kirim)\\b/i.test(labelBtn(b))&&!buruk.test(labelBtn(b));});
  if(pilih.length){pilih.sort(function(x,y){return ((!!x.disabled)-(!!y.disabled))||(dekat(x)-dekat(y));});return pilih[0];}
  pilih=btns.filter(function(b){return b.type==='submit'&&!buruk.test(labelBtn(b));});
  if(pilih.length){pilih.sort(function(x,y){return ((!!x.disabled)-(!!y.disabled))||(dekat(x)-dekat(y));});return pilih[0];}
  var node=comp;
  for(var lvl=0;node&&lvl<6;lvl++,node=node.parentElement){
    var dalam=[].slice.call(node.querySelectorAll('button,[role="button"]')).filter(function(b){return terlihatEl(b)&&!buruk.test(labelBtn(b));});
    if(dalam.length){dalam.sort(function(x,y){var rx=x.getBoundingClientRect(),ry=y.getBoundingClientRect();
      return ((!!x.disabled)-(!!y.disabled))||(ry.bottom-rx.bottom)||(ry.right-rx.right);});return dalam[0];}}
  return null;};
var cariTombolCobaLagi=function(){
  var btns=[].slice.call(document.querySelectorAll('button,[role="button"],a')).filter(terlihatEl);
  for(var i=0;i<btns.length;i++){if(/^\\s*(try again|coba lagi|reload|muat ulang|refresh)\\s*$/i.test(labelBtn(btns[i])))return btns[i];}
  return null;};
var adaOverlayError=function(){
  var kuat=/something went wrong|an error occurred|terjadi kesalahan|application error/i;
  var els=document.querySelectorAll('h1,h2,[role="alert"]');
  for(var i=0;i<els.length;i++){if(terlihatEl(els[i])&&kuat.test(els[i].innerText||els[i].textContent||''))return true;}
  var divs=document.querySelectorAll('div');
  for(var j=0;j<divs.length;j++){var st=getComputedStyle(divs[j]);if(st.position!=='fixed')continue;
    var r=divs[j].getBoundingClientRect();
    if(r.width>=window.innerWidth*0.5&&r.height>=window.innerHeight*0.4&&kuat.test(divs[j].innerText||''))return true;}
  return false;};
var sedangBekerja=function(){
  // Cermin watcher Android yang terbukti: label aria + teks tombol,
  // bukan aria-label saja (tombol berhenti muse.ai bisa tanpa
  // aria-label "stop" sehingga status jujur salah "menunggu").
  var els=document.querySelectorAll('button,[role="button"],[role="status"]');
  var mulai=Math.max(0,els.length-500);
  for(var i=els.length-1;i>=mulai;i--){var e=els[i];
    if(e.getAttribute&&e.getAttribute('aria-hidden')==='true')continue;
    var label=(((e.getAttribute&&e.getAttribute('aria-label'))||'')+' '+
      ((e.getAttribute&&e.getAttribute('title'))||'')+' '+
      ((e.getAttribute&&e.getAttribute('data-testid'))||'')+' '+
      (e.tagName==='BUTTON'?(e.textContent||'').substring(0,60):'')).toLowerCase();
    if(label.indexOf('stop generating')>=0||label.indexOf('stop response')>=0||
       label.indexOf('berhenti membuat')>=0||label.indexOf('berhenti menjawab')>=0||
       label==='stop'||label==='berhenti'||
       label.indexOf('thinking')>=0||label.indexOf('berpikir')>=0||
       label.indexOf('sedang bekerja')>=0||label.indexOf('working on')>=0)return true;}
  return false;};
var __msBurukCache=(typeof WeakMap!=='undefined')?new WeakMap():null;
var burukEl=function(el,akar){
  // Cermin PAGE_TEXT_JS Android: leluhur tersembunyi (drawer/sidebar
  // mobile yang display:none / aria-hidden / opacity 0) WAJIB dibuang.
  // Dulu walker iOS memasukkan teks drawer tersembunyi — judul chat
  // (= teks prompt) di drawer berada SESUDAH balasan di urutan DOM,
  // jangkar "prompt terakhir" jatuh di judul itu, sisa sesudahnya
  // kosong/label UI, balasan asli tidak pernah terbaca sampai batas.
  if(__msBurukCache&&el&&__msBurukCache.has(el))return __msBurukCache.get(el);
  var hasil=false;
  for(var n=el;n&&n!==akar;n=n.parentElement){
    if(__msBurukCache&&n!==el&&__msBurukCache.has(n)&&__msBurukCache.get(n)){hasil=true;break;}
    var t=n.tagName||'';
    if(t==='SCRIPT'||t==='STYLE'||t==='NOSCRIPT'||t==='TEMPLATE'||t==='IFRAME'||
       t==='OBJECT'||t==='EMBED'||t==='SVG'||t==='CANVAS'||t==='HEAD'||t==='TITLE'||
       t==='NAV'||t==='ASIDE'||t==='HEADER'||t==='FOOTER'||t==='FORM'||
       t==='BUTTON'||t==='TEXTAREA'||t==='INPUT'||t==='SELECT'){hasil=true;break;}
    if(n.getAttribute){
      if(n.getAttribute('contenteditable')==='true'){hasil=true;break;}
      if(n.getAttribute('aria-hidden')==='true'||n.hidden){hasil=true;break;}
      var role=n.getAttribute('role')||'';
      if(role==='navigation'||role==='complementary'||role==='button'){hasil=true;break;}
      var tanda=(((n.getAttribute('aria-label'))||'')+' '+((n.getAttribute('data-testid'))||'')+' '+
        (typeof n.className==='string'?n.className:'')+' '+(n.id||'')).toLowerCase();
      if(/sidebar|side-bar|scheduled|jadwal|drawer|chat-list|conversation-list|nav-panel|composer/.test(tanda)){hasil=true;break;}
    }
    try{var cs=getComputedStyle(n);
      if(cs&&(cs.display==='none'||cs.visibility==='hidden'||cs.opacity==='0')){hasil=true;break;}}catch(e){}
  }
  if(__msBurukCache&&el)__msBurukCache.set(el,hasil);
  return hasil;};
var teksElBersih=function(el){
  var NL=String.fromCharCode(10);
  var klon=el.cloneNode(true);
  var buang=klon.querySelectorAll('script,style,noscript,template,svg,button,nav,aside,header,footer,form,textarea,input,select,[contenteditable="true"],[aria-hidden="true"]');
  for(var i=0;i<buang.length;i++){if(buang[i].parentNode)buang[i].parentNode.removeChild(buang[i]);}
  var keluar=[];
  (function jalan(n){if(n.nodeType===3){keluar.push(n.nodeValue);return;}
    if(n.nodeType!==1)return;var t=n.tagName;
    if(t==='BR'){keluar.push(NL);return;}
    var blok=/^(P|DIV|LI|UL|OL|PRE|BLOCKQUOTE|H[1-6]|TR|TABLE|SECTION|ARTICLE)$/.test(t);
    if(blok)keluar.push(NL);
    for(var k=0;k<n.childNodes.length;k++)jalan(n.childNodes[k]);
    if(blok)keluar.push(NL);})(klon);
  return keluar.join('').split(NL).map(function(l){return l.replace(/\\s+/g,' ').trim();})
    .filter(function(l){return l;}).join(NL).trim();};
var teksHalamanScoped=function(){
  var NL=String.fromCharCode(10);
  var akar=document.querySelector('main,[role="main"]')||document.body;
  if(!akar)return '';
  var potongan=[],total=0,head=0,walker=document.createTreeWalker(akar,NodeFilter.SHOW_TEXT),n,seen=0;
  while((n=walker.nextNode())&&seen<12000){seen++;
    var induk=n.parentElement;if(!induk||burukEl(induk,akar))continue;
    var v=(n.nodeValue||'').replace(/[ \\t]+/g,' ').trim();
    if(!v)continue;
    potongan.push(v);total+=v.length+1;
    while(total>60000&&head<potongan.length-1){total-=potongan[head].length+1;potongan[head]=null;head++;}}
  var teks=potongan.slice(head).filter(function(x){return x;}).join(NL);
  if(teks.length>30000)teks=teks.substring(teks.length-30000);
  return teks;};
var gulirKeBawah=function(){
  // Daftar chat muse.ai tervirtualisasi: gelembung terakhir hanya
  // dirender bila wadah gulirnya di bawah. Webview Talk tidak pernah
  // digulir pengguna, jadi paksa ke bawah tiap baca balasan.
  try{
    var comp=cariComposer();var node=comp;
    for(var lvl=0;node&&lvl<12;lvl++,node=node.parentElement){
      if(node.scrollHeight>node.clientHeight+40&&node.clientHeight>120){
        node.scrollTop=node.scrollHeight;}}
    var akar=document.querySelector('main,[role="main"]')||document.body;
    var semua=akar?akar.querySelectorAll('div,section'):[];var terbaik=null;
    for(var i=0;i<semua.length;i++){var e=semua[i];
      if(e.scrollHeight>e.clientHeight+200&&e.clientHeight>200){
        if(!terbaik||e.scrollHeight>terbaik.scrollHeight)terbaik=e;}}
    if(terbaik)terbaik.scrollTop=terbaik.scrollHeight;
    window.scrollTo(0,document.documentElement.scrollHeight);
  }catch(e){}
  return '';};
var kekuatanPenandaSidebar=function(baris){
  var t=String(baris||'').trim().toLowerCase();if(!t)return 0;
  if(t==='connected'||t==='terhubung'||/^\\d+ scheduled tasks?$/.test(t)||
     /^\\d+ tugas terjadwal$/.test(t)||t==='search memory'||t==='cari memori'||
     t==='search chats'||t==='cari chat'||t.indexOf('agentic feature tour')>=0||
     t==='feature tour')return 2;
  if(t==='tomorrow'||t==='yesterday'||t==='today'||t==='besok'||t==='kemarin'||
     t==='hari ini'||t==='scheduled'||t==='terjadwal'||t==='new chat'||
     t==='chat baru'||t==='new side chat'||t==='side chat baru'||
     t==='pinned'||t==='disematkan'||t==='recent'||t==='terbaru'||
     t==='history'||t==='riwayat'||t==='feed'||t==='goals')return 1;
  return 0;};
var potongEkorSidebar=function(teks){
  var NL=String.fromCharCode(10);var baris=String(teks||'').split(NL);
  for(var i=0;i<baris.length;i++){
    if(kekuatanPenandaSidebar(baris[i])===0)continue;
    var kuat=0,lemah=0,lihat=0;
    for(var j=i;j<baris.length&&lihat<9;j++){
      if(!baris[j].trim())continue;lihat++;
      var k=kekuatanPenandaSidebar(baris[j]);
      if(k===2)kuat++;else if(k===1)lemah++;}
    if(!(kuat>=2||(kuat>=1&&lemah>=2)||lemah>=4))continue;
    var potong=i;var prev=i-1;
    while(prev>=0&&!baris[prev].trim())prev--;
    if(prev>=0){var pt=baris[prev].trim();
      if(kekuatanPenandaSidebar(baris[i])===2&&pt.length<=30&&
         !/[.!?:]$/.test(pt))potong=prev;}
    return baris.slice(0,potong).join(NL).trim();}
  return teks;};
var didominasiSidebar=function(teks){
  var sisa=potongEkorSidebar(teks).trim();
  if(sisa)return false;
  var baris=String(teks||'').split(String.fromCharCode(10));
  for(var i=0;i<baris.length;i++)if(kekuatanPenandaSidebar(baris[i])===2)return true;
  return false;};
var saringBalasan=function(s){
  if(!s)return '';var NL=String.fromCharCode(10);
  // Ekor sidebar dipotong SEBELUM label dibuang satu-satu, kalau
  // tidak klaster penandanya hilang dan judul chat + daftar riwayat
  // sesudah balasan ikut terbaca sebagai isi balasan.
  s=potongEkorSidebar(String(s));
  var baris=String(s).split(NL),hasilB=[];
  var label={'Message':1,'Pesan':1,'Chats':1,'Call':1,'Invite':1,'Connected':1,
    'See all':1,'Yesterday':1,'Today':1,'Tomorrow':1,'Search memory':1,'Copy':1,
    'Salin':1,'Retry':1,'Coba lagi':1,'New chat':1,'Chat baru':1,'Feed':1,'Goals':1};
  for(var i=0;i<baris.length;i++){var x=baris[i].trim();if(!x)continue;var r=x.toLowerCase();
    var bentukKode=(x.indexOf('{')>=0||x.indexOf('}')>=0||x.indexOf('=')>=0||
      x.indexOf(';')>=0||x.indexOf('/_next/')>=0||x.length>110);
    if(bentukKode&&(r.indexOf('turbopack')>=0||r.indexOf('__next_f')>=0||
       r.indexOf('__next_data__')>=0||r.indexOf('webpackchunk')>=0||
       r.indexOf('static/chunks')>=0||r.indexOf('self.__')>=0))continue;
    if(label[x])continue;
    if(/^(message muse|kirim pesan|tulis pesan)/i.test(x))break;
    x=x.replace(/\\bnonce\\s*[=:]\\s*"?[A-Za-z0-9+/=_-]{12,}"?/gi,'')
       .replace(/\\b[A-Za-z0-9+/=_-]{64,}\\b/g,'').trim();
    if(!x)continue;
    if(/^[A-Za-z0-9+/=_-]{40,}$/.test(x))continue;
    var spasi=(x.match(/ /g)||[]).length;
    if(x.length>160&&spasi/x.length<0.08&&(x.indexOf(';')>=0||x.indexOf('{')>=0))continue;
    hasilB.push(x);}
  var jadi=potongEkorSidebar(hasilB.join(NL).trim());
  jadi=jadi.replace(/\\n[ \\t]*message[ \\t]*\\n[ \\t\\n]*(muse|Muse|claude)[ \\t]*$/i,'').trim();

  if(/^(thinking|berpikir)/i.test(jadi)&&jadi.length<40)return '';
  return jadi;};
var ekstrakSesudahPrompt=function(gabung,p){
  // SEMUA kemunculan prompt dinilai dari yang terakhir (cermin
  // promptCandidateEnds Android): judul chat = prompt bisa muncul
  // sesudah gelembung asli; kandidat sidebar/kosong ditolak dan
  // kandidat gelembung asli sebelumnya dipakai. Dulu iOS hanya
  // lastIndexOf -> kosong selamanya walau balasan tampil.
  if(!gabung||!p)return '';
  var ends=[];var dari=0;
  while(true){var idx=gabung.indexOf(p,dari);if(idx<0)break;
    var end=idx+p.length;if(ends.indexOf(end)<0)ends.push(end);dari=idx+1;}
  var norm='',peta=[],terakhirSpasi=true;
  for(var i=0;i<gabung.length;i++){var c=gabung[i];
    if(/\\s/.test(c)){if(!terakhirSpasi){norm+=' ';peta.push(i);terakhirSpasi=true;}}
    else{norm+=c;peta.push(i);terakhirSpasi=false;}}
  var pNorm=p.replace(/\\s+/g,' ').trim();dari=0;
  if(pNorm){while(true){var ni=norm.indexOf(pNorm,dari);if(ni<0)break;
    var endN=ni+pNorm.length-1;
    var end2=endN<peta.length?peta[endN]+1:gabung.length;
    if(ends.indexOf(end2)<0)ends.push(end2);dari=ni+1;}}
  ends.sort(function(a,b){return a-b;});
  for(var k=ends.length-1;k>=0;k--){
    if(ends[k]>=gabung.length)continue;
    var mentah=gabung.substring(ends[k]);
    var bersih=saringBalasan(mentah);
    if(!bersih)continue;
    if(bersih===pNorm)continue;
    if(didominasiSidebar(mentah))continue;
    return bersih;}
  return '';};
var asistenTerakhir=function(){
  var akar=document.querySelector('main,[role="main"]')||document.body;
  if(!akar)return {teks:'',jumlah:0};
  var els=akar.querySelectorAll('[data-message-author-role="assistant"],[data-testid*="assistant"]');
  var daftar=[];
  for(var i=0;i<els.length;i++){var el=els[i];
    if(burukEl(el,akar))continue;
    if(el.querySelector('textarea,[contenteditable="true"]'))continue;
    var t=saringBalasan(teksElBersih(el));
    if(t)daftar.push(t);}
  return {teks:daftar.length?daftar[daftar.length-1]:'',jumlah:daftar.length};};
"""

/// Mesin Talk v1.0.21 (balasan terbaca + streaming): akar screenshot
/// Bos v1.0.20 "Terkirim — menunggu balasan… 35 detik" semua akun:
/// 1) Ekstraksi hanya jangkar prompt TERAKHIR; judul chat/drawer
///    tersembunyi (= teks prompt) sesudah balasan di DOM membuat
///    hasil kosong selamanya. Sekarang semua kandidat dinilai
///    (ekstrakSesudahPrompt), drawer tersembunyi dibuang burukEl,
///    gelembung asisten dibandingkan baseline sebelum kirim, dan
///    cadangan selisih-baseline bila gelembung prompt tervirtualisasi
///    keluar DOM (cermin Logic Android v1.7.6 yang terbukti).
/// 2) Webview menyusut 360x620 mengubah layout/virtualisasi SPA;
///    kembali layar penuh di belakang alpha 0,01 (cermin Android),
///    wadah chat digulir ke bawah tiap baca supaya gelembung
///    terakhir dirender.
/// 3) Verifikasi palsu "composer kosong = terkirim" dicabut: wajib
///    indikator bekerja / gelembung prompt / balasan terbaca; ambigu
///    dimuat ulang anti-dobel, bukan menunggu batas 5 menit.
/// 4) Polling 1,2 detik, teks sebagian langsung tampil di gelembung
///    yang sama, selesai saat teks stabil + indikator hilang.
///
/// Mesin Talk v1.0.20: satu mesin = satu akun = satu pekerjaan, jadi
/// @semua bisa jalan PARALEL (tiap akun mesin+webview+batas waktunya
/// sendiri; satu akun lambat tidak menghabiskan waktu akun lain —
/// akar screenshot "3 gagal, 1 mengirim, 1 mengantre" v1.0.19 yang
/// berurutan 150 detik per akun).
///
/// Akar gagal palsu lain yang diperbaiki (cermin mesin Windows):
/// 1) Isi composer cara lama (textContent/nilai + Event('input') polos)
///    tidak dikenali editor muse.ai: tombol kirim tetap mati, klik
///    mengenai tombol disabled/GAGAL diabaikan, lalu polling menunggu
///    balasan atas pesan yang TIDAK PERNAH terkirim sampai batas waktu
///    habis = "Tidak terbaca dalam batas waktu". Sekarang: fokus +
///    execCommand insertText (beforeinput/input asli), verifikasi teks
///    benar-benar masuk composer, tunggu tombol kirim aktif, klik
///    tombol dekat composer, VERIFIKASI terkirim (indikator bekerja /
///    gelembung prompt / composer kosong), 3 tahap otomatis dengan
///    muat ulang + anti-dobel, gagal menyebut penyebab persis.
/// 2) Webview sesi akun dibangunkan sebelum kirim (cache sesi +
///    skripBangunkan berkala) dan evaluateJavaScript diberi batas 8
///    detik: webview latar yang dibekukan iOS tidak lagi menggantung
///    rantai polling diam-diam sampai watchdog.
/// 3) Batas baca balasan 5 menit per akun, bertahap diperpanjang
///    selama indikator bekerja tampil (maks 10 menit); balasan
///    sebagian yang stabil dikembalikan dengan catatan, bukan gagal.
final class MesinTalk: NSObject, WKNavigationDelegate {
    private var webView: WKWebView?
    private var selesaiMuat: (() -> Void)?
    private var tahanDiri: MesinTalk?
    private var aktif = false
    private var sudahSelesai = false
    private var akunJob: Akun?
    private var promptJob = ""
    private var batasJob: Double = 300
    private var stabilPerluJob = 3
    private var progresJob: (String) -> Void = { _ in }
    private var statusJob: (String) -> Void = { _ in }
    private var selesaiJob: ((Result<String, Error>) -> Void)?
    private var tugasLatar: UIBackgroundTaskIdentifier = .invalid
    private var pengawas: DispatchWorkItem?
    private var fase = "menyiapkan"
    private var upaya: [String] = []
    private var baselinePrompt = -1
    private var baselineTeks = ""
    private var baselineAsisten = ""
    private var baselineJumlahAsisten = -1
    private var adaProgres = false
    private var terakhirBangun = Date.distantPast
    private var mulaiTungguBalasan = Date.distantPast
    private var terakhirCekSesi = Date.distantPast

    func kirim(akun: Akun, prompt: String, batasDetik: Double = 300, stabilPerlu: Int = 3,
               progres: @escaping (String) -> Void,
               status: @escaping (String) -> Void = { _ in },
               selesai: @escaping (Result<String, Error>) -> Void) {
        guard !aktif else {
            selesai(.failure(NSError(domain: "Talk", code: 7, userInfo: [NSLocalizedDescriptionKey: "Mesin Talk akun ini masih sibuk — tunggu pekerjaan sebelumnya selesai, lalu ketuk Coba lagi"])))
            return
        }
        aktif = true; sudahSelesai = false; tahanDiri = self
        akunJob = akun; promptJob = prompt; batasJob = batasDetik
        stabilPerluJob = stabilPerlu; progresJob = progres; statusJob = status
        selesaiJob = selesai; fase = "membangunkan sesi"; upaya = []
        baselinePrompt = -1; baselineTeks = ""; baselineAsisten = ""
        baselineJumlahAsisten = -1; adaProgres = false
        terakhirBangun = Date.distantPast
        mulaiTungguBalasan = Date.distantPast
        terakhirCekSesi = Date.distantPast
        PenjagaLatar.bersama.mulai("talk-\(akun.id.uuidString)", maksDetik: 660)
        tugasLatar = UIApplication.shared.beginBackgroundTask(withName: "talk-\(akun.nama)") { [weak self] in
            guard let self, self.tugasLatar != .invalid else { return }
            UIApplication.shared.endBackgroundTask(self.tugasLatar); self.tugasLatar = .invalid
        }
        // Pengawas batas total 11 menit: apa pun yang menggantung,
        // akun ini berakhir dengan fase terakhir yang jujur dan akun
        // lain (mesin terpisah) tidak ikut berhenti.
        let awas = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.tuntaskan(.failure(NSError(domain: "Talk", code: 5, userInfo: [NSLocalizedDescriptionKey: "Kehabisan waktu total saat \(self.fase) — jaringan/VPN sangat lambat atau halaman menggantung; ketuk Coba lagi"])))
        }
        pengawas = awas
        DispatchQueue.main.asyncAfter(deadline: .now() + 660, execute: awas)
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            // Bangunkan webview sesi akun ini yang sudah ada di cache
            // (websocket-nya mungkin dibekukan iOS di latar) sebelum
            // webview Talk dibuat: sesi latar tidak langsung dihitung
            // gagal dan koneksinya segar saat Talk memuat halaman.
            SesiWeb.bangunkanCache(akun.id)
            self.statusJob("Membangunkan sesi \(akun.nama)…")
            let wv = buatWebView(akun: akun)
            if let win = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first?.windows.first {
                // Layar penuh seperti sesi manual (cermin mesin Android
                // yang terbukti): penyusutan 360x620 v1.0.20 mengubah
                // layout + virtualisasi daftar chat muse.ai sehingga
                // gelembung balasan tidak dirender/terbaca. Tetap di
                // belakang alpha 0,01 tanpa sentuh: UI fleksibel.
                wv.frame = win.bounds
                // Di belakang + tanpa sentuh: UI tetap bisa digerakkan,
                // digulir, ganti tab/sesi selagi menunggu balasan.
                wv.alpha = 0.01
                wv.isUserInteractionEnabled = false
                win.insertSubview(wv, at: 0)
            } else {
                wv.frame = CGRect(x: 0, y: 0, width: 390, height: 700)
                wv.alpha = 0.01
                wv.isUserInteractionEnabled = false
            }
            wv.navigationDelegate = self
            self.webView = wv
            var sudah = false
            self.selesaiMuat = { [weak self] in
                guard let self, !sudah, !self.sudahSelesai else { return }
                sudah = true
                self.bangunkan(wv, paksa: true)
                self.tahapKirim(wv: wv, tahap: 1)
            }
            // Talk memakai region VPN aktif saat kirim: skrip region
            // terpasang di buatWebView + Accept-Language permintaan ini.
            wv.load(permintaanRegion(SesiWeb.urlAwalUji[akun.id] ?? AppStore.urlMuse))
            DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in self?.selesaiMuat?() }
        }
    }

    func webView(_ w: WKWebView, didFinish n: WKNavigation!) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.selesaiMuat?() }
    }
    func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) {
        // Gagal muat awal bukan vonis: tahap kirim menunggu composer
        // lalu muat ulang bertahap dengan alasan jujur bila tetap gagal.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.selesaiMuat?() }
    }
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) {
        // Proses web Talk crash (memori @semua paralel): muat ulang
        // halaman yang sama; polling balasan lanjut membaca jawaban
        // dari server, tahap kirim lanjut lewat verifikasi/anti-dobel.
        guard !sudahSelesai else { return }
        upaya.append("proses web Talk mati, halaman dimuat ulang pemulihan")
        if !adaProgres { statusJob("Halaman sesi dimuat ulang — balasan tetap ditunggu…") }
        if w.url?.scheme?.hasPrefix("http") == true {
            w.reload()
        } else if let akun = akunJob {
            w.load(permintaanRegion(SesiWeb.urlAwalUji[akun.id] ?? AppStore.urlMuse))
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in self?.selesaiMuat?() }
    }

    private func tuntaskan(_ hasil: Result<String, Error>) {
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.sudahSelesai else { return }
            self.sudahSelesai = true; self.aktif = false
            self.pengawas?.cancel(); self.pengawas = nil
            if let akun = self.akunJob {
                PenjagaLatar.bersama.selesai("talk-\(akun.id.uuidString)")
            }
            self.webView?.stopLoading()
            self.webView?.removeFromSuperview()
            self.webView = nil; self.selesaiMuat = nil
            let cb = self.selesaiJob; self.selesaiJob = nil
            cb?(hasil)
            if self.tugasLatar != .invalid {
                UIApplication.shared.endBackgroundTask(self.tugasLatar); self.tugasLatar = .invalid
            }
            self.tahanDiri = nil
        }
    }

    /// evaluateJavaScript dengan batas 8 detik: webview yang dibekukan
    /// iOS bisa tidak pernah memanggil completion — dulu rantai polling
    /// mati diam di situ. Lewat batas = hasil nil, pemanggil lanjut
    /// (probe ulang / tahap berikut), bukan menggantung.
    private func js(_ wv: WKWebView, _ kode: String, _ cb: @escaping (Any?) -> Void) {
        var terpanggil = false
        let sekali: (Any?) -> Void = { hasil in
            DispatchQueue.main.async {
                guard !terpanggil else { return }; terpanggil = true; cb(hasil)
            }
        }
        wv.evaluateJavaScript(kode) { hasil, _ in sekali(hasil) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { sekali(nil) }
    }

    private func bangunkan(_ wv: WKWebView, paksa: Bool = false) {
        guard paksa || Date().timeIntervalSince(terakhirBangun) > 10 else { return }
        terakhirBangun = Date()
        wv.evaluateJavaScript(skripBangunkan)
    }

    private var promptJSON: String {
        (try? JSONSerialization.data(withJSONObject: [promptJob]))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "[\"\"]"
    }

    private struct Probe {
        var valid = false
        var login = false
        var composer = false
        var composerAdaPrompt = false
        var jumlahPrompt = 0
        var bekerja = false
        var errorHalaman = false
        var tombolSiap = false
        var baselineTeks = ""
        var baselineAsisten = ""
        var baselineJumlahAsisten = -1
    }

    private func probe(_ wv: WKWebView, _ cb: @escaping (Probe) -> Void) {
        let ambilBaseline = baselinePrompt < 0
        let kode = """
        (function(){\(kodeAlatTalk)
        var p=\(promptJSON)[0];
        var comp=cariComposer();
        var compTeks=teksComposer(comp);
        var compAda=!!comp&&normT(compTeks).indexOf(normT(p))>=0&&normT(p).length>0;
        var akar=document.querySelector('main')||document.body;
        var teksMain=akar?(akar.innerText||''):'';
        var hay=normT(teksMain),needle=normT(p),jumlah=0,idx=0;
        if(needle){while((idx=hay.indexOf(needle,idx))>=0){jumlah++;idx+=needle.length;}}
        if(compAda&&jumlah>0)jumlah--;
        var pw=document.querySelector('input[type="password"]');
        var login=!!pw||/\\/login|\\/sign-in|\\/signin|\\/auth/.test(location.pathname);
        if(!comp&&!login){
          var teks=(document.body?document.body.innerText:'').slice(0,4000);
          if(/sign in|log in|masuk ke akun|continue with/i.test(teks)&&/(email|otp|verification code|kode verifikasi|password|kata sandi)/i.test(teks))login=true;
        }
        var btn=comp?cariTombolKirim(comp):null;
        var baseTeks='',baseAsisten='',baseJumlah=-1;
        if(\(ambilBaseline ? "true" : "false")&&comp){
          // Baseline v1.0.22 = innerText akar yang sama dengan yang
          // dibaca bacaBalasan, diambil SEBELUM kirim. Walker scoped
          // v1.0.21 bisa kosong (burukEl menolak leluhur form/header/
          // class) sehingga cadangan selisih-baseline mati total.
          var akarB=document.querySelector('main,[role="main"]')||document.body;
          baseTeks=akarB?(akarB.innerText||''):'';
          if(baseTeks.length>30000)baseTeks=baseTeks.substring(baseTeks.length-30000);}
        return JSON.stringify({login:login,composer:!!comp,composerAdaPrompt:compAda,
          jumlahPrompt:jumlah,bekerja:sedangBekerja(),errorHalaman:adaOverlayError(),
          tombolSiap:!!btn&&!btn.disabled,baselineTeks:baseTeks,
          baselineAsisten:baseAsisten,baselineJumlahAsisten:baseJumlah});})()
        """
        js(wv, kode) { hasil in
            var pr = Probe()
            if let s = hasil as? String, let d = s.data(using: .utf8),
               let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
                pr.valid = true
                pr.login = (o["login"] as? Bool) ?? false
                pr.composer = (o["composer"] as? Bool) ?? false
                pr.composerAdaPrompt = (o["composerAdaPrompt"] as? Bool) ?? false
                pr.jumlahPrompt = (o["jumlahPrompt"] as? NSNumber)?.intValue ?? 0
                pr.bekerja = (o["bekerja"] as? Bool) ?? false
                pr.errorHalaman = (o["errorHalaman"] as? Bool) ?? false
                pr.tombolSiap = (o["tombolSiap"] as? Bool) ?? false
                pr.baselineTeks = (o["baselineTeks"] as? String) ?? ""
                pr.baselineAsisten = (o["baselineAsisten"] as? String) ?? ""
                pr.baselineJumlahAsisten = (o["baselineJumlahAsisten"] as? NSNumber)?.intValue ?? -1
            }
            cb(pr)
        }
    }

    // MARK: - Kirim terverifikasi, 3 tahap otomatis

    private func tahapKirim(wv: WKWebView, tahap: Int) {
        guard !sudahSelesai else { return }
        fase = "menunggu halaman akun siap (tahap \(tahap)/3)"
        statusJob(tahap == 1 ? "Mengirim…" : "Mengirim ulang (tahap \(tahap)/3, halaman dimuat ulang)…")
        let batasSehat = tahap == 1 ? 60.0 : 45.0
        tungguSehat(wv: wv, tahap: tahap, mulai: Date(), batas: batasSehat, klikCobaLagiSudah: false)
    }

    private func tungguSehat(wv: WKWebView, tahap: Int, mulai: Date, batas: Double, klikCobaLagiSudah: Bool) {
        guard !sudahSelesai else { return }
        bangunkan(wv)
        probe(wv) { [weak self] pr in
            guard let self, !self.sudahSelesai else { return }
            if pr.valid && pr.login && !pr.composer {
                self.tuntaskan(.failure(NSError(domain: "Talk", code: 4, userInfo: [NSLocalizedDescriptionKey: "Belum login / sesi kedaluwarsa — buka sesi akun ini, login ulang, lalu ketuk Coba lagi di Talk"])))
                return
            }
            // Anti-dobel: tahap sebelumnya ternyata terkirim (prompt
            // tampil di riwayat, composer tidak memuatnya lagi) —
            // jangan kirim ulang, langsung baca balasannya.
            if tahap > 1, self.baselinePrompt >= 0, pr.valid,
               pr.jumlahPrompt > self.baselinePrompt, !pr.composerAdaPrompt {
                self.upaya.append("prompt sudah tampil di riwayat sesudah muat ulang, tidak dikirim dobel")
                self.tungguBalasan(wv: wv)
                return
            }
            if pr.valid && pr.composer && !pr.errorHalaman {
                if self.baselinePrompt < 0 {
                    self.baselinePrompt = pr.jumlahPrompt
                    self.baselineTeks = pr.baselineTeks
                    self.baselineAsisten = pr.baselineAsisten
                    self.baselineJumlahAsisten = pr.baselineJumlahAsisten
                }
                self.isiComposer(wv: wv, tahap: tahap, metode: 1)
                return
            }
            if pr.valid && pr.errorHalaman && !klikCobaLagiSudah {
                self.upaya.append("halaman error muse.ai: klik Try again tahap \(tahap)")
                self.js(wv, "(function(){\(kodeAlatTalk)var b=cariTombolCobaLagi();if(b){b.click();return 'klik';}return '';})()") { _ in
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                        self?.tungguSehat(wv: wv, tahap: tahap, mulai: mulai, batas: batas, klikCobaLagiSudah: true)
                    }
                }
                return
            }
            if Date().timeIntervalSince(mulai) > batas {
                let penyebab = (pr.valid && pr.errorHalaman)
                    ? "halaman muse.ai error (\"Something went wrong\") dan belum pulih — jaringan/VPN mungkin jelek"
                    : "kolom chat muse.ai tidak tampil dalam \(Int(batas)) detik (halaman belum selesai dimuat atau jaringan/VPN lambat)"
                self.tahapBerikutnya(wv: wv, tahap: tahap, penyebab: penyebab)
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                self?.tungguSehat(wv: wv, tahap: tahap, mulai: mulai, batas: batas, klikCobaLagiSudah: klikCobaLagiSudah)
            }
        }
    }

    private func isiComposer(wv: WKWebView, tahap: Int, metode: Int) {
        guard !sudahSelesai else { return }
        fase = "mengisi kolom chat (tahap \(tahap)/3)"
        // Metode 1 (editor asli): fokus + execCommand selectAll/insertText
        // memicu beforeinput/input yang didengarkan editor muse.ai.
        // Metode 2 (cadangan): setter nilai asli / textContent +
        // InputEvent berdata. Keduanya diverifikasi sesudahnya.
        let kode: String
        if metode == 1 {
            kode = """
            (function(){\(kodeAlatTalk)var p=\(promptJSON)[0];
            var comp=cariComposer();if(!comp)return 'tidak-ada';
            comp.focus();
            try{document.execCommand('selectAll',false,null);}catch(e){}
            var ok=false;
            try{ok=document.execCommand('insertText',false,p);}catch(e){}
            if(!ok||normT(teksComposer(comp)).indexOf(normT(p))<0){
              if(comp.tagName==='TEXTAREA'||comp.tagName==='INPUT'){
                var proto=comp.tagName==='TEXTAREA'?window.HTMLTextAreaElement.prototype:window.HTMLInputElement.prototype;
                Object.getOwnPropertyDescriptor(proto,'value').set.call(comp,p);
              }else{comp.textContent=p;}
              try{comp.dispatchEvent(new InputEvent('beforeinput',{bubbles:true,cancelable:true,inputType:'insertText',data:p}));}catch(e){}
              try{comp.dispatchEvent(new InputEvent('input',{bubbles:true,inputType:'insertText',data:p}));}catch(e){}
            }
            return normT(teksComposer(comp)).indexOf(normT(p))>=0?'masuk':'belum';})()
            """
        } else {
            kode = """
            (function(){\(kodeAlatTalk)var p=\(promptJSON)[0];
            var comp=cariComposer();if(!comp)return 'tidak-ada';
            comp.focus();
            if(comp.tagName==='TEXTAREA'||comp.tagName==='INPUT'){
              var proto=comp.tagName==='TEXTAREA'?window.HTMLTextAreaElement.prototype:window.HTMLInputElement.prototype;
              Object.getOwnPropertyDescriptor(proto,'value').set.call(comp,p);
            }else{
              try{document.execCommand('selectAll',false,null);
                  document.execCommand('insertText',false,p);}catch(e){comp.textContent=p;}
            }
            try{comp.dispatchEvent(new InputEvent('beforeinput',{bubbles:true,cancelable:true,inputType:'insertText',data:p}));}catch(e){}
            try{comp.dispatchEvent(new InputEvent('input',{bubbles:true,inputType:'insertText',data:p}));}catch(e){}
            comp.dispatchEvent(new Event('change',{bubbles:true}));
            return normT(teksComposer(comp)).indexOf(normT(p))>=0?'masuk':'belum';})()
            """
        }
        js(wv, kode) { [weak self] hasil in
            guard let self, !self.sudahSelesai else { return }
            if (hasil as? String) == "masuk" {
                self.tungguTombolLaluKlik(wv: wv, tahap: tahap, mulai: Date())
            } else if metode == 1 {
                self.upaya.append("sisip teks metode editor belum masuk, coba metode cadangan tahap \(tahap)")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                    self?.isiComposer(wv: wv, tahap: tahap, metode: 2)
                }
            } else {
                self.tahapBerikutnya(wv: wv, tahap: tahap,
                    penyebab: "teks tidak masuk ke kolom chat muse.ai")
            }
        }
    }

    private func tungguTombolLaluKlik(wv: WKWebView, tahap: Int, mulai: Date) {
        guard !sudahSelesai else { return }
        fase = "menunggu tombol kirim aktif (tahap \(tahap)/3)"
        probe(wv) { [weak self] pr in
            guard let self, !self.sudahSelesai else { return }
            if pr.valid && pr.tombolSiap {
                self.klikKirim(wv: wv, tahap: tahap)
                return
            }
            if Date().timeIntervalSince(mulai) > 8 {
                // Tombol tidak kunjung aktif/ketemu: Enter di composer
                // adalah jalur kirim resmi muse.ai juga.
                self.upaya.append("tombol kirim tidak aktif dalam 8 detik, pakai Enter tahap \(tahap)")
                self.tekanEnter(wv: wv) { [weak self] in
                    self?.verifikasiTerkirim(wv: wv, tahap: tahap, mulai: Date(), cobaEnter: true, cobaKlik: false)
                }
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                self?.tungguTombolLaluKlik(wv: wv, tahap: tahap, mulai: mulai)
            }
        }
    }

    private func klikKirim(wv: WKWebView, tahap: Int) {
        fase = "mengklik tombol kirim (tahap \(tahap)/3)"
        let kode = """
        (function(){\(kodeAlatTalk)var comp=cariComposer();var b=comp?cariTombolKirim(comp):null;
        if(b&&!b.disabled){b.click();return 'klik';}return 'tidak-siap';})()
        """
        js(wv, kode) { [weak self] hasil in
            guard let self, !self.sudahSelesai else { return }
            if (hasil as? String) == "klik" {
                self.verifikasiTerkirim(wv: wv, tahap: tahap, mulai: Date(), cobaEnter: false, cobaKlik: true)
            } else {
                self.tekanEnter(wv: wv) { [weak self] in
                    self?.verifikasiTerkirim(wv: wv, tahap: tahap, mulai: Date(), cobaEnter: true, cobaKlik: false)
                }
            }
        }
    }

    private func tekanEnter(wv: WKWebView, selesai: @escaping () -> Void) {
        let kode = """
        (function(){\(kodeAlatTalk)var comp=cariComposer();if(!comp)return 'tidak-ada';
        comp.focus();
        var ev={key:'Enter',code:'Enter',keyCode:13,which:13,bubbles:true,cancelable:true};
        comp.dispatchEvent(new KeyboardEvent('keydown',ev));
        comp.dispatchEvent(new KeyboardEvent('keypress',ev));
        comp.dispatchEvent(new KeyboardEvent('keyup',ev));
        return 'enter';})()
        """
        js(wv, kode) { _ in selesai() }
    }

    private func verifikasiTerkirim(wv: WKWebView, tahap: Int, mulai: Date, cobaEnter: Bool, cobaKlik: Bool) {
        guard !sudahSelesai else { return }
        fase = "memverifikasi pesan terkirim (tahap \(tahap)/3)"
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            guard let self, !self.sudahSelesai else { return }
            self.probe(wv) { [weak self] pr in
                guard let self, !self.sudahSelesai else { return }
                let lewat = Date().timeIntervalSince(mulai)
                if pr.valid {
                    if pr.errorHalaman {
                        self.tahapBerikutnya(wv: wv, tahap: tahap,
                            penyebab: "halaman muse.ai error saat mengirim (jaringan/VPN putus di tengah)")
                        return
                    }
                    let gelembung = !pr.composerAdaPrompt && self.baselinePrompt >= 0
                        && pr.jumlahPrompt > self.baselinePrompt
                    // Bukti terkirim wajib nyata (cermin sendEvidence
                    // Android): indikator bekerja / gelembung prompt.
                    // "Composer kosong saja" v1.0.20 adalah verifikasi
                    // palsu — pesan yang tidak pernah terkirim divonis
                    // terkirim lalu ditunggu sampai batas 5 menit.
                    if pr.bekerja || gelembung {
                        self.statusJob("Terkirim — menunggu balasan…")
                        self.tungguBalasan(wv: wv)
                        return
                    }
                    if !pr.composerAdaPrompt && lewat > 12 {
                        // Ambigu: kolom kosong, belum ada bukti. Baca
                        // balasan sekali — terbaca = benar terkirim;
                        // kosong = muat ulang anti-dobel tahap berikut
                        // (prompt tampil di riwayat -> tidak kirim dobel,
                        // tidak tampil -> kirim ulang), bukan menunggu batas.
                        self.bacaBalasan(wv) { [weak self] teks, _, _ in
                            guard let self, !self.sudahSelesai else { return }
                            let bersih = bersihkanTeksBalasanTalk(teks)
                            if !bersih.isEmpty {
                                self.adaProgres = true
                                self.progresJob(bersih)
                                self.tungguBalasan(wv: wv)
                            } else {
                                self.tahapBerikutnya(wv: wv, tahap: tahap,
                                    penyebab: "kolom chat kosong tetapi prompt/balasan tidak tampil, pengiriman belum terbukti")
                            }
                        }
                        return
                    }
                    if pr.composerAdaPrompt && !cobaEnter && lewat > 5 {
                        self.upaya.append("teks masih di kolom chat, Enter ulang tahap \(tahap)")
                        self.tekanEnter(wv: wv) { [weak self] in
                            self?.verifikasiTerkirim(wv: wv, tahap: tahap, mulai: mulai, cobaEnter: true, cobaKlik: cobaKlik)
                        }
                        return
                    }
                    if pr.composerAdaPrompt && !cobaKlik && lewat > 10 {
                        self.upaya.append("teks masih di kolom chat, klik tombol kirim ulang tahap \(tahap)")
                        let kode = "(function(){\(kodeAlatTalk)var comp=cariComposer();var b=comp?cariTombolKirim(comp):null;if(b&&!b.disabled){b.click();return 'klik';}return '';})()"
                        self.js(wv, kode) { [weak self] _ in
                            self?.verifikasiTerkirim(wv: wv, tahap: tahap, mulai: mulai, cobaEnter: cobaEnter, cobaKlik: true)
                        }
                        return
                    }
                }
                if lewat > 18 {
                    self.tahapBerikutnya(wv: wv, tahap: tahap,
                        penyebab: "tombol kirim/Enter tidak mengirim, teks tetap tertahan di kolom chat")
                    return
                }
                self.verifikasiTerkirim(wv: wv, tahap: tahap, mulai: mulai, cobaEnter: cobaEnter, cobaKlik: cobaKlik)
            }
        }
    }

    private func tahapBerikutnya(wv: WKWebView, tahap: Int, penyebab: String) {
        guard !sudahSelesai else { return }
        upaya.append("\(penyebab) (tahap \(tahap))")
        guard tahap < 3 else {
            tuntaskan(.failure(NSError(domain: "Talk", code: 6, userInfo: [NSLocalizedDescriptionKey: "Pesan belum terkirim sesudah 3 tahap otomatis. Penyebab terakhir: \(penyebab). Sudah dicoba: \(upaya.joined(separator: "; ")). Periksa jaringan/VPN, lalu ketuk Coba lagi atau buka sesi akun"])))
            return
        }
        fase = "memuat ulang halaman untuk tahap \(tahap + 1)/3"
        statusJob("Belum terkirim — memuat ulang halaman, coba tahap \(tahap + 1)/3…")
        if tahap == 1 {
            wv.reload()
        } else {
            var req = permintaanRegion(SesiWeb.urlAwalUji[akunJob?.id ?? UUID()] ?? AppStore.urlMuse)
            req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
            wv.load(req)
        }
        // Tunggu muatan tahap berikut; cadangan waktu bila didFinish
        // tidak datang (halaman menggantung) supaya tidak diam.
        var sudah = false
        selesaiMuat = { [weak self] in
            guard let self, !sudah, !self.sudahSelesai else { return }
            sudah = true
            self.bangunkan(wv, paksa: true)
            self.tahapKirim(wv: wv, tahap: tahap + 1)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 25) { [weak self] in self?.selesaiMuat?() }
    }

    // MARK: - Baca balasan (streaming, batas bertahap)

    private func tungguBalasan(wv: WKWebView) {
        fase = "menunggu balasan"
        if mulaiTungguBalasan == Date.distantPast { mulaiTungguBalasan = Date() }
        tungguBalasanPoll(wv: wv, mulai: Date(), terakhir: "", stabil: 0,
                          jumlahMuatUlang: 0, statusTerakhir: Date.distantPast)
    }

    private func tungguBalasanPoll(wv: WKWebView, mulai: Date, terakhir: String, stabil: Int,
                                   jumlahMuatUlang: Int, statusTerakhir: Date) {
        guard !sudahSelesai else { return }
        let lewat = Date().timeIntervalSince(mulai)
        let batasKeras = batasJob >= 300 ? 600.0 : batasJob + 30
        if lewat > batasJob && lewat > batasKeras {
            if terakhir.count >= 20 {
                tuntaskan(.success(terakhir + "\n\n(catatan: dibaca saat batas waktu \(Int(batasKeras / 60)) menit, mungkin belum selesai)"))
            } else {
                tuntaskan(.failure(NSError(domain: "Talk", code: 3, userInfo: [NSLocalizedDescriptionKey: "Pesan terkirim, tapi balasan tidak terbaca dalam \(Int(batasKeras / 60)) menit — buka sesi akun untuk melihat jawabannya, atau ketuk Coba lagi"])))
            }
            return
        }
        bangunkan(wv)
        bacaBalasan(wv) { [weak self] teksMentah, bekerja, errorHalaman in
            guard let self, !self.sudahSelesai else { return }
            let teksAwal = bersihkanTeksBalasanTalk(teksMentah)
            // Cek silang webview SESI akun ini (v1.0.22): laporan Bos
            // balasan sudah tampil di masing-masing sesi tetapi Talk
            // nyangkut menunggu. Lewat 12 detik Talk belum membaca
            // apa pun, baca halaman sesi yang sama (wajib memuat
            // prompt ini, tanpa menggeser guliran pengguna) dan
            // ambil balasan terakhirnya. Diulang tiap 8 detik.
            if teksAwal.isEmpty, lewat > 12,
               Date().timeIntervalSince(self.terakhirCekSesi) > 8,
               let akun = self.akunJob,
               let wvSesi = SesiWeb.webViewCache(akun.id), wvSesi !== wv {
                self.terakhirCekSesi = Date()
                self.bacaBalasanDari(wvSesi, gulir: false, wajibPrompt: true) { [weak self] teksSesi, bekerjaSesi, _ in
                    guard let self, !self.sudahSelesai else { return }
                    let teks = bersihkanTeksBalasanTalk(teksSesi)
                    if !teks.isEmpty {
                        self.upaya.append("balasan diambil dari webview sesi akun (cek silang)")
                    }
                    self.lanjutPollBalasan(wv: wv, mulai: mulai, lewat: lewat,
                        teks: teks, bekerja: bekerjaSesi || bekerja,
                        errorHalaman: errorHalaman, terakhir: terakhir,
                        stabil: stabil, jumlahMuatUlang: jumlahMuatUlang,
                        statusTerakhir: statusTerakhir)
                }
                return
            }
            self.lanjutPollBalasan(wv: wv, mulai: mulai, lewat: lewat,
                teks: teksAwal, bekerja: bekerja, errorHalaman: errorHalaman,
                terakhir: terakhir, stabil: stabil,
                jumlahMuatUlang: jumlahMuatUlang, statusTerakhir: statusTerakhir)
        }
    }

    private func lanjutPollBalasan(wv: WKWebView, mulai: Date, lewat: Double,
                                   teks: String, bekerja: Bool, errorHalaman: Bool,
                                   terakhir: String, stabil: Int,
                                   jumlahMuatUlang: Int, statusTerakhir: Date) {
        var statusBaru = statusTerakhir
        // Streaming: teks sebagian langsung tampil di gelembung
        // yang sama begitu muncul, tidak menunggu stabil/batas.
        if !teks.isEmpty && teks != terakhir {
            adaProgres = true
            progresJob(teks)
        }
        if teks.isEmpty && !adaProgres
            && Date().timeIntervalSince(statusTerakhir) > 5 {
            statusBaru = Date()
            statusJob(bekerja
                ? "Menjawab… \(Int(lewat)) detik"
                : "Terkirim — menunggu balasan… \(Int(lewat)) detik")
        }
        let stabilBaru = (!teks.isEmpty && teks == terakhir) ? stabil + 1 : 0
        // Selesai: teks stabil + indikator bekerja hilang; atau
        // teks tidak berubah ~11 detik walau indikator macet.
        if (!bekerja && stabilBaru >= stabilPerluJob) || stabilBaru >= 9 {
            tuntaskan(.success(teks)); return
        }
        // Halaman error / membeku sesudah terkirim dan belum ada
        // teks: muat ulang — percakapan tersimpan di server, balasan
        // tampil lagi sesudah muat ulang (tidak mengirim ulang).
        if teks.isEmpty && ((errorHalaman && lewat > 15 && jumlahMuatUlang < 2)
            || (!bekerja && lewat > 45 && jumlahMuatUlang < 1)
            || (lewat > 150 && jumlahMuatUlang < 2)) {
            upaya.append("halaman \(errorHalaman ? "error" : "diam") saat menunggu balasan: muat ulang ke-\(jumlahMuatUlang + 1)")
            if !adaProgres {
                statusJob("Halaman diam — dimuat ulang, balasan tetap ditunggu…")
            }
            wv.reload()
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
                self?.tungguBalasanPoll(wv: wv, mulai: mulai, terakhir: terakhir, stabil: 0,
                                        jumlahMuatUlang: jumlahMuatUlang + 1,
                                        statusTerakhir: statusBaru)
            }
            return
        }
        // Batas lunak lewat tapi akun masih bekerja: perpanjang
        // bertahap sampai batas keras, jangan gagalkan palsu.
        if lewat > batasJob && !bekerja {
            if terakhir.count >= 20 {
                tuntaskan(.success(terakhir + "\n\n(catatan: dibaca saat batas waktu \(Int(batasJob / 60)) menit, mungkin belum selesai)"))
            } else if !teks.isEmpty {
                tuntaskan(.success(teks))
            } else {
                tuntaskan(.failure(NSError(domain: "Talk", code: 3, userInfo: [NSLocalizedDescriptionKey: "Pesan terkirim, tapi balasan tidak terbaca dalam \(Int(batasJob / 60)) menit — buka sesi akun untuk melihat jawabannya, atau ketuk Coba lagi"])))
            }
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            self?.tungguBalasanPoll(wv: wv, mulai: mulai,
                                    terakhir: teks.isEmpty ? terakhir : teks,
                                    stabil: stabilBaru,
                                    jumlahMuatUlang: jumlahMuatUlang,
                                    statusTerakhir: statusBaru)
        }
    }

    /// Baca balasan v1.0.22 RINGAN: satu innerText akar chat +
    /// label tombol berhenti. Ekstraksi di Swift
    /// (ekstrakBalasanTalk: sesudah prompt semua kandidat dinilai,
    /// selisih multiset terhadap baseline sebelum kirim, terima
    /// kandidat sesudah prompt bila lama + tidak bekerja).
    /// v1.0.21 meng-clone gelembung + walker getComputedStyle tiap
    /// leluhur + parse kodeAlatTalk ~15 KB tiap 1,2 detik x 5 akun
    /// paralel: evaluateJavaScript lewat batas / halaman jank,
    /// hasil kosong selamanya walau sesi sudah menjawab, dan ikut
    /// memicu crash proses web. Wadah gulir di-cache di halaman,
    /// dipindai sekali, digulir ke bawah anti-virtualisasi.
    private func bacaBalasan(_ wv: WKWebView, _ cb: @escaping (String, Bool, Bool) -> Void) {
        bacaBalasanDari(wv, gulir: true, wajibPrompt: false, cb)
    }

    private func bacaBalasanDari(_ wv: WKWebView, gulir: Bool, wajibPrompt: Bool,
                                 _ cb: @escaping (String, Bool, Bool) -> Void) {
        let kode = """
        (function(){
        var akar=document.querySelector('main,[role="main"]')||document.body;
        if(!akar)return JSON.stringify({halaman:'',bekerja:false,errorHalaman:false});
        if(\(gulir ? "true" : "false")){try{
          if(!window.__msWadah||!document.contains(window.__msWadah)){
            var semua=akar.querySelectorAll('div,section');var terbaik=null;
            for(var i=0;i<semua.length;i++){var e=semua[i];
              if(e.scrollHeight>e.clientHeight+200&&e.clientHeight>200){
                if(!terbaik||e.scrollHeight>terbaik.scrollHeight)terbaik=e;}}
            window.__msWadah=terbaik;}
          if(window.__msWadah)window.__msWadah.scrollTop=window.__msWadah.scrollHeight;
        }catch(e){}}
        var teks=akar.innerText||'';
        if(teks.length>30000)teks=teks.substring(teks.length-30000);
        var bekerja=false;
        var els=document.querySelectorAll('button,[role="button"],[role="status"]');
        for(var i=els.length-1;i>=Math.max(0,els.length-300);i--){var el=els[i];
          if(el.getAttribute&&el.getAttribute('aria-hidden')==='true')continue;
          var label=(((el.getAttribute&&el.getAttribute('aria-label'))||'')+' '+
            ((el.getAttribute&&el.getAttribute('title'))||'')+' '+
            ((el.getAttribute&&el.getAttribute('data-testid'))||'')+' '+
            (el.tagName==='BUTTON'?(el.textContent||'').substring(0,60):'')).toLowerCase();
          if(label.indexOf('stop generating')>=0||label.indexOf('stop response')>=0||
             label.indexOf('berhenti membuat')>=0||label.indexOf('berhenti menjawab')>=0||
             label==='stop'||label==='berhenti'||
             label.indexOf('thinking')>=0||label.indexOf('berpikir')>=0||
             label.indexOf('sedang bekerja')>=0||label.indexOf('working on')>=0){bekerja=true;break;}}
        var errH=teks.length<4000&&/something went wrong|an error occurred|terjadi kesalahan|application error/i.test(teks);
        return JSON.stringify({halaman:teks,bekerja:bekerja,errorHalaman:errH});})()
        """
        js(wv, kode) { [weak self] hasil in
            guard let self else { cb("", false, false); return }
            if let s = hasil as? String, let d = s.data(using: .utf8),
               let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
                let halaman = (o["halaman"] as? String) ?? ""
                let bekerja = (o["bekerja"] as? Bool) ?? false
                // Lama menunggu + indikator bekerja hilang = jawaban
                // sudah selesai di sesi; terima kandidat sesudah
                // prompt walau barisnya sama dengan baseline.
                let lama = self.mulaiTungguBalasan != Date.distantPast
                    && Date().timeIntervalSince(self.mulaiTungguBalasan) > 20
                let teks = ekstrakBalasanTalk(
                    halaman: halaman, baseline: self.baselineTeks,
                    prompt: self.promptJob,
                    terimaTanpaExcess: lama && !bekerja,
                    wajibPrompt: wajibPrompt)
                cb(teks, bekerja, (o["errorHalaman"] as? Bool) ?? false)
            } else { cb("", false, false) }
        }
    }

    func cekToken(akun: Akun, selesai: @escaping (String) -> Void) {
        var sudah = false
        let tuntaskan: (String) -> Void = { teks in
            DispatchQueue.main.async { if !sudah { sudah = true; selesai(teks) } }
        }
        // Batas jujur 150 detik: lewat itu status gagal jelas, bukan muter terus.
        DispatchQueue.main.asyncAfter(deadline: .now() + 150) {
            tuntaskan("Tidak terbaca dalam 150 detik — coba lagi atau buka sesi akun untuk melihat Usage")
        }
        kirim(akun: akun,
              prompt: "Sebutkan Usage saya saat ini format ringkas persis: Mingguan X% terpakai · sisa token Y · reset Z. Tanpa kalimat lain.",
              batasDetik: 120, stabilPerlu: 2, progres: { _ in }) { hasil in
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
