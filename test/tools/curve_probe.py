#!/usr/bin/env python3
"""Our supervision limits against a SUBSET-076 sequence's workbook (B174).

    curve_probe.py <sequence .scn> [set] [options]
    curve_probe.py --breadth <sequence .scn>... [options]

Reads the workbook of the sequence (the cells of `Train (main)`, `Track`,
`Brake parameters (lambda)`, the `track G(...)` gradient line, the
`curves` block number `set`, 1 by default) and the national values of
its packet 3 (the first one of the file, `--nv N` the N-th, `--nv 0`
the one that fits the workbook best), runs
obj/evc_curve_probe at the speeds of the curve rows (every 5 km/h and the
initial speed) and prints, per speed and limit (Indication, Permitted,
Warning, SBI, EBI; metres from the max safe front end to the target):
the workbook, ours with the train's brake percentage (F2), ours minus
the workbook, and the B175 margin, ours at F2 minus ours at the tool's
emergency brake percentage (F3): the part of the difference that is the
tool's lambda_o = 100 (A.3.7.1, decided B175).

The workbook's train has the speed accuracy of SUBSET-041 when the
compensation is not inhibited (Q_NVINHSMICPERM 0: the tool's Subset_sci,
V_delta0 = S41_speed_inacc(V_est)); the probe's odometer reports the
same (vura=f41) unless `--vura 0` (the runner's bench: V_max = V_est).
`--with "kv=0:0.96 kt=1.0"` gives keys of evc_curve_probe by hand (they
win over the workbook's).

`--breadth` runs every curves block of every sequence given and prints, per limit, the median
and the extremes of ours minus the workbook over all their rows (with
the margin taken off: `--raw` keeps it), nearer negative; `--lines FILE`
writes the per-sequence lines there, then the blocks within 2 m in
every row, the others by family (their workbook), ours nearer the target
first, and the refusals counted by reason. A Gamma set takes the
sequence's sheet "Brake parameters (gamma)" as the SUBSET-076 runner
reads and installs it (evc_curve_probe gamma=, S076_Bench.Build_Gamma:
one reading of the sheet's layout), M_NVAVADH of the packet 3 and the
nominal rotating mass (Train (main)!D19 when RotatingMassEnter, which
Build_Gamma leaves out); it has no B175 margin. Refused with the reason:
a set whose gamma sheet is not the sequence's (the runner's Gamma_Other),
a brake inhibition area (Track!Brake_inhibition), a train that
accelerates (Train (main)!D22: the probe runs at a constant speed), the
tool's LoA/MRSP target at 0 km/h (B192). `--only gamma|lambda` keeps the
sets of one train. `--odo` gives the train the workbook's confidence
interval (Train (main)!D9 m + D10 % of the distance from the relocation
balise Track!F2, its location accuracy G2, the consist in front of the
engine F17 - D16) and compares the estimated front end's limits, as the
tool's are. The rows under the release speed of an EOA are not compared
(our status there is the release speed monitoring's).
"""
import os
import re
import statistics
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
PROBE = os.path.join(ROOT, "obj", "evc_curve_probe")
LIMITS = ["I", "P", "W", "SBI", "EBI"]
COLUMNS = {"I": "Indication", "P": "Permitted", "W": "Warning", "SBI": "SBI-", "EBI": "EBI"}


WITH = []
ONLY = []   # --only gamma|lambda: the breadth over the sets of one train
ODO = []    # --odo: the workbook's confidence interval (Train (main)!D9, D10, Track!G2)


class Refused(Exception):
    pass


