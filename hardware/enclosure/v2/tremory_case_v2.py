# TreMoRy enclosure v2 - parametric model for FreeCAD 1.1 (all sizes in mm).
# Run:  "C:\Program Files\FreeCAD 1.1\bin\python.exe" tremory_case_v2.py [output folder]
# Change a number in PART SIZES if your caliper says something else, then run it again.
#
# Main case: x = 0 at the USB end. w = 0 at the EN / buzzer / battery-switch side. z = 0 underneath.
import sys, os
FC = r"C:\Program Files\FreeCAD 1.1"
for p in (FC + r"\bin", FC + r"\lib", FC + r"\Mod", FC + r"\Mod\Part"):
    if p not in sys.path: sys.path.append(p)
import FreeCAD, Part, Mesh, MeshPart
V = FreeCAD.Vector

# ---------------- PART SIZES (estimated from photos: CHECK WITH A CALIPER) ----------------
PCB_L, PCB_W, PCB_T = 92.0, 60.0, 1.6
SOLDER = 4.0                 # free height under the PCB for solder joints
USB_W   = 32.3               # USB centre from the PCB edge nearest the buzzer
USB_H   = 14.2               # USB centre above the PCB top face
BTN_X, BTN_D = 9.0, 8.0      # EN/BOOT: from the USB-side PCB edge, and +/- from the USB centre
BUZ_X, BUZ_W = 67.9, 19.0    # buzzer centre from the same PCB corner
BAT_L, BAT_W, BAT_H = 70.0, 60.0, 20.0
SW_X, SW_W = 5.8, 10.3       # battery switch centre from the holder corner nearest the buzzer
MPU_L, MPU_H, MPU_T = 20.8, 16.0, 1.6   # GY-521: along the pins, across, thickness

# ---------------- MAIN CASE ----------------
T, FLOOR, LID = 2.4, 2.4, 2.5
IN_W, IN_H = 70.0, 32.0
W = IN_W + 2*T;  RIM = FLOOR + IN_H
EL_END = 99.5;   DIV = 2.0;  LEN = 185.0
PX, PW = 3.4, 5.8            # PCB corner position in the case
PZ = FLOOR + SOLDER;  PTOP = PZ + PCB_T
BX, BW = EL_END + DIV + 6.0, T + 3.0      # battery holder corner
BZ = RIM - 22.0              # battery shelf: keeps 22 mm for the holder, as in v1
OLX, OLW = 78.5, 52.5        # centre of the four OLED screws; the screen's pin edge faces the buzzer side (low w)
SCREWS = [(3.0, 3.0), (3.0, W-3.0), (EL_END+1, 3.0), (EL_END+1, W-3.0), (LEN-3.2, 3.2), (LEN-3.2, W-3.2)]
CAB_W = 16.0                 # sensor cable slot centre (USB end wall)
PRESS = [(9.0, 9.2), (9.0, 61.5), (36.0, 61.5), (90.0, 9.2)]   # lid posts that hold the PCB down

def box(x0, x1, w0, w1, z0, z1):          # w runs opposite to y, so the case is not mirrored
    return Part.makeBox(x1-x0, w1-w0, z1-z0, V(x0, W-w1, z0))
def cyl(x, w, r, z0, z1):  return Part.makeCylinder(r, z1-z0, V(x, W-w, z0))
def cone(x, w, r0, r1, z0, z1): return Part.makeCone(r0, r1, z1-z0, V(x, W-w, z0))
def rbox(x0, x1, w0, w1, z0, z1, r):      # rounded vertical corners
    b = box(x0, x1, w0, w1, z0, z1)
    e = [e for e in b.Edges if abs(e.Vertexes[0].Z-e.Vertexes[1].Z) > 1e-6]
    return b.makeFillet(r, e)
def flare(cx, cw, lx, lw, r, z0, z1, grow):   # opening that widens towards the top
    def wire(ex, z):
        f = [f for f in rbox(cx-lx/2-ex, cx+lx/2+ex, cw-lw/2-ex, cw+lw/2+ex, z, z+1, r+ex).Faces if abs(f.CenterOfMass.z-z) < 1e-6][0]
        return f.OuterWire
    return Part.makeLoft([wire(0, z0), wire(grow, z1)], True)
