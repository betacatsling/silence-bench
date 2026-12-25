import FSRS
import Foundation

@main enum Benchmark {
  static func median(_ body: () throws -> Int) rethrows -> Double {
    var samples = [Double]()
    var checksum = 0
    for _ in 0..<11 {
      let start = DispatchTime.now().uptimeNanoseconds
      checksum += try body()
      samples.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
    }
    precondition(checksum > 0)
    return samples.sorted()[samples.count / 2]
  }

  // Keep the same entry count, chapter distribution and reading order as a
  // large imported book. Include the write and both in-memory indexes.
  static func reading(_ library: Library, folder: URL) throws {
    var source = library
    source.articles = stride(from: 0, to: library.entries.count, by: 20).map { start in
      let rows = library.entries[start..<min(start + 20, library.entries.count)]
      var text = ""
      var marks = [ReadingMark]()
      for row in rows {
        let range = NSRange(location: text.utf16.count, length: row.word.utf16.count)
        marks.append(ReadingMark(range: range, entryID: row.id, word: row.word))
        text += row.word + " "
      }
      return ReadingArticle(
        book: "Demo", title: "Story \(start)", source: "", path: "", text: text + "shore",
        styles: [], marks: marks)
    }
    let repo = LibraryRepository(folder: folder)
    try repo.replace(with: source)
    let original = source.reading[0]
    var index = 0
    let add = try median {
      var article = source.reading[index]
      let range = (article.text as NSString).range(of: "shore")
      var mark = ReadingMark(range: range, word: "shore")
      let newCard = article.entry(for: mark)
      mark.entryID = newCard.id
      article.marks.append(mark)
      try repo.save(article, adding: newCard)
      index += 1
      return repo.reading.origins(of: newCard.id).count
    }
    let edit = try median {
      let saved = repo.library.reading[index]
      var article = saved
      article.marks.removeFirst()
      try repo.save(article, adding: nil)
      index += 1
      return article.marks.count
    }
    let cardID = original.marks[0].entryID!
    let select = median {
      var count = 0
      for _ in 0..<100 {
        count += repo.reading.origins(of: cardID).count
        count += repo.article(original.id)?.marks.count ?? 0
      }
      return count
    }
    let reloaded = try LibraryDatabase(folder: folder).load()
    precondition(
      reloaded.entries == repo.library.entries && reloaded.reading == repo.library.reading)
    precondition(repo.count(.all) == source.entries.count + 11)
    precondition(repo.reading.origins(of: cardID).count == 1)
    print(
      String(
        format:
          "Add highlight + card %.3f ms, remove highlight %.3f ms, 100 origin lookups %.3f ms", add,
        edit, select))
  }

  static func main() throws {
    let temp = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: temp) }
    for size in [1500, 10000] {
      var library = Library(
        entries: (0..<size).map { n in
          Entry(
            book: "Demo",
            data: [
              "word": "sample \(n)", "group": "Unit \(n/30)", "meaning": "词义 \(n)",
              "example": "We went hiking on a clear morning in the hills.", "scene": "Riverside",
              "note": "Reading practice",
            ])
        })
      let json = temp.appending(path: "Library.json")
      try library.save(to: json)
      let bytes = (try json.resourceValues(forKeys: [.fileSizeKey])).fileSize!
      let row = size / 2
      let oldSave = try median {
        library.entries[row].card = Card()
        try library.save(to: json)
        return 1
      }
      let terms = ["hiking", "词义 10", "SAMPLE 2", "Riverside", "unmatched"]
      let oldSearch = median {
        terms.reduce(0) { total, key in
          total
            + library.entries.filter { $0.searchable.localizedCaseInsensitiveContains(key) }.count
        }
      }
      print("N=\(size) JSON=\(bytes) bytes")
      print(String(format: "JSON save %.3f ms, 5 searches %.3f ms", oldSave, oldSearch))
      try reading(library, folder: temp.appending(path: "reading-\(size)"))
      let db = try LibraryDatabase(folder: temp.appending(path: "store-\(size)"))
      try db.replace(with: library)
      let index = LibraryIndex(entries: library.entries)
      let newSave = try median {
        library.entries[row].card = Card()
        try db.update(library.entries[row])
        return 1
      }
      let newSearch = median {
        terms.reduce(0) { total, key in
          total + index.matching(library.entries, scope: .all, query: key, now: Date()).count
        }
      }
      // Keep correctness checks outside the timed loops. No machine-specific time limits.
      let reloaded = try db.load()
      precondition(reloaded.entries == library.entries, "SQLite did not preserve all entries")
      for key in terms {
        let old = library.entries.filter { $0.searchable.localizedCaseInsensitiveContains(key) }
        precondition(index.matching(library.entries, scope: .all, query: key, now: Date()) == old)
      }
      print(String(format: "SQLite save %.3f ms, 5 searches %.3f ms", newSave, newSearch))
    }
  }
}
