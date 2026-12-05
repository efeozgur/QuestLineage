"""Draws the navigation rail's icons in Media/ (run from the repo root: python tools/make_icons.py).
Needs Pillow. White on transparent, 64x64; the game tints them (muted, or the accent when active).

  nav_quests.tga   a list: three bullets and lines
  nav_chains.tga   two linked chain rings
  nav_class.tga    a shield
  nav_zones.tga    a map pin over a folded map
  nav_search.tga   a magnifying glass
  nav_dungeons.tga a stone gateway with a portcullis
  nav_home.tga     a house (the Home page of the new interface)
  nav_plan.tga     a route through three stops (the Plan page)
  round.tga        a white rounded square 32x32, radius 8: the corners of the new interface's cards (9-slice)
  round_ring.tga   the same shape as a 1 px line (their borders)
  corpse.tga       a tombstone (the corpse marker on the maps)
  speaker.tga      a speaker with sound waves (the quest card's voice button)
  obj_*.tga        what an objective asks: slay (swords), loot (bag), use (hand), talk (bubble)
  mark_*.tga       the world map's quest marks: "!" and "?" (white, tinted) and their outlines (*_edge)
  area_*.tga       the map's objective areas: soft fill, thin ring, dotted ring
  lock.tga         a closed padlock (the current quest window pinned in place)
  lock_open.tga    an open padlock (the window can be dragged)
  gear.tga         the settings gear (the current quest window's settings button)
  ozgurx.tga       the author's mark (in colour): "OX" on a dark disc with a teal -> violet rim
  step_*.tga       the Steps window: skip, pin, check, chev (down), chev_r (right), cross, up (double chevron)
  route_*.tga      the route line's marks: sparkle, foot_l / foot_r, chev, diamond (pointing up)
                   (python tools/make_icons.py --route-marks draws only these)
"""
import os
from PIL import Image, ImageDraw

SIZE, SS = 64, 4
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "Media")
W = (255, 255, 255, 255)


def canvas():
    img = Image.new("RGBA", (SIZE * SS, SIZE * SS), (255, 255, 255, 0))
    return img, ImageDraw.Draw(img)


def s(v):
    return int(v * SS)


def save(img, name):
    img.resize((SIZE, SIZE), Image.LANCZOS).save(os.path.join(OUT, name))
    print("wrote", name)


def quests():
    img, d = canvas()
    for i, y in enumerate((18, 32, 46)):
        d.ellipse((s(10), s(y - 4), s(18), s(y + 4)), fill=W)
        d.rounded_rectangle((s(24), s(y - 3), s(54), s(y + 3)), radius=s(3), fill=W)
    save(img, "nav_quests.tga")


def chains():
    img, d = canvas()
    # two rounded links, one rising left to right, overlapping in the middle
    d.rounded_rectangle((s(6), s(26), s(36), s(46)), radius=s(10), outline=W, width=s(5))
    d.rounded_rectangle((s(28), s(18), s(58), s(38)), radius=s(10), outline=W, width=s(5))
    save(img, "nav_chains.tga")


def shield():
    img, d = canvas()
    outline = [(32, 6), (54, 14), (52, 36), (44, 49), (32, 58), (20, 49), (12, 36), (10, 14)]
    d.polygon([(s(x), s(y)) for x, y in outline], fill=W)
    # a cut-out band so it reads as a crest
    inner = [(32, 14), (46, 19), (45, 34), (32, 49), (32, 14)]
    d.polygon([(s(x), s(y)) for x, y in inner], fill=(255, 255, 255, 110))
    save(img, "nav_class.tga")


def zones():
    img, d = canvas()
    # a folded map (three panels) along the bottom, a pin standing on it
    d.polygon([(s(x), s(y)) for x, y in [(6, 40), (22, 34), (22, 58), (6, 62)]], fill=(255, 255, 255, 150))
    d.polygon([(s(x), s(y)) for x, y in [(22, 34), (42, 40), (42, 62), (22, 58)]], fill=(255, 255, 255, 210))
    d.polygon([(s(x), s(y)) for x, y in [(42, 40), (58, 34), (58, 58), (42, 62)]], fill=(255, 255, 255, 150))
    # the pin: a disc with a point below, a hole in the middle
    d.ellipse((s(19), s(4), s(45), s(30)), fill=W)
    d.polygon([(s(21), s(22)), (s(43), s(22)), (s(32), s(46))], fill=W)
    d.ellipse((s(27), s(12), s(37), s(22)), fill=(255, 255, 255, 0))
    save(img, "nav_zones.tga")


