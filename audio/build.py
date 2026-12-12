"""
Bomb For Oil sound pipeline: catalog.json -> processed files -> Roblox -> SoundCatalog.luau

    python audio/build.py            process every sound and show what would be uploaded
    python audio/build.py --upload   ...and upload the ones Roblox does not have yet
    python audio/build.py --upload --limit 5
    python audio/build.py --grant    let the catalog's experiences use every upload
    python audio/build.py --grant 123456789   ...or these experiences (universe ids)

Uploaded audio is private: it plays only in experiences given permission to use
it. Every experience in the catalog's "experiences" is given it for each new
upload; --grant gives it again for all of them, for an experience added later.

Processing (numpy + soundfile, no ffmpeg):
  music   mp3 as-is; wav to 16-bit, or Ogg Vorbis where 16-bit would pass 20 MB
  stereo  (UI, Ambient) silence trimmed, peak to -1 dBFS, 16-bit
  mono    (World, 3D)   as stereo, then folded to mono -- Roblox positions it
Surround files (5.1 and the like) are folded to stereo first.

A file in a sound's "files" can be a name, or an object with options:
  {"file": "Wave siren.wav", "clip": [0, 12], "fade": 3}
      only that stretch of it, in seconds, faded out over `fade` (default 0.03)
  {"file": "...", "join": [[0, 4], [10, 13]], "crossfade": 0.4, "fade": 0.6}
      those stretches of it one after another, each blended into the one
      before over `crossfade` seconds (default 0.4) -- its start shifted by up
      to JOIN_ALIGN first, to line up with the waveform it blends into, so a
      held tone carries straight through the seam -- and faded out over `fade`
  {"file": "...", "loop": "seamless"}
      a recording made to loop: its edges are kept as they are, untrimmed and
      unfaded, so nothing opens up at the seam
  {"file": "...", "loop": "crossfade", "crossfade": 0.4}
      a recording that does not loop by itself: its end is blended into its
      start over `crossfade` seconds, so it repeats with no seam
  {"file": "...", "maxGainDb": 32}
      how far a very quiet recording may be lifted (default MAX_GAIN_DB)
  {"file": "...", "recut": true}
      a new cut of a recording already uploaded, written to a file of its own:
      never matched to the old cut by the audio check below -- which finds the
      same sound when most of it is the same, and would keep the old cut --
      so it goes up as an asset of its own
  {"file": "...", "from": 0.1}
      its first this many seconds, as processed, left out: a lead-in before
      what it is of, measured off its processed file in the build dir --
      played from there on, it starts on its cue with nothing left to skip.
      Faded in over FROM_FADE against a click, and as loud as the whole take
      was, whatever the stretch left out held. A new cut, as `recut` is.
  {"file": "...", "asset": "138767822711105"}
      already on Roblox, put up by hand as the file is (Studio's Asset
      Manager, say): played as that asset, never processed or uploaded. Its
      Volume is worked out from the file as it plays -- untouched, measured
      over the stretch trim() would keep, as a processed file's is -- so the
      file must still be in a source folder. Not in uploaded.lock.json:
      --check and --grant leave it be, and whoever put it up shares it.

A sound's "rollOff" is [min, max] studs: full volume out to min, nothing heard
past max. Its "rollOffMode", one of Roblox's RollOffMode names, is how it fades
in between -- Inverse when not given, which is cut dead at max, where
"InverseTapered" dies away to nothing by it.

Every upload is keyed by the processed file's sha256 in uploaded.lock.json, so a
sound is never uploaded twice: re-running only sends what is new or changed.
Nor is the same audio uploaded again under another name, in another format or
processed another way: before anything goes up it is compared, by the audio
itself, with every sound already uploaded, and a match reuses that asset.

Files are looked for in each of the catalog's "sourceDirs" in turn.

The API key is read from ROBLOX_ASSET_KEY (the process environment, else the
Windows user/machine environment) and never printed.
"""
import argparse
import hashlib
import json
import os
import struct
import sys
import time
import urllib.error
import urllib.request
import uuid
import wave

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
CATALOG = os.path.join(HERE, "catalog.json")
LOCK = os.path.join(HERE, "uploaded.lock.json")

