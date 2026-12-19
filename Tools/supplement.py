"""Prepare read-only Chinese auxiliary tables for the IMK service."""
from pathlib import Path
import sqlite3
base = Path('Vendor/Data')
def read(name):
    for line in (base / name).read_text().splitlines():
        if line.startswith('#') or '\t' not in line: continue
        fields = line.split('\t')
        if len(fields) >= 2: yield fields
freq = {}
for row in read('cn_dicts/8105.dict.yaml'):
    if len(row)>2 and row[2].isdigit(): freq[row[0]]=max(freq.get(row[0],0),int(row[2]))
db = sqlite3.connect('.build/supplement.db')
for source,table in [('radical_pinyin.dict.yaml','radical'),('stroke.dict.yaml','stroke')]:
    db.execute('drop table if exists '+table)
    db.execute('create table '+table+'(code text, word text, freq integer, primary key(code,word)) without rowid')
    db.executemany('insert or ignore into '+table+' values(?,?,?)',
        ((c.replace("'",'').replace(" ",""),w,freq.get(w,0)) for w,c,*_ in read(source)))
db.execute('drop table if exists emoji')
db.execute('create table emoji(word text primary key,symbols text) without rowid')
db.executemany('insert or ignore into emoji values(?,?)',
               ((w,' '.join(e.split()[1:4])) for w,e,*_ in read('emoji.txt')))
db.commit()
for q in ["select word from radical where code='jiji' order by freq desc limit 5","select word from stroke where code='nnzzsh' order by freq desc limit 5"]:
    print(' '.join(x[0] for x in db.execute(q)))
db.close()