def search():
    img, d = canvas()
    d.ellipse((s(8), s(8), s(40), s(40)), outline=W, width=s(6))
    d.line((s(36), s(36), s(55), s(55)), fill=W, width=s(8))
    d.ellipse((s(51), s(51), s(59), s(59)), fill=W)
    save(img, "nav_search.tga")


def dungeons():
    img, d = canvas()
    # a stone arch: the outer gateway, its dark opening, and the portcullis bars inside
    d.rectangle((s(8), s(26), s(56), s(58)), fill=W)
    d.ellipse((s(8), s(4), s(56), s(48)), fill=W)
    clear = (255, 255, 255, 0)
    d.rectangle((s(18), s(28), s(46), s(58)), fill=clear)
    d.ellipse((s(18), s(14), s(46), s(42)), fill=clear)
    for x in (25, 32, 39):
        d.rectangle((s(x - 1.5), s(18 if x == 32 else 20), s(x + 1.5), s(52)), fill=(255, 255, 255, 190))
    d.rectangle((s(18), s(34), s(46), s(37)), fill=(255, 255, 255, 190))
    d.rectangle((s(4), s(56), s(60), s(61)), fill=W)
    save(img, "nav_dungeons.tga")


def home():
    img, d = canvas()
    clear = (255, 255, 255, 0)
    # a roof (a wide triangle), the walls under it and a door cut out of them
    d.polygon([(s(32), s(6)), (s(60), s(30)), (s(4), s(30))], fill=W)
    d.rectangle((s(12), s(28), s(52), s(58)), fill=W)
    d.rectangle((s(26), s(40), s(38), s(58)), fill=clear)
    # a chimney
    d.rectangle((s(44), s(10), s(51), s(24)), fill=W)
    save(img, "nav_home.tga")


def plan():
    img, d = canvas()
    # three stops joined by a winding route: a start, a bend and a flag-like end
    pts = [(14, 48), (28, 20), (44, 40), (52, 14)]
    d.line([(s(x), s(y)) for x, y in pts], fill=(255, 255, 255, 190), width=s(5), joint="curve")
    for x, y in pts[:3]:
        d.ellipse((s(x - 7), s(y - 7), s(x + 7), s(y + 7)), fill=W)
    d.polygon([(s(50), s(6)), (s(60), s(10)), (s(50), s(16))], fill=W)
    d.rectangle((s(49), s(6), s(51), s(26)), fill=W)
    save(img, "nav_plan.tga")