def add(a, *bs): return a.multiFuse(list(bs)) if bs else a
def text(s, x, w, z, size, depth):        # engraved, centred on (x, w), readable from above
    fs = []
    for ch in Part.makeWireString(s, "C:/Windows/Fonts/", "arialbd.ttf", size, 0):
        if ch: fs.append(Part.makeFace(ch, "Part::FaceMakerBullseye"))
    c = Part.makeCompound(fs); b = c.BoundBox
    c.translate(V(x-b.Center.x, W-w-b.Center.y, z-depth)); return c.extrude(V(0, 0, depth+1))

def main_base():
    s = rbox(0, LEN, 0, W, 0, RIM, 4.0)
    s = s.cut(box(T, EL_END, T, W-T, FLOOR, RIM+1)).cut(box(EL_END+DIV, LEN-T, T, W-T, FLOOR, RIM+1))
    a = [cyl(x, w, 2.6 if x < 50 or x > 150 else 2.9, FLOOR, RIM) for x, w in SCREWS]
    for x0, x1 in ((3.4, 20), (38, 52), (76, 93)):              # shelves under the long PCB edges
        a += [box(x0, x1, T-.1, PW+3.3, 1, PZ), box(x0, x1, PW+PCB_W-3.3, W-T+.1, 1, PZ)]
    a += [box(x0, x1, T-.1, PW, 1, PTOP+1) for x0, x1 in ((12, 20), (78, 90))]          # side stops
    a += [box(x0, x1, PW+62.7, W-T+.1, 1, PTOP+1) for x0, x1 in ((12, 20), (78, 90))]   # far side: fill the gap with a shim
    a += [box(T-.1, PX, w0, w1, 1, PTOP+1) for w0, w1 in ((20, 28), (50, 58))]          # USB-end stops
    a += [box(BX-6, LEN-T+.1, w-.8, w+.8, 1, BZ) for w in (14, 38, 60)]                 # battery shelf
    a += [box(x-.8, x+.8, T-.1, W-T+.1, 1, BZ) for x in (BX+4, BX+35, BX+64)]
    a += [box(BX-6.1, BX, w-1, w+1, 1, BZ+12) for w in (31, 46)]                        # battery stops
    a += [box(x-1, x+1, T-.1, BW, 1, BZ+12) for x in (BX+28, BX+58)]
    a += [box(x-1, x+1, BW+64.3, W-T+.1, 1, BZ+12) for x in (BX+28, BX+58)]
    a += [box(BX+72.7, LEN-T+.1, w-1, w+1, 1, BZ+12) for w in (25, 50)]
    for w0, w1, sl in ((-11, 1, 0), (W-1, W+11, 0)):                         # strap tabs
        a.append(rbox(57, 125, w0, w1, 0, 3.5, .9))
    s = add(s, *a)
    for sl in (-4.6, W+4.6): s = s.cut(rbox(64, 118, sl-2, sl+2, -1, 5, 1.9))
    for x, w in SCREWS: s = s.cut(cyl(x, w, .9, RIM-10, RIM+1))
    uw, uz = PW+USB_W, PTOP+USB_H
    u = Part.makeBox(6, 20, 11, V(-1, W-uw-10, uz-5.5))
    s = s.cut(u.makeFillet(3, [e for e in u.Edges if abs(e.Vertexes[0].X-e.Vertexes[1].X) > 1]))
    s = s.cut(box(-1, T+.05, CAB_W-2.5, CAB_W+2.5, RIM-8, RIM+1))       # sensor cable: open at the top
    for k in (-1, 1): s = s.cut(box(-1, T+1, CAB_W+k*3.6-.9, CAB_W+k*3.6+.9, RIM-13, RIM-9.4))   # cable-tie holes
    s = s.cut(box(EL_END-.1, EL_END+DIV+.1, 50, 64, RIM-14, RIM+1))    # battery wires: open at the top
    return s.removeSplitter()

