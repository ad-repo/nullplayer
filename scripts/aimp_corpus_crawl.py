#!/usr/bin/env python3
"""Download every AIMP for PC skin in the aimp.ru catalog into a corpus directory.

    python3 -I scripts/aimp_corpus_crawl.py [<outdir>]
    python3 -I scripts/aimp_corpus_crawl.py selftest

<outdir> defaults to ~/Library/Application Support/NullPlayer/AIMPCorpus (not AIMPSkins, which is
what the app installs from). It gets:
  downloads/    each catalog download as served, `<rec_id>-<served name>` (a .zip or .rar; kept: it
                also holds fonts and readmes)
  screenshots/  each skin page's *_full.jpg, the reference render, `<rec_id>-<served name>`
  skins/        every skin file unpacked from the downloads, deduped by sha256; a name clash with
                different content is prefixed with its rec_id, then numbered. AIMP 2's `.acs2` is named `.acs`
  manifest.tsv  rec_id, title, app version, listed size, download, skin file, sha256; one row per
                skin file found, so a duplicate names the first file of its content

A re-run only fetches what is not in downloads/ or screenshots/. Archives are read by bsdtar (zip,
rar, 7z), nested archives included; a zip member's name not flagged UTF-8 is read as cp866, as the
catalog's Russian zips write them. The page fetch is the `.wal` crawler's (`wal_corpus_crawl.get`,
`pmap`); the layout is AIMP's own, since a skin here is one file, not a directory to repack.

The corpus this made (797 skins, rev c20baa3c) is `docs/aimp/corpus-manifest.tsv`; check a local copy
against it with `scripts/aimp_corpus_check.sh`, and measure it with
`scripts/aimp_skin_census.sh <out> --corpus <outdir>/skins`.
"""
import hashlib, html, os, pathlib, re, subprocess, sys, tempfile, unicodedata, urllib.parse, urllib.request

sys.dont_write_bytecode = True  # no scripts/__pycache__
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))  # -I drops the script dir
from wal_corpus_crawl import UA, get, pmap

SITE = "https://aimp.ru"
SKIN_EXT = (".acs5", ".acs4", ".acs3", ".acs", ".acs2", ".acs4proj")
ARCHIVE_EXT = (".zip", ".rar", ".7z")
# One catalog card's fields, each the first group of its pattern (None where it does not match).
FIELDS = {"rec": r'rec_id=(\d+)">', "title": r'rec_id=\d+">([^<]*)</a></h1>', "size": r"\| ([\d.,]+ [KMG]B) \|",
          "shot": r'href="(/files/[^"]*_full\.jpg)"', "version": r"App Version</b>: v?([\d.]+)",
          "dl": r"catalog\.download&amp;id=(\d+)"}


def text(path): return get(SITE + path).decode("utf-8", "replace")


def save(path, prefix):
    """The body of `path` saved as `<prefix><served file name>`, through a temp name so a killed
    run leaves no half file; the served name is the last part of the URL after redirects. A body
    shorter than its Content-Length (the server closed early: `read` returns EOF without raising)
    raises OSError and is not saved, so the next run fetches it again."""
    req = urllib.request.Request(SITE + path, headers={"User-Agent": UA})
    with urllib.request.urlopen(req, timeout=600) as r:
        tmp = prefix.parent / f".tmp-{prefix.name}"
        got = 0
        with open(tmp, "wb") as f:
            while chunk := r.read(1 << 20): f.write(chunk); got += len(chunk)
        declared = r.headers.get("Content-Length")
        if declared is not None and got != int(declared):
            tmp.unlink()
            raise OSError(f"{path}: {got} of {declared} bytes")
        final = prefix.parent / (prefix.name + urllib.parse.unquote(r.url.rsplit("/", 1)[-1]))
        tmp.rename(final)
        return final


def cards(page_text):
    out = []
    for chunk in page_text.split('class="card_content"')[1:]:
        card = {k: (m.group(1) if (m := re.search(p, chunk)) else None) for k, p in FIELDS.items()}
        if card["dl"]: out.append(tuple(card[k] for k in FIELDS))
    return out


def listing():
    """Every card in the catalog, page by page. Past its end the catalog serves its last page again,
    so a page that adds no record ends it."""
    found, page = {}, 0
    while True:
        new = [c for c in cards(text(f"/?do=catalog&os=desktop&id=0&pagesize=20&page={page}")) if c[0] not in found]
        if not new: return list(found.values())
        found.update((c[0], c) for c in new)
        page += 1