def round_square():
    """The new interface's rounded surfaces: Theme.lua's T.Round cuts this into nine pieces (corners 8 px)."""
    n, rad = 32, 8
    big = 8
    img = Image.new("RGBA", (n * big, n * big), (255, 255, 255, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle((0, 0, n * big - 1, n * big - 1), radius=rad * big, fill=W)
    small = img.resize((n, n), Image.LANCZOS)
    # white everywhere, only the alpha shapes it (no dark fringe where the corners fade out)
    alpha = small.getchannel("A")
    white = Image.new("L", small.size, 255)
    Image.merge("RGBA", (white, white, white, alpha)).save(os.path.join(OUT, "round.tga"))
    print("wrote round.tga")
    # the ring: the same outline, one pixel wide
    ring = Image.new("RGBA", (n * big, n * big), (255, 255, 255, 0))
    ImageDraw.Draw(ring).rounded_rectangle((0, 0, n * big - 1, n * big - 1), radius=rad * big, outline=W, width=big)
    rs = ring.resize((n, n), Image.LANCZOS)
    Image.merge("RGBA", (white, white, white, rs.getchannel("A"))).save(os.path.join(OUT, "round_ring.tga"))
    print("wrote round_ring.tga")


def disc():
    """A filled circle: route stop badges, the player's dot, the flowing lights."""
    img, d = canvas()
    d.ellipse((s(2), s(2), s(62), s(62)), fill=W)
    save(img, "disc.tga")


def ring():
    """A circle outline round a stop badge."""
    img, d = canvas()
    d.ellipse((s(3), s(3), s(61), s(61)), outline=W, width=s(5))
    save(img, "ring.tga")


# --- service icons for the "Where?" quick bar (svc_*.tga) ----------------------------------------

def poly(d, pts, fill=W):
    d.polygon([(s(x), s(y)) for x, y in pts], fill=fill)


def svc(name, draw):
    img, d = canvas()
    draw(d)
    save(img, "svc_%s.tga" % name)


def repair(d):  # hammer over an anvil
    poly(d, [(8, 40), (56, 40), (50, 48), (40, 48), (44, 56), (20, 56), (24, 48), (14, 48)])
    d.line((s(20), s(32), s(44), s(8)), fill=W, width=s(6))
    d.rounded_rectangle((s(36), s(4), s(56), s(16)), radius=s(2), fill=W)


def inn(d):  # a bed
    d.rounded_rectangle((s(6), s(30), s(58), s(44)), radius=s(3), fill=W)
    d.rounded_rectangle((s(8), s(20), s(24), s(30)), radius=s(4), fill=W)
    d.rectangle((s(6), s(16), s(11), s(54)), fill=W)
    d.rectangle((s(53), s(36), s(58), s(54)), fill=W)


def flight(d):  # two wings
    poly(d, [(32, 34), (4, 18), (10, 30), (6, 34), (14, 40), (12, 46), (28, 44)])
    poly(d, [(32, 34), (60, 18), (54, 30), (58, 34), (50, 40), (52, 46), (36, 44)])
    d.ellipse((s(27), s(30), s(37), s(46)), fill=W)


def book(d):  # an open book (professions)
    poly(d, [(31, 14), (6, 10), (6, 50), (31, 54)])
    poly(d, [(33, 14), (58, 10), (58, 50), (33, 54)])


def food(d):  # a mug
    d.rounded_rectangle((s(10), s(14), s(42), s(56)), radius=s(5), fill=W)
    d.rounded_rectangle((s(38), s(22), s(56), s(46)), radius=s(9), outline=W, width=s(5))
    d.rectangle((s(16), s(20), s(36), s(26)), fill=(255, 255, 255, 110))


def mail(d):  # an envelope
    d.rounded_rectangle((s(6), s(14), s(58), s(50)), radius=s(4), fill=W)
    d.line((s(8), s(17), s(32), s(36), s(56), s(17)), fill=(0, 0, 0, 0), width=s(5))


def more(d):  # three dots
    for x in (14, 32, 50):
        d.ellipse((s(x - 6), s(26), s(x + 6), s(38)), fill=W)


def bank(d):  # a coin
    d.ellipse((s(8), s(8), s(56), s(56)), fill=W)
    d.ellipse((s(18), s(18), s(46), s(46)), outline=(0, 0, 0, 0), width=s(4))


def auction(d):  # a gavel
    d.line((s(14), s(50), s(38), s(26)), fill=W, width=s(6))
    poly(d, [(30, 10), (48, 28), (40, 36), (22, 18)])
    d.rounded_rectangle((s(8), s(52), s(36), s(58)), radius=s(2), fill=W)


def stable(d):  # a horseshoe
    d.arc((s(10), s(8), s(54), s(52)), 140, 400, fill=W, width=s(9))


def reagent(d):  # a flask
    poly(d, [(26, 8), (38, 8), (38, 24), (54, 52), (50, 58), (14, 58), (10, 52), (26, 24)])


def trade(d):  # a crate
    d.rectangle((s(8), s(16), s(56), s(54)), fill=W)
    d.line((s(8), s(16), s(56), s(54)), fill=(0, 0, 0, 0), width=s(4))
    d.line((s(56), s(16), s(8), s(54)), fill=(0, 0, 0, 0), width=s(4))


def weapon(d):  # a sword
    poly(d, [(32, 4), (38, 12), (36, 40), (28, 40), (26, 12)])
    d.rectangle((s(18), s(40), s(46), s(45)), fill=W)
    d.rectangle((s(29), s(45), s(35), s(56)), fill=W)
    d.ellipse((s(27), s(55), s(37), s(61)), fill=W)


def armor(d):  # a breastplate
    poly(d, [(12, 10), (24, 6), (32, 12), (40, 6), (52, 10), (54, 30), (46, 56), (18, 56), (10, 30)])


def ammo(d):  # an arrow
    d.line((s(10), s(54), s(48), s(16)), fill=W, width=s(5))
    poly(d, [(56, 8), (40, 14), (50, 24)])
    poly(d, [(10, 54), (8, 42), (14, 46)])
    poly(d, [(10, 54), (22, 56), (18, 50)])


def general(d):  # a bag
    d.rounded_rectangle((s(10), s(22), s(54), s(58)), radius=s(10), fill=W)
    d.arc((s(20), s(8), s(44), s(32)), 180, 360, fill=W, width=s(5))


def spirit(d):  # an ankh
    d.ellipse((s(20), s(4), s(44), s(30)), outline=W, width=s(6))
    d.rectangle((s(29), s(28), s(35), s(60)), fill=W)
    d.rectangle((s(16), s(32), s(48), s(38)), fill=W)


def weaponmaster(d):  # crossed swords
    for flip in (False, True):
        a = (14, 50, 46, 14) if not flip else (50, 50, 18, 14)
        d.line((s(a[0]), s(a[1]), s(a[2]), s(a[3])), fill=W, width=s(5))
    d.rectangle((s(12), s(44), s(24), s(48)), fill=W)
    d.rectangle((s(40), s(44), s(52), s(48)), fill=W)


def riding(d):  # a saddle-ish horse head
    poly(d, [(20, 58), (22, 34), (16, 26), (24, 10), (34, 6), (50, 18), (54, 28), (46, 30), (40, 24), (38, 40), (44, 58)])


SERVICES = {
    "repair": repair, "inn": inn, "flight": flight, "book": book, "food": food, "mail": mail,
    "more": more, "bank": bank, "auction": auction, "stable": stable, "reagent": reagent,
    "trade": trade, "weapon": weapon, "armor": armor, "ammo": ammo, "general": general,
    "spirit": spirit, "weaponmaster": weaponmaster, "riding": riding,
}


def quest_mark():
    """The nameplate badge: a filled circle with an exclamation mark cut out (tinted in game)."""
    img, d = canvas()
    d.ellipse((s(2), s(2), s(62), s(62)), fill=W)
    clear = (0, 0, 0, 0)
    d.rounded_rectangle((s(27), s(12), s(37), s(40)), radius=s(4), fill=clear)
    d.ellipse((s(27), s(44), s(37), s(54)), fill=clear)
    save(img, "quest_mark.tga")


def objective_icons():
    """What an objective asks for (map areas and nameplates; white, tinted in game):
    obj_slay crossed swords, obj_loot a bag, obj_use a hand, obj_talk a speech bubble."""
    clear = (0, 0, 0, 0)
    # crossed swords: a wide blade with a point, a guard across it, grip and pommel
    img, d = canvas()
    for flip in (False, True):
        def P(x, y):
            return (64 - x if flip else x, y)
        def L(a, b, w):
            d.line([tuple(s(v) for v in P(*a)), tuple(s(v) for v in P(*b))], fill=W, width=s(w))
        poly(d, [P(4, 4), P(16, 7), P(43, 34), P(34, 43), P(7, 16)])  # blade with its point
        L((31, 49), (49, 31), 7)  # guard
        L((44, 44), (54, 54), 7)  # grip
        x, y = P(57, 57)
        d.ellipse((s(x - 5.5), s(y - 5.5), s(x + 5.5), s(y + 5.5)), fill=W)  # pommel
    save(img, "obj_slay.tga")
    # a round bag, its neck tied with a cord, the top flaring out
    img, d = canvas()
    d.ellipse((s(8), s(24), s(56), s(62)), fill=W)
    poly(d, [(22, 28), (42, 28), (38, 18), (26, 18)])
    poly(d, [(16, 6), (48, 6), (40, 16), (24, 16)])
    d.rectangle((s(18), s(16), s(46), s(20)), fill=clear)  # the cord
    save(img, "obj_loot.tga")
    # an open hand (use, interact)
    img, d = canvas()
    d.rounded_rectangle((s(14), s(30), s(50), s(62)), radius=s(10), fill=W)  # palm
    for x, top in ((15, 14), (24, 6), (33, 4), (42, 9)):
        d.rounded_rectangle((s(x), s(top), s(x + 7), s(38)), radius=s(3.5), fill=W)  # fingers
    d.line((s(14), s(44), s(4), s(30)), fill=W, width=s(8))  # thumb
    d.ellipse((s(0), s(25), s(9), s(34)), fill=W)
    save(img, "obj_use.tga")
    # a speech bubble with three dots
    img, d = canvas()
    d.rounded_rectangle((s(4), s(8), s(60), s(46)), radius=s(14), fill=W)
    poly(d, [(14, 42), (28, 44), (10, 58)])
    for x in (18, 32, 46):
        d.ellipse((s(x - 4), s(23), s(x + 4), s(31)), fill=clear)
    save(img, "obj_talk.tga")


def quest_marks():
    """The world map's quest marks, as the game draws its own: "!" (a quest to take) and "?" (to
    hand in, or in progress), in Inter SemiBold (SIL OFL, shipped). mark_<k>.tga is the white glyph
    (tinted in game: yellow, grey), mark_<k>_edge.tga the same glyph with a thick stroke, drawn dark
    under it as the outline."""
    from PIL import ImageFont
    font_path = os.path.join(OUT, "Fonts", "Inter-SemiBold.ttf")
    big = SIZE * SS
    for key, ch in (("excl", "!"), ("query", "?")):
        for edge in (False, True):
            img = Image.new("RGBA", (big, big), (255, 255, 255, 0))
            d = ImageDraw.Draw(img)
            font = ImageFont.truetype(font_path, int(big * 0.78))
            stroke = int(big * 0.07) if edge else 0
            box = d.textbbox((0, 0), ch, font=font, stroke_width=stroke)
            w, h = box[2] - box[0], box[3] - box[1]
            d.text(((big - w) / 2 - box[0], (big - h) / 2 - box[1]), ch, font=font, fill=W,
                   stroke_width=stroke, stroke_fill=W)
            save(img, "mark_%s%s.tga" % (key, "_edge" if edge else ""))


def corpse():
    """The corpse marker: a tombstone with a cross cut out (tinted in game)."""
    img, d = canvas()
    d.rounded_rectangle((s(14), s(6), s(50), s(56)), radius=s(17), fill=W)
    d.rectangle((s(14), s(30), s(50), s(56)), fill=W)
    d.rounded_rectangle((s(8), s(52), s(56), s(60)), radius=s(3), fill=W)  # the ground
    clear = (0, 0, 0, 0)
    d.rectangle((s(29), s(16), s(35), s(44)), fill=clear)
    d.rectangle((s(22), s(23), s(42), s(29)), fill=clear)
    save(img, "corpse.tga")


def speaker():
    """The quest card's voice button: a speaker with two sound waves (tinted in game)."""
    img, d = canvas()
    d.rounded_rectangle((s(6), s(23), s(18), s(41)), radius=s(2), fill=W)
    poly(d, [(18, 23), (32, 11), (32, 53), (18, 41)])
    for r, w in ((12, 4), (22, 4)):
        d.arc((s(32 - r), s(32 - r), s(32 + r), s(32 + r)), start=-50, end=50, fill=W, width=s(w))
    save(img, "speaker.tga")


def area_textures():
    """The map's objective areas, 256x256, white (tinted in game):
      area_soft.tga  a soft fill: clear in the middle, rising towards the edge, fading out past it
      area_ring.tga  a thin anti-aliased circle
      area_dash.tga  a thin dotted circle (other quests' areas)"""
    import math
    N = 256
    big = N * SS
    # soft fill, computed per pixel at the final size
    img = Image.new("RGBA", (N, N), (255, 255, 255, 0))
    px = img.load()
    c = (N - 1) / 2
    R = N / 2 - 2
    for y in range(N):
        for x in range(N):
            r = math.hypot(x - c, y - c) / R
            if r <= 1:
                a = 0.10 + 0.55 * (r ** 3)          # faint centre, brighter towards the edge
            elif r <= 1.04:
                a = 0.65 * (1 - (r - 1) / 0.04)    # a soft falloff just past it
            else:
                a = 0
            px[x, y] = (255, 255, 255, int(255 * max(0, min(1, a))))
    img.save(os.path.join(OUT, "area_soft.tga"))
    print("wrote area_soft.tga")
    # thin ring
    img = Image.new("RGBA", (big, big), (255, 255, 255, 0))
    d = ImageDraw.Draw(img)
    w = 3 * SS
    d.ellipse((w, w, big - w, big - w), outline=W, width=w)
    img.resize((N, N), Image.LANCZOS).save(os.path.join(OUT, "area_ring.tga"))
    print("wrote area_ring.tga")
    # dotted ring
    img = Image.new("RGBA", (big, big), (255, 255, 255, 0))
    d = ImageDraw.Draw(img)
    cc, rr, dot = big / 2, big / 2 - 4 * SS, 2.6 * SS
    n = 48
    for k in range(n):
        t = 2 * math.pi * k / n
        x, y = cc + rr * math.cos(t), cc + rr * math.sin(t)
        d.ellipse((x - dot, y - dot, x + dot, y + dot), fill=W)
    img.resize((N, N), Image.LANCZOS).save(os.path.join(OUT, "area_dash.tga"))
    print("wrote area_dash.tga")


def logo():
    """The addon's own icon (the AddOns list, ## IconTexture): in colour, not tinted by the game.
    A dark rounded tile with a family tree in the accent gradient: one quest above, two below."""
    big = SIZE * SS
    img = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle((s(2), s(2), s(62), s(62)), radius=s(14), fill=(16, 19, 26, 255), outline=(52, 60, 74, 255), width=s(2))
    # the tree in white on a mask, painted with a teal -> violet gradient
    mask = Image.new("L", (big, big), 0)
    m = ImageDraw.Draw(mask)
    w = s(4)
    m.line((s(32), s(24), s(32), s(32)), fill=255, width=w)        # stem
    m.line((s(18), s(32), s(46), s(32)), fill=255, width=w)        # bar
    m.line((s(18), s(32), s(18), s(40)), fill=255, width=w)        # drops
    m.line((s(46), s(32), s(46), s(40)), fill=255, width=w)
    m.rounded_rectangle((s(22), s(10), s(42), s(24)), radius=s(4), fill=255)   # the quest
    m.rounded_rectangle((s(8), s(40), s(28), s(54)), radius=s(4), fill=255)    # its follow-ups
    m.rounded_rectangle((s(36), s(40), s(56), s(54)), radius=s(4), fill=255)
    grad = Image.new("RGBA", (big, big))
    gp = grad.load()
    teal, violet = (61, 214, 198), (139, 124, 246)
    for y in range(big):
        for x in range(big):
            t = (x + y) / (2 * big)
            gp[x, y] = tuple(int(teal[i] + (violet[i] - teal[i]) * t) for i in range(3)) + (255,)
    img.paste(grad, (0, 0), mask)
    img.resize((SIZE, SIZE), Image.LANCZOS).save(os.path.join(OUT, "icon.tga"))
    print("wrote icon.tga")


def lock(opened):
    """The current quest window's lock: a padlock, closed or with its shackle swung open."""
    img, d = canvas()
    clear = (255, 255, 255, 0)
    # the body: a rounded block with a keyhole
    d.rounded_rectangle((s(14), s(28), s(50), s(58)), radius=s(6), fill=W)
    d.ellipse((s(28), s(36), s(36), s(44)), fill=clear)
    d.rectangle((s(30), s(42), s(34), s(50)), fill=clear)
    # the shackle: an arch standing on the body, lifted and swung right when open
    if opened:
        d.arc((s(30), s(4), s(54), s(30)), start=180, end=360, fill=W, width=s(5))
        d.rectangle((s(49), s(16), s(54), s(24)), fill=W)
        d.rectangle((s(30), s(16), s(35), s(28)), fill=W)
    else:
        d.arc((s(20), s(8), s(44), s(34)), start=180, end=360, fill=W, width=s(5))
        d.rectangle((s(20), s(20), s(25), s(28)), fill=W)
        d.rectangle((s(39), s(20), s(44), s(28)), fill=W)
    save(img, "lock_open.tga" if opened else "lock.tga")


def ozgurx():
    """The author's mark shared by every OzgurX addon (Brand.lua): in colour, not tinted.
    A dark disc, a teal -> violet rim, and "OX" drawn as a ring and two strokes in violet."""
    big = SIZE * SS
    img = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.ellipse((s(1), s(1), s(63), s(63)), fill=(16, 19, 26, 255))
    grad = Image.new("RGBA", (big, big))
    gd = ImageDraw.Draw(grad)
    a, b = (61, 214, 198), (139, 124, 246)
    for x in range(big):
        t = x / (big - 1)
        gd.line((x, 0, x, big), fill=tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3)) + (255,))
    mask = Image.new("L", (big, big), 0)
    m = ImageDraw.Draw(mask)
    m.ellipse((s(1), s(1), s(63), s(63)), outline=255, width=s(4))
    m.ellipse((s(10), s(21), s(32), s(43)), outline=255, width=s(5))  # O
    m.line((s(36), s(22), s(54), s(42)), fill=255, width=s(5))        # X
    m.line((s(54), s(22), s(36), s(42)), fill=255, width=s(5))
    img.paste(grad, (0, 0), mask)
    save(img, "ozgurx.tga")


