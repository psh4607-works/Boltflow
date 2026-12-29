// SPDX-License-Identifier: MIT
import Foundation

// Foundation keeps /var aliases on macOS. Resolve the parent before opening
// the leaf with O_NOFOLLOW_ANY so a link replacing it cannot redirect a read.
private func physicalPath(_ file: URL) throws -> String {
  guard let parent = realpath(file.deletingLastPathComponent().path, nil) else {
    throw TransferFailure.unavailable
  }
  defer { free(parent) }
  return String(cString: parent) + "/" + file.lastPathComponent
}

enum TransferFailure: LocalizedError {
  case invalid, unsupported, changed, unavailable, timeout
  var errorDescription: String? {
    switch self {
    case .invalid: return translate("WindowShare", "Invalid file information or size.")
    case .unsupported: return translate("WindowShare", "Only regular files and folders can be copied. Check for links or special files.")
    case .changed: return translate("WindowShare", "The source changed. Copy it again.")
    case .unavailable: return translate("WindowShare", "Choose a writable folder in Finder.")
    case .timeout: return translate("WindowShare", "File transfer timed out.")
    }
  }
}

struct FileEntry: Codable {
  let name: String
  let parent: Int?
  let size: Int64?  // nil identifies a directory
  var valid: Bool {
    !name.isEmpty && name != "." && name != ".." && name.utf8.count <= 1024
      && !name.unicodeScalars.contains(where: { $0 == "/" || $0 == ":" || $0 == "\0" })
      && (size ?? 0) >= 0
  }
}

enum FilePart {
  case entry(FileEntry)
  case bytes(Data)
}

struct FilePlan {
  static let maxEntries = 100_000
  struct Item {
    let url: URL
    let entry: FileEntry
    let stat: stat

    func verify(_ fd: Int32) throws {
      var current = Darwin.stat()
      guard fstat(fd, &current) == 0, current.st_dev == stat.st_dev, current.st_ino == stat.st_ino,
        current.st_size == stat.st_size, current.st_mtimespec.tv_sec == stat.st_mtimespec.tv_sec,
        current.st_mtimespec.tv_nsec == stat.st_mtimespec.tv_nsec
      else { throw TransferFailure.changed }
    }
  }
  private(set) var items = [Item]()
  private(set) var bytes: Int64 = 0

  init(_ sources: [URL], cancelled: () -> Bool = { false }) throws {
    guard !sources.isEmpty else { throw TransferFailure.invalid }
    for url in sources { try visit(url, parent: nil, depth: 0, cancelled: cancelled) }
  }

  private mutating func visit(_ url: URL, parent: Int?, depth: Int, cancelled: () -> Bool) throws {
    if cancelled() { throw CancellationError() }
    guard url.isFileURL, depth < 128, items.count < Self.maxEntries else {
      throw TransferFailure.invalid
    }
    var info = stat()
    guard lstat(url.path, &info) == 0 else { throw TransferFailure.changed }
    let directory = info.st_mode & S_IFMT == S_IFDIR
    guard directory || info.st_mode & S_IFMT == S_IFREG else { throw TransferFailure.unsupported }
    let entry = FileEntry(
      name: url.lastPathComponent, parent: parent, size: directory ? nil : info.st_size)
    guard entry.valid, (entry.size ?? 0) <= Int64.max - bytes else { throw TransferFailure.invalid }
    bytes += entry.size ?? 0
    let index = items.count
    items.append(Item(url: url, entry: entry, stat: info))
    if directory {
      for child in try FileManager.default.contentsOfDirectory(
        at: url, includingPropertiesForKeys: nil)
      {
        try visit(child, parent: index, depth: depth + 1, cancelled: cancelled)
      }
    }
  }
}

final class FileReader {
  let plan: FilePlan
  private var index = 0
  private var handle: FileHandle?
  private var remaining: Int64 = 0
  init(_ plan: FilePlan) { self.plan = plan }

