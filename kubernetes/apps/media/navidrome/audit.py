"""navidrome-audit — READ-ONLY metadata report for the music library, through the Subsonic API.

Shipped as a ConfigMap (kustomization.yaml → configMapGenerator) and run weekly by audit-cronjob.yaml.
Stdlib only. It never writes anything: not to Navidrome, not to the music files.

What it flags, per album:
  unknown-artist    album artist missing or "[Unknown Artist]"
  unknown-album     album title "[Unknown Album]" (files with no album tag)
  no-year           no year on the album
  no-genre          no genre on the album
  no-mbid           no MusicBrainz album id (not matched/tagged against MusicBrainz)
  no-cover          Navidrome serves its placeholder image (no embedded art, no cover.jpg)
  track-numbers     tracks with no number, duplicate numbers, or gaps (per disc)
  mixed-years       tracks of one album disagree on the year
  mixed-artists     tracks of one album disagree on the album artist
  split-album       the same album title shows up more than once for one album artist
                    (usually inconsistent tags splitting one album in two)

Output: a summary, then one line per album that needs attention (stdout → Loki → Grafana "App logs",
app=navidrome-audit). Optional Bark summary push. Exit 1 only if the API fails, so a broken audit
shows up as a failed Job (KubeJobFailed → Bark) instead of a silent "all fine".

Run once by hand:  kubectl -n media create job --from=cronjob/navidrome-audit audit-now
                   kubectl -n media logs -f job/audit-now
"""
import hashlib
import json
import os
import re
import secrets
import sys
import urllib.parse
import urllib.request
from collections import Counter, defaultdict

URL = os.environ.get("ND_URL", "http://navidrome.media.svc.cluster.local:4533").rstrip("/")
USER = os.environ["ND_USER"]
PASSWORD = os.environ["ND_PASSWORD"]
BARK_URL = os.environ.get("BARK_URL", "http://bark.monitoring.svc.cluster.local:8080/push")
BARK_KEY = os.environ.get("BARK_DEVICE_KEY", "")
CHECK_COVERS = os.environ.get("CHECK_COVERS", "true").lower() == "true"
# The exact image Navidrome serves for an album with no art, at the running version ({version}).
# Override to point at a local copy if the cluster has no internet.
PLACEHOLDER_URL = os.environ.get("PLACEHOLDER_URL", "https://raw.githubusercontent.com/navidrome/navidrome"
                                 "/v{version}/resources/album-placeholder.webp")
UNKNOWN_ARTIST = {"", "[unknown artist]", "unknown artist"}
UNKNOWN_ALBUM = {"", "[unknown album]", "unknown album"}

LABELS = {
    "unknown-artist": "no album artist",
    "unknown-album": "no album title",
    "no-year": "no year",
    "no-genre": "no genre",
    "no-mbid": "no MusicBrainz id",
    "no-cover": "no cover art",
    "track-numbers": "track numbering",
    "mixed-years": "tracks disagree on year",
    "mixed-artists": "tracks disagree on album artist",
    "split-album": "album split in two",
}


class ApiError(Exception):
    pass


def _auth():
    salt = secrets.token_hex(8)
    token = hashlib.md5((PASSWORD + salt).encode()).hexdigest()  # noqa: S324 — the Subsonic protocol's token
    return {"u": USER, "t": token, "s": salt, "v": "1.16.1", "c": "homelab-audit"}


def raw(method, **params):
    query = urllib.parse.urlencode({**_auth(), **params})
    with urllib.request.urlopen(f"{URL}/rest/{method}?{query}", timeout=30) as r:
        return r.read(), r.headers.get("Content-Type", "")


def api(method, **params):
    body, _ = raw(method, f="json", **params)
    resp = json.loads(body).get("subsonic-response", {})
    if resp.get("status") != "ok":
        raise ApiError(f"{method}: {resp.get('error', resp)}")
    return resp


def all_albums():
    out, offset = [], 0
    while True:
        page = api("getAlbumList2", type="alphabeticalByName", size=500, offset=offset)
        albums = page.get("albumList2", {}).get("album", [])
        out += albums
        if len(albums) < 500:
            return out
        offset += 500


def placeholder_hash(version):
    """sha256 of the placeholder Navidrome serves for an album with no art, at the running version."""
    m = re.match(r"(\d+\.\d+\.\d+)", version or "")
    if not m:
        return None
    try:
        with urllib.request.urlopen(PLACEHOLDER_URL.format(version=m.group(1)), timeout=20) as r:
            return hashlib.sha256(r.read()).hexdigest()
    except OSError as e:
        print(f"warn: could not fetch the placeholder for v{m.group(1)} ({e}); cover check off", file=sys.stderr)
        return None


def album_artist(a):
    return (a.get("displayAlbumArtist") or a.get("artist") or "").strip()


