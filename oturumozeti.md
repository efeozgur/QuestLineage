# Oturum özeti (2026-12-08) - QuestLineage, adımlar penceresi "Yolculuk" tasarımı

Dal: bu iş `gorev-listesi-yolculuk` dalında (taban: `redesign`, son yerel commit `824b18a`). Sürüm hâlâ **0.3.5** (CurseForge'a yüklenmedi). Önce bu bölümü, sonra aşağıdaki önceki özeti, `CLAUDE.md` ve `.claude/rules/*.md` dosyalarını oku.

## Ne yapıldı (hepsi oyunda **doğrulanmadı**; testler 34 süit geçiyor)
- **Adımlar (görev) penceresi baştan tasarlandı: "Yolculuk"** (`Steps.lua`). Kullanıcı önizlemeyi (`PoleFoto\onizleme-gorev-listesi-yeni.png`, A tasarımı) seçti, 3D portre istedi, sonra "simge/yazı çok büyük, diğer pencerelerle uyumsuz" dedi, her şey küçültüldü.
  - Rota çubuğu: her durak için bir parça (biten yeşil, şimdiki altın, kalan sönük; en çok 20 parça).
  - Durak kartı (kayan listenin en üstünde, `frame.head`): görevi veren/teslim alan NPC'nin donmuş 3D yüzü (`QL.NewCreatureModel` + `QL.SetCreatureModel`; çalışılacak iş durağında simge), köşede `!`/`?`, etiket (GÖREVİ AL / TESLİM ET / YAP), kişi adı, yer, mesafe ("çok yakın": 40 yd altı), dungeon görevi ise mor satır, iki düğme: "Oku bu yöne çevir", "Haritada göster". Eski sabit başlık, `nowHead`, `stepsBox` kaldırıldı.
  - BU DURAKTA: her görev kendi kartında (`stepRow`/`putStep`/`closeStep`): daire işaret, ad, etiketler (seviye, XP, mor `ZİNDAN · ad`), sağ üstte tek başına "i", hedef sayaçları kartın içinde. "Elle bitirdim" kutusu artık yalnız fare görevin üstündeyken çıkan bir hap düğme (bitirilmişse hep "Geri al"); kalıcı kutu yok. Bu, "i butonu kutuya yapışıyor" şikâyetinin çözümü.
  - SONRA: iki sütunlu küçük kartlar (`thenRow`/`putThen`): numara, kişi, fiil (+ yürüme süresi), yer ya da mor dungeon adı. "Rotada değil" satırı eski katlanır satır.
- **Dungeon bilgisi**: görev kartında etiket; durak kartında ve SONRA kartlarında da (`dungeonChip`). `QL.QuestDungeonArea` (Details.lua): görevi veren/teslim alan NPC dungeon içindeyse görev dungeon görevi sayılır (testi `tests/details.lua`).
- **Tanı komutu**: `/ql dungeon quest <ad ya da no>` (`QL.DungeonQuestDebug`): bölge, gereken yaratıklar, veren/teslim alan, sonuç. 1098 "Deathstalkers in Shadowfang" gerçek veride zaten dungeon çıkıyor (bölgesi 209); sorun etiketin yalnız görev kartında olmasıydı.
- **Görev ayrıntı penceresi** (`QuestDetail.lua`): "Zincir ağacında göster" düğmesi yerine **"Haritada göster"** (`QL.ShowQuestOnMap`, görevin aşamasına göre).
- Yan ürünler: `QL.StepsDungeonTag` ("[Dungeon: ...]", "rota dışı" satırında), yazı boyutu değişince Steps penceresi 0,3 sn sonra bir kez daha yerleşir.

## Kaldırılan / rafa kalkan
- `git stash@{0}` ("geri alinan: rota otomatik alma, sehir cizgisi, yaratik uyarisi (2026-12-07)"): kullanıcı 2026-12-07 işini geri aldırdı. İçinde rota görevlerini kendiliğinden alma, şehirde rota çizgisini gizleme/duvar düzeltmesi, yaratık seviyesi uyarısının daha görünür hali var. Gerekirse `git stash show -p stash@{0}` ile bak, kullanıcı isterse geri getir.
- Tasarım turları: A kartlı, B/C/D, E/F/G, "sade" Kılavuz (çerçeveli ŞİMDİ kutusu), sonunda "Yolculuk" A. Önizleme PNG'leri `C:\Users\ahmet\Desktop\PoleFoto\onizleme-gorev-listesi*.png` (repoda değil).

## Oyunda bakılacaklar (sırayla)
- 3D portre: model geç yüklenebilir (önce simge, sonra yüz). Hadrec gibi bir durakta yüz geliyor mu, `!`/`?` köşe işareti yerinde mi.
- Dar pencerede etiketlerin (seviye / XP / dungeon) alt satıra inmesi; %150 yazı boyutunda kart yükseklikleri; uzun görev adı.
- Durak kartı kayan listenin içinde: uzun listede yukarı çıkınca kaybolur (tasarım gereği).
- "Elle bitirdim" hapının fare üstündeyken çıkması (kart 0,1 sn'de bir `IsMouseOver` sorar).
- Dungeon görevi: durak kartında mor satır, SONRA kartında mor dungeon adı.
- Haritada göster düğmesi (ayrıntı penceresi): görev aşamasına göre doğru yer; yeri yoksa "No location data".

## Tuzaklar (bu oturumda öğrenildi)
- WoW'da **satır sonu içeren, kaydırması kapalı** bir `FontString` ilk satırdan sonra "..." ile kesilir, diğer satırlar kaybolur. Çok satırlı küçük metin için ya `SetWordWrap(true)` + genişlik (`fit`), ya her satır ayrı `FontString`.
- `T.ModernButton`'da `SetUsable` yok (`flatButton`'da var); etkisiz yapmak için `SetAlpha` + `SetEnabled`.
- Etiketli renk tabloları (`T.STATUS.*`, 4. sırada ad) `textRow`/`SetTextColor`'a doğrudan verilmez; sayısal 4'lü tablo kur.
- Adım penceresinin başı artık `frame.content`'in çocuğu (`SetParent`): sabit alan hesapları (`topY`) başlığı içermez.
- Araç tuzağı: komutlardaki Python metninde çift ters bölü tek bölüye çökebiliyor (`\194` -> `\194` -> sekizlik kaçış `\001`); Lua kaynağına ters bölüyü `chr(92)` ile yaz. `Edit` aracı CRLF'li çok satırlı dizelerde sık başarısız olur; `Steps.lua` çalışma kopyasında CRLF (git LF saklar).

---

# Oturum özeti (2026-12-06 / 07) - QuestLineage

Dal: `redesign` (GitHub: efeozgur/QuestLineage). Sürüm: **0.3.5** hazır, CurseForge'a **henüz yüklenmedi**.
0.3.4 yüklendi (kullanıcı yükledi). Yapay zekâ ile çalışırken önce bu dosyayı, sonra `CLAUDE.md` ve ilgili `.claude/rules/*.md` dosyalarını oku.

## Yarın işyerinde nasıl devam edilir
1. `git pull` (dal `redesign`). `QuestLineage_Nav*` klasörleri ayrı eklenti klasörleridir, AddOns'a junction ile bağlanır (`tools/link_nav_addons.ps1`).
2. Testler: `python tests/run.py` (Python 3 + `pip install lupa`). Bu bilgisayarda Python yolu `C:\Users\ahmet\AppData\Local\Programs\Python\Python311\python.exe`; işyerinde başka olabilir. Son durum: 34 süit geçiyor, 0 hata.
3. Paket: `python tools/package.py` -> `dist/QuestLineage-0.3.5.zip` (`dist` git'te yok, yeniden üretilir). Sürüm notları: `CHANGELOG.md` en üst bölüm; `dist/QuestLineage-0.3.5-changelog.md` (İngilizce) ve `...-tr.md` (Türkçe) bundan türetildi (bunlar da `dist`'te, yeniden yazılabilir).
4. Yeni dosya eklenince oyunu tam kapat-aç gerekir (`/reload` yetmez). 0.3.5'te yeni dosya: `QuestDetail.lua`.

## Bu oturumda yapılanlar
- **0.3.3 / 0.3.4** hazırlandı ve kullanıcı CurseForge'a yükledi (yazı boyutu, adımlar penceresi boyut/kaydırma, isim plakası rozeti, ok iş rengi, rota dışı görev sorusu, güncelleme kartı, uçuşta düşen bloklar oyunu).
- **0.3.5** (hazır, yüklenmedi):
  - **Seviyenin üstündeki bölgede kırmızı, titreyen ok** (`Arrow.lua`: `QL.ArrowDanger`; ayarlar `arrowDanger`, `arrowDangerAbove`; Ayarlar > Ok > Davranış). Bölge seviyesi bölgenin görevlerinden hesaplanır (3'ten az görev = uyarı yok).
  - **Görev detay kartı** (`QuestDetail.lua`, yeni dosya): adımlar penceresinde görev adının yanındaki küçük "i" düğmesi ya da sağ tık açar. Bölümler: veren NPC yüzü + etiketler + zorluk cümlesi, NE YAPILACAK, NEREDE, HİKÂYE, ÖDÜLLER, ZİNCİRİN. Zindan/baskın/savaş alanı görevi açıkça yazılır; zindan adına (etiket ya da bağlantı) tıklayınca `QL.OpenDungeons(area)` o zindanın görevler sayfasını açar. Kart uzunsa kayar, sürüklenir, Esc kapatır.
  - Adım satırına **sol tık** artık oku o göreve çevirir (eskiden ana pencereyi açıyordu).
  - Yenilikler sayfaları 4 sayfa: görev kartı, uyarı oku, düşen bloklar, güncelleme kartı.
- Ara bir fikir (görev satırının listede açılması, akordeon) denendi ve kullanıcı isteğiyle **kaldırıldı**; yalnızca ayrı detay kartı kaldı.
- Mock-up'lar: `C:\Users\ahmet\Desktop\PoleFoto\onizleme-gorev-karti*.png`, `onizleme-gorev-detay.png` (repoda değil, ev bilgisayarında).

## Oyunda henüz doğrulanmayanlar (sırayla bak)
- Görev detay kartı: 3D yüz geliyor mu, uzun hikâyede kaydırma, %150 yazı boyutu, Türkçe (WoWTR), hedeflerin altındaki "Bulunduğu yer" notları, hap etiketlerinin sarması (taşma düzeltildi, oyunda bakılmadı).
- Zindan adına tıklayınca Zindanlar sayfasının o zindanın görev sekmesiyle açılması. Not: "Excavation Site: Wetlands" tespitinin doğruluğu görev verisine bağlı ("Değişen Damak Tatları").
- "i" düğmesinin yeri (görev adından sonra; uzun adda sol kenarda), tick kutusuna yanlışlıkla basılmaması.
- Kırmızı ok: seviyenin 3+ üstündeki bir bölgede kırmızı + titreme, geri dönünce normal.
- Önceki oturumlardan açık kalanlar: yazı boyutu %150, adımlar penceresi kaydırma/boyut, isim plakası rozeti, rota dışı görev sorusu, güncelleme kartı, düşen bloklar sayfası ve yalnız-oyun uçuşu, görev paylaşma düğmesi, zamanlı görev uyarıları, zincir bitti kartı, bölge sahibi etiketleri.

## Bilinen eksikler / yapılacaklar
- 0.3.5 Yenilikler sayfalarının ve yeni dizelerin bir kısmının **Türkçesi yok** (`Locale.lua` `TR`): Yenilikler'deki dört sayfa metni. Eklenmeli.
- Detay kartında **para ödülü** ve NPC'nin **bölge adı** yok (veri çağrısı bulunamadı). "Grup gerekir" gibi bilgiler oyunda yok, uydurulmadı.
- Rotada olmayan / yakındaki / başka yerde teslim satırlarında "i" düğmesi yok (sağda "+ Ekle" var); orada kart için sağ tık kullanılır.
- Bitmiş rota görünümündeki (fin) satırlara sağ tık/i bağlanmadı.
- Sonraki özellik fikirleri (kullanıcıya hatırlat, paylaş/zamanlayıcı/zincir kartı oyunda onaylanınca): 4) görev eşyası düşme ipucu, 5) oyunun görev işareti (`C_SuperTrack`), 6) grup görev ilerlemesi (`QuestSession`). Yetenek (talent) sayfası ertelendi (yedek: `C:\Users\ahmet\Desktop\QuestLineage-talent-yedek\`).

## Kurallar (kullanıcı tercihleri)
- Kullanıcı Türkçe yazar, basit anlatım ister; büyük arayüz işinde önce önizleme (mock-up PNG) ister, onay vermeden koda geçilmez.
- Commit/push/merge/etiket kararlarını kullanıcı verir; bu oturumda "commit ve push yap" dediği için `redesign`'a push edildi. CurseForge'a yüklemeyi kullanıcı yapar.
- Her WoW eklentisinde OzgurX markası (Brand.lua, `Media/ozgurx.tga`, toc `[OX]`) bulunur.
- Repoda olmayan, dokunulmayan dosyalar: `AGENTS.md`, `QuestLineage-Proje-Promptu.md` (kullanıcının kendi notları; commit'e alınmadı).

---

# Önceki oturum notları (değiştirilmedi)

# QuestLineage — oturum özeti (27 Kasım 2026)

Kaldığımız yerden devam etmek için kısa özet. Modüllerin teknik ayrıntıları `CLAUDE.md`'de.

## Durum

- Depo: `C:\Users\ahmet\Desktop\QuestLineage`, dal `main`, GitHub: https://github.com/efeozgur/QuestLineage
- Oyuna bağlantı: `_forever_\Interface\AddOns\QuestLineage` bu klasöre junction ile bağlı; Lua değişiklikleri `/reload` ile gelir, **yeni dosya eklenince oyun tamamen yeniden başlatılmalı**.
- Testler: `C:\Users\ahmet\AppData\Local\Programs\Python\Python311\python.exe tests/run.py` (10 dosya, hepsi geçiyor).
- Oyunda hata ayıklama: `/ql hedef [id]` (hedeflerin kaynağı), `/ql kart` (görev kartı), `/ql arrow`, `/ql plate` (hedefin plakasında neden rozet var/yok), `/ql bul <ad>` (yaratık arama), `/ql errors`.

## Başka bilgisayarda devam etmek

1. Depoyu indir:
   `git clone https://github.com/efeozgur/QuestLineage.git`
2. Oyuna bağla. Klasörü kopyalamak yerine bağlantı kur ki değişiklikler doğrudan oyuna yansısın. Yolları o bilgisayara göre düzelt; komut istemi yönetici olarak açılmalı:
   `mklink /J "C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\QuestLineage" "C:\...\QuestLineage"`
3. Oyunda gerekenler:
   - **QuestieDB** eklentisi gerekli; QuestLineage görev verisini onun `LibQuestieDB` arayüzünden okur.
   - **WoWTR** isteğe bağlı (Türkçe).
   - **WoWTR_Voices** isteğe bağlı (görev kartındaki hoparlör).
4. Testler için Python 3 ve `pip install lupa`. Sonra depo klasöründe:
   `python tests/run.py`
5. Claude Code'u depo klasöründe aç ve ilk mesajda "oturumozeti.md'yi oku, kaldığımız yerden devam edelim" de. Diğer bilgisayardaki hafıza notları oraya taşınmaz; bu dosya ve `CLAUDE.md` yeterli.

## Son oturumda eklenenler (27 Kasım 2026)

- **Bölgeler sekmesi:**
  - kıtalara göre bütün bölgeler, seviye aralığı ve bulunduğun bölge;
  - bölgeye tıklayınca görevleri ve ortada bölge haritası, haritada görev iğneleri;
  - aynı iğneler oyunun dünya haritasında da çıkıyor.
- **Görevin hedef yerleri:** detay panelinde bir hedefe (eşya, yaratık, nesne) tıklayınca bütün yerleri haritada; noktaya tıklayınca ok oraya döner.
- **Sıralama:**
  - XP · Sv · Yakın düğmeleri: Görevler, Zincirler, Sınıf ve bir bölgenin görev listesi;
  - her sekmenin seçimi ayrı kaydediliyor;
  - açık düğmeye yeniden tıklayınca listenin kendi sırası geri geliyor.
- **Yaratık arama:**
  - Ara sekmesinde "Yaratıklar" bölümü ve `/ql bul boar`;
  - sonuçlarda bölge adı ve yer sayısı;
  - "Hepsi haritada" satırı;
  - Ayarlar → Genel'den kapatılabiliyor;
  - İngilizce adlarla arıyor.
- **Güncel görev penceresi:**
  - GÖREVLER başlığında EN|TR düğmesi;
  - üst kenarda kilit sekmesi (pencereyi sabitler, ayarlarda da var);
  - daralırken üst kenarı yerinde kalıyor.
- **Oyunun görev takipçisi** varsayılan olarak gizli ve kendiliğinden açılmıyor (savaşta da).
- **İsim plakaları:**
  - güncel görevin rozeti açık yeşil, diğer görevlerinki amber;
  - görev eşyası düşüren yaratıklar listede yoksa yağmalayınca öğreniliyor.
- **Takılı kalan bilgi kutusu** düzeltildi (kendini kapatan güvenlik ağı).
- **Optimizasyon:**
  - görev günlüğü olayları savaşta tek seferde işleniyor;
  - hedef satırları ve alan şekilleri önbellekte;
  - mini harita gereksiz yere yeniden çizilmiyor.

## Önceki oturumda eklenenler (26 Kasım 2026)

- **İsim plakaları:** rozet ayarları (aç/kapa, konum, renk, boyut, yatay kaydırma, sayaç, düşürenler).
- **Güncel görev penceresi:**
  - hedefler ve tamamlanma oranı ("2/3 hedef · %70" + çubuk);
  - daraltılınca "N hedef gizli · sağ tık: göster";
  - altında GÖREVLER listesi: Tümü/Bölge/Sınıf/Zincir filtreleri, listelenecek görev sayısı, her satırda bütün hedefler, satır başına ve tümüne simge durumuna küçültme, satır başında görevi bırakma (×).
- **Oyunun kendi görev takipçisi** ayardan gizlenebiliyor.
- **Görevi bırakma:** onay penceresiyle; güncel görevde, listede ve ana pencerede.
- **Haritalar:**
  - güncel görevin alanları (yumuşak dolgu + ince çember, yavaş nefes alma);
  - diğer görevlerin alanları (soluk noktalı çember, her görev kendi renginde);
  - üzerine gelince hedefi ve görevi söyleyen ipucu;
  - oyunun mavi alanını gizleme.
- **Ceset yolu:** ölünce mini haritada ve dünya haritasında cesede giden yol; ok da cesede döner.
- **Görev kartı** (oyunun NPC pencereleri yerine):
  - NPC'nin görev listesi, görev alma, devam eden görev, ödül seçimi ve teslim;
  - zincir kutusu;
  - "Görevi Görev Listesinde Göster";
  - WoWTR Voices hoparlörü (kendiliğinden okuma ayarı, varsayılan kapalı);
  - oyunun penceresini gizleme ayarı.
- **Kabul edilen görev** güncel görev oluyor.
- **Yakındaki diğer görevler kartı:** hedef, isim plakası ya da alan; bekleme süresi ayarlanabilir.
- **Ana pencere:** Görevler sekmesinde zincir görevleri yok (Zincirler sekmesinde).
- **Ayarlar sayfası:** solda menü (Genel, Görev takibi, Haritalar, Ok, İsim plakaları), gruplar ve her ayarda açıklama.

## Oyunda henüz denenmedi

- Sıralama düğmeleri ve bölge adlı yaratık sonuçları (yaratık arama denendi, çalışıyor).

- Haritadaki halkaların yeni görünümü.
- Görev kartının görev listesi ve teslim ekranları; gizleme ayarı açıkken NPC seçenekleri.
- Yakındaki görev kartları.
- Görev bırakma.

## Bekleyen fikirler

- İsim plakası rozeti için dikey kaydırma sürgüsü.
- Güncel görev başlığındaki × düğmesini de başa almak.
- Oyunda gördükten sonra halkaların opaklığını ince ayarlamak.
- Depo herkese açıksa `CLAUDE.md`'nin depoda kalıp kalmayacağı.
