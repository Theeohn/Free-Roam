#!/usr/bin/env python3
"""Free Roam ground-ride seat audit (1.3.2).

Exports the silhouettes of a follower mod's own walk art, each frame drawn the
way its renderer draws it on Free Roam's 128 px probe canvas (tile top-left at
56,96; tile bottom row 112, centre column 64), runs Free Roam's own
F.rideSeat (lib/flight.lua, through tests/seat_audit.lua under LuaJIT) on
every one, and checks the seats:

  touching   the rider's lower edge is inside the body under it (no gap)
  on it      most of the rider's columns have body under them
  shift      never more than F.RIDE_SHIFT_PX sideways
  behind     seated behind (coming toward you), its lower edge is hidden all
             the way across

  python3 tools/seat_audit.py [--woh <Vivid Worlds release folder>]
      [--vwog <Vivid Worlds: OG release folder>] [--pmdc <PMDCollab sprite folder>]
      [--rider <a player sheet: Emerald Lens's gen3/<game>/walk.png>]
      [--png out.png] [--keys 093,006]

--woh / --vwog: the mods' unpacked release zips (assets/atlas/*): every
HG/SS (true size, 18-frame) sheet in each, and the PMD walk sheets Vivid
Worlds ships. HG/SS art is checked on its standing frame and on both walk
frames, the rider moved with the body's own shift as the ride draws it.
--pmdc: PMDCollab SpriteCollab sheets (<dex>-Walk-Anim.png and
<dex>-AnimData.xml, e.g. 0093-...), placed the way Vivid Worlds places its
PMD art: a stand-in for the Explorers of Sky art Vivid Worlds 2.2.0 imports
for Gen I-IV, which isn't in its download.
"""
import json, os, statistics, subprocess, sys, tempfile
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
MOD = os.path.dirname(HERE)
FEET, CX, TILE_X, TILE_Y = 112, 64, 56, 96

class Atlas:
    def __init__(self, root, family):
        self.root = root
        self.idx = json.load(open(os.path.join(root, 'assets/atlas', family + '.json')))
        self.files = {}
        for d, files in self.idx['dirs'].items():
            for name, e in files.items():
                self.files[d + '/' + name] = e
        self.shards = {}
    def keys(self, d):
        return sorted(k[len(d) + 1:-len('-normal.png')] for k in self.files
                      if k.startswith(d + '/') and k.endswith('-normal.png'))
    def sheet(self, path):
        e = self.files.get(path)
        if not e: return None
        s, x, y, w, h = e[:5]
        if s not in self.shards:
            self.shards[s] = Image.open(os.path.join(self.root, self.idx['shards'][s]['file'])).convert('L')
        return self.shards[s].crop((x, y, x + w, y + h)).point(lambda v: 255 if v else 0)

def blank(): return Image.new('L', (128, 128))

# ---- HG/SS (true size, 18 frames; right = left mirrored; stand on its tile's
# bottom, centred, lowered by its feet pad: the fewest empty rows under the
# art over all 18 frames, as both mods' ActorRenderer.feetPadFor)
HGSS_FRAMES = {'down': (0, 3, 4), 'up': (1, 5, 6), 'left': (2, 7, 8), 'right': (2, 7, 8)}
def feet_pad(sh, fh):
    best = None
    for f in range(18):
        bb = sh.crop((0, f * fh, sh.size[0], (f + 1) * fh)).getbbox()
        if bb:
            pad = fh - bb[3]
            best = pad if best is None else min(best, pad)
    return best or 0
