#!/usr/bin/env python3
# /// script
# requires-python = ">=3.10"
# dependencies = ["mutagen==1.48.1"]
# ///
"""music-audit — DRY RUN over music files on disk: what's wrong with the tags and layout, and what a
fixer WOULD change. It opens every file read-only and never writes, renames or moves anything.

  uv run scripts/music-audit.py /mnt/media/music/*          # uv installs mutagen for this run only
  # or, without uv:
  python3 -m venv /tmp/ma && /tmp/ma/bin/pip install mutagen==1.48.1
  /tmp/ma/bin/python scripts/music-audit.py /mnt/media/music/*

  Options:  --files   list every file under an album that has problems
            --json    machine-readable output instead of the report

Paths can be the library root or artist folders (the shell glob above). An "album" is one folder's
tracks that share an album tag. The in-cluster audit (kubernetes/apps/media/navidrome/audit.py) checks
the same things through Navidrome's API; this one reads the files, so it also sees layout and
hardlinks, which Navidrome can't.

Checked per album:
  missing tags      album artist, album, year, genre, MusicBrainz album id, track titles
  track numbering   missing, duplicate or skipped numbers, per disc
  mixed tags        tracks disagree on album artist or year (splits one album in two in Navidrome)
  cover art         none embedded and no cover/folder/front image in the folder
  layout            several albums' tracks loose in one folder (e.g. Lidarr with Rename Tracks off)
  hardlinked        link count > 1 = Lidarr hardlinked it from a torrent that may still be seeding.
                    Writing tags to such a file changes the torrent's data too, so a fixer skips them.

"WOULD" lines are the safe fixes only (majority vote inside one album folder). Anything that needs a
guess (finding the right MusicBrainz release) is reported, not planned. Moves are planned as hints:
do them with Lidarr's Rename (artist → Preview Rename), so Lidarr keeps tracking the files.
"""
import argparse
import json
import os
import re
import sys
from collections import Counter, defaultdict

try:
    import mutagen
except ImportError:
    sys.exit("needs mutagen: run with `uv run scripts/music-audit.py …` or see the header for a venv")

AUDIO = {".flac", ".mp3", ".m4a", ".mp4", ".aac", ".ogg", ".oga", ".opus", ".wma", ".ape", ".wv", ".aiff", ".aif"}
COVERS = {"cover", "folder", "front", "album", "albumart"}
IMAGE = {".jpg", ".jpeg", ".png", ".webp"}
UNKNOWN = {"", "[unknown artist]", "unknown artist", "[unknown album]", "unknown album"}


def first(tags, *keys):
    for k in keys:
        v = tags.get(k)
        if v:
            v = v[0] if isinstance(v, list) else v
            v = str(v).strip()
            if v:
                return v
    return ""


def number(value):
    """'3/12' -> 3; '' -> 0."""
    try:
        return int(str(value).split("/")[0].strip() or 0)
    except ValueError:
        return 0


def has_embedded_art(path):
    try:
        f = mutagen.File(path)  # full (not "easy") view: art lives outside the easy keys
    except Exception:  # noqa: BLE001 — unreadable is reported elsewhere
        return False
    if f is None:
        return False
    if getattr(f, "pictures", None):                     # FLAC
        return True
    tags = f.tags or {}
    keys = list(tags.keys()) if hasattr(tags, "keys") else []
    return any(k.startswith("APIC") or k in ("covr", "metadata_block_picture", "WM/Picture") for k in keys)


def read(path):
    """-> dict of the tags we care about, or {'error': …}."""
    try:
        f = mutagen.File(path, easy=True)
    except Exception as e:  # noqa: BLE001 — a corrupt file must not stop the run
        return {"error": f"{type(e).__name__}: {e}"}
    if f is None:
        return {"error": "not a recognised audio file"}
    t = f.tags or {}
    return {
        "title": first(t, "title"),
        "artist": first(t, "artist"),
        "albumartist": first(t, "albumartist", "album artist", "album_artist"),
        "album": first(t, "album"),
        "year": first(t, "date", "originaldate", "year")[:4],
        "genre": first(t, "genre"),
        "track": number(first(t, "tracknumber")),
        "disc": number(first(t, "discnumber")) or 1,
        "mbid": first(t, "musicbrainz_albumid"),
    }