def read(path):
    cells, grad, sets, packets, adh = {}, None, [], [], None
    cur_packet, workbook = None, ""
    for line in open(path, encoding="utf-8"):
        s = line.strip()
        w = s.split()
        if s.startswith("workbook "):
            # B192: a file can hold several workbooks (3131030_24a, _24b):
            # each curves block takes the cells of its own
            cells, grad, adh = {}, None, None
            workbook = s[9:]
        elif s.startswith("cell "):
            key, _, val = s[5:].partition(" ")
            m = re.match(r"(.*![A-Z]+[0-9]+)$", key)
            if not m:   # sheet names hold spaces: split at the cell ref
                # (or a named cell, Train (main)!RotatingMassEnter)
                m2 = re.match(r"(.*?![A-Za-z_][A-Za-z0-9_]*) (.*)$", s[5:])
                key, val = (m2.group(1), m2.group(2)) if m2 else (key, val)
            cells[key] = val
        elif s.startswith("track Max. Acceleration under reduced adhesion"):
            # B192: one reduced adhesion area, its A_max (the tool's
            # A_NVMAXREDADH of the train)
            pts = [p.split(":") for p in w if ":" in p]
            if len(pts) >= 2 and pts[0][1] != "end":
                adh = (pts[0][0], pts[1][0], pts[0][1])
        elif s.startswith("track G(") and "compensated" not in s:
            grad = [p.split(":") for p in w[2:]]
        elif s.startswith("curves "):
            sets.append({"sheet": s[7:], "limits": {}, "rows": [], "cols": None,
                         "cells": cells, "grad": grad, "adh": adh,
                         "workbook": workbook})
        elif s.startswith("curve-columns") and sets:
            sets[-1]["cols"] = w[1:]
        elif s.startswith("curve ") and sets:
            sets[-1]["rows"].append([None if x == "-" else float(x) for x in w[1:]])
        elif s.startswith("limit ") and sets:
            sets[-1]["limits"][w[1]] = w[2]
        elif s.startswith("var ") and len(w) >= 5:
            name, val = w[1], "".join(w[3:-1]) if w[-1] in ("b", "d") else w[3]
            num = int(val, 2) if w[-1] == "b" else int(val) if val.lstrip("-").isdigit() else 0
            if name == "NID_PACKET":
                cur_packet = [] if num == 3 else None
                if cur_packet is not None:
                    packets.append(cur_packet)
            elif cur_packet is not None:
                cur_packet.append((name, num))
    return cells, grad, sets, packets


def national(fields):
    """The probe's keys from packet 3 (resolutions of 7.5.1)."""
    f = dict(fields)
    args = ["ebcl=%d" % f.get("M_NVEBCL", 9),
            "inhsmic=%d" % f.get("Q_NVINHSMICPERM", 0),
            "gui=%d" % f.get("Q_NVGUIPERM", 0),
            "sbtsm=%d" % f.get("Q_NVSBTSMPERM", 1)]
    if not f.get("Q_NVKINT", 0):
        # A.3.2: the default integrated correction factors
        return args + ["kv=0:0.7", "kr=0:0.9", "kt=1.1"]
    sets, kr, kt, last_v, kind = {}, [], 1.0, None, 0
    for name, num in fields:
        if name == "Q_NVKVINTSET":
            kind = num
            sets.setdefault(kind, [])
        elif name == "V_NVKVINT":
            last_v = num * 5
        elif name == "M_NVKVINT" and last_v is not None:
            sets.setdefault(kind, []).append("%d:%.2f" % (last_v, num * 0.02))
            last_v = None
        elif name == "L_NVKRINT":
            kr.append(num * 25)
        elif name == "M_NVKRINT" and kr and isinstance(kr[-1], int):
            kr[-1] = "%d:%.2f" % (kr[-1], num * 0.05)
        elif name == "M_NVKTINT":
            kt = num * 0.05
    if 0 in sets:
        args.append("kv=" + ",".join(sets[0]))
    if 1 in sets:
        args.append("kvp=" + ",".join(sets[1]))
    if kr:
        args.append("kr=" + ",".join(str(x) for x in kr))
    return args + ["kt=%.2f" % kt]