def gather_ore():
    """A faceted ore chunk on the maps (Gather.lua): black outline, faces in greys so the kind's tint
    in game gives light and shade, a white glint."""
    img, d = canvas()
    outline = [(10, 40), (18, 16), (36, 8), (54, 20), (58, 42), (42, 58), (20, 56)]
    d.polygon([(s(x), s(y)) for x, y in outline], fill=(0, 0, 0, 255))
    d.line([(s(x), s(y)) for x, y in outline + [outline[0]]], fill=(0, 0, 0, 255), width=s(6), joint="curve")
    face = lambda pts, g: d.polygon([(s(x), s(y)) for x, y in pts], fill=(g, g, g, 255))
    face([(14, 39), (20, 19), (34, 13), (33, 33)], 255)          # lit top-left face
    face([(34, 13), (51, 22), (54, 40), (33, 33)], 205)          # right face
    face([(14, 39), (33, 33), (40, 54), (21, 52)], 170)          # lower-left face
    face([(33, 33), (54, 40), (40, 54)], 120)                    # shadow face
    d.polygon([(s(22), s(22)), (s(27), s(19)), (s(25), s(27))], fill=(255, 255, 255, 255))  # glint
    save(img, "gather_ore.tga")


def gather_herb():
    """A sprig of two leaves on the maps (Gather.lua): black outline, grey veins, tinted in game."""
    img, d = canvas()
    leaves = [
        [(32, 58), (14, 44), (10, 22), (26, 10), (34, 30)],   # left leaf
        [(32, 58), (40, 30), (52, 12), (58, 32), (48, 50)],   # right leaf
    ]
    for pts in leaves:
        d.polygon([(s(x), s(y)) for x, y in pts], fill=(0, 0, 0, 255))
        d.line([(s(x), s(y)) for x, y in pts + [pts[0]]], fill=(0, 0, 0, 255), width=s(6), joint="curve")
    d.polygon([(s(x), s(y)) for x, y in [(31, 54), (16, 42), (13, 23), (25, 14), (32, 31)]], fill=(255, 255, 255, 255))
    d.polygon([(s(x), s(y)) for x, y in [(33, 54), (42, 31), (51, 16), (55, 32), (46, 48)]], fill=(215, 215, 215, 255))
    d.line([(s(31), s(52)), (s(22), s(24))], fill=(120, 120, 120, 255), width=s(2))
    d.line([(s(33), s(52)), (s(50), s(22))], fill=(110, 110, 110, 255), width=s(2))
    d.line([(s(32), s(58)), (s(32), s(62))], fill=(0, 0, 0, 255), width=s(5))   # stem
    save(img, "gather_herb.tga")