def scan(roots):
    """-> {folder: [ (path, tags, nlink) ]}"""
    folders = defaultdict(list)
    for root in roots:
        if os.path.isfile(root):
            walk = [(os.path.dirname(root), [], [os.path.basename(root)])]
        else:
            walk = os.walk(root)
        for dirpath, dirnames, filenames in walk:
            dirnames.sort()
            for name in sorted(filenames):
                if os.path.splitext(name)[1].lower() not in AUDIO or name.startswith("._"):
                    continue
                p = os.path.join(dirpath, name)
                try:
                    nlink = os.stat(p).st_nlink
                except OSError:
                    nlink = 1
                folders[dirpath].append((p, read(p), nlink))
    return folders


def folder_has_cover(folder):
    try:
        return any(os.path.splitext(n)[0].lower() in COVERS and os.path.splitext(n)[1].lower() in IMAGE
                   for n in os.listdir(folder))
    except OSError:
        return False


def track_notes(tracks):
    notes, by_disc = [], defaultdict(list)
    for t in tracks:
        by_disc[t["disc"]].append(t["track"])
    multi = len(by_disc) > 1
    for disc, nums in sorted(by_disc.items()):
        where = f"disc {disc}: " if multi else ""
        if 0 in nums:
            notes.append(f"{where}{nums.count(0)} without a number")
        real = [n for n in nums if n]
        dups = sorted(n for n, c in Counter(real).items() if c > 1)
        if dups:
            notes.append(f"{where}duplicate {', '.join(map(str, dups))}")
        if real:
            gaps = sorted(set(range(1, max(real) + 1)) - set(real))
            if gaps:
                notes.append(f"{where}missing {', '.join(map(str, gaps[:6]))}{'…' if len(gaps) > 6 else ''}")
    return notes


def majority(values):
    """Most common non-empty value, if it is a clear winner (more than half of the non-empty ones)."""
    c = Counter(v for v in values if v)
    if not c:
        return ""
    value, n = c.most_common(1)[0]
    return value if n * 2 > sum(c.values()) else ""