ASSETS_URL = "https://apis.roblox.com/assets/v1/assets"
OPERATIONS_URL = "https://apis.roblox.com/assets/v1/operations/"
PERMISSIONS_URL = "https://apis.roblox.com/asset-permissions-api/v1/assets/permissions"
GRANT_BATCH = 50  # assets per permission request
MAX_BYTES = 20_000_000
SILENCE_DB = -50  # below this counts as silence when trimming
KEEP_LEAD = 0.005  # seconds kept before the first sound
TAIL_FADE = 0.03  # seconds faded out after the last sound
FROM_FADE = 0.002  # seconds a "from" cut is faded in over, against a click
JOIN_ALIGN = 0.02  # seconds either way a joined stretch's start may shift to line up
PEAK_DB = -1.0
ROLL_OFF_MODES = ("Inverse", "Linear", "LinearSquare", "InverseTapered")  # Roblox's RollOffMode names
MAX_GAIN_DB = 18.0  # never lift a quiet file further than this (noise floor)
OGG_COMPRESSION = 0.3  # libsndfile's 0 (best) to 1 (smallest); 0.3 is about Vorbis q7
FINGERPRINT_RATE = 4000  # Hz the audio is compared at when looking for duplicates
DUPLICATE_SIMILARITY = 0.97  # correlation at or above which two files are the same audio


# ── audio ────────────────────────────────────────────────────────────────