def gear():
    """The settings gear: eight rounded teeth around a ring with a round hole."""
    import math
    img, d = canvas()
    clear = (255, 255, 255, 0)
    c, r_out, r_in, r_hole = 32, 29, 21, 9
    teeth = 8
    pts = []
    for i in range(teeth * 4):
        a = math.pi * 2 * i / (teeth * 4) - math.pi / 2
        # each tooth: two points out, two points in
        r = r_out if (i % 4) in (1, 2) else r_in
        pts.append((s(c + r * math.cos(a)), s(c + r * math.sin(a))))
    d.polygon(pts, fill=W)
    d.ellipse((s(c - 22), s(c - 22), s(c + 22), s(c + 22)), fill=W)
    d.ellipse((s(c - r_hole), s(c - r_hole), s(c + r_hole), s(c + r_hole)), fill=clear)
    save(img, "gear.tga")


def gather_glow():
    """A soft round glow behind a gathering mark (white, tinted in game)."""
    big = SIZE * SS
    img = Image.new("RGBA", (big, big), (255, 255, 255, 0))
    px = img.load()
    c = big / 2
    for y in range(big):
        for x in range(big):
            r = ((x - c) ** 2 + (y - c) ** 2) ** 0.5 / c
            if r < 1:
                px[x, y] = (255, 255, 255, int(255 * (1 - r) ** 2))
    save(img, "gather_glow.tga")