def audit(folders):
    """Pure function (tested): -> (albums, errors). Each album: dict with issues and plan."""
    albums, errors = [], []
    for folder, entries in sorted(folders.items()):
        good = []
        for path, tags, nlink in entries:
            if "error" in tags:
                errors.append((path, tags["error"]))
            else:
                good.append((path, tags, nlink))
        if not good:
            continue
        groups = defaultdict(list)
        for path, tags, nlink in good:
            groups[tags["album"].casefold()].append((path, tags, nlink))
        loose = len(groups) > 1                     # several albums' tracks in one folder

        for _, items in sorted(groups.items()):
            tags = [t for _, t, _ in items]
            files = [p for p, _, _ in items]
            linked = [p for p, _, n in items if n > 1]
            name = majority([t["album"] for t in tags]) or tags[0]["album"]
            aa_vals = [t["albumartist"] or t["artist"] for t in tags]
            aa = majority(aa_vals) or (aa_vals[0] if aa_vals else "")
            year = majority([t["year"] for t in tags])
            issues, plan = [], []

            if not any(t["albumartist"] for t in tags):
                issues.append("no album artist tag")
            if name.casefold() in UNKNOWN:
                issues.append("no album tag")
            if not any(t["year"] for t in tags):
                issues.append("no year")
            if not any(t["genre"] for t in tags):
                issues.append("no genre")
            if not any(t["mbid"] for t in tags):
                issues.append("no MusicBrainz id")
            untitled = sum(1 for t in tags if not t["title"])
            if untitled:
                issues.append(f"{untitled} tracks without a title")
            notes = track_notes(tags)
            if notes:
                issues.append("track numbering: " + "; ".join(notes))
            years = sorted({t["year"] for t in tags if t["year"]})
            if len(years) > 1:
                issues.append(f"mixed years ({', '.join(years)})")
            aas = sorted({t["albumartist"] for t in tags if t["albumartist"]})
            if len(aas) > 1:
                issues.append(f"mixed album artists ({' / '.join(aas[:4])})")
            if not folder_has_cover(folder) and not any(has_embedded_art(p) for p in files[:3]):
                issues.append("no cover art")
            if loose:
                issues.append(f"shares its folder with {len(groups) - 1} other album(s)")
            if linked:
                issues.append(f"{len(linked)}/{len(files)} files hardlinked (seeding?)")

            # ── the safe fixes a fixer WOULD make (majority vote inside this album only) ──────────
            writable = [(p, t) for p, t, n in items if n == 1]
            if aa and aa.casefold() not in UNKNOWN:
                n = sum(1 for _, t in writable if t["albumartist"] != aa)
                if n:
                    plan.append(f"set album artist = {aa!r} on {n} file(s)")
            if year:
                n = sum(1 for _, t in writable if t["year"] != year)
                if n:
                    plan.append(f"set year = {year} on {n} file(s)")
            if linked and (plan or issues):
                plan.append(f"skip {len(linked)} hardlinked file(s) until the torrent is removed")
            if loose:
                target = f"{name} ({year})" if year else name
                plan.append(f"move {len(files)} file(s) into {os.path.join(folder, target)}/ (do it with Lidarr's Rename)")

            albums.append({"folder": folder, "album": name, "albumartist": aa, "year": year,
                           "tracks": len(files), "issues": issues, "plan": plan, "files": files})
    return albums, errors


def report(albums, errors, show_files):
    bad = [a for a in albums if a["issues"]]
    tracks = sum(a["tracks"] for a in albums)
    # "2/3 files hardlinked (seeding?)" -> "files hardlinked": count albums per KIND of issue
    counts = Counter(re.sub(r"^\d+(/\d+)? ", "", i.split(" (")[0].split(":")[0]) for a in bad for i in a["issues"])
    print(f"DRY RUN — nothing was changed.  {len(albums)} albums · {tracks} tracks · "
          f"{len(bad)} albums with problems · {len(errors)} unreadable files\n")
    for issue, n in counts.most_common():
        print(f"  {n:5d}  {issue}")
    print()
    for a in bad:
        print(f"- {a['albumartist'] or '?'} — {a['album'] or '?'} ({a['year'] or '?'}), {a['tracks']} tracks")
        print(f"    {a['folder']}")
        for i in a["issues"]:
            print(f"    ✗ {i}")
        for p in a["plan"]:
            print(f"    → WOULD {p}")
        if show_files:
            for f in a["files"]:
                print(f"      {os.path.basename(f)}")
    if errors:
        print("\nUnreadable:")
        for p, e in errors:
            print(f"  {p}: {e}")
    planned = sum(1 for a in albums if any(not p.startswith("skip") for p in a["plan"]))
    print(f"\n{planned} albums have safe fixes planned. Nothing was written.")


def main(argv=None):
    ap = argparse.ArgumentParser(description="Dry-run audit of music tags and layout (read-only).")
    ap.add_argument("paths", nargs="+", help="library root and/or artist folders, e.g. /mnt/media/music/*")
    ap.add_argument("--files", action="store_true", help="list the files of every album with problems")
    ap.add_argument("--json", action="store_true", help="JSON output")
    args = ap.parse_args(argv)
    missing = [p for p in args.paths if not os.path.exists(p)]
    if missing:
        ap.error(f"not found: {', '.join(missing)}")
    albums, errors = audit(scan(args.paths))
    if args.json:
        json.dump({"albums": albums, "errors": [{"path": p, "error": e} for p, e in errors]},
                  sys.stdout, indent=2, ensure_ascii=False)
        print()
    else:
        report(albums, errors, args.files)


if __name__ == "__main__":
    main()