def setup(path, set_no=1, nv=1, vura="f41"):
    cells, grad, sets, packets = read(path)
    if set_no > len(sets):
        raise Refused("no curves block %d" % set_no)
    cs = sets[set_no - 1]
    gamma = "gamma" in cs["sheet"].lower()
    c = lambda k, d=None: cs["cells"].get(k, d)
    if gamma and c("Track!Brake_inhibition", "0") == "1":
        raise Refused("a brake inhibition area (Track!Brake_inhibition 1):"
                      " the tool's combination 2 in it, the probe has no"
                      " inhibition area")
    grad = cs["grad"]
    if float(c("Train (main)!D22", "0") or 0) != 0:
        raise Refused("the workbook's train accelerates (A_est %s m/s2): the probe runs at a constant speed"
                      % c("Train (main)!D22"))
    pos = c("Train (main)!D23", "")
    pos = "pp" if pos.startswith("Passenger") else "fg" if pos.endswith("G") else "fp"
    target_speed = float(c("Track!B2", "0") or 0)
    cols = cs["cols"] or []
    sbd = [i for i, col in enumerate(cols) if col.startswith(("SBD", "SBI1"))]
    if target_speed == 0 and sbd and not any(
            r[i] is not None for r in cs["rows"] for i in sbd if i < len(r)):
        # B192: the tool's target type LoA/MRSP at 0 km/h, not EoA/SvL:
        # no SBD nor SBI1 (vba-sv30-tool 3790), the EBD anchored at
        # dV_ebi(0) (EBD 0 m at 7.5 km/h), T_bs never reduced (3684:
        # LoA_MRSP and V_t2bs >= 0), no release speed (3752)
        raise Refused("the workbook's target is the tool's LoA/MRSP at 0 km/h,"
                      " not the EOA of the sequence (B192: T_bs not reduced,"
                      " no SBI1, no release speed)")
    initial = int(float(c("Track!B4", "0") or 0))
    if gamma:
        # the sequence's gamma sheet as the runner reads and installs it
        # (evc_curve_probe gamma=: S076_Sequences.Read, S076_Bench.Build_Gamma)
        args = ["gamma=%s:%d" % (os.path.abspath(path), set_no)]
        if initial > 200:
            args.append("vmax=%d" % initial)
        if c("Train (main)!RotatingMassEnter") == "1":
            # 3.13.4.3.2 b): the nominal rotating mass Train (main)!D19,
            # which S076_Bench.Build_Gamma leaves out
            args.append("mrot=%d" % round(float(c("Train (main)!D19", "0") or 0)))
    else:
        args = ["lambda=" + c("Brake parameters (lambda)!F2", "100"), "pos=" + pos]
    args = args[:1] + ["length=" + c("Train (main)!D18", "400")] + args[1:]
    args += ["tco=" + c("Train (main)!D4", "0"),
             "target=" + c("Track!B3", "2000"), "ci=0"]
    odo = [float(c(k, "0") or 0) for k in ("Train (main)!D9", "Train (main)!D10", "Track!G2")]
    # the consist in front of the engine: its maximum (F17) beyond its
    # nominal length (D16) is the tool's too
    front = float(c("Train (main)!F17", "0") or 0) - float(c("Train (main)!D16", "0") or 0)
    odo[2] += max(0.0, front)
    if ODO and any(odo):
        # --odo: the tool's confidence interval (Train (main)!D9 m + D10 %
        # of the distance run since the relocation balise Track!F2, plus
        # its location accuracy G2 and the front consist's F17 - D16); its
        # limits are then those of the estimated front end
        if c("Track!F3") not in (None, "", "0") and c("Track!F3") != c("Track!F2"):
            raise Refused("--odo: several relocation balises (Track!F3)")
        args.append("odo=%g:%g:%s" % (odo[0] + odo[2], odo[1], c("Track!F2", "0") or "0"))
    release = "0"
    if target_speed > 0:
        args.append("loa=%d" % target_speed)
    else:
        release = c("Track!E2", "0")
        if float(release or 0) == 0 and re.match(r"[0-9.]+$", cs["limits"].get("Release-speed", "-")):
            release = cs["limits"]["Release-speed"]   # calculated on-board
        args += ["svl=" + c("Track!E1", "0"), "release=" + release]
    if grad:
        args.append("grad=" + ",".join("%s:%s" % (a, b) for a, b in grad if b != "end"))
    if cs["adh"]:
        args += ["adhesion=%s:%s" % cs["adh"][:2], "redadh=" + cs["adh"][2]]
    if packets:
        args += national(packets[min(nv, len(packets)) - 1])
        if gamma:
            # 3.13.6.2.1.4: the weighting of the wet rail factor
            avadh = dict(packets[min(nv, len(packets)) - 1]).get("M_NVAVADH", 0)
            args.append("avadh=%.2f" % (avadh * 0.05))
    inhibit = "inhsmic=1" in args
    args.append("vura=" + ("0" if inhibit else vura))
    args += WITH   # --with: the probe's keys given by hand win
    args.append("ceiling=%d" % initial)
    idx = {}
    for lim in LIMITS:
        for i, col in enumerate(cols):
            if col.startswith(COLUMNS[lim]):
                idx[lim] = i
                break
    rows = {int(r[0]): r for r in cs["rows"] if r and r[0] is not None and r[0] == int(r[0])}
    # under the release speed of an EOA our status is that of the release
    # speed monitoring, not the workbook's curves: not compared
    floor = float(release) if target_speed == 0 else 0.0
    speeds = sorted(v for v in rows if v > floor and (v % 5 == 0 or v == initial)
                    and v <= initial and rows[v][idx.get("P", 0)] is not None)
    # the B175 margin is the lambda train's alone: none for a gamma train
    lambda_eb = None if gamma else c("Brake parameters (lambda)!F3", "100")
    return args, rows, idx, speeds, lambda_eb, cs["sheet"]


