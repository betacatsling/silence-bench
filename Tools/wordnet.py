"""Build the local reference index from NLTK's copy of Princeton WordNet 3.0."""
import sys, zipfile, sqlite3
from pathlib import Path

root=Path(__file__).resolve().parent.parent/'Resources'
z=zipfile.ZipFile(sys.argv[1])
(root/'WordNet-LICENSE.txt').write_bytes(z.read('wordnet/LICENSE'))
def records(name):
    for line in z.read('wordnet/'+name).decode('utf-8').splitlines():
        if line and not line.startswith(' '):
            yield line
db=sqlite3.connect(root/'WordNet.sqlite')
with db:
    db.executescript('''
        DROP TABLE IF EXISTS entries;
        CREATE TABLE entries(term TEXT NOT NULL, body TEXT NOT NULL);
    ''')
    for pos in ['noun','verb','adj','adv']:
        gloss={}
        for row in records('data.'+pos):
            head,definition=row.split('|',1)
            fields=head.split()
            names=[w.replace('_',' ') for w in fields[4:4+2*int(fields[3],16):2]]
            gloss[fields[0]]=definition.strip(),names
        for row in records('index.'+pos):
            fields=row.split()
            term=fields[0].replace('_',' ')
            for offset in fields[-int(fields[2]):]:
                meaning,names=gloss[offset]
                synonyms=', '.join(w for w in names if w.lower()!=term)
                body=pos+'  ·  '+meaning+ ('\n≈ '+synonyms if synonyms else '')
                db.execute('INSERT INTO entries VALUES(?,?)',(term,body))
    db.execute('CREATE INDEX by_term ON entries(term)')
print(db.execute('select count(distinct term), count(*) from entries').fetchone())
