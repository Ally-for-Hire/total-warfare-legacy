"""Writes bench/fields.txt, the ground evenwar.lua fights on, from the walking graphs the mod saves of every map it is
played on (data/tw_bases/ways, sv_ways_path.lua).

    python dev/tools/bench/fields.py <garrysmod/data/tw_bases/ways> [map ...]

Of each map, the 64 x 64 cells of 224 u with the most ground in reach of each other. A cell is three characters: height
in steps of 16 u, then nine bits: the eight neighbours a man can go to, and whether a vehicle fits. "..." is a wall:
no graph node, so also water and drops, and ground with no way back out of it.
"""
import collections, concurrent.futures, os, sys

N, CELL = 64, 224
MAPS = ("gm_construct gm_bigcity_improved gm_goldencity_day gm_marsh gm_guadalcanal gm_desertdriving gm_tankmania "
        "rp_southside zombiesurvival_mojave").split()
CODE = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
AROUND = [(1, 0), (0, 1), (-1, 0), (0, -1), (1, 1), (-1, 1), (-1, -1), (1, -1)]  # evenwar.lua reads them in this order


def mutual(ways):
    """The largest set of cells each of which can reach every other. ways: cell -> the cells it leads to."""
    back = collections.defaultdict(set)
    for a, to in ways.items():
        for b in to:
            back[b].add(a)
    def reach(start, links):
        seen, todo = {start}, [start]
        for a in todo:
            for b in links.get(a, ()):
                if b in ways and b not in seen:
                    seen.add(b)
                    todo.append(b)
        return seen
    left, best = set(ways), set()
    while len(left) > len(best):
        start = min(left)
        both = reach(start, ways) & reach(start, back)
        best = max(best, both, key=len)
        left -= both
    return best


def field(path):
    with open(path) as f:
        rows = [line.split() for line in f.read().splitlines()[1:]]
    nodes = [tuple(map(int, row[:3])) for row in rows]
    links = [[int(to) - 1 for to in row[3::2]] for row in rows]
    seen, main = set(), []
    for start in range(len(nodes)):  # the largest piece in reach of itself
        if start not in seen:
            piece = [start]
            seen.add(start)
            for a in piece:
                for b in links[a]:
                    if b not in seen:
                        seen.add(b)
                        piece.append(b)
            main = max(main, piece, key=len)
    cell = {n: (nodes[n][0] // CELL, nodes[n][1] // CELL) for n in main}
    held = collections.defaultdict(list)
    for n, c in cell.items():
        held[c].append(nodes[n])
    xs, ys = [c[0] for c in held], [c[1] for c in held]
    ox, oy = max(((x, y) for x in range(min(xs), max(min(xs), max(xs) - N + 1) + 1, 4)
                  for y in range(min(ys), max(min(ys), max(ys) - N + 1) + 1, 4)),
                 key=lambda o: sum(o[0] <= x < o[0] + N and o[1] <= y < o[1] + N for x, y in held))
    ways = {c: set() for c in held if ox <= c[0] < ox + N and oy <= c[1] < oy + N}
    for n, c in cell.items():
        if c in ways:
            ways[c].update(cell[to] for to in links[n] if to in cell and (cell[to][0] - c[0], cell[to][1] - c[1]) in AROUND)
    foot = mutual(ways)
    wide = {c for c in foot if len({p[:2] for p in held[c]}) == 4}  # all four columns of the cell stand free
    track = mutual({c: ways[c] & wide for c in wide})
    low, out = min(p[2] for c in foot for p in held[c]), []
    for y in range(oy, oy + N):
        line = ""
        for x in range(ox, ox + N):
            c = (x, y)
            bits = sum(1 << i for i, (dx, dy) in enumerate(AROUND) if (x + dx, y + dy) in foot & ways.get(c, set()))
            bits += (c in track) << 8
            line += CODE[min(63, (min(p[2] for p in held[c]) - low) // 16)] + CODE[bits >> 6] + CODE[bits & 63] if c in foot else "..."
        out.append(line)
    return out


if __name__ == "__main__":
    names = sys.argv[2:] or MAPS
    with concurrent.futures.ProcessPoolExecutor(4) as pool:
        fields = list(pool.map(field, [os.path.join(sys.argv[1], name + ".txt") for name in names]))
    with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "fields.txt"), "w", newline="\n") as f:
        for name, rows in zip(names, fields):
            f.write(name + "\n" + "\n".join(rows) + "\n")
            cells = [row[i:i + 3] for row in rows for i in range(0, len(row), 3)]
            print(name, sum(c != "..." for c in cells), "cells of 4096,", sum(c[1] in "EFGH" for c in cells), "for vehicles")