def run_probe(args, speeds):
    run = subprocess.run([PROBE] + args + ["speeds=" + ",".join(map(str, speeds))],
                         capture_output=True, text=True)
    if run.returncode == 3:   # evc_curve_probe's refusal of a gamma set
        raise Refused(run.stderr.strip().replace("refused: ", "", 1))
    run.check_returncode()
    out = run.stdout
    res = {}
    # with odo= the estimated front end's distances (after the "|")
    first = 7 if any(a.startswith("odo=") for a in args) else 1
    for line in out.splitlines():
        if line.startswith("#"):
            continue
        w = line.split()
        res[int(w[0])] = [int(x) for x in w[first:first + 5]]
    return res


def compare(path, set_no=1, nv=1, vura="f41"):
    """nv 0: every packet 3 of the file in turn, the one whose rows sit
    nearest the workbook's (the median of the rest) kept: the workbook
    does not carry its national values"""
    if nv == 0:
        best, seen = None, set()
        for n in range(1, max(1, len(read(path)[3])) + 1):
            args = setup(path, set_no, n, vura)[0]
            if tuple(args) in seen:
                continue
            seen.add(tuple(args))
            res = compare(path, set_no, n, vura)
            rest = [abs(d - m) for _, _, _, _, d, m in res[2]]
            score = statistics.median(rest) if rest else 1e9
            if best is None or score < best[0]:
                best = (score, res)
        return best[1]
    args, rows, idx, speeds, lambda_eb, sheet = setup(path, set_no, nv, vura)
    ours = run_probe(args, speeds)
    eb = ours if lambda_eb is None else run_probe(
        [a for a in args if not a.startswith("lambda=")] + ["lambda=" + lambda_eb], speeds)
    table = []
    # a limit at the origin of the workbook is its "everywhere" (V = MRSP)
    origin = float([a for a in args if a.startswith("target=")][0][7:])
    for v in speeds:
        for k, lim in enumerate(LIMITS):
            wb = rows[v][idx[lim]] if lim in idx else None
            o, o_eb = ours[v][k], eb[v][k]
            if wb is None or wb >= origin or o < 0 or o_eb < 0:
                continue
            table.append((v, lim, wb, o, o - wb, o - o_eb))
    return args, sheet, table


def show(path, set_no, nv, vura):
    args, sheet, table = compare(path, set_no, nv, vura)
    print("# %s, %s; probe: %s" % (os.path.basename(path), sheet, " ".join(args)))
    print("# V_kmh limit workbook ours ours-workbook B175-margin rest  (m, max safe front end to the target; nearer negative)")
    for v, lim, wb, o, d, m in table:
        print("%3d %-3s %8.1f %6d %7.1f %6d %7.1f" % (v, lim, wb, o, d, m, d - m))


