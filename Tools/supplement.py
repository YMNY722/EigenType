"""Prepare read-only Chinese auxiliary tables for the IMK service."""
from pathlib import Path
import sqlite3
base = Path('Vendor/Data')
def read(name):
    for line in (base / name).read_text().splitlines():
        if line.startswith('#') or '\t' not in line: continue
        fields = line.split('\t')
        if len(fields) >= 2: yield fields
freq, readings = {}, {}
for row in read('cn_dicts/8105.dict.yaml'):
    if len(row)>2 and row[2].isdigit() and int(row[2]) > freq.get(row[0], -1):
        freq[row[0]] = int(row[2])
        readings[row[0]] = row[1]
db = sqlite3.connect('.build/supplement.db')
for source,table in [('radical_pinyin.dict.yaml','radical'),('stroke.dict.yaml','stroke')]:
    db.execute('drop table if exists '+table)
    db.execute('create table '+table+'(code text, word text, freq integer, primary key(code,word)) without rowid')
    db.executemany('insert or ignore into '+table+' values(?,?,?)',
        ((c.replace("'",'').replace(" ",""),w,freq.get(w,0)) for w,c,*_ in read(source)))
# Build the reverse index once, independent of the user's top Chinese candidate.
symbols = {w: e.split()[1:] for w,e,*_ in read('emoji.txt')}
symbols.update({'笑哭':['😂','🤣'], '哈哈哈':['😂','🤣','😄'], '晚安':['🌙','😴'],
                '生日快乐':['🎂','🎉','🥳'], '捂脸':['🤦','🤦‍♀️','🤦‍♂️'], '比心':['🫶','🫰','💕']})
for w,c,*_ in read('cn_dicts/base.dict.yaml'):
    if w in symbols and len(w)>1:
        readings[w] = c.replace(' ','')
db.executescript("""
DROP TABLE IF EXISTS emoji;
CREATE TABLE emoji(word TEXT PRIMARY KEY,code TEXT,symbols TEXT) WITHOUT ROWID;
CREATE INDEX emoji_by_code ON emoji(code);
""")
for word, icons in symbols.items():
    code = readings.get(word) or ''.join(readings.get(c,c) for c in word).lower()
    db.execute('INSERT INTO emoji VALUES(?,?,?)',(word,code,' '.join(icons)))
db.commit()
for q in ["select word from radical where code='jiji' order by freq desc limit 5","select word from stroke where code='nnzzsh' order by freq desc limit 5"]:
    print(' '.join(x[0] for x in db.execute(q)))
db.close()