def read_wav(path):
    """(samples float64 [n, ch], rate). Handles 8/16/24/32-bit PCM and 32/64-bit float."""
    with open(path, "rb") as f:
        data = f.read()
    if data[:4] != b"RIFF" or data[8:12] != b"WAVE":
        raise ValueError("not a RIFF/WAVE file")
    pos, fmt, pcm = 12, None, None
    while pos + 8 <= len(data):
        cid = data[pos:pos + 4]
        size = struct.unpack("<I", data[pos + 4:pos + 8])[0]
        body = data[pos + 8:pos + 8 + size]
        if cid == b"fmt ":
            tag, ch, rate, _, _, bits = struct.unpack("<HHIIHH", body[:16])
            if tag == 0xFFFE and len(body) >= 26:
                tag = struct.unpack("<H", body[24:26])[0]
            fmt = (tag, ch, rate, bits)
        elif cid == b"data":
            pcm = body
        pos += 8 + size + (size & 1)
    if not fmt or pcm is None:
        raise ValueError("missing fmt or data chunk")
    tag, ch, rate, bits = fmt
    w = bits // 8
    pcm = pcm[: len(pcm) // (w * ch) * (w * ch)]
    if tag == 3 and bits == 32:
        x = np.frombuffer(pcm, dtype="<f4").astype(np.float64)
    elif tag == 3 and bits == 64:
        x = np.frombuffer(pcm, dtype="<f8").copy()
    elif tag == 1 and bits == 16:
        x = np.frombuffer(pcm, dtype="<i2") / 32768.0
    elif tag == 1 and bits == 24:
        b = np.frombuffer(pcm, dtype=np.uint8).reshape(-1, 3).astype(np.int32)
        v = b[:, 0] | (b[:, 1] << 8) | (b[:, 2] << 16)
        x = np.where(v & 0x800000, v - 0x1000000, v) / 8388608.0
    elif tag == 1 and bits == 32:
        x = np.frombuffer(pcm, dtype="<i4") / 2147483648.0
    elif tag == 1 and bits == 8:
        x = (np.frombuffer(pcm, dtype=np.uint8).astype(np.float64) - 128) / 128.0
    else:
        raise ValueError(f"unsupported wav codec {tag}/{bits}-bit")
    return x.reshape(-1, ch), rate


def write_wav16(path, x, rate):
    pcm = np.clip(np.round(x * 32767), -32768, 32767).astype("<i2")
    with wave.open(path, "wb") as w:
        w.setnchannels(x.shape[1])
        w.setsampwidth(2)
        w.setframerate(rate)
        w.writeframes(pcm.tobytes())


def db(v):
    return 20 * np.log10(v) if v > 0 else -120.0


def rms_db(x):
    return db(float(np.sqrt((x ** 2).mean()))) if len(x) else -120.0


def normalize(x, max_gain=MAX_GAIN_DB):
    """Peak to PEAK_DB, lifted by no more than `max_gain` dB."""
    peak = float(np.abs(x).max())
    if peak <= 0:
        raise ValueError("file is silent")
    gain = min(PEAK_DB - db(peak), max_gain)
    return x * 10 ** (gain / 20)


def trim(x, rate):
    """Silence off both ends: KEEP_LEAD kept before the first sound, TAIL_FADE faded out after the last."""
    level = np.abs(x).max(axis=1)
    loud = np.nonzero(level > 10 ** (SILENCE_DB / 20))[0]
    if len(loud) == 0:
        raise ValueError("file is silent")
    start = max(0, loud[0] - int(KEEP_LEAD * rate))
    fade = int(TAIL_FADE * rate)
    end = min(len(x), loud[-1] + 1 + fade)
    x = x[start:end].copy()
    n = min(fade, len(x))
    x[len(x) - n:] *= np.linspace(1, 0, n)[:, None]
    return x


def trim_and_normalize(x, rate, max_gain=MAX_GAIN_DB):
    return normalize(trim(x, rate), max_gain)


def to_stereo(x):
    """More than two channels (5.0, 5.1 and the like) folded to stereo; mono and stereo as they are."""
    if x.shape[1] <= 2:
        return x
    # WAV channel order: front left, front right, centre, then for 5.1 the LFE
    # and the back pair; 5.0 has the back pair straight after the centre
    left, right = x[:, 0].copy(), x[:, 1].copy()
    left += 0.707 * x[:, 2]
    right += 0.707 * x[:, 2]
    if x.shape[1] == 5:
        left += 0.707 * x[:, 3]
        right += 0.707 * x[:, 4]
    elif x.shape[1] >= 6:
        left += 0.707 * x[:, 4]
        right += 0.707 * x[:, 5]
    return np.stack([left, right], axis=1)


def clip(x, rate, start, end, fade):
    """`start` to `end` seconds of `x`, faded in over 10 ms and out over `fade` seconds."""
    x = x[max(0, int(start * rate)):min(len(x), int(end * rate))].copy()
    if len(x) == 0:
        raise ValueError(f"clip {start}-{end} s is outside the file")
    n = min(int(0.01 * rate), len(x))
    x[:n] *= np.linspace(0, 1, n)[:, None]
    n = min(int(fade * rate), len(x))
    if n > 0:
        x[len(x) - n:] *= np.linspace(1, 0, n)[:, None]
    return x


def cut_lead(x, rate, start):
    """`x` from `start` seconds on, faded in over FROM_FADE."""
    x = x[int(round(start * rate)):].copy()
    if len(x) == 0:
        raise ValueError(f"from {start} s is past the end of the file")
    n = min(int(FROM_FADE * rate), len(x))
    x[:n] *= np.linspace(0, 1, n)[:, None]
    return x


def join(x, rate, stretches, seconds, fade):
    """
    The `stretches` of `x` ([start, end] seconds each) one after another, each
    blended into the one before over `seconds`, the whole faded in over 10 ms and
    out over `fade` seconds. Each joined stretch starts wherever within JOIN_ALIGN
    of its own start best matches the end it blends into, and the blend's two
    gains add to one (sin^2 / cos^2): lined up, the same tone either side of the
    seam carries through it at the same loudness, with no dip and no beating.
    Comes out `seconds` shorter per seam than the stretches added up.
    """
    def cut(start, end):
        piece = x[max(0, int(start * rate)):min(len(x), int(end * rate))]
        if len(piece) == 0:
            raise ValueError(f"join {start}-{end} s is outside the file")
        return piece

    out = cut(*stretches[0]).copy()
    reach = int(JOIN_ALIGN * rate)
    for start, end in stretches[1:]:
        cut(start, end)
        n = min(int(seconds * rate), len(out))
        tail = out[len(out) - n:].mean(axis=1)
        begin = int(start * rate)
        best, best_score = begin, -np.inf
        for at in range(max(0, begin - reach), min(len(x) - n, begin + reach) + 1):
            head = x[at:at + n].mean(axis=1)
            score = float(np.dot(tail, head)) / (float(np.linalg.norm(head)) + 1e-9)
            if score > best_score:
                best, best_score = at, score
        piece = x[best:min(len(x), int(end * rate))]
        n = min(n, len(piece))
        t = np.linspace(0, np.pi / 2, n)[:, None]
        blend = out[len(out) - n:] * np.cos(t) ** 2 + piece[:n] * np.sin(t) ** 2
        out = np.concatenate([out[:len(out) - n], blend, piece[n:]])

    n = min(int(0.01 * rate), len(out))
    out[:n] *= np.linspace(0, 1, n)[:, None]
    n = min(int(fade * rate), len(out))
    if n > 0:
        out[len(out) - n:] *= np.linspace(1, 0, n)[:, None]
    return out


def crossfade_loop(x, rate, seconds):
    """
    `x` with its end blended into its start over `seconds` (equal power), so it
    repeats with no seam. Comes out that much shorter: the blend is the last
    stretch, and running off its end lands on the sample after the blended start.
    """
    c = min(int(seconds * rate), len(x) // 2)
    t = np.linspace(0, np.pi / 2, c)[:, None]
    blend = x[len(x) - c:] * np.cos(t) + x[:c] * np.sin(t)
    return np.concatenate([x[c:len(x) - c], blend])


def write_ogg(path, x, rate):
    """Ogg Vorbis at about q7, written in blocks (libsndfile can fall over on one huge write)."""
    import soundfile

    with soundfile.SoundFile(path, "w", rate, x.shape[1], format="OGG", subtype="VORBIS",
                             compression_level=OGG_COMPRESSION) as f:
        for i in range(0, len(x), rate * 10):
            f.write(x[i:i + rate * 10].astype(np.float32))


def process(src, dst_base, mode, opts=None):
    """
    Writes the processed file next to dst_base. Returns (path, content type, rms dB,
    seconds, signature): the signature stands in for the output's hash where that hash
    would change from run to run (an Ogg stream gets a random serial number), else None.
    `opts` are the file's options from the catalog (see the top of this file).
    """
    opts = opts or {}
    loop = opts.get("loop")
    if loop not in (None, "seamless", "crossfade"):
        raise ValueError(f'loop "{loop}": "seamless" or "crossfade"')
    ext = src.rsplit(".", 1)[-1].lower()
    if ext == "mp3":
        import soundfile

        x, rate = soundfile.read(src, always_2d=True)
        if mode == "music" and not opts:
            dst = dst_base + ".mp3"
            with open(src, "rb") as a, open(dst, "wb") as b:
                b.write(a.read())
            return dst, "audio/mpeg", rms_db(x), len(x) / rate, None
        # A sound effect, or music cut or looped: decoded, and treated as any wav from here
    else:
        x, rate = read_wav(src)
    if rate > 48000:
        raise ValueError(f"{rate} Hz: Roblox takes 48 kHz at most")
    x = to_stereo(x)
    if "join" in opts:
        x = join(x, rate, opts["join"], opts.get("crossfade", 0.4), opts.get("fade", TAIL_FADE))
    elif "clip" in opts:
        start, end = opts["clip"]
        # A loop's cut is its seam: no fade there
        x = clip(x, rate, start, end, 0.0 if loop else opts.get("fade", TAIL_FADE))
    max_gain = opts.get("maxGainDb", MAX_GAIN_DB)
    if mode in ("stereo", "mono"):
        # A loop keeps its edges: trimming or fading them would open a gap at the seam
        x = normalize(x, max_gain) if loop else trim_and_normalize(x, rate, max_gain)
    if mode == "mono" and x.shape[1] > 1:
        x = x.mean(axis=1, keepdims=True)
        x *= 10 ** ((PEAK_DB - db(float(np.abs(x).max()))) / 20)
    if loop == "crossfade":
        x = crossfade_loop(x, rate, opts.get("crossfade", 0.4))
    # How loud it plays is the whole take's: a lead-in left out does not change it
    rms = rms_db(x)
    if "from" in opts:
        x = cut_lead(x, rate, opts["from"])
    if mode == "music" and 44 + x.size * 2 >= MAX_BYTES:
        # Too long to go up as 16-bit wav: Ogg Vorbis, kept from an earlier run
        # only if it was made from this very source, as the signature written
        # beside it says. <Key>_<n> is a place in the catalog, not a file: a
        # newer encode of whatever held that place before is not this one.
        dst = dst_base + ".ogg"
        recipe = f"ogg:{OGG_COMPRESSION}:" + (f"from:{opts['from']}:" if "from" in opts else "")
        with open(src, "rb") as f:
            sig = hashlib.sha256(recipe.encode() + f.read()).hexdigest()
        stamp = dst + ".sha256"
        kept = False
        if os.path.exists(dst) and os.path.exists(stamp):
            with open(stamp, encoding="utf-8") as f:
                kept = f.read().strip() == sig
        if not kept:
            write_ogg(dst, x, rate)
            with open(stamp, "w", encoding="utf-8") as f:
                f.write(sig)
        return dst, "audio/ogg", rms, len(x) / rate, sig
    dst = dst_base + ".wav"
    write_wav16(dst, x, rate)
    return dst, "audio/wav", rms, len(x) / rate, None


def as_is_rms(src):
    """
    How loud a file put up by hand as it is (an "asset" entry) plays: its rms dB,
    untouched, over the stretch trim() would keep -- the measure a processed
    file's Volume is worked out from, without the processing.
    """
    if src.rsplit(".", 1)[-1].lower() == "mp3":
        import soundfile

        x, rate = soundfile.read(src, always_2d=True)
    else:
        x, rate = read_wav(src)
    return rms_db(trim(to_stereo(x), rate))


def catalog_volume(cat, rms):
    """The Volume a take `rms` dB loud plays at: about as loud as the rest of its category."""
    vol = 0.5 if rms is None else 0.5 * 10 ** ((cat["targetRms"] - rms) / 20)
    return round(min(max(vol, 0.1), 2.0), 2)


# ── duplicates ───────────────────────────────────────────────────────────


def fingerprint(path):
    """The audio itself, whatever file holds it: mono at FINGERPRINT_RATE, silence trimmed, unit length."""
    import soundfile

    x, rate = soundfile.read(path, dtype="float32", always_2d=True)
    m = x.mean(axis=1)
    step = max(1, int(round(rate / FINGERPRINT_RATE)))
    n = len(m) // step
    m = m[: n * step].reshape(n, step).mean(axis=1).astype(np.float64)
    loud = np.nonzero(np.abs(m) > 10 ** (SILENCE_DB / 20))[0]
    if len(loud):
        m = m[loud[0]: loud[-1] + 1]
    m -= m.mean()
    norm = np.linalg.norm(m)
    return m / norm if norm else m


def same_audio(a, b) -> bool:
    """Whether two fingerprints are the same sound, lined up at whatever offset suits them best."""
    size = 1 << (len(a) + len(b) - 1).bit_length()
    c = np.fft.irfft(np.fft.rfft(a, size) * np.conj(np.fft.rfft(b, size)), size)
    return float(np.abs(c).max()) >= DUPLICATE_SIMILARITY


AUDIO_EXTENSIONS = (".wav", ".mp3", ".ogg", ".flac")


def file_sha(path, cache={}):
    if path not in cache:
        with open(path, "rb") as f:
            cache[path] = hashlib.sha256(f.read()).hexdigest()
    return cache[path]


def equivalents(path, source_dirs):
    """
    Every file that holds the same audio as `path`, as far as the files
    themselves can say: byte-for-byte copies of it under any name, in any of
    the source dirs, and its twin in another format -- the pack ships many
    sounds as both X.wav and X.mp3 -- with the twin's own copies.
    """
    def copies(p):
        size = os.path.getsize(p)
        found = set()
        for d in source_dirs:
            for name in os.listdir(d):
                q = os.path.join(d, name)
                if (not name.startswith("._") and name.lower().endswith(AUDIO_EXTENSIONS)
                        and os.path.isfile(q) and os.path.getsize(q) == size and file_sha(q) == file_sha(p)):
                    found.add(os.path.normcase(os.path.abspath(q)))
        return found

    def twins(p):
        stem = os.path.splitext(p)[0]
        return {os.path.normcase(os.path.abspath(stem + ext)) for ext in AUDIO_EXTENSIONS
                if os.path.isfile(stem + ext)}

    same = copies(path) | {os.path.normcase(os.path.abspath(path))}
    for p in list(same):
        same |= twins(p)
    for p in list(same):
        same |= copies(p)
    return same


def find_duplicates(pending, lock, find_source, source_dirs):
    """
    The pending uploads that are audio Roblox already has -- under another name,
    in another format, processed another way -- or that an earlier pending one
    is. [id(row)] = {"entry": lock entry} or {"row": the earlier row}.

    Same audio is what the files say (equivalents) or, failing that, the same
    waveform (same_audio): a sound saved again, with nothing else changed.
    """
    import soundfile

    def norm(p):
        return os.path.normcase(os.path.abspath(p))

    def duration(path):
        try:
            return soundfile.info(path).duration
        except Exception:  # noqa: BLE001
            return None

    prints = {}

    def fp(path):
        if path not in prints:
            prints[path] = fingerprint(path)
        return prints[path]

    known = []
    for entry in lock.values():
        path = find_source(entry["file"])
        if path:
            known.append({"path": path, "dur": duration(path), "entry": entry})

    same = {}
    for r in pending:
        # Its own cut of a sound already up: meant to differ from it
        if r.get("recut"):
            continue
        path, dur = r["src"], duration(r["src"])
        files = equivalents(path, source_dirs)
        match = next((k for k in known if norm(k["path"]) in files), None)
        if not match:
            for k in known:
                if dur is None or k["dur"] is None or abs(k["dur"] - dur) > max(0.6, dur * 0.25):
                    continue
                if same_audio(fp(path), fp(k["path"])):
                    match = k
                    break
        if match:
            same[id(r)] = match
        else:
            known.append({"path": path, "dur": dur, "row": r})
    return same


# ── Roblox Open Cloud ────────────────────────────────────────────────────


def api_key():
    key = os.environ.get("ROBLOX_ASSET_KEY")
    if not key and sys.platform == "win32":
        import winreg

        for hive, sub in (
            (winreg.HKEY_CURRENT_USER, r"Environment"),
            (winreg.HKEY_LOCAL_MACHINE, r"SYSTEM\CurrentControlSet\Control\Session Manager\Environment"),
        ):
            try:
                with winreg.OpenKey(hive, sub) as k:
                    key = winreg.QueryValueEx(k, "ROBLOX_ASSET_KEY")[0]
                    break
            except OSError:
                pass
    if not key:
        sys.exit("ROBLOX_ASSET_KEY is not set")
    return key


class QuotaError(Exception):
    pass


def http(method, url, key, body=None, headers=None):
    req = urllib.request.Request(url, data=body, method=method)
    req.add_header("x-api-key", key)
    for k, v in (headers or {}).items():
        req.add_header(k, v)
    for attempt in range(6):
        try:
            with urllib.request.urlopen(req, timeout=120) as r:
                return json.loads(r.read() or b"{}")
        except urllib.error.HTTPError as e:
            text = e.read().decode("utf-8", "replace")
            if e.code == 429 or e.code >= 500:
                wait = int(e.headers.get("Retry-After") or 0) or 2 ** (attempt + 1)
                if e.code == 429 and ("quota" in text.lower() or "limit" in text.lower()) and attempt >= 2:
                    raise QuotaError(f"HTTP {e.code}: {text[:300]}")
                print(f"    HTTP {e.code}, retrying in {wait}s")
                time.sleep(wait)
                continue
            if "quota" in text.lower() or "exceeded" in text.lower():
                raise QuotaError(f"HTTP {e.code}: {text[:300]}")
            raise RuntimeError(f"HTTP {e.code}: {text[:500]}") from None
    raise RuntimeError(f"{method} {url} kept failing")


def grant(asset_ids, universe_id, key):
    """Lets experience `universe_id` use the assets. Returns [(asset id, error code)] for any refused."""
    refused = []
    for i in range(0, len(asset_ids), GRANT_BATCH):
        body = {
            "subjectType": "Universe",
            "subjectId": str(universe_id),
            "action": "Use",
            "requests": [{"assetId": int(a)} for a in asset_ids[i:i + GRANT_BATCH]],
        }
        res = http("PATCH", PERMISSIONS_URL, key, json.dumps(body).encode(), {"Content-Type": "application/json"})
        refused += [(str(e.get("assetId")), e.get("code")) for e in res.get("errors") or []]
    return refused


def grant_all(asset_ids, universes, key):
    for universe in universes:
        refused = grant(asset_ids, universe, key)
        print(f"Experience {universe}: {len(asset_ids) - len(refused)} of {len(asset_ids)} sounds shared")
        for asset_id, code in refused:
            print(f"    refused rbxassetid://{asset_id}: {code}")


def upload(path, ctype, display, description, creator, key):
    request = {
        "assetType": "Audio",
        "displayName": display,
        "description": description,
        "creationContext": {"creator": creator},
    }
    boundary = uuid.uuid4().hex
    with open(path, "rb") as f:
        content = f.read()
    body = b"".join(
        [
            f"--{boundary}\r\nContent-Disposition: form-data; name=\"request\"\r\n"
            f"Content-Type: application/json\r\n\r\n".encode(),
            json.dumps(request).encode(),
            f"\r\n--{boundary}\r\nContent-Disposition: form-data; name=\"fileContent\"; "
            f"filename=\"{os.path.basename(path)}\"\r\nContent-Type: {ctype}\r\n\r\n".encode(),
            content,
            f"\r\n--{boundary}--\r\n".encode(),
        ]
    )
    op = http("POST", ASSETS_URL, key, body, {"Content-Type": f"multipart/form-data; boundary={boundary}"})
    op_id = op.get("operationId") or op.get("path", "").split("/")[-1]
    for _ in range(60):
        if op.get("done"):
            break
        time.sleep(2)
        op = http("GET", OPERATIONS_URL + op_id, key)
    if not op.get("done"):
        raise RuntimeError(f"operation {op_id} did not finish")
    if "error" in op:
        raise RuntimeError(f"upload failed: {json.dumps(op['error'])[:500]}")
    res = op.get("response", {})
    state = (res.get("moderationResult") or {}).get("moderationState", "?")
    return res["assetId"], state


# ── Luau ─────────────────────────────────────────────────────────────────


def luau_string(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def write_luau(path, catalog, rows):
    cats = catalog["categories"]
    out = [
        "--!strict",
        "-- GENERATED by audio/build.py from audio/catalog.json. Do not edit by hand:",
        "-- change the catalog and run `python audio/build.py --upload`.",
        "--",
        "-- [Key] = how SoundController plays it. Volume is per variant, set so every",
        "-- variant of a category comes out about as loud as the rest of it.",
        "",
        "export type Variant = { Id: string, Volume: number }",
        "export type Entry = {",
        "\tCategory: string,",
        "\tLooped: boolean,",
        "\tRollOff: { number }?,",
        "\tRollOffMode: string?,",
        "\tVariants: { Variant },",
        "}",
        "",
        "local SoundCatalog: { [string]: Entry } = {",
    ]
    missing = []
    # Turned down by Roblox's moderation: never played, so left out (--check
    # brings the moderation states up to date)
    rejected = [r for r in rows if r.get("rejected")]
    for s in catalog["sounds"]:
        variants = [r for r in rows if r["key"] == s["key"] and r.get("assetId") and not r.get("rejected")]
        if not variants:
            missing.append(s["key"])
            continue
        roll = s.get("rollOff", cats[s["category"]]["rollOff"])
        out.append(f"\t{s['key']} = {{")
        out.append(f"\t\tCategory = {luau_string(s['category'])},")
        out.append(f"\t\tLooped = {'true' if s.get('looped') else 'false'},")
        if roll:
            out.append(f"\t\tRollOff = {{ {roll[0]}, {roll[1]} }},")
        if s.get("rollOffMode"):
            out.append(f"\t\tRollOffMode = {luau_string(s['rollOffMode'])},")
        out.append("\t\tVariants = {")
        for v in variants:
            out.append(f"\t\t\t{{ Id = \"rbxassetid://{v['assetId']}\", Volume = {v['volume']} }}, -- {v['file']}")
        out.append("\t\t},")
        out.append("\t},")
    out.append("}")
    if missing:
        out.append("")
        out.append("-- Not uploaded yet: " + ", ".join(missing))
    if rejected:
        out.append("")
        out.append("-- Rejected by Roblox moderation, so left out:")
        for r in rejected:
            out.append(f"--   {r['key']}: {r['file']} (rbxassetid://{r['assetId']})")
    out.append("")
    out.append("return SoundCatalog")
    out.append("")
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(out))
    return missing


# ── main ─────────────────────────────────────────────────────────────────


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--upload", action="store_true", help="upload what Roblox does not have yet")
    ap.add_argument("--limit", type=int, default=0, help="upload at most this many this run")
    ap.add_argument("--check", action="store_true", help="refresh the moderation state of every upload")
    ap.add_argument("--grant", nargs="*", metavar="UNIVERSE_ID",
                    help="let these experiences (default: the catalog's) use every upload")
    args = ap.parse_args()

    with open(CATALOG, encoding="utf-8") as f:
        catalog = json.load(f)
    lock = {}
    if os.path.exists(LOCK):
        with open(LOCK, encoding="utf-8") as f:
            lock = json.load(f)
    experiences = [str(u) for u in catalog.get("experiences", [])]

    if args.grant is not None:
        universes = args.grant or experiences
        if not universes:
            sys.exit('No experience given, and none in catalog.json "experiences"')
        grant_all(sorted({e["assetId"] for e in lock.values()}), universes, api_key())
        return

    if args.check:
        key = api_key()
        for entry in lock.values():
            res = http("GET", f"{ASSETS_URL}/{entry['assetId']}?readMask=moderationResult", key)
            entry["moderation"] = (res.get("moderationResult") or {}).get("moderationState", "?")
            if entry["moderation"] != "Approved":
                print(f"  {entry['moderation']:10} {entry['key']:16} rbxassetid://{entry['assetId']}  {entry['file']}")
        with open(LOCK, "w", encoding="utf-8", newline="\n") as f:
            json.dump(lock, f, indent="\t", sort_keys=True)
        states = {}
        for entry in lock.values():
            states[entry["moderation"]] = states.get(entry["moderation"], 0) + 1
        print("Moderation:", ", ".join(f"{n} {s}" for s, n in sorted(states.items())))
        return

    for s in catalog["sounds"]:
        mode = s.get("rollOffMode")
        if mode is not None and mode not in ROLL_OFF_MODES:
            sys.exit(f'{s["key"]}: rollOffMode "{mode}" is not one of {", ".join(ROLL_OFF_MODES)}')

    source_dirs = [os.path.normpath(os.path.join(HERE, d))
                   for d in catalog.get("sourceDirs") or [catalog["sourceDir"]]]
    build_dir = os.path.normpath(os.path.join(HERE, catalog["buildDir"]))
    os.makedirs(build_dir, exist_ok=True)

    def find_source(name):
        for d in source_dirs:
            path = os.path.join(d, name)
            if os.path.isfile(path):
                return path
        return None

    rows = []
    errors = 0
    for s in catalog["sounds"]:
        cat = catalog["categories"][s["category"]]
        for i, entry in enumerate(s["files"], 1):
            # A plain name, or {"file": name, ...options}
            name, opts = (entry, None) if isinstance(entry, str) else (entry["file"], entry)
            row = {"key": s["key"], "file": name, "priority": s.get("priority", 3), "note": s.get("note", "")}
            # A new cut of its recording, its start left out or otherwise
            if opts and (opts.get("recut") or "from" in opts):
                row["recut"] = True
            try:
                src = find_source(name)
                if not src:
                    raise ValueError("not found in any of the catalog's sourceDirs")
                row["src"] = src
                if opts and "asset" in opts:
                    # Put up by hand, as the file is: that asset, as loud as it plays
                    extra = sorted(set(opts) - {"file", "asset"})
                    if extra or not str(opts["asset"]).isdigit():
                        raise ValueError('"asset" is an asset id, played as it was put up: '
                                         + (", ".join(extra) + " can't apply" if extra else "not a number"))
                    row.update(assetId=str(opts["asset"]), volume=catalog_volume(cat, as_is_rms(src)))
                    rows.append(row)
                    continue
                path, ctype, rms, secs, sig = process(
                    src, os.path.join(build_dir, f"{s['key']}_{i}"), cat["process"],
                    {k: v for k, v in opts.items() if k not in ("file", "recut")} if opts else None,
                )
                size = os.path.getsize(path)
                if size >= MAX_BYTES:
                    raise ValueError(f"{size / 1e6:.1f} MB after processing: Roblox takes under 20 MB")
                if secs and secs >= 7 * 60:
                    raise ValueError(f"{secs:.0f} s long: Roblox takes under 7 minutes")
                sha = sig
                if not sha:
                    with open(path, "rb") as f:
                        sha = hashlib.sha256(f.read()).hexdigest()
                row.update(path=path, ctype=ctype, sha=sha, bytes=size, secs=secs,
                           volume=catalog_volume(cat, rms))
                if sha in lock:
                    row["assetId"] = lock[sha]["assetId"]
            except Exception as e:  # noqa: BLE001 -- reported, the rest carries on
                row["error"] = str(e)
                errors += 1
            rows.append(row)

    def save_lock():
        with open(LOCK, "w", encoding="utf-8", newline="\n") as f:
            json.dump(lock, f, indent="\t", sort_keys=True)

    # `r`'s processed file is asset `asset_id`, for it and every row like it
    def settle(r, asset_id, state, duplicate_of=None):
        lock[r["sha"]] = {"assetId": str(asset_id), "key": r["key"], "file": r["file"],
                          "moderation": state, "uploaded": time.strftime("%Y-%m-%d %H:%M:%S")}
        if duplicate_of:
            lock[r["sha"]]["duplicateOf"] = duplicate_of
        save_lock()
        for other in rows:
            if other.get("sha") == r["sha"]:
                other["assetId"] = str(asset_id)

    # One upload per distinct processed file, most important first
    pending, seen = [], set()
    for r in sorted(rows, key=lambda r: r["priority"]):
        if "sha" in r and "assetId" not in r and r["sha"] not in seen:
            seen.add(r["sha"])
            pending.append(r)

    # ...and none of the same audio as something already up, or as another of them
    same = find_duplicates(pending, lock, find_source, source_dirs) if pending else {}
    later = []
    for r in pending:
        match = same.get(id(r))
        if match and "entry" in match:
            entry = match["entry"]
            settle(r, entry["assetId"], entry.get("moderation", "?"), entry["file"])
            print(f"  same audio as {entry['file']}: {r['key']} <- {r['file']} reuses rbxassetid://{entry['assetId']}")
        elif match:
            r["sameAs"] = match["row"]
            later.append(r)
            print(f"  same audio as {match['row']['file']}: {r['key']} <- {r['file']} will reuse its upload")
    pending = [r for r in pending if id(r) not in same]

    print(f"{len(catalog['sounds'])} sounds, {len(rows)} files, {errors} errors, "
          f"{len({r['sha'] for r in rows if 'sha' in r})} distinct files, {len(pending)} new to upload")
    for r in rows:
        if "error" in r:
            print(f"  ERROR {r['key']}: {r['file']}: {r['error']}")

    if args.upload and pending:
        key = api_key()
        todo = pending[: args.limit] if args.limit else pending
        uploaded = []
        print(f"Uploading {len(todo)}...")
        for n, r in enumerate(todo, 1):
            display = f"BFO {r['key']}"[:50]
            desc = f"Bomb For Oil: {r['note']}"[:1000]
            print(f"  [{n}/{len(todo)}] {r['key']} <- {r['file']} ({r['bytes'] / 1e6:.1f} MB)", flush=True)
            try:
                asset_id, state = upload(r["path"], r["ctype"], display, desc, catalog["creator"], key)
            except QuotaError as e:
                print(f"  STOPPED: Roblox upload quota reached. {e}")
                break
            except Exception as e:  # noqa: BLE001
                print(f"    FAILED: {e}")
                continue
            settle(r, asset_id, state)
            print(f"    -> rbxassetid://{asset_id} ({state})", flush=True)
            uploaded.append(str(asset_id))
        # The same audio as one just uploaded: that upload, not another
        for r in later:
            original = r["sameAs"]
            if original.get("assetId"):
                settle(r, original["assetId"], lock[original["sha"]]["moderation"], original["file"])
        # Private until shared: the game's experiences may use them straight away
        if uploaded and experiences:
            grant_all(uploaded, experiences, key)
    elif pending:
        print("Would upload (run with --upload):")
        for r in pending:
            print(f"  p{r['priority']} {r['key']:16} {r['bytes'] / 1e6:5.1f} MB  {r['file']}")

    for r in rows:
        if r.get("sha") in lock and lock[r["sha"]].get("moderation") == "Rejected":
            r["rejected"] = True
            print(f"  REJECTED by moderation, left out: {r['key']} <- {r['file']}")

    out = os.path.normpath(os.path.join(HERE, catalog["output"]))
    missing = write_luau(out, catalog, rows)
    print(f"Wrote {os.path.relpath(out, os.path.dirname(HERE))}"
          + (f" ({len(missing)} keys still waiting on uploads)" if missing else ""))


if __name__ == "__main__":
    main()