def breadth(paths, nv, vura, raw, lines_file):
    per = {lim: [] for lim in LIMITS}
    out = open(lines_file, "w") if lines_file else None
    blocks, refused = [], {}
    for p, set_no in [(p, k) for p in paths
                      for k in range(1, max(1, len(read(p)[2])) + 1)]:
        # every curves block of the file (B192), the second as name/2
        name = os.path.basename(p)[:-4] + ("/%d" % set_no if set_no > 1 else "")
        sets = read(p)[2]
        if ONLY and sets and (("gamma" in sets[set_no - 1]["sheet"].lower())
                              != (ONLY[0] == "gamma")):
            continue
        try:
            _, _, table = compare(p, set_no, nv, vura)
        except Refused as e:
            print("# %s: refused, %s" % (name, e), file=sys.stderr)
            refused[str(e)] = refused.get(str(e), 0) + 1
            continue
        except (subprocess.CalledProcessError, KeyError, ValueError) as e:
            print("# %s: not probed, %s" % (name, e), file=sys.stderr)
            refused["not probed"] = refused.get("not probed", 0) + 1
            continue
        rests = []
        for v, lim, wb, o, d, m in table:
            rest = d if raw else d - m
            per[lim].append((rest, name, v))
            rests.append((rest, v, lim))
            if out:
                out.write("%s %d %s %.1f %d %.1f %d\n" % (name, v, lim, wb, o, d, m))
        if rests:
            blocks.append((name, sets[set_no - 1]["workbook"], min(rests), max(rests)))
        else:
            print("# %s: no row compared" % name, file=sys.stderr)
            refused["no row compared"] = refused.get("no row compared", 0) + 1
    print("| limit | rows | median | nearest | furthest |")
    print("|---|---|---|---|---|")
    for lim in LIMITS:
        xs = sorted(per[lim])
        if not xs:
            continue
        med = statistics.median(x[0] for x in xs)
        lo, hi = xs[0], xs[-1]
        print("| %s | %d | %.1f | %.1f (%s, %d) | %.1f (%s, %d) |"
              % (lim, len(xs), med, lo[0], lo[1], lo[2], hi[0], hi[1], hi[2]))
    summary(blocks, refused)


def summary(blocks, refused):
    """The blocks within 2 m in every row, the others by family (their
    workbook), the nearer ones (a row of ours nearer the target by more
    than 2 m) first, and the refusals by reason"""
    within = [b for b in blocks if b[2][0] >= -2 and b[3][0] <= 2]
    print("# blocks: %d probed, %d within 2 m in every row, %d refused"
          % (len(blocks), len(within), sum(refused.values())))
    for why, n in sorted(refused.items(), key=lambda x: -x[1]):
        print("#   refused %d: %s" % (n, why))
    for side, test, key in (("nearer", lambda b: b[2][0] < -2, lambda b: b[2][0]),
                            ("further", lambda b: b[2][0] >= -2 and b[3][0] > 2,
                             lambda b: -b[3][0])):
        fams = {}
        for b in blocks:
            if test(b):
                fams.setdefault(b[1], []).append(b)
        print("# %s: %d blocks, %d families" % (side, sum(map(len, fams.values())), len(fams)))
        for wb, bs in sorted(fams.items(), key=lambda f: min(key(b) for b in f[1])):
            lo = min((b[2] for b in bs))
            hi = max((b[3] for b in bs))
            print("#   %s: %s; nearest %.1f (%d km/h %s), furthest %.1f (%d km/h %s)"
                  % (wb, " ".join(b[0] for b in bs), lo[0], lo[1], lo[2], hi[0], hi[1], hi[2]))


def main():
    argv = sys.argv[1:]
    opts = {"--nv": "1", "--vura": "f41", "--lines": None, "--with": "", "--only": ""}
    pos, raw, mode = [], False, "show"
    i = 0
    while i < len(argv):
        a = argv[i]
        if a in opts:
            opts[a] = argv[i + 1]
            i += 2
            continue
        if a == "--raw":
            raw = True
        elif a == "--breadth":
            mode = "breadth"
        elif a == "--odo":
            pass
        else:
            pos.append(a)
        i += 1
    WITH.extend(opts["--with"].split())
    if opts["--only"]:
        ONLY.append(opts["--only"])
    if "--odo" in argv:
        ODO.append(True)
    if not pos:
        print(__doc__)
        return 2
    try:
        if mode == "breadth":
            breadth(pos, int(opts["--nv"]), opts["--vura"], raw, opts["--lines"])
        else:
            show(pos[0], int(pos[1]) if len(pos) > 1 else 1, int(opts["--nv"]), opts["--vura"])
    except Refused as e:
        print("curve_probe: refused: %s" % e)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