def skin_name(name):
    """The name a skin file keeps in skins/: composed (NFC; macOS hands back an extracted name
    decomposed), and AIMP 2's `.acs2` renamed `.acs`, as the committed corpus manifest names it."""
    name = unicodedata.normalize("NFC", name)
    return name[:-1] if name.lower().endswith(".acs2") else name


def entries_of(download):
    """(name, bytes) of the skin files in one download: an archive's, or the skin file itself."""
    low = download.name.lower()
    if low.endswith(ARCHIVE_EXT):
        return list(skins_in(download))
    if low.endswith(SKIN_EXT):
        return [(skin_name(download.name.split("-", 1)[1]), download.read_bytes())]
    return []


def skins_in(archive, depth=0):
    """(name, bytes) of every skin file in `archive`, recursing into archives inside it. An archive
    bsdtar does not extract cleanly raises OSError, so none of its entries (nor those of an archive
    it holds) reach the corpus. A symlink entry is skipped: its target is not the archive's."""
    with tempfile.TemporaryDirectory() as tmp:
        if subprocess.run(["bsdtar", "--options", "zip:hdrcharset=CP866", "-xf", str(archive), "-C", tmp],
                          capture_output=True).returncode:
            raise OSError(f"{archive.name}: bsdtar could not extract it cleanly")
        for p in sorted(pathlib.Path(tmp).rglob("*")):
            low = p.name.lower()
            if p.is_symlink() or not p.is_file() or "__macosx" in str(p).lower(): continue
            if low.endswith(SKIN_EXT): yield skin_name(p.name), p.read_bytes()
            elif low.endswith(ARCHIVE_EXT) and depth < 3: yield from skins_in(p, depth + 1)


def destination(skins, rec, name, sha):
    """`name` in skins/, else `<rec>-<name>`, else `<rec>-<n>-<name>`: the first that is unused or
    already holds the bytes of `sha`."""
    dest, n = skins / name, 1
    while dest.exists() and hashlib.sha256(dest.read_bytes()).hexdigest() != sha:
        dest = skins / (f"{rec}-{name}" if n == 1 else f"{rec}-{n}-{name}")
        n += 1
    return dest


def fetch(card, out):
    rec, title, size, shot, version, dl = card
    hits = list((out / "downloads").glob(f"{rec}-*"))
    archive = hits[0] if hits else save(f"/?do=catalog.download&id={dl}", out / "downloads" / f"{rec}-")
    if shot and not list((out / "screenshots").glob(f"{rec}-*")):
        try: save(shot, out / "screenshots" / f"{rec}-")
        except OSError as e: print(f"  {rec} screenshot: {e}", file=sys.stderr)
    return rec, html.unescape(title or ""), version or "", size, archive


def crawl(out):
    for d in ("downloads", "screenshots", "skins"): (out / d).mkdir(parents=True, exist_ok=True)
    found = listing()
    print(f"catalog: {len(found)} skins", flush=True)

    def one(card):
        try: return fetch(card, out)
        except OSError as e:
            print(f"  {card[0]} {card[1]}: {e}", file=sys.stderr); return None
    done = [d for d in pmap(one, found, workers=4) if d]
    failed = [c[0] for c in found if c[0] not in {d[0] for d in done}]

    seen, rows, empty, unreadable = {}, [], [], []
    for rec, title, version, size, archive in sorted(done, key=lambda d: int(d[0])):
        try: files = entries_of(archive)
        except OSError as e:
            unreadable.append(f"{rec} {e}"); continue
        if not files: empty.append(f"{rec} {archive.name}")
        for name, data in files:
            sha = hashlib.sha256(data).hexdigest()
            if sha not in seen:
                dest = destination(out / "skins", rec, name, sha)
                dest.write_bytes(data)
                seen[sha] = dest.name
            rows.append("\t".join([rec, title, version, size or "", archive.name, seen[sha], sha]))
    (out / "manifest.tsv").write_text("rec_id\ttitle\tversion\tsize\tdownload\tskin\tsha256\n" + "\n".join(rows) + "\n")
    print(f"{len(done)} downloaded, {len(failed)} failed {failed}; {len(seen)} unique skin files from {len(rows)} entries; "
          f"{len(unreadable)} unreadable (none of their entries kept); {len(empty)} downloads with no skin file:")
    for e in unreadable: print(f"  unreadable {e}")
    for e in empty: print(f"  {e}")


