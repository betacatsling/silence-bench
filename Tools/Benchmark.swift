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
