"""Builds the dictionary files of the bundled language packs (Keyboard/Languages).

    python -X utf8 scripts/make_languages.py

Sources are downloaded once into build/languages (not committed):
- Pinyin: github.com/rime/rime-pinyin-simp, from Android's Pinyin IME (Apache 2.0)
- Malay:  github.com/hermitdave/FrequencyWords, OpenSubtitles 2018 (CC BY-SA 4.0)
Licence notes: ThirdParty/languages-LICENSE.md

Both outputs are text files with one entry per line, sorted by the bytes of the
key (everything before the tab). The keyboard finds entries by binary search
without loading the file into memory (see SortedLines in Dictionary.swift).
"""
import re
import urllib.request
from collections import defaultdict
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CACHE = ROOT / "build" / "languages"
OUT = ROOT / "Keyboard" / "Languages"
FREQ = "https://raw.githubusercontent.com/hermitdave/FrequencyWords/master/content/2018/{0}/{0}_50k.txt"
SOURCES = {
    "pinyin_simp.dict.yaml":
        "https://raw.githubusercontent.com/rime/rime-pinyin-simp/master/pinyin_simp.dict.yaml",
    "ms.txt": FREQ.format("ms"),
    "en.txt": FREQ.format("en"),
    "id.txt": FREQ.format("id"),
}


def fetch(name):
    path = CACHE / name
    if not path.exists():
        with urllib.request.urlopen(SOURCES[name], timeout=30) as reply:
            path.write_bytes(reply.read())


def write(name, lines):
    data = "".join(line + "\n" for line in sorted(lines, key=lambda l: l.split("\t")[0].encode()))
    (OUT / name).write_bytes(data.encode("utf-8"))
    print(f"{name}: {len(lines)} lines, {len(data.encode('utf-8')) / 1e6:.2f} MB")


def pinyin():
    """ "ni hao<tab>你好 20728 …", most used word first."""
    words = defaultdict(dict)
    for line in (CACHE / "pinyin_simp.dict.yaml").read_text(encoding="utf-8").splitlines():
        parts = line.split("\t")
        if line.startswith("#") or len(parts) != 3:
            continue
        word, key, weight = parts[0], parts[1], int(parts[2])
        # "n", "m", "ng" and "hm" (grunts) would split ordinary words in odd places.
        if weight == 0 or {"n", "m", "ng", "hm"} & set(key.split()):
            continue
        words[key][word] = max(weight, words[key].get(word, 0))
    write("zh-Hans.dict.txt", [
        key + "\t" + " ".join(f"{w} {n}" for w, n in sorted(found.items(), key=lambda x: -x[1]))
        for key, found in words.items()])


def frequencies(name):
    rows = [l.split() for l in (CACHE / name).read_text(encoding="utf-8").splitlines()]
    total = sum(int(n) for _, n in rows)
    return {w: int(n) for w, n in rows}, total


def malay():
    """ "makan<tab>12345". Subtitles hold English words, names and Indonesian;
    a word much more common there than in Malay is left out."""
    ms, ms_total = frequencies("ms.txt")
    en, en_total = frequencies("en.txt")
    ind, ind_total = frequencies("id.txt")
    lines = []
    for word, count in ms.items():
        share = count / ms_total
        if not re.fullmatch(r"[a-z]{2,20}", word) or count < 15:
            continue
        if en.get(word, 0) / en_total > share or ind.get(word, 0) / ind_total > 6 * share:
            continue
        lines.append(f"{word}\t{count}")
    write("ms.dict.txt", lines)


if __name__ == "__main__":
    CACHE.mkdir(parents=True, exist_ok=True)
    OUT.mkdir(parents=True, exist_ok=True)
    with ThreadPoolExecutor() as pool:
        list(pool.map(fetch, SOURCES))
    pinyin()
    malay()