def step_icons():
    """The Steps window's small glyphs (white, tinted in game): skip, map pin, tick, the fold chevrons,
    the cross of "not in your route" and the double chevron of the level pace."""
    img, d = canvas()
    poly(d, [(12, 12), (42, 32), (12, 52)])
    d.rectangle((s(44), s(12), s(52), s(52)), fill=W)
    save(img, "step_skip.tga")

    img, d = canvas()
    d.ellipse((s(14), s(6), s(50), s(42)), fill=W)
    poly(d, [(17, 32), (47, 32), (32, 58)])
    d.ellipse((s(25), s(17), s(39), s(31)), fill=(0, 0, 0, 0))
    save(img, "step_pin.tga")

    img, d = canvas()
    d.line([(s(10), s(34)), (s(26), s(48)), (s(54), s(16))], fill=W, width=s(8), joint="curve")
    save(img, "step_check.tga")

    img, d = canvas()
    d.line([(s(14), s(24)), (s(32), s(42)), (s(50), s(24))], fill=W, width=s(7), joint="curve")
    save(img, "step_chev.tga")

    img, d = canvas()
    d.line([(s(24), s(14)), (s(42), s(32)), (s(24), s(50))], fill=W, width=s(7), joint="curve")
    save(img, "step_chev_r.tga")

    img, d = canvas()
    d.line([(s(14), s(14)), (s(50), s(50))], fill=W, width=s(7))
    d.line([(s(50), s(14)), (s(14), s(50))], fill=W, width=s(7))
    save(img, "step_cross.tga")

    img, d = canvas()
    for y in (26, 44):
        d.line([(s(14), s(y + 6)), (s(32), s(y - 12)), (s(50), s(y + 6))], fill=W, width=s(7), joint="curve")
    save(img, "step_up.tga")


