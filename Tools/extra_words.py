"""Select lower-weight, unambiguous readings for the bundled fallback vocabulary."""
from collections import defaultdict
from pathlib import Path

root = Path('Vendor/Data/cn_dicts')
def entries(path):
    with path.open(encoding='utf-8') as f:
        for row in f:
            fields = row.rstrip().split('\t')
            if not row.startswith('#') and len(fields) >= 2:
                yield fields[0], fields[1]

# The upstream supplement has no pinyin. As with the Rime character table,
# readings at least 5% as frequent as the strongest one are plausible.
readings = defaultdict(dict)
for line in (root / '8105.dict.yaml').read_text().splitlines():
    fields = line.split('\t')
    if len(fields) == 3 and len(fields[0]) == 1 and fields[2].isdigit():
        readings[fields[0]][fields[1]] = int(fields[2])
single = {}
for char, freq in readings.items():
    best = max(freq.values())
    if sum(20 * weight >= best for weight in freq.values()) == 1:
        single[char] = max(freq, key=freq.get)

# Protect both the spelling and the word of an established entry. The daily
# table supplies explicit readings for common exceptions, including polyphones.
existing = set()
codes = set()
for path in [root / 'base.dict.yaml',root / 'ext.dict.yaml',Path('Assets/Rime/daily.dict.yaml')]:
    for word, reading in entries(path):
        existing.add(word)
        codes.add(reading.replace(' ', ''))

count = 0
out = Path('.build/dictionary/source/extra.dict.yaml')
with out.open('w', encoding='utf-8') as f:
    f.write('---\nname: extra\nversion: "1.0"\nsort: by_weight\n...\n')
    for word, _ in entries(root / 'tencent.dict.yaml'):
        if not 3 <= len(word) <= 6 or word in existing:
            continue
        try:
            parts = [single[ch] for ch in word]
        except KeyError:
            continue
        if ''.join(parts) in codes:
            continue
        f.write(f"{word}\t{' '.join(parts)}\t15\n")
        count += 1
print(count, 'supplementary dictionary entries')
