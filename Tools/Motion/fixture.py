"""Build one disposable, linked article from the project's example cards."""
import csv
import json
import re
import sys
from pathlib import Path
from uuid import uuid4


def length(text):
    return len(text.encode("utf-16-le")) // 2


folder = Path(sys.argv[1]) / "Library/Application Support/FolioQA"
folder.mkdir(parents=True)
title = "A walk along the coast"
book = "海岸手记"
text = title + "\n\n"
entries, marks = [], []
with open("Examples/Coast.csv", encoding="utf-8-sig") as source:
    for row in csv.DictReader(source):
        entry = str(uuid4())
        entries.append(dict(id=entry, book=book, data=row))
        example = row["example"]
        hit = re.search(r"\*\*(.+?)\*\*", example)
        start = length(text) + length(example[:hit.start()])
        marks.append(dict(id=str(uuid4()), entryID=entry, word=row["word"],
                          range=[start, length(hit.group(1))]))
        text += example.replace("**", "") + "\n\n"
article = dict(id=str(uuid4()), book=book, title=title, text=text, source="", path="",
               styles=[dict(kind="title", range=[0, length(title)])], marks=marks)
# A second book exercises real scope changes without touching a personal library.
entries.append(dict(id=str(uuid4()), book="远洋摘录", data=entries[1]["data"].copy()))
(folder / "Library.json").write_text(json.dumps(dict(entries=entries, articles=[article])))
