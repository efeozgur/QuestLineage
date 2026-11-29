"""CurseForge gallery images for QuestLineage (run from the repo root: python tools/make_gallery.py).
Needs Pillow. 1920x1080 PNGs, English and Turkish, written to ../QuestLineage-Gallery/ (outside the
repo). Stylized pictures in the addon's own colours and font (Inter): they show what each part does;
they are not screenshots of the game.

  01-hero          the logo, what QuestLineage is, three highlights
  02-chains        the quest chain tree
  03-route         the route and the arrow on a map
  04-adventure     My adventure: a plan in steps, nearby work before handing in
  05-gear          gear against your level, upgrades from quests and the auction house
  06-tour          the first-run tour, the settings window, Turkish
"""
import math
import os
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(os.path.dirname(ROOT), "QuestLineage-Gallery")
MEDIA = os.path.join(ROOT, "Media")
W, H = 1920, 1080

# the night theme (Theme.lua)
BG1, BG2 = (11, 13, 18), (18, 21, 29)
CARD = (24, 28, 38)
CARD2 = (30, 35, 47)
LINE = (52, 58, 74)
TEXT = (236, 239, 244)
MUTED = (148, 157, 173)
DIM = (98, 106, 122)
TEAL = (61, 214, 198)
VIOLET = (139, 124, 246)
GREEN = (34, 197, 94)
BLUE = (56, 189, 248)
AMBER = (251, 191, 36)
RED = (248, 113, 113)
GREY = (107, 114, 128)


def font(size, bold=False):
    name = "Inter-SemiBold.ttf" if bold else "Inter-Regular.ttf"
    return ImageFont.truetype(os.path.join(MEDIA, "Fonts", name), size)