def selftest():
    page = ('<div class="card_content"><h1><a href="/?do=catalog&rec_id=504">Minimal v1.5</a></h1> | 1,009 KB |'
            ' <b>App Version</b>: v2.60 <a href="/files/x_full.jpg"></a> <a href="/?do=catalog.download&amp;id=77">'
            '</div><div class="card_content">no download</div>')
    assert cards(page) == [("504", "Minimal v1.5", "1,009 KB", "/files/x_full.jpg", "2.60", "77")], cards(page)
    assert skin_name("Minimal.acs2") == "Minimal.acs" and skin_name("Deck.acs4") == "Deck.acs4"
    assert skin_name(unicodedata.normalize("NFD", "ий.acs3")) == "ий.acs3"
    import zipfile
    with tempfile.TemporaryDirectory() as tmp:
        tmp = pathlib.Path(tmp)
        inner, outer = tmp / "inner.zip", tmp / "outer.zip"
        with zipfile.ZipFile(inner, "w") as z: z.writestr("Nested.acs3", b"n")
        with zipfile.ZipFile(outer, "w") as z:
            z.writestr("SKIF.acs4", b"s")
            z.writestr("__MACOSX/._Skif.acs4", b"junk")
            z.writestr("Minimal.acs2", b"m")
            z.write(inner, "inner.zip")
            link = zipfile.ZipInfo("Link.acs3"); link.create_system = 3; link.external_attr = 0o120777 << 16
            z.writestr(link, "/etc/hosts")  # a symlink entry: skipped, never followed
        # A member name not flagged UTF-8, in cp866, as the catalog's Russian zips write them (zipfile
        # flags any non-ASCII name UTF-8, so the name's bytes are put in after).
        outer.write_bytes(outer.read_bytes().replace(b"SKIF.acs4", "Скиф.acs4".encode("cp866")))
        assert sorted(skins_in(outer)) == [("Minimal.acs", b"m"), ("Nested.acs3", b"n"), ("Скиф.acs4", b"s")], list(skins_in(outer))
        # Two members, the second's data cut short: bsdtar extracts the first and exits 1.
        with zipfile.ZipFile(tmp / "two.zip", "w") as z: z.writestr("Good.acs3", b"g" * 500); z.writestr("Bad.acs3", b"b" * 500)
        cut = tmp / "cut.zip"; cut.write_bytes((tmp / "two.zip").read_bytes()[:-200])
        try: list(skins_in(cut)); raise AssertionError("a damaged archive yielded entries")
        except OSError: pass

        # A body shorter than its Content-Length is an error and leaves nothing behind; a whole one is saved.
        import http.server, threading
        class Served(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                self.send_response(200); self.send_header("Content-Length", "2000"); self.end_headers()
                self.wfile.write(b"x" * (1000 if self.path.startswith("/short") else 2000))
            def log_message(self, *args): pass
        server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Served)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        global SITE
        SITE, site = f"http://127.0.0.1:{server.server_port}", SITE
        try:
            try: save("/short/Short.acs3", tmp / "9-"); raise AssertionError("a short body was saved")
            except OSError: pass
            assert not list(tmp.glob("9-*")), list(tmp.glob("9-*"))
            assert save("/full/Full.acs3", tmp / "9-").name == "9-Full.acs3"
        finally:
            SITE = site; server.shutdown()

        skins = tmp / "skins"; skins.mkdir()
        assert destination(skins, "7", "Foo.acs3", "a") == skins / "Foo.acs3"
        (skins / "Foo.acs3").write_bytes(b"one")
        assert destination(skins, "7", "Foo.acs3", "a") == skins / "7-Foo.acs3"
        (skins / "7-Foo.acs3").write_bytes(b"two")
        sha_one = hashlib.sha256(b"one").hexdigest()
        assert destination(skins, "7", "Foo.acs3", sha_one) == skins / "Foo.acs3"
        assert destination(skins, "7", "Foo.acs3", "c") == skins / "7-2-Foo.acs3"
    print("selftest ok")


if __name__ == "__main__":
    a = sys.argv[1:]
    if a[:1] == ["selftest"]: selftest(); sys.exit()
    if a[:1] and a[0].startswith("-"): sys.exit(__doc__)
    crawl(pathlib.Path(a[0] if a else os.path.expanduser("~/Library/Application Support/NullPlayer/AIMPCorpus")).absolute())
