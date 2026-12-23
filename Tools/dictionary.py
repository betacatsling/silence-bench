import csv, json, sys, re
from pathlib import Path
# Input: https://raw.githubusercontent.com/skywind3000/ECDICT/master/ecdict.csv
data=[]
with open(sys.argv[1],encoding='utf8') as f:
    for r in csv.DictReader(f):
        w=r['word']
        if not re.fullmatch("[a-z][a-z'-]+",w) or not r['translation']:continue
        rank=int(r['frq'] or 0) or int(r['bnc'] or 0) or 999999
        tags=r['tag'].split()
        if rank>25000 and not tags:continue
        d=dict(word=w,meaning=r['translation'].replace('\\n','\n'),tags=r['tag'])
        if r['phonetic']:d['ipa']='/'+r['phonetic']+'/'
        if r['definition']:d['definition']=r['definition'].split('\\n')[0]
        data.append((rank,d))
data.sort(key=lambda p:p[0])
print(len(data),{k:sum(k in d['tags'].split() for _,d in data) for k in 'cet4 cet6 ky ielts toefl gre'.split()})
Path('Resources/Dictionary.json').write_text(json.dumps([d for _,d in data],ensure_ascii=False,separators=(',',':')))
