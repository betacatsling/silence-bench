"""Local MDict import. Use the unmodified mdict-utils reader in an isolated process."""
from pathlib import Path
import sys, sqlite3, re, html, contextlib, unicodedata, os
sys.path.insert(0, str(Path(__file__).resolve().parent))
from mdictbase.readmdict import MDX, MDD


def normalize(s):
    return unicodedata.normalize("NFC", s.strip().lower().replace("’", "'"))


def path_key(s):
    return normalize(s.replace(chr(92), "/").lstrip("/"))


def pair(source):
    root=source.parent
    if source.suffix.lower()==".mdd":
        possible=[p for p in root.iterdir() if p.suffix.lower()==".mdx" and
                  re.fullmatch(re.escape(p.stem)+r"(?:\.\d+)?",source.stem,re.I)]
        if not possible:
            raise ValueError("请将资源包和同名 MDX 放在一起，再选择 MDX。")
        source=max(possible,key=lambda p:len(p.stem))
    if source.suffix.lower()!=".mdx" or not source.is_file():
        raise ValueError("没有找到 MDX 文件。")
    mdds=sorted(p for p in root.iterdir() if p.is_file() and
                re.fullmatch(re.escape(source.stem)+r"(?:\.\d+)?\.mdd",p.name,re.I))
    return source,mdds


def convert(source,dest):
    main,resources=pair(source)
    entries=MDX(str(main),substyle=True)
    index=sqlite3.connect(dest)
    with contextlib.closing(index), index:
        index.executescript("""
            CREATE TABLE entries(term TEXT NOT NULL,body TEXT NOT NULL);
            CREATE TABLE resources(path TEXT PRIMARY KEY,content BLOB NOT NULL) WITHOUT ROWID;
            CREATE TABLE related(term TEXT NOT NULL,head TEXT NOT NULL, PRIMARY KEY(term,head)) WITHOUT ROWID;
            CREATE TABLE mdict_info(name TEXT PRIMARY KEY, value TEXT);
        """)
        count=0
        for key,data in entries.items():
            key=normalize(key.decode("utf8"))
            body=data.decode("utf8",errors="replace").strip("\x00\r\n ")
            if not key or not body:
                continue
            index.execute("INSERT INTO entries VALUES(?,?)",(key,body))
            count+=1
            if "_" in key:
                index.execute("INSERT OR IGNORE INTO related VALUES(?,?)",(key.replace("_"," "),key))
            for name in re.findall(r'vExplain_r["\x27][^>]*>\s*<b[^>]*>([^<]{1,100})</b>',body):
                index.execute("INSERT OR IGNORE INTO related VALUES(?,?)",(normalize(html.unescape(name)),key))
        if count==0:
            raise ValueError("词典为空。")
        index.execute("CREATE INDEX by_term ON entries(term)")
        for p in resources:
            for k,b in MDD(str(p)).items():
                index.execute("INSERT OR REPLACE INTO resources VALUES(?,?)",(path_key(k.decode("utf8")),b))
        # Sidecar styles are limited to the matching stem and the source directory.
        for ext in (".css",".png",".jpg",".svg",".woff",".woff2"):
            p=main.with_suffix(ext)
            if p.is_file() and not p.is_symlink() and p.stat().st_size<16000000:
                index.execute("INSERT OR IGNORE INTO resources VALUES(?,?)",(path_key(p.name),p.read_bytes()))
        n=index.execute("SELECT count(*) FROM resources").fetchone()[0]
        index.execute("INSERT INTO mdict_info VALUES('source',?)",(main.name,))
        index.execute("INSERT INTO mdict_info VALUES('resources',?)",(str(n),))
    return count,n


if __name__=="__main__":
    import json
    os.umask(0o077)
    try:
        with contextlib.redirect_stdout(sys.stderr):
            count,n=convert(Path(sys.argv[1]),Path(sys.argv[2]))
        print(json.dumps({"entries":count,"resources":n}))
    except Exception as e:
        print(json.dumps({"error":str(e)[:240] or "文件损坏或不支持此版本。"}))
        sys.exit(1)