def route_marks():
    """The route line's marks (white, tinted in game; drawn pointing up, the way the line runs, like
    arrow.tga): a four-pointed sparkle, a left and a right footprint, a chevron and a diamond bead."""
    import math
    img, d = canvas()
    pts = []
    for i in range(8):
        a = i * math.pi / 4 - math.pi / 2
        r = 30 if i % 2 == 0 else 7
        pts.append((32 + r * math.cos(a), 32 + r * math.sin(a)))
    poly(d, pts)
    d.ellipse((s(27), s(27), s(37), s(37)), fill=W)
    save(img, "route_sparkle.tga")

    for side, name in ((1, "route_foot_l.tga"), (-1, "route_foot_r.tga")):
        img, d = canvas()
        def x(v):  # a right foot is the left one mirrored
            return v if side == 1 else 64 - v
        # the sole, wider at the toes, leaning to the inside; the heel apart below it
        d.ellipse(sorted_box(x(24), 4, x(48), 32), fill=W)   # the ball and toes, to the inside
        d.ellipse(sorted_box(x(19), 18, x(39), 42), fill=W)  # the arch, to the outside
        d.ellipse(sorted_box(x(20), 42, x(36), 60), fill=W)  # the heel
        save(img, name)

    img, d = canvas()
    d.line([(s(10), s(44)), (s(32), s(16)), (s(54), s(44))], fill=W, width=s(11), joint="curve")
    save(img, "route_chev.tga")

    img, d = canvas()
    poly(d, [(32, 4), (52, 32), (32, 60), (12, 32)])
    save(img, "route_diamond.tga")


def sorted_box(x0, y0, x1, y1):
    return (s(min(x0, x1)), s(y0), s(max(x0, x1)), s(y1))


if __name__ == "__main__":
    import sys
    os.makedirs(OUT, exist_ok=True)
    if "--route-marks" in sys.argv:  # only the route line's marks
        route_marks()
        sys.exit(0)
    route_marks()
    step_icons()
    gather_ore()
    gather_herb()
    gather_glow()
    gear()
    logo()
    ozgurx()
    quest_mark()
    objective_icons()
    quest_marks()
    corpse()
    area_textures()
    speaker()
    lock(False)
    lock(True)
    quests()
    chains()
    shield()
    zones()
    search()
    dungeons()
    home()
    plan()
    round_square()
    disc()
    ring()
    for name, draw in SERVICES.items():
        svc(name, draw)