def hgss_probes(atlas, key):
    sh = atlas.sheet('assets/wilds_generated/true_size18/hgss/%s-normal.png' % key)
    if sh is None: return {}
    w, h = sh.size; fh = h // 18
    pad = feet_pad(sh, fh)
    out = {}
    for facing, idx in HGSS_FRAMES.items():
        frames = []
        for i in idx:   # stand (beat 0), walkA (beat 1), walkB (beat 2)
            f = sh.crop((0, i * fh, w, (i + 1) * fh))
            if facing == 'right': f = f.transpose(Image.FLIP_LEFT_RIGHT)
            c = blank(); c.paste(f, (TILE_X + 8 - w // 2, FEET - fh + pad), f)
            frames.append(c)
        out[facing] = frames
    return out

# ---- PMD (Vivid Worlds' bake: rows down, right, up, left; ground point on the feet line)
PMD_ROW = {'down': 0, 'right': 1, 'up': 2, 'left': 3}
def frame_at(durs, clock):
    t = clock % sum(durs)
    for i, d in enumerate(durs):
        if t < d: return i
        t -= d
    return 0
def pmd_probes(atlas, index, key, samples=4):
    e = index.get(key, {}).get('walk')
    sh = atlas.sheet('assets/pmd/walk/%s-normal.png' % key)
    if not e or sh is None: return {}
    cw, ch, ax, ay, foot, durs = e['cw'], e['ch'], e['ax'], e['ay'], e['foot'], e['durations']
    def cell(col, row): return sh.crop((col * cw, row * ch, (col + 1) * cw, (row + 1) * ch))
    def rowfoot(row):
        bs = []
        for col, d in enumerate(durs):
            bb = cell(col, row).getbbox()
            if bb: bs += [bb[3]] * d
        return statistics.median(bs) if bs else None
    groundY = 15 - max(1, foot - ay)
    out = {}
    for facing, row in PMD_ROW.items():
        rf = rowfoot(row)
        lift = max(0, (rf - ay) - max(1, foot - ay)) if rf is not None else 0
        frames = []
        for col in range(len(durs)):     # every frame of its walk: the rider follows each
            f = cell(col, row)
            c = blank()
            c.paste(f, (int(TILE_X + 8 - ax + 0.5), int(TILE_Y + groundY - ay - lift + 0.5)), f)
            frames.append(c)
        out[facing] = frames
    return out

# ---- PMDCollab sheets (raw: 8 direction rows, frame centre = ground point),
# placed as Vivid Worlds places its baked PMD art
PMDC_ROW = {'down': 0, 'right': 2, 'up': 4, 'left': 6}
def pmdc_probes(folder, dex, samples=4):
    import xml.etree.ElementTree as ET
    png = os.path.join(folder, '%s-Walk-Anim.png' % dex); xml = os.path.join(folder, '%s-AnimData.xml' % dex)
    if not (os.path.exists(png) and os.path.exists(xml)): return {}
    im = Image.open(png).convert('RGBA').split()[3].point(lambda v: 255 if v else 0)
    fw = fh = None; durs = []
    for a in ET.parse(xml).getroot().iter('Anim'):
        if a.findtext('Name') == 'Walk':
            if a.findtext('CopyOf'): return {}
            fw, fh = int(a.findtext('FrameWidth')), int(a.findtext('FrameHeight'))
            durs = [int(d.text) for d in a.iter('Duration')]
    if not fw or not durs: return {}
    ax, ay = fw / 2, fh / 2
    def cell(col, row): return im.crop((col * fw, row * fh, (col + 1) * fw, (row + 1) * fh))
    def rowfoot(row):
        bs = []
        for col, d in enumerate(durs):
            bb = cell(col, row).getbbox()
            if bb: bs += [bb[3]] * d
        return statistics.median(bs) if bs else None
    foot = rowfoot(0)
    if foot is None: return {}
    groundY = 15 - max(1, foot - ay)
    out = {}
    for facing, row in PMDC_ROW.items():
        if (row + 1) * fh > im.size[1]: row = 0
        rf = rowfoot(row)
        lift = max(0, (rf - ay) - max(1, foot - ay)) if rf is not None else 0
        frames = []
        for col in range(len(durs)):
            f = cell(col, row)
            c = blank(); c.paste(f, (int(TILE_X + 8 - ax + 0.5), int(TILE_Y + groundY - ay - lift + 0.5)), f)
            frames.append(c)
        out[facing] = frames
    return out

# ---- a rider: a player-sprite sheet's standing frames (down, up, left;
# right = left mirrored), feet on the frame's bottom row -- Emerald Lens's
# walk.png (Gen 3: 16 or 32 x 32 frames), or none for the usual player
RIDER_FRAME = {'down': 0, 'up': 1, 'left': 2, 'right': 2}
def rider_frames(path, fh=32):
    if not path: return None
    im = Image.open(path).convert('RGBA').split()[3].point(lambda v: 255 if v else 0)
    w = im.size[0]
    out = {}
    for facing, i in RIDER_FRAME.items():
        f = im.crop((0, i * fh, w, (i + 1) * fh))
        if facing == 'right': f = f.transpose(Image.FLIP_LEFT_RIGHT)
        out[facing] = (f, w, fh)
    return out

def rle(img):
    px = img.load(); W, H = img.size; lines = []
    for y in range(H):
        runs, x = [], 0
        while x < W:
            if px[x, y]:
                x0 = x
                while x < W and px[x, y]: x += 1
                runs.append('%d-%d' % (x0, x - 1))
            else: x += 1
        if runs: lines.append('%d %s' % (y, ' '.join(runs)))
    return lines

def run_lua(probes, gen=3, rider=None):
    with tempfile.NamedTemporaryFile('w', delete=False, suffix='.txt') as f:
        for facing, (img, w, fh) in (rider or {}).items():
            f.write('R %s %d %d\n' % (facing, w, fh)); f.write('\n'.join(rle(img)) + '\n')
        for (style, key, facing), frames in probes.items():
            g = 1 if style.endswith(':vwog') else gen
            f.write('P %s %s %s %d %d\n' % (style, key, facing, len(frames), g))
            for img in frames:
                f.write('F\n'); f.write('\n'.join(rle(img)) + '\n')
        name = f.name
    out = subprocess.run(['luajit', os.path.join(MOD, 'tests', 'seat_audit.lua'), MOD, name, str(gen)],
                         capture_output=True, text=True)
    os.unlink(name)
    if out.returncode != 0: sys.exit(out.stdout + out.stderr)
    res = {}
    for line in out.stdout.splitlines():
        p = line.split()
        if p and p[0] == 'M':
            res.setdefault('_rider', {})[p[1]] = dict(h=int(p[2]), x0=int(p[3]), x1=int(p[4]), pad=int(p[5]))
        if p and p[0] == 'S':
            res[(p[1], p[2], p[3])] = dict(lift=int(float(p[4])), seatH=float(p[5]), dx=int(float(p[6])),
                                           topC=float(p[7]), behind=p[8] == 'true', beats={})
        elif p and p[0] == 'B' and (p[1], p[2], p[3]) in res:
            res[(p[1], p[2], p[3])]['beats'][int(p[4])] = (int(p[5]), int(p[6]))   # lift, bob
        elif p and p[0] == 'C' and (p[1], p[2], p[3]) in res:
            res[(p[1], p[2], p[3])].setdefault('cols', {})[int(p[4])] = (int(p[5]), int(p[6]))  # lift, dx
    return res

SINK, RIDER_W, RIDER_H = 5, 10, 22
def shifted(img, up):
    if not up: return img
    c = blank(); c.paste(img, (0, -up)); return c

def check_one(img, lift, dx, behind, frames_all=None, base_dx=None, rider_h=22, rx=(-5, 4)):
    px = img.load()
    bottomY = FEET - lift - SINK          # the first row of the rider that shows
    cols = range(CX + dx + rx[0], CX + dx + rx[1] + 1)
    RW = len(cols)
    body = [x for x in cols if any(px[x, y] for y in range(128))]
    bb = img.getbbox(); width = bb[2] - bb[0] if bb else 0
    problems = []
    if len(body) < RW * 0.6 and width >= RW * 0.6:
        problems.append('off its body (%d/%d columns)' % (len(body), RW))
    if abs(dx if base_dx is None else base_dx) > 8: problems.append('shifted %d px' % dx)
    if behind:
        for f in (frames_all or [img]):
            fp = f.load()
            gap = [x for x in cols if not fp[x, bottomY]]
            if gap:
                problems.append('behind: edge shows at %d columns' % len(gap)); break
        # its head over the body: the rider's top PEEK_MIN px above the body's top in its columns
        tops = sorted(min((y for y in range(128) if px[x, y]), default=999) for x in cols)
        tops = [t for t in tops if t != 999]
        top = tops[(len(tops) + 1) // 2 - 1] if tops else None
        if top is not None and FEET - lift - rider_h > top - 4:
            problems.append('behind: head hidden')
    else:
        inside = [x for x in body if any(px[x, y] for y in range(bottomY - 1, min(127, bottomY + 2)))]
        if len(inside) < len(body) * 0.5: problems.append('not touching (%d/%d)' % (len(inside), len(body)))
    return problems

def check(style, frames, seat, rider_h=22, rx=(-5, 4)):
    """the rider's visible lower edge, on the probe: what's under it -- on
    each walk frame of beat art (HG/SS), with the lift the ride draws it at"""
    if style == 'hgss':
        out = []
        for b, img in enumerate(frames):
            lift, bob = seat['beats'].get(b, (seat['lift'], 0))
            for p in check_one(shifted(img, bob), lift, seat['dx'], seat['behind'], rider_h=rider_h, rx=rx):
                out.append(('stand' if b == 0 else 'walk %d' % b) + ': ' + p)
        return sorted(set(out))
    out = []
    for c, img in enumerate(frames):     # each frame, the rider where the ride draws it on that frame
        lift, dx = seat.get('cols', {}).get(c, (seat['lift'], seat['dx']))
        for p in check_one(img, lift, dx, seat['behind'], base_dx=seat['dx'], rider_h=rider_h, rx=rx):
            out.append('frame %d: %s' % (c, p))
    return sorted(set(o.split(': ', 1)[1] for o in out)) and \
        ['%d/%d frames: %s' % (sum(1 for o in out if o.endswith(q)), len(frames), q)
         for q in sorted(set(o.split(': ', 1)[1] for o in out))]

def compose(img, seat, label):
    m = Image.new('RGBA', img.size, (0, 0, 0, 0)); m.paste((90, 190, 90, 255), mask=img)
    r = Image.new('RGBA', img.size, (0, 0, 0, 0)); d = ImageDraw.Draw(r)
    feet = FEET - seat['lift']; x0 = CX + seat['dx'] - 8
    d.ellipse((x0 + 4, feet - 26, x0 + 11, feet - 19), fill=(235, 60, 60, 255))
    d.rectangle((x0 + 3, feet - 19, x0 + 12, feet - 1), fill=(60, 90, 235, 255))
    r.paste((0, 0, 0, 0), (0, feet - SINK, 128, 128))
    out = Image.new('RGBA', img.size, (255, 255, 255, 255))
    ImageDraw.Draw(out).line((0, FEET, 128, FEET), fill=(190, 190, 190, 255))
    for layer in ((r, m) if seat['behind'] else (m, r)): out.alpha_composite(layer)
    out = out.crop((24, 48, 104, 120)).resize((160, 144), Image.NEAREST)
    ImageDraw.Draw(out).text((3, 2), label, fill=(0, 0, 0, 255))
    return out

def arg(name):
    return sys.argv[sys.argv.index(name) + 1] if name in sys.argv else None

def main():
    png, only = arg('--png'), (arg('--keys').split(',') if arg('--keys') else None)
    woh, vwog, pmdc = arg('--woh'), arg('--vwog'), arg('--pmdc')
    if not (woh or vwog or pmdc):
        woh = sys.argv[1] if len(sys.argv) > 1 and not sys.argv[1].startswith('--') else None
    probes = {}
    for root, tag in ((woh, 'hgss:woh'), (vwog, 'hgss:vwog')):
        if not root: continue
        hg = Atlas(root, 'hgss18')
        for key in (only or hg.keys('assets/wilds_generated/true_size18/hgss')):
            for facing, frames in hgss_probes(hg, key).items(): probes[(tag, key, facing)] = frames
    if woh:
        pm = Atlas(woh, 'pmd_walk')
        index = json.load(open(os.path.join(woh, 'assets/pmd/index.json')))['dex']
        for key in (only or pm.keys('assets/pmd/walk')):
            for facing, frames in pmd_probes(pm, index, key).items(): probes[('pmd:woh', key, facing)] = frames
    if pmdc:
        keys = only or sorted(f.split('-')[0] for f in os.listdir(pmdc) if f.endswith('-Walk-Anim.png'))
        for key in keys:
            key = key.zfill(4)
            for facing, frames in pmdc_probes(pmdc, key).items(): probes[('pmd:pmdc', key, facing)] = frames
    rider = rider_frames(arg('--rider'))
    res = run_lua(probes, rider=rider)
    rspec = res.pop('_rider', {})
    bad = 0; tiles = []
    for k, frames in sorted(probes.items()):
        seat = res.get(k)
        if not seat: continue
        gb = k[0].endswith(':vwog')
        R = rspec.get(k[2]) if rider else None
        if R:
            p = check(k[0].split(':')[0], frames, seat, R['h'], (R['x0'], R['x1']))
        else:
            p = check(k[0].split(':')[0], frames, seat, 16 if gb else 22, (-7, 6) if gb else (-5, 4))
        if p:
            bad += 1; print('%s %s %s: %s' % (k + ('; '.join(p),)))
        if png: tiles.append(compose(frames[0], seat, '%s %s %s' % k))
    print('%d seats audited, %d with problems' % (len(res), bad))
    if png and tiles:
        cols = 8; rows = (len(tiles) + cols - 1) // cols
        sheet = Image.new('RGB', (cols * 162, rows * 146), 'white')
        for i, t in enumerate(tiles): sheet.paste(t, ((i % cols) * 162, (i // cols) * 146))
        sheet.save(png)
    return 1 if bad else 0

if __name__ == '__main__':
    sys.exit(main())