  func next() throws -> FilePart? {
    if let handle {
      guard let data = try handle.read(upToCount: Int(min(remaining, 512 * 1024))), !data.isEmpty
      else { throw TransferFailure.changed }
      remaining -= Int64(data.count)
      if remaining == 0 {
        try plan.items[index - 1].verify(handle.fileDescriptor)
        try handle.close()
        self.handle = nil
      }
      return .bytes(data)
    }
    guard index < plan.items.count else { return nil }
    let item = plan.items[index]
    if let size = item.entry.size {
      let fd = open(try physicalPath(item.url), O_RDONLY | O_NOFOLLOW_ANY | O_NONBLOCK | O_CLOEXEC)
      guard fd >= 0 else { throw TransferFailure.changed }
      let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
      try item.verify(fd)
      if size > 0 {
        handle = file
        remaining = size
      }
    }
    index += 1
    return .entry(item.entry)
  }
}

// Stage on the destination volume. No path or overwrite decision comes from the sender.
final class FileSink {
  private let directory: URL
  private let staging: URL
  private let count: Int
  let bytes: Int64
  private(set) var written: Int64 = 0
  private var remaining: Int64 = 0
  private var handle: FileHandle?
  private var directories = [Int: URL]()
  private var roots = [(URL, String)]()
  private var index = 0
  private var declared: Int64 = 0

  init(directory: URL, bytes: Int64, count: Int) throws {
    guard directory.isFileURL, bytes >= 0, (1...FilePlan.maxEntries).contains(count) else {
      throw TransferFailure.invalid
    }
    self.directory = directory.resolvingSymlinksInPath()
    self.count = count
    self.bytes = bytes
    if let space = try? self.directory.resourceValues(forKeys: [.volumeAvailableCapacityKey])
      .volumeAvailableCapacity,
      Int64(space) < bytes
    {
      throw CocoaError(.fileWriteOutOfSpace)
    }
    staging = self.directory.appendingPathComponent(
      ".deskflow-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(
      at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
  }

  deinit {
    try? handle?.close()
    try? FileManager.default.removeItem(at: staging)
  }

  func begin(_ entry: FileEntry) throws {
    guard entry.valid, index < count, remaining == 0, (entry.size ?? 0) <= bytes - declared else {
      throw TransferFailure.invalid
    }
    let url: URL
    if let parent = entry.parent {
      guard let base = directories[parent] else { throw TransferFailure.invalid }
      url = base.appendingPathComponent(entry.name, isDirectory: entry.size == nil)
    } else {
      url = staging.appendingPathComponent(String(index), isDirectory: entry.size == nil)
      roots.append((url, entry.name))
    }
    if let size = entry.size {
      let fd = open(
        try physicalPath(url), O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW_ANY | O_CLOEXEC, 0o600)
      guard fd >= 0 else { throw TransferFailure.invalid }
      let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
      if size == 0 { try file.close() } else { handle = file }
      remaining = size
      declared += size
    } else {
      try FileManager.default.createDirectory(
        at: url, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
      directories[index] = url
    }
    index += 1
  }

  func append(_ data: Data) throws {
    guard let handle, !data.isEmpty, data.count <= remaining else { throw TransferFailure.invalid }
    try handle.write(contentsOf: data)
    remaining -= Int64(data.count)
    written += Int64(data.count)
    if remaining == 0 {
      try handle.close()
      self.handle = nil
    }
  }

  func finish() throws -> [URL] {
    guard index == count, remaining == 0, written == bytes, !roots.isEmpty else {
      throw TransferFailure.invalid
    }
    var result = [URL]()
    for (url, name) in roots {
      let file = name as NSString
      let ext = file.pathExtension
      for n in 1...10000 {
        let candidate =
          n == 1 ? name : "\(file.deletingPathExtension) \(n)" + (ext.isEmpty ? "" : ".\(ext)")
        let to = directory.appendingPathComponent(candidate, isDirectory: false)
        if renamex_np(url.path, to.path, UInt32(RENAME_EXCL)) == 0 {
          result.append(to)
          break
        }
        guard errno == EEXIST, n < 10000 else { throw TransferFailure.unavailable }
      }
    }
    roots.removeAll()
    return result
  }
}
