import AppKit
import MyFileManagerKit

/// Headless performance probe used by M0. Runs before the first window opens:
/// APP_BENCHMARK=1 APP_BENCHMARK_COUNT=100000 MyFileManager
@MainActor
enum Benchmark {
    static func runIfRequested() -> Bool {
        guard ProcessInfo.processInfo.environment["APP_BENCHMARK"] == "1" else {
            return false
        }
        if let path = ProcessInfo.processInfo.environment["APP_BULK_BENCHMARK_PATH"], !path.isEmpty {
            do {
                let comparison = try BulkListingBenchmark.compare(directory: URL(fileURLWithPath: path, isDirectory: true))
                print("[bulk] items=\(comparison.itemCount)")
                print("[bulk] filemanager=\(comparison.fileManagerTime) bulk=\(comparison.bulkTime)")
                print("[bulk] mismatched=\(comparison.mismatchedNames.prefix(10))")
            } catch {
                print("[bulk] failed: \(error)")
            }
            exit(0)
        }

        if let path = ProcessInfo.processInfo.environment["APP_DIR_BENCHMARK_PATH"], !path.isEmpty {
            runDirectoryBenchmark(path: path)
            exit(0)
        }

        let count = Int(ProcessInfo.processInfo.environment["APP_BENCHMARK_COUNT"] ?? "100000") ?? 100_000
        let clock = ContinuousClock()

        let buildTime = clock.measure {
            _ = FileListBenchmark.syntheticItems(count: count)
        }
        let items = FileListBenchmark.syntheticItems(count: count)
        let sortTime = clock.measure {
            _ = FileSort.sorted(items, by: .name)
        }

        let table = NSTableView(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
        column.width = 860
        table.addTableColumn(column)
        table.rowHeight = 22
        table.usesAlternatingRowBackgroundColors = true
        let source = BenchmarkDataSource(items: items)
        table.dataSource = source
        table.delegate = source

        let scroll = NSScrollView(frame: NSRect(x: -30000, y: -30000, width: 900, height: 620))
        scroll.documentView = table
        let window = NSWindow(
            contentRect: NSRect(x: -30000, y: -30000, width: 900, height: 620),
            styleMask: [.titled, .resizable],
            backing: .buffered,
            defer: false
        )
        window.contentView = scroll
        window.alphaValue = 0.01
        window.makeKeyAndOrderFront(nil)
        window.displayIfNeeded()
        table.sizeLastColumnToFit()
        table.scrollRowToVisible(0)
        table.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.15))

        var reloadSamples: [Duration] = []
        for _ in 0..<5 {
            reloadSamples.append(clock.measure {
                table.reloadData()
                table.layoutSubtreeIfNeeded()
            })
        }

        // reloadData alone is lazy; materialize the first screenful so cell
        // creation is part of the number.
        var cellSamples: [Duration] = []
        for _ in 0..<3 {
            cellSamples.append(clock.measure {
                for row in 0..<min(60, items.count) {
                    _ = table.rowView(atRow: row, makeIfNecessary: true)?.view(atColumn: 0)
                }
            })
        }

        var scrollSamples: [Duration] = []
        for _ in 0..<3 {
            scrollSamples.append(clock.measure {
                for step in 0..<300 {
                    let y = CGFloat(step) * 40
                    scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
                    scroll.reflectScrolledClipView(scroll.contentView)
                    table.layoutSubtreeIfNeeded()
                    window.displayIfNeeded()
                }
            })
        }

        let small = FileListBenchmark.syntheticItems(count: 1_000)
        let smallSort = clock.measure {
            _ = FileSort.sorted(small, by: .name)
        }

        print("[benchmark] items=\(count)")
        print("[benchmark] build=\(buildTime) sort=\(sortTime)")
        print("[benchmark] sort-1k=\(smallSort)")
        print("[benchmark] reload=" + reloadSamples.map(String.init(describing:)).joined(separator: ", "))
        print("[benchmark] cells-60=" + cellSamples.map(String.init(describing:)).joined(separator: ", "))
        print("[benchmark] scroll-300=" + scrollSamples.map(String.init(describing:)).joined(separator: ", "))
        print("[benchmark] realized-rows=\(table.numberOfRows)")
        return true
    }
}

@MainActor
private extension Benchmark {
    static func runDirectoryBenchmark(path: String) {
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        let clock = ContinuousClock()
        var items: [FileItem] = []
        var samples: [Duration] = []
        var firstPaintSamples: [Duration] = []
        do {
            for _ in 0..<3 {
                let namesDuration = try clock.measure {
                    _ = try DirectoryLister.names(at: directory)
                }
                print("[dir] names=\(namesDuration)")
                let firstPaintDuration = try clock.measure {
                    _ = try DirectoryLister.firstPaint(at: directory)
                }
                firstPaintSamples.append(firstPaintDuration)
                print("[dir] first=\(firstPaintDuration)")
                let duration = try clock.measure {
                    items = try DirectoryLister.items(at: directory)
                }
                samples.append(duration)
                print("[dir] load=\(duration)")
            }
        } catch {
            print("[dir] failed: \(error)")
            return
        }
        print("[dir] path=\(directory.path) items=\(items.count)")
        print("[dir] worst=\(samples.max()!) best=\(samples.min()!)")
        print("[dir] first-worst=\(firstPaintSamples.max()!)")
        print("[dir] rss=\(String(format: "%.1f", residentMegabytes()))MB")
    }

    static func residentMegabytes() -> Double {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return -1 }
        return Double(info.resident_size) / 1024 / 1024
    }
}

@MainActor
final class BenchmarkDataSource: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let items: [FileItem]

    init(items: [FileItem]) {
        self.items = items
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        items.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let identifier = NSUserInterfaceItemIdentifier("benchmark-cell")
        let field = tableView.makeView(withIdentifier: identifier, owner: nil) as? NSTextField
            ?? NSTextField(labelWithString: "")
        field.identifier = identifier
        field.stringValue = items[row].name
        return field
    }
}