def mix(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def background():
    img = Image.new("RGB", (W, H), BG1)
    d = ImageDraw.Draw(img)
    for y in range(H):
        d.line([(0, y), (W, y)], fill=mix(BG1, BG2, y / H))
    # soft teal and violet light
    glow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    g = ImageDraw.Draw(glow)
    g.ellipse((-300, -350, 900, 600), fill=TEAL + (46,))
    g.ellipse((1150, 500, 2300, 1450), fill=VIOLET + (52,))
    glow = glow.filter(ImageFilter.GaussianBlur(160))
    img = Image.alpha_composite(img.convert("RGBA"), glow)
    return img


def rrect(img, box, r, fill=None, outline=None, width=2):
    d = ImageDraw.Draw(img)
    d.rounded_rectangle(box, radius=r, fill=fill, outline=outline, width=width)


def glow_layer(img, draw_fn, blur=18, alpha=1.0):
    layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
    draw_fn(ImageDraw.Draw(layer))
    layer = layer.filter(ImageFilter.GaussianBlur(blur))
    if alpha < 1:
        a = layer.getchannel("A").point(lambda v: int(v * alpha))
        layer.putalpha(a)
    return Image.alpha_composite(img, layer)


def gradient_bar(img, box, c1=TEAL, c2=VIOLET):
    x1, y1, x2, y2 = box
    d = ImageDraw.Draw(img)
    for x in range(x1, x2):
        d.line([(x, y1), (x, y2)], fill=mix(c1, c2, (x - x1) / max(1, x2 - x1 - 1)))


def wrap(text, f, width):
    words, lines, cur = text.split(), [], ""
    d = ImageDraw.Draw(Image.new("RGB", (1, 1)))
    for w in words:
        t = (cur + " " + w).strip()
        if d.textlength(t, font=f) <= width:
            cur = t
        else:
            if cur:
                lines.append(cur)
            cur = w
    if cur:
        lines.append(cur)
    return lines


def text_block(img, x, y, text, f, fill, width, gap=10):
    d = ImageDraw.Draw(img)
    for line in wrap(text, f, width):
        d.text((x, y), line, font=f, fill=fill)
        y += f.size + gap
    return y


def tinted(path, size, color=None):
    im = Image.open(path).convert("RGBA").resize((size, size), Image.LANCZOS)
    if color:
        r, g, b = color
        px = im.load()
        for yy in range(im.size[1]):
            for xx in range(im.size[0]):
                pr, pg, pb, pa = px[xx, yy]
                k = (pr + pg + pb) / 765
                px[xx, yy] = (int(r * k), int(g * k), int(b * k), pa)
    return im


def header(img, lang):
    # top left: the logo, the name, by OzgurX
    logo = Image.open(os.path.join(ROOT, "logo.png")).convert("RGBA").resize((64, 64), Image.LANCZOS)
    img.alpha_composite(logo, (110, 64))
    d = ImageDraw.Draw(img)
    d.text((190, 66), "QuestLineage", font=font(32, True), fill=TEXT)
    ox = tinted(os.path.join(MEDIA, "ozgurx.tga"), 26)
    img.alpha_composite(ox, (190, 108))
    d.text((222, 109), "OzgurX yapımı" if lang == "tr" else "by OzgurX", font=font(19, True), fill=VIOLET)
    # bottom strip
    d.line([(110, H - 92), (W - 110, H - 92)], fill=LINE, width=1)
    strip = ("World of Warcraft: Forever  ·  Ücretsiz  ·  English & Türkçe  ·  QuestieDB ile"
             if lang == "tr" else "World of Warcraft: Forever  ·  Free  ·  English & Türkçe  ·  built on QuestieDB")
    d.text((110, H - 70), strip, font=font(22), fill=MUTED)


def left_copy(img, kicker, title, body, bullets=None):
    d = ImageDraw.Draw(img)
    x, y, width = 110, 230, 700
    d.text((x, y), kicker, font=font(22, True), fill=TEAL)
    y += 44
    y = text_block(img, x, y, title, font(62, True), TEXT, width, gap=6) + 18
    gradient_bar(img, (x, y, x + 120, y + 4))
    y += 30
    y = text_block(img, x, y, body, font(27), MUTED, width, gap=12)
    if bullets:
        y += 18
        for b in bullets:
            d.ellipse((x, y + 12, x + 12, y + 24), fill=TEAL)
            y = text_block(img, x + 28, y, b, font(25), TEXT, width - 28, gap=8) + 10
    return y


def panel(img, box):
    x1, y1, x2, y2 = box
    img2 = glow_layer(img, lambda g: g.rounded_rectangle((x1 + 10, y1 + 20, x2 - 10, y2 + 10), 28, fill=(0, 0, 0, 170)), blur=30)
    rrect(img2, box, 24, fill=CARD, outline=LINE, width=2)
    gradient_bar(img2, (x1 + 24, y1 + 1, x2 - 24, y1 + 4))
    return img2


# 01 hero ---------------------------------------------------------------------------------------------

def hero(lang):
    img = background()
    header(img, lang)
    T = {
        "en": ("QUEST HELPER FOR WOW FOREVER", "Your quests, in order.",
               "Quest chains as a family tree, a route that does the nearby work first, and an arrow that follows the roads.",
               ["Chain trees: what comes before, what it opens, what it closes", "My adventure: pick up, do, turn in, nearest first",
                "Gear upgrades from quest rewards and the auction house"]),
        "tr": ("WOW FOREVER İÇİN GÖREV YARDIMCISI", "Görevlerin, sırasıyla.",
               "Soy ağacı gibi görev zincirleri, önce yakındaki işleri yaptıran bir rota ve yolları izleyen bir ok.",
               ["Zincir ağacı: önce ne gelir, neyi açar, neyi kapatır", "Maceram: al, yap, teslim et; en yakın önce",
                "Görev ödüllerinden ve müzayededen ekipman önerileri"]),
    }[lang]
    left_copy(img, *T)
    # the big logo with a glow
    cx, cy, size = 1390, 520, 560
    img = glow_layer(img, lambda g: g.ellipse((cx - 300, cy - 300, cx + 300, cy + 300), fill=TEAL + (70,)), blur=80)
    img = glow_layer(img, lambda g: g.ellipse((cx - 180, cy - 120, cx + 320, cy + 330), fill=VIOLET + (70,)), blur=90)
    logo = Image.open(os.path.join(ROOT, "logo.png")).convert("RGBA").resize((size, size), Image.LANCZOS)
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).ellipse((0, 0, size, size), fill=255)
    logo.putalpha(mask)
    img.alpha_composite(logo, (cx - size // 2, cy - size // 2))
    return img


# 02 chains -------------------------------------------------------------------------------------------

def chains(lang):
    img = background()
    header(img, lang)
    T = {
        "en": ("CHAIN TREES", "See the whole story of a quest.",
               "Pick any quest: its lineage unfolds as a family tree, generation by generation, each card in its state for your character.",
               ["Breadcrumbs that lead to it and follow-ups it opens", "Quests it closes for good, marked in red", "XP left in the chain at your level"]),
        "tr": ("ZİNCİR AĞAÇLARI", "Bir görevin bütün hikâyesi.",
               "Herhangi bir göreve tıkla: soyu bir aile ağacı gibi, kuşak kuşak açılır; her kart karakterine göre durumunu gösterir.",
               ["Ona götüren yönlendirmeler ve açtığı devam görevleri", "Kalıcı olarak kapattığı görevler kırmızıyla", "Zincirde seviyende kalan XP"]),
    }[lang]
    left_copy(img, *T)
    box = (880, 170, 1810, 940)
    img = panel(img, box)
    d = ImageDraw.Draw(img)
    names = {
        "en": [["The Lost Caravan"], ["Tracks in the Dust", "A Merchant's Plea"], ["Into the Ravine", "Bandit Camp", "Silent Watch"], ["The Final Ledger"]],
        "tr": [["Kayıp Kervan"], ["Tozdaki İzler", "Tüccarın Ricası"], ["Vadiye İniş", "Haydut Kampı", "Sessiz Nöbet"], ["Son Defter"]],
    }[lang]
    states = [[GREEN], [GREEN, GREEN], [BLUE, TEAL, RED], [GREY]]
    levels = [[8], [9, 9], [10, 11, 11], [12]]
    cw, ch = 250, 76
    cxs = (box[0] + box[2]) // 2
    rows_y = [box[1] + 70, box[1] + 245, box[1] + 420, box[1] + 595]
    pos = []
    for gi, gen in enumerate(names):
        n = len(gen)
        span = n * cw + (n - 1) * 40
        row = []
        for i, name in enumerate(gen):
            x = cxs - span // 2 + i * (cw + 40)
            row.append((x, rows_y[gi], name, states[gi][i], levels[gi][i]))
        pos.append(row)
    # lines: parent -> children (stem, bar, drops)
    def link(parents, children, color):
        py = parents[0][1] + ch
        mid = py + (children[0][1] - py) // 2
        for p in parents:
            d.line([(p[0] + cw // 2, py), (p[0] + cw // 2, mid)], fill=color, width=3)
        xs = [c[0] + cw // 2 for c in children] + [p[0] + cw // 2 for p in parents]
        d.line([(min(xs), mid), (max(xs), mid)], fill=color, width=3)
        for c in children:
            d.line([(c[0] + cw // 2, mid), (c[0] + cw // 2, c[1])], fill=color, width=3)
    link(pos[0], pos[1], LINE)
    link(pos[1], pos[2], LINE)
    link([pos[2][0], pos[2][1]], pos[3], LINE)
    focus = pos[2][0]
    img = glow_layer(img, lambda g: g.rounded_rectangle((focus[0] - 6, focus[1] - 6, focus[0] + cw + 6, focus[1] + ch + 6), 16, fill=TEAL + (120,)), blur=16)
    d = ImageDraw.Draw(img)
    for row in pos:
        for (x, y, name, col, lv) in row:
            is_focus = (x, y) == (focus[0], focus[1])
            rrect(img, (x, y, x + cw, y + ch), 12, fill=CARD2, outline=TEAL if is_focus else LINE, width=3 if is_focus else 2)
            d.rectangle((x + 2, y + 10, x + 6, y + ch - 10), fill=col)
            d.text((x + 20, y + 13), name, font=font(21, True), fill=TEXT if col != GREY else MUTED)
            st = {"en": {GREEN: "Done", BLUE: "In your log", TEAL: "Available", RED: "Closes another", GREY: "Locked"},
                  "tr": {GREEN: "Bitti", BLUE: "Günlükte", TEAL: "Alınabilir", RED: "Başkasını kapatır", GREY: "Kilitli"}}[lang][col]
            d.text((x + 20, y + 44), ("Lv %d" if lang == "en" else "Sv %d") % lv + "  ·  " + st, font=font(17), fill=col if col != GREY else DIM)
    # the info bar
    info = {"en": "Chain 3/6  ·  +4,250 XP left at your level", "tr": "Zincir 3/6  ·  seviyende +4.250 XP kaldı"}[lang]
    d.text((box[0] + 40, box[3] - 58), info, font=font(22, True), fill=TEAL)
    return img


# 03 route --------------------------------------------------------------------------------------------

def route(lang):
    img = background()
    header(img, lang)
    T = {
        "en": ("ROUTE & ARROW", "Follow the line, not the map.",
               "Your next stops drawn on the world map and the minimap; the arrow turns along the roads and counts the yards.",
               ["Five line styles: glowing, thin, dashed, dotted, arrows", "Icons only or nothing, if you prefer a clean map", "Flights, boats and the tram when they are quicker"]),
        "tr": ("ROTA VE OK", "Haritayı değil, çizgiyi izle.",
               "Sıradaki durakların dünya haritasında ve mini haritada çizilir; ok yollar boyunca döner ve yardları sayar.",
               ["Beş çizgi tarzı: parlayan, ince, kesikli, noktalı, oklu", "Temiz harita isteyene sadece simge ya da hiçbiri", "Daha hızlıysa uçuş, gemi ve tram"]),
    }[lang]
    left_copy(img, *T)
    box = (880, 170, 1810, 940)
    img = panel(img, box)
    # the map: soft land shapes and roads, clipped to the panel
    mp = Image.new("RGBA", (box[2] - box[0] - 40, box[3] - box[1] - 40), (34, 44, 38, 255))
    m = ImageDraw.Draw(mp)
    for (ex, col) in [((-80, 300, 380, 760), (44, 58, 46)), ((420, -100, 980, 380), (52, 60, 44)), ((260, 360, 900, 800), (40, 52, 60))]:
        m.ellipse(ex, fill=col + (255,))
    mp = mp.filter(ImageFilter.GaussianBlur(40))
    m = ImageDraw.Draw(mp)
    road = [(0, 520), (180, 470), (330, 400), (470, 380), (620, 300), (900, 260)]
    m.line(road, fill=(120, 100, 70, 255), width=9, joint="curve")
    m.line([(470, 380), (520, 560), (560, 730)], fill=(120, 100, 70, 255), width=7, joint="curve")
    img.alpha_composite(mp, (box[0] + 20, box[1] + 20))
    ox, oy = box[0] + 20, box[1] + 20
    pts = [(150, 600), (330, 400), (470, 380), (640, 290), (800, 470)]
    pts = [(ox + x, oy + y) for x, y in pts]
    img = glow_layer(img, lambda g: g.line(pts[:4], fill=TEAL + (200,), width=22, joint="curve"), blur=12)
    img = glow_layer(img, lambda g: g.line(pts[3:], fill=VIOLET + (160,), width=18), blur=12)
    d = ImageDraw.Draw(img)
    d.line(pts[:4], fill=TEAL, width=6, joint="curve")
    d.line(pts[3:], fill=VIOLET, width=4)
    for i in range(1, 4):
        a, b = pts[i - 1], pts[i]
        for k in range(1, 4):
            t = k / 4
            x, y = a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t
            d.ellipse((x - 5, y - 5, x + 5, y + 5), fill=(255, 255, 255))
    # the player and the stops
    px, py = pts[0]
    d.ellipse((px - 14, py - 14, px + 14, py + 14), outline=TEAL, width=3)
    d.ellipse((px - 7, py - 7, px + 7, py + 7), fill=TEAL)
    for n, (x, y) in enumerate(pts[3:], 1):
        c = TEAL if n == 1 else VIOLET
        if n == 1:
            img = glow_layer(img, lambda g: g.ellipse((x - 40, y - 40, x + 40, y + 40), fill=TEAL + (130,)), blur=16)
            d = ImageDraw.Draw(img)
        d.ellipse((x - 22, y - 22, x + 22, y + 22), fill=(16, 18, 24), outline=c, width=4)
        tw = d.textlength(str(n), font=font(22, True))
        d.text((x - tw / 2, y - 14), str(n), font=font(22, True), fill=TEXT)
    # the arrow widget
    ax, ay = box[0] + 200, box[1] + 60
    rrect(img, (ax - 120, ay - 20, ax + 120, ay + 230), 18, fill=(14, 16, 22), outline=LINE, width=2)
    arrow = tinted(os.path.join(MEDIA, "arrow.tga"), 110, TEAL).rotate(-35, resample=Image.BICUBIC)
    img.alpha_composite(arrow, (ax - arrow.size[0] // 2, ay + 10))
    d = ImageDraw.Draw(img)
    num = "120"
    nw = d.textlength(num, font=font(40, True))
    d.text((ax - nw / 2 - 16, ay + 128), num, font=font(40, True), fill=TEXT)
    d.text((ax + nw / 2 - 12, ay + 146), "yd", font=font(20), fill=MUTED)
    lab = {"en": "Route 1/4 · Follow road", "tr": "Rota 1/4 · Yolu izle"}[lang]
    lw = d.textlength(lab, font=font(18, True))
    d.text((ax - lw / 2, ay + 186), lab, font=font(18, True), fill=TEAL)
    return img


# 04 adventure ----------------------------------------------------------------------------------------

def adventure(lang):
    img = background()
    header(img, lang)
    T = {
        "en": ("MY ADVENTURE", "A plan for the quests around you.",
               "Quests split into steps and ordered nearest first, with the work nearby done before going back to hand in.",
               ["Steps at one place share a stop", "Up to ten routes: a new one never drops the running one", "Where the plan leaves you: level and XP"]),
        "tr": ("MACERAM", "Etrafındaki görevler için bir plan.",
               "Görevler adımlara ayrılır ve en yakın önce sıralanır; teslime dönmeden önce yakındaki işler yapılır.",
               ["Aynı yerdeki adımlar tek durakta", "On rotaya kadar: yenisi çalışanı silmez", "Plan seni nereye getirir: seviye ve XP"]),
    }[lang]
    left_copy(img, *T)
    box = (880, 170, 1810, 940)
    img = panel(img, box)
    d = ImageDraw.Draw(img)
    stops = {
        "en": [("Pick up", "Wolves of the Vale  ·  Lost Supplies", "120 yd", TEAL),
               ("Do", "Wolves of the Vale  ·  Lost Supplies", "340 yd", BLUE),
               ("Do", "Kobold Candles", "210 yd", BLUE),
               ("Turn in", "Wolves of the Vale  ·  Lost Supplies  ·  Kobold Candles", "480 yd", GREEN)],
        "tr": [("Al", "Vadinin Kurtları  ·  Kayıp Erzak", "120 yd", TEAL),
               ("Yap", "Vadinin Kurtları  ·  Kayıp Erzak", "340 yd", BLUE),
               ("Yap", "Kobold Mumları", "210 yd", BLUE),
               ("Teslim et", "Vadinin Kurtları  ·  Kayıp Erzak  ·  Kobold Mumları", "480 yd", GREEN)],
    }[lang]
    head = {"en": "4 quests · 4 stops · about 1,150 yd in all", "tr": "4 görev · 4 durak · toplam yaklaşık 1.150 yd"}[lang]
    d.text((box[0] + 40, box[1] + 40), head, font=font(22, True), fill=MUTED)
    y = box[1] + 95
    for i, (stage, what, dist, col) in enumerate(stops, 1):
        rrect(img, (box[0] + 40, y, box[2] - 40, y + 112), 14, fill=CARD2, outline=LINE, width=2)
        d.ellipse((box[0] + 64, y + 34, box[0] + 108, y + 78), fill=(16, 18, 24), outline=col, width=3)
        tw = d.textlength(str(i), font=font(22, True))
        d.text((box[0] + 86 - tw / 2, y + 42), str(i), font=font(22, True), fill=TEXT)
        sw = d.textlength(stage, font=font(19, True)) + 28
        rrect(img, (box[0] + 132, y + 22, box[0] + 132 + sw, y + 54), 10, fill=mix(CARD2, col, 0.25))
        d.text((box[0] + 146, y + 26), stage, font=font(19, True), fill=col)
        d.text((box[0] + 132, y + 66), what, font=font(21), fill=TEXT)
        dw = d.textlength(dist, font=font(20))
        d.text((box[2] - 70 - dw, y + 26), dist, font=font(20), fill=MUTED)
        y += 128
    # the forecast
    fy = box[3] - 120
    d.text((box[0] + 40, fy), {"en": "AFTER THIS PLAN", "tr": "BU PLANDAN SONRA"}[lang], font=font(18, True), fill=TEAL)
    d.text((box[0] + 40, fy + 30), {"en": "Lv 12  →  ~Lv 13  40%    +3,450 XP", "tr": "Sv 12  →  ~Sv 13  %40    +3.450 XP"}[lang], font=font(26, True), fill=TEXT)
    rrect(img, (box[0] + 40, fy + 74, box[2] - 40, fy + 84), 5, fill=LINE)
    gradient_bar(img, (box[0] + 42, fy + 75, box[0] + 42 + int((box[2] - box[0] - 84) * 0.7), fy + 83))
    return img


# 05 gear ---------------------------------------------------------------------------------------------

def gear(lang):
    img = background()
    header(img, lang)
    T = {
        "en": ("GEAR", "Know when your gear falls behind.",
               "Every slot against your level, the quest rewards that beat it, and upgrades to buy at the auction house.",
               ["Only what your class uses: no bows for warriors", "A green mark on quests whose reward is an upgrade", "Prices against your money and budget; it never buys"]),
        "tr": ("EKİPMAN", "Ekipmanın geride kalınca bil.",
               "Her yuva seviyene göre, onu geçen görev ödülleri ve müzayede evinde alınabilecek yükseltmeler.",
               ["Sadece sınıfının kullandıkları: savaşçıya yay yok", "Ödülü yükseltme olan görevlerde yeşil işaret", "Fiyatlar paran ve bütçene göre; asla satın almaz"]),
    }[lang]
    left_copy(img, *T)
    box = (880, 170, 1810, 940)
    img = panel(img, box)
    d = ImageDraw.Draw(img)
    rows = {
        "en": [("Worn Shortsword", "Main hand  ·  Lv 6  ·  8 levels behind", "Old", RED, (157, 157, 157)),
               ("Leather Vest", "Chest  ·  Lv 9  ·  5 levels behind", "Getting old", AMBER, (255, 255, 255)),
               ("Ranger's Hood", "Head  ·  Lv 13", "Fine", GREEN, (30, 255, 0))],
        "tr": [("Yıpranmış Kılıç", "Ana el  ·  Sv 6  ·  8 seviye geride", "Eski", RED, (157, 157, 157)),
               ("Deri Yelek", "Göğüs  ·  Sv 9  ·  5 seviye geride", "Eskiyor", AMBER, (255, 255, 255)),
               ("Korucu Başlığı", "Baş  ·  Sv 13", "Uygun", GREEN, (30, 255, 0))],
    }[lang]
    ups = {
        "en": [("Blade of the Vale", "Main hand: Lv 6 → Lv 14  ·  quest: Bandit Camp", "In your log", GREEN, (30, 255, 0)),
               ("Axe of the Bear", "Main hand: Lv 6 → Lv 15  ·  auction house", "3g 40s", GREEN, (0, 112, 221))],
        "tr": [("Vadinin Kılıcı", "Ana el: Sv 6 → Sv 14  ·  görev: Haydut Kampı", "Günlükte", GREEN, (30, 255, 0)),
               ("Ayının Baltası", "Ana el: Sv 6 → Sv 15  ·  müzayede evi", "3g 40s", GREEN, (0, 112, 221))],
    }[lang]
    y = box[1] + 40
    d.text((box[0] + 40, y), {"en": "EQUIPPED", "tr": "KUŞANILAN"}[lang], font=font(19, True), fill=TEAL)
    y += 44

    def item_row(y, name, sub, badge, col, qcol):
        rrect(img, (box[0] + 40, y, box[2] - 40, y + 92), 12, fill=CARD2)
        d.rectangle((box[0] + 40, y + 8, box[0] + 44, y + 84), fill=col)
        rrect(img, (box[0] + 62, y + 18, box[0] + 118, y + 74), 8, fill=mix(CARD, qcol, 0.35), outline=qcol, width=2)
        d.text((box[0] + 138, y + 16), name, font=font(23, True), fill=qcol)
        d.text((box[0] + 138, y + 52), sub, font=font(19), fill=MUTED)
        bw = d.textlength(badge, font=font(18, True)) + 30
        rrect(img, (box[2] - 64 - bw, y + 28, box[2] - 64, y + 64), 10, fill=mix(CARD2, col, 0.22))
        d.text((box[2] - 64 - bw + 15, y + 34), badge, font=font(18, True), fill=col)
        return y + 106

    for r in rows:
        y = item_row(y, *r)
    y += 14
    d.text((box[0] + 40, y), {"en": "UPGRADES", "tr": "YÜKSELTMELER"}[lang], font=font(19, True), fill=TEAL)
    y += 44
    for r in ups:
        y = item_row(y, *r)
    return img


# 06 tour ---------------------------------------------------------------------------------------------

def tour(lang):
    img = background()
    header(img, lang)
    T = {
        "en": ("EASY TO START", "A tour on the first start.",
               "A few choices, then every window lit and explained beside it. Its own settings window, themes, and a full Turkish interface with WoWTR.",
               ["Language, colours, the way on the maps, screen parts", "/ql tour starts it again any time", "Türkçe arayüz ve görev metinleri (WoWTR)"]),
        "tr": ("KOLAY BAŞLANGIÇ", "İlk açılışta bir tur.",
               "Birkaç seçim, sonra her pencere ışıklandırılıp yanında anlatılır. Kendi ayar penceresi, temalar ve WoWTR ile tam Türkçe arayüz.",
               ["Dil, renkler, haritadaki yol, ekrandaki parçalar", "/ql tur ile istediğin zaman yeniden", "English interface too"]),
    }[lang]
    left_copy(img, *T)
    box = (880, 170, 1810, 940)
    img = panel(img, box)
    d = ImageDraw.Draw(img)
    # a settings menu on the left of the panel
    menu = {"en": ["General", "Quest tracking", "Maps", "Route", "Arrow", "Gathering", "Level up", "Gear"],
            "tr": ["Genel", "Görev takibi", "Haritalar", "Rota", "Ok", "Toplama", "Seviye atlama", "Ekipman"]}[lang]
    icons = ["svc_general", "nav_quests", "nav_zones", "nav_chains", "arrow", "gather_ore", "nav_class", "svc_armor"]
    mx, my = box[0] + 40, box[1] + 50
    rrect(img, (mx, my, mx + 300, box[3] - 50), 16, fill=(20, 23, 31))
    for i, (name, ic) in enumerate(zip(menu, icons)):
        y = my + 30 + i * 70
        active = i == 3
        if active:
            rrect(img, (mx + 12, y - 10, mx + 288, y + 46), 10, fill=(34, 40, 54))
            gradient_bar(img, (mx + 12, y - 10, mx + 16, y + 46))
        icon = tinted(os.path.join(MEDIA, ic + ".tga"), 28, TEAL if active else MUTED)
        img.alpha_composite(icon, (mx + 34, y + 4))
        d.text((mx + 78, y + 4), name, font=font(23, True), fill=TEXT if active else MUTED)
    # the tour card with its glow, pointing at the menu
    cx1, cy1 = mx + 360, my + 150
    img = glow_layer(img, lambda g: g.rounded_rectangle((mx + 6, my + 214, mx + 294, my + 290), 12, outline=TEAL + (255,), width=8), blur=10)
    d = ImageDraw.Draw(img)
    d.rounded_rectangle((mx + 6, my + 214, mx + 294, my + 290), 12, outline=TEAL, width=3)
    img = glow_layer(img, lambda g: g.rounded_rectangle((cx1 - 4, cy1 - 4, box[2] - 36, cy1 + 404), 22, fill=TEAL + (60,)), blur=24)
    rrect(img, (cx1, cy1, box[2] - 40, cy1 + 400), 18, fill=(14, 16, 22), outline=LINE, width=2)
    gradient_bar(img, (cx1 + 18, cy1 + 1, box[2] - 58, cy1 + 4))
    d = ImageDraw.Draw(img)
    d.text((cx1 + 32, cy1 + 30), {"en": "SETUP  ·  4/24", "tr": "KURULUM  ·  4/24"}[lang], font=font(18, True), fill=TEAL)
    d.text((cx1 + 32, cy1 + 62), {"en": "The way on the maps", "tr": "Haritalardaki yol"}[lang], font=font(28, True), fill=TEXT)
    text_block(img, cx1 + 32, cy1 + 108, {"en": "How the way to your quest shows on the world map and the minimap, and how its line looks.",
                                          "tr": "Görevine giden yolun dünya haritasında ve mini haritada nasıl göründüğü, çizgisinin nasıl olduğu."}[lang],
               font(20), MUTED, box[2] - 40 - cx1 - 64, gap=8)
    opts = {"en": ["Line on both maps", "Icons only", "Glowing", "Dashed"], "tr": ["İki haritada çizgi", "Sadece simge", "Parlayan", "Kesikli"]}[lang]
    bx, by = cx1 + 32, cy1 + 200
    bw = (box[2] - 40 - cx1 - 64 - 14) // 2
    for i, o in enumerate(opts):
        x = bx + (i % 2) * (bw + 14)
        y = by + (i // 2) * 52
        on = i in (0, 2)
        rrect(img, (x, y, x + bw, y + 40), 10, fill=(34, 40, 54) if on else CARD2, outline=TEAL if on else LINE, width=2)
        d.text((x + 14, y + 9), ("✓ " if on else "") + o, font=font(18, True), fill=TEXT if on else MUTED)
    # buttons
    yb = cy1 + 330
    d.text((cx1 + 32, yb + 8), {"en": "Back", "tr": "Geri"}[lang], font=font(20, True), fill=MUTED)
    nx2 = box[2] - 72
    nl = {"en": "Next", "tr": "İleri"}[lang]
    nw = d.textlength(nl, font=font(20, True)) + 40
    rrect(img, (nx2 - nw, yb, nx2, yb + 42), 10, fill=mix(CARD2, TEAL, 0.3), outline=TEAL, width=2)
    d.text((nx2 - nw + 20, yb + 8), nl, font=font(20, True), fill=TEXT)
    return img


MAKERS = [("01-hero", hero), ("02-chains", chains), ("03-route", route), ("04-adventure", adventure), ("05-gear", gear), ("06-tour", tour)]

if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    for lang in ("en", "tr"):
        for name, make in MAKERS:
            path = os.path.join(OUT, "%s-%s.png" % (name, lang))
            make(lang).convert("RGB").save(path, optimize=True)
            print("wrote", path)
