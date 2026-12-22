"""Build the EigenType English lookup table, preferring typed abbreviations over definitions."""
from pathlib import Path
entries = {}
for name in ['en.dict.yaml','en_ext.dict.yaml','cn_en.txt']:
    for line in (Path('Vendor/Data')/name).read_text().splitlines():
        if line.startswith('#') or '\t' not in line: continue
        word, code, *_ = line.split('\t')
        if len(code) >= 2 and code.isascii() and code.isalnum() and word:
            key = code.lower()
            rank = (word.lower() == key, word.lower() == key and not word.islower(), ' ' not in word)
            if key not in entries or rank >= entries[key][0]:
                entries[key] = (rank,word)
Path('.build/english.tsv').write_text(''.join(f'{code}\t{pair[1]}\n' for code,pair in entries.items()))