def main_lid():
    z0, z1 = RIM, RIM+LID
    s = rbox(0, LEN, 0, W, z0, z1, 4.0)
    top = [e for e in s.Edges if abs(e.BoundBox.ZMin-z1) < 1e-6 and abs(e.BoundBox.ZMax-z1) < 1e-6]
    s = s.makeChamfer(.3, top)
    g, t, d = .3, 1.2, 2.3                                             # lip: gap, thickness, depth
    o, i = T+g, T+g+t
    lip = [box(7, EL_END-3.4, o, i, z0-d, z0+.1), box(EL_END+5.6, LEN-8, o, i, z0-d, z0+.1),
           box(7, EL_END-3.4, W-i, W-o, z0-d, z0+.1), box(EL_END+5.6, LEN-8, W-i, W-o, z0-d, z0+.1),
           box(o, i, 20, W-8, z0-d, z0+.1), box(LEN-i, LEN-o, 8, W-8, z0-d, z0+.1)]
    a = lip + [box(.3, T, CAB_W-2.2, CAB_W+2.2, z0-4.2, z0+.1)]        # tongue that closes the cable slot
    for x, w in PRESS: a += [cyl(x, w, 3.5, PTOP+1.0, z0+.1), cone(x, w, 3.5, 5.0, z0-4, z0+.05)]
    ol = [(OLX+dx, OLW+dw) for dx in (-15.2, 15.2) for dw in (-14.5, 14.5)]
    a += [cyl(x, w, 2.0, z0-2.3, z0+.1) for x, w in ol]
    s = add(s, *a)
    for x, w in ol: s = s.cut(cyl(x, w, .9, z0-3, z0+1.5))
    s = s.cut(flare(OLX, OLW-1.5, 31.0, 16.5, .5, z0-1, z1+.01, 1.2))
    s = s.cut(flare(BX+SW_X+.9, BW+SW_W+2.8, 22, 26, 5, z0-3, z0+.51, 0.01)).cut(flare(BX+SW_X+.9, BW+SW_W+2.8, 22, 26, 5, z0+.5, z1+.01, 2.0))
    for k in (-1, 1): s = s.cut(rbox(PX+BTN_X-4, PX+BTN_X+4, PW+USB_W+k*BTN_D-5, PW+USB_W+k*BTN_D+5, z0-1, z1+1, 3.4))
    for dx, dw in ((0, 0), (4, 0), (-4, 0), (2, 3.46), (-2, 3.46), (2, -3.46), (-2, -3.46)): s = s.cut(cyl(PX+BUZ_X+dx, PW+BUZ_W+dw, 1.0, z0-1, z1+1))
    for x, w in SCREWS: s = s.cut(cyl(x, w, 1.2, z0-1, z1+1)).cut(cyl(x, w, 2.1, z1-1.7, z1+1))
    for t_, x, w, h in (("EN", PX+BTN_X+9.5, PW+USB_W-BTN_D, 4), ("BOOT", PX+BTN_X+13.6, PW+USB_W+BTN_D, 4),
                        ("ON / OFF", 156, 12, 5), ("SWITCH OFF", 156, 23, 4.2), ("BEFORE USB", 156, 30, 4.2), ("TreMoRy", 156, 52, 9)):
        s = s.cut(text(t_, x, w, z1, h, .5))
    return s.removeSplitter()

# ---------------- SENSOR CASE: the GY-521 stands on its long edge, pins point at the cable exit ----------------
ST, SF = 2.2, 2.2
SIX, SIY, SIH = 32.0, 36.0, 18.0
SX, SY, SRIM = SIX+2*ST, SIY+2*ST, SF+SIH
MX = ST + 4.5                # component face of the board
CY = SY/2
SSC = [(3.2, 3.2), (3.2, SY-3.2), (SX-3.2, 3.2), (SX-3.2, SY-3.2)]
def b2(x0, x1, y0, y1, z0, z1): return Part.makeBox(x1-x0, y1-y0, z1-z0, V(x0, y0, z0))
def rb2(x0, x1, y0, y1, z0, z1, r):
    b = b2(x0, x1, y0, y1, z0, z1)
    return b.makeFillet(r, [e for e in b.Edges if abs(e.Vertexes[0].Z-e.Vertexes[1].Z) > 1e-6])
def c2(x, y, r, z0, z1): return Part.makeCylinder(r, z1-z0, V(x, y, z0))