def check_tracks(songs):
    """-> list of human notes about numbering, per disc."""
    notes = []
    by_disc = defaultdict(list)
    for s in songs:
        by_disc[s.get("discNumber") or 1].append(s.get("track") or 0)
    multi = len(by_disc) > 1
    for disc, nums in sorted(by_disc.items()):
        where = f"disc {disc}: " if multi else ""
        if 0 in nums:
            notes.append(f"{where}{nums.count(0)} without a track number")
        real = [n for n in nums if n]
        dups = sorted(n for n, c in Counter(real).items() if c > 1)
        if dups:
            notes.append(f"{where}duplicate {', '.join(map(str, dups))}")
        if real:
            gaps = sorted(set(range(1, max(real) + 1)) - set(real))
            if gaps:
                shown = ", ".join(map(str, gaps[:6])) + ("…" if len(gaps) > 6 else "")
                notes.append(f"{where}missing {shown}")
    return notes


def audit(albums, details, cover_hashes, placeholder):
    """Pure function (tested): -> {album_id: [(issue, note)]}"""
    found = defaultdict(list)
    seen = defaultdict(list)
    for a in albums:
        aid = a["id"]
        d = details.get(aid, a)
        songs = d.get("song", [])
        artist = album_artist(d)
        name = (d.get("name") or "").strip()
        seen[(artist.casefold(), name.casefold())].append(aid)

        if artist.casefold() in UNKNOWN_ARTIST:
            found[aid].append(("unknown-artist", ""))
        if name.casefold() in UNKNOWN_ALBUM:
            found[aid].append(("unknown-album", ""))
        if not d.get("year"):
            found[aid].append(("no-year", ""))
        if not d.get("genre") and not d.get("genres"):
            found[aid].append(("no-genre", ""))
        if not d.get("musicBrainzId"):
            found[aid].append(("no-mbid", ""))
        if placeholder and cover_hashes.get(aid) == placeholder:
            found[aid].append(("no-cover", ""))
        notes = check_tracks(songs)
        if notes:
            found[aid].append(("track-numbers", "; ".join(notes)))
        years = {s.get("year") for s in songs if s.get("year")}
        if len(years) > 1:
            found[aid].append(("mixed-years", ", ".join(map(str, sorted(years)))))
        artists = {album_artist(s) for s in songs if album_artist(s)}
        if len(artists) > 1:
            found[aid].append(("mixed-artists", " / ".join(sorted(artists)[:4])))
    for (artist, name), ids in seen.items():
        if len(ids) > 1 and name not in UNKNOWN_ALBUM:
            for aid in ids:
                found[aid].append(("split-album", f"{len(ids)} copies"))
    return found


def push(title, body):
    if not BARK_KEY or BARK_KEY.startswith("REPLACE_ME"):
        return
    data = json.dumps({"device_key": BARK_KEY, "title": title, "subtitle": "Navidrome audit", "body": body,
                       "level": "passive", "group": "audit",
                       "icon": "https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/png/navidrome.png",
                       "url": "https://grafana.williampring.ca/d/homelab-app-logs"}).encode()
    req = urllib.request.Request(BARK_URL, data=data, headers={"Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=10) as r:
            r.read()
    except OSError as e:
        print(f"warn: Bark push failed: {e}", file=sys.stderr)


def main():
    ping = api("ping")
    version = ping.get("serverVersion", "")
    albums = all_albums()
    details = {a["id"]: api("getAlbum", id=a["id"]).get("album", a) for a in albums}

    placeholder, cover_hashes = None, {}
    if CHECK_COVERS:
        placeholder = placeholder_hash(version)
        if placeholder:
            for a in albums:
                if a.get("coverArt"):
                    try:
                        body, _ = raw("getCoverArt", id=a["coverArt"], size=64)
                        cover_hashes[a["id"]] = hashlib.sha256(body).hexdigest()
                    except OSError:
                        pass

    found = audit(albums, details, cover_hashes, placeholder)
    counts = Counter(issue for issues in found.values() for issue, _ in issues)
    songs = sum(len(d.get("song", [])) for d in details.values())

    print(f"Navidrome {version} · {len(albums)} albums · {songs} tracks · "
          f"{len(found)} albums need attention")
    for issue, label in LABELS.items():
        if issue == "no-cover" and not placeholder:
            label += " (not checked)"
        print(f"  {counts.get(issue, 0):5d}  {label}")
    print()
    for a in sorted(albums, key=lambda x: (album_artist(details[x['id']]).casefold(), x.get("name", "").casefold())):
        issues = found.get(a["id"])
        if not issues:
            continue
        d = details[a["id"]]
        text = ", ".join(LABELS[i] + (f" ({n})" if n else "") for i, n in issues)
        print(f"- {album_artist(d) or '?'} — {d.get('name') or '?'} ({d.get('year') or '?'}) [{a['id']}]: {text}")

    top = ", ".join(f"{counts[i]} {LABELS[i]}" for i in LABELS if counts.get(i))
    push(f"Music audit: {len(found)} of {len(albums)} albums need attention", top or "Everything looks tagged.")


if __name__ == "__main__":
    try:
        main()
    except (ApiError, OSError, KeyError, ValueError) as e:
        print(f"audit failed: {e!r}", file=sys.stderr)
        sys.exit(1)
