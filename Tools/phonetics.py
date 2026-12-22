"""Build the local pinyin spellings and phrase boundaries from the shipped Rime data."""
from pathlib import Path
import sqlite3
from collections import Counter, defaultdict
from math import log1p

root = Path('Vendor/Data/cn_dicts')
def records(name):
    directory = Path('Assets/Rime') if name == 'daily' else root
    for row in (directory/(name+'.dict.yaml')).open():
        fields = row.rstrip().split('\t')
        if row.startswith('#') or len(fields)<3 or not fields[2].isdigit(): continue
        word, syllables = fields[0], fields[1].split()
        code = ''.join(syllables)
        if not (code.isascii() and code.isalpha() and len(word)==len(syllables)): continue
        yield word,syllables,int(fields[2])

# One operation per pronunciation. Variants are deduplicated by cost.
letters = {x[0] for _,x,_ in records('8105')}
for syllable in ['m','n','ng','hm','hng']: letters.discard(syllable)
rows = ['qwertyuiop','asdfghjkl','zxcvbnm']
points = {ch:(i+[0,0.25,0.75][r],r) for r,row in enumerate(rows) for i,ch in enumerate(row)}
near = {ch:[c for c,(a,b) in points.items() if c!=ch and abs(x-a)<=1 and abs(y-b)<=1] for ch,(x,y) in points.items()}
edits = {}
def add(typed,right,cost):
    if typed and typed!=right:
        k = (typed,right)
        edits[k] = min(cost,edits.get(k,100))
for syl in sorted(letters):
    for i,ch in enumerate(syl):
        add(syl[:i]+syl[i+1:],syl,10 if 0<i<len(syl)-1 else 15)
        if i+1<len(syl):
            add(syl[:i]+syl[i+1]+ch+syl[i+2:],syl,7)
        for other in near.get(ch,[]):
            add(syl[:i]+other+syl[i+1:],syl,12)
        for other in [ch]+near.get(ch,[]):
            add(syl[:i]+other+syl[i:],syl,7 if other==ch else 13)
            add(syl[:i+1]+other+syl[i+1:],syl,7 if other==ch else 13)
with Path('.build/spellings.tsv').open('w') as f:
    f.write(' '.join(sorted(letters))+'\n')
    for (bad,good),penalty in sorted(edits.items()):
        f.write(f'{bad}\t{good}\t{penalty}\n')

db=sqlite3.connect('.build/phonetics.db')
db.executescript('''
PRAGMA journal_mode=OFF;
PRAGMA synchronous=OFF;
PRAGMA cache_size=-100000;
DROP TABLE IF EXISTS sound;
DROP TABLE IF EXISTS context;
CREATE TABLE sound(code TEXT, word TEXT, weight INTEGER, PRIMARY KEY(code,word)) WITHOUT ROWID;
CREATE TABLE context(code TEXT, leftPart TEXT, rightPart TEXT, weight INTEGER, PRIMARY KEY(code,leftPart,rightPart)) WITHOUT ROWID;
''')
# A precise everyday reading should block unrelated spelling repairs. The
# large, low-frequency supplement is for decoding, not for guessing typos.
sounds = {}
for source in ('base','daily'):
    for w,syllables,count in records(source):
        if 2 <= len(w) <= 10 and count >= 100:
            key = (''.join(syllables), w)
            sounds[key] = max(sounds.get(key, 0), count)
sounds = [(k,w,n) for (k,w),n in sounds.items()]
ambiguous=defaultdict(int)
for code,word,_ in sounds:
    ambiguous[code]+=1
db.executemany('insert or ignore into sound values(?,?,?)', sorted(sounds))
def pairs():
    for name in ('base','ext','daily'):
        for w,syllables,count in records(name):
            if not 3<=len(w)<=8:continue
            for i in range(1,len(w)):
                a,b=w[:i],w[i:]
                if len(a)>5 or len(b)>5 or len(b)==1:continue
                code=''.join(syllables[i:])
                if ambiguous.get(code,0)>1 and (len(a)>=2 or count>=2500):
                    yield (code,a,b,count)
db.executemany('insert or ignore into context values(?,?,?,?)',sorted(pairs()))
# Train an interpolated character model on the bundled phrases only. Store
# the discounted log lift above the shorter history, not raw corpus counts.
# P(c|ab) / P(c|b) = count(abc) * count(b) / (count(ab) * count(bc)).
counts = Counter()
for source in ('base', 'ext', 'daily'):
    for phrase, _, frequency in records(source):
        if len(phrase) < 2: continue
        # Dictionary frequencies vary by orders of magnitude across sources.
        weight = log1p(max(1, frequency))
        for i, ch in enumerate(phrase):
            counts[ch] += weight
            if i >= 1: counts[phrase[i-1:i+1]] += weight
            if i >= 2: counts[phrase[i-2:i+1]] += weight

total = sum(n for g,n in counts.items() if len(g) == 1)
def gains():
    for g,n in counts.items():
        if len(g) == 1: continue
        # Interpolate with the shorter history when evidence is scarce.
        prior = counts[g[:-1]] * counts[g[1:]] / (total if len(g)==2 else counts[g[1]])
        support = n / (n + 12)
        gain = log1p(support * (n / prior - 1))
        if gain * support >= 0.45:
            yield g, round(min(7, gain) * support * 100)
db.execute("DROP TABLE IF EXISTS grams")
db.execute("CREATE TABLE grams(gram TEXT PRIMARY KEY, gain INTEGER) WITHOUT ROWID")
db.executemany("INSERT INTO grams VALUES(?,?)", sorted(gains()))
print(db.execute("SELECT count(*) FROM grams").fetchone()[0], "language model entries")
db.commit()
print(len(letters),'syllables,',len(sounds),'words,',db.execute('select count(*) from context').fetchone()[0],'context rules')
db.close()