def sensor_base():
    s = rb2(0, SX, 0, SY, 0, SRIM, 5).cut(b2(ST, SX-ST, ST, SY-ST, SF, SRIM+1))
    a = [c2(x, y, 2.9, SF-1, SRIM) for x, y in SSC]
    half = MPU_L/2 + .8
    for k in (-1, 1):
        def r(x0, x1, inner, h):
            y0, y1 = sorted((CY+k*inner, CY+k*(half+2.4))); return b2(x0, x1, y0, y1, 1, SF+h)
        a += [r(MX-2.2, MX-.15, MPU_L/2-.9, 13), r(MX+MPU_T+.15, MX+MPU_T+2.35, MPU_L/2-1.3, 11.5), r(MX-2.2, MX+MPU_T+2.35, half, 11.5)]
    for k in (-1, 1):                                                  # thin crush ribs: the board must not rattle
        y0, y1 = sorted((CY+k*(half-.6), CY+k*(half+.1))); a.append(b2(MX+MPU_T/2-.3, MX+MPU_T/2+.3, y0, y1, 1, SF+11.5))
        y0, y1 = sorted((CY+k*(MPU_L/2-.6), CY+k*(MPU_L/2-.1))); a.append(b2(MX+MPU_T-.05, MX+MPU_T+.3, y0, y1, 1, SF+10))
    for y0, y1, in ((-10, 1), (SY-1, SY+10)): a.append(rb2(SX/2-16, SX/2+16, y0, y1, 0, 3.5, .9))
    s = add(s, *a)
    for y in (-4.5, SY+4.5): s = s.cut(rb2(SX/2-13.5, SX/2+13.5, y-2.5, y+2.5, -1, 5, 1.5))
    for x, y in SSC: s = s.cut(c2(x, y, .9, SRIM-9, SRIM+1))
    for k in (-1, 1): s = s.cut(b2(SX-ST-1, SX+1, CY+k*5-.9, CY+k*5+.9, SRIM-11.8, SRIM-8.2))   # cable-tie holes
    return s.cut(b2(SX-ST-.05, SX+1, CY-4.5, CY+4.5, SRIM-6.6, SRIM+1)).removeSplitter()

def sensor_lid():
    z0, z1 = SRIM, SRIM+LID
    s = rb2(0, SX, 0, SY, z0, z1, 5)
    s = s.makeChamfer(.6, [e for e in s.Edges if abs(e.BoundBox.ZMin-z1) < 1e-6 and abs(e.BoundBox.ZMax-z1) < 1e-6])
    o, i, d = ST+.25, ST+1.45, 2.0
    a = [b2(7, SX-7, o, i, z0-d, z0+.1), b2(7, SX-7, SY-i, SY-o, z0-d, z0+.1), b2(o, i, 7, SY-7, z0-d, z0+.1)]
    a += [b2(SX-ST, SX-.3, CY-4.2, CY+4.2, z0-1.6, z0+.1)]             # tongue that closes the cable slot
    a += [b2(MX-1, MX+MPU_T+1, CY+k*7-2.5, CY+k*7+2.5, z0-1.4, z0+.1) for k in (-1, 1)]   # holds the board down (add foam)
    s = add(s, *a)
    for x, y in SSC: s = s.cut(c2(x, y, 1.2, z0-1, z1+1)).cut(c2(x, y, 2.2, z1-1.7, z1+1))
    return s.removeSplitter()

def shims():                 # 1, 1.5, 2, 3 mm spacers (two of each) for the gap beside the PCB
    r, y = [], 0
    for t in (1, 1.5, 2, 3):
        for k in (0, 1): r.append(b2(k*14, k*14+10, y, y+8, 0, t))
        y += 12
    return Part.makeCompound(r)

def parts(): return {"TreMoRy_Base_v2": main_base(), "TreMoRy_Lid_v2": main_lid(), "Sensor_Base_v2": sensor_base(), "Sensor_Lid_v2": sensor_lid(), "PCB_Shims_v2": shims()}

if __name__ == "__main__":
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.dirname(os.path.abspath(__file__))
    for n, s in parts().items():
        assert s.isValid() and (len(s.Solids) == 1 or 'Shims' in n), n + " is not one valid solid"
        s.exportStep(os.path.join(out, n + ".step"))
        p = s.copy()
        if "Lid" in n: p.rotate(V(0, 0, 0), V(1, 0, 0), 180)           # lids print top face down
        b = p.BoundBox; p.translate(V(-b.XMin, -b.YMin, -b.ZMin))
        m = MeshPart.meshFromShape(Shape=p, LinearDeflection=.05, AngularDeflection=.3)
        m.write(os.path.join(out, n + ".stl"))
        print(f"{n}: {b.XLength:.1f} x {b.YLength:.1f} x {b.ZLength:.1f} mm, {s.Volume/1000:.1f} cm3, watertight {m.isSolid()}, facets {m.CountFacets}")
