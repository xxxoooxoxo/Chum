// Live test for a disposable, otherwise idle Mac only. The runner refuses
// to act on an installed app or on the wrong frontmost process.
import AppKit

enum Stop: Error, CustomStringConvertible {
    case failed(String)
    var description: String { switch self { case .failed(let message): return message } }
}

let args = CommandLine.arguments
guard args.count == 4,
      ProcessInfo.processInfo.environment["CHUM_REMOTE_TEST"] == "1",
      let pid = Int32(args[1]), let app = NSRunningApplication(processIdentifier: pid) else {
    print("Requires test PID, notes directory and test name")
    exit(2)
}
let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).resolvingSymlinksInPath()
let notes = root.appendingPathComponent(args[2]).resolvingSymlinksInPath()
let source = root.appendingPathComponent("fixtures")
let note = notes.appendingPathComponent("a.md")
let store = notes.appendingPathComponent("Attachments")
guard ["/tmp", "/private/tmp"].contains(root.deletingLastPathComponent().path), root.lastPathComponent.hasPrefix("chum-check."), notes.deletingLastPathComponent().path == root.path,
      notes.lastPathComponent.hasPrefix("notes-"),
      app.executableURL?.resolvingSymlinksInPath().path.hasPrefix(root.path + "/") == true,
      let initial = try? String(contentsOf: note, encoding: .utf8), initial.hasPrefix("# Quick trip\n"),
      CGPreflightPostEventAccess() else { print("Refusing to drive outside the temporary test session"); exit(2) }

func settle(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
func guardFocus() throws {
    if !app.isActive || NSWorkspace.shared.frontmostApplication?.processIdentifier != pid || app.isTerminated {
        throw Stop.failed("The test window lost focus. Input stopped.")
    }
}
func checkTarget(_ point: CGPoint) throws {
    var target: AXUIElement?
    var owner: pid_t = 0
    guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &target) == .success,
          let target, AXUIElementGetPid(target, &owner) == .success, owner == pid else {
        throw Stop.failed("Another surface covers the test window. Mouse input stopped.")
    }
}
func position() throws {
    try guardFocus()
    let target = AXUIElementCreateApplication(pid)
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(target, kAXWindowsAttribute as CFString, &value) == .success,
          let ws = value as? [AXUIElement], ws.count == 1 else { throw Stop.failed("Expected exactly one editor") }
    var pt = CGPoint(x: 60, y: 95)
    guard AXUIElementSetAttributeValue(ws[0], kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &pt)!) == .success else {
        throw Stop.failed("Could not position the isolated editor")
    }
    settle(0.25)
}
func windows() -> [(Int, CGRect)] {
    guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return [] }
    return list.compactMap { item in
        guard item["kCGWindowOwnerPID"] as? Int32 == pid, let layer = item["kCGWindowLayer"] as? Int,
              let dict = item["kCGWindowBounds"] as? [String: CGFloat],
              let x = dict["X"], let y = dict["Y"], let w = dict["Width"], let h = dict["Height"] else { return nil }
        return (layer, CGRect(x:x, y:y, width:w, height:h))
    }
}
func frame() throws -> CGRect {
    guard let window = windows().first(where: { ($0.0 == 3 || $0.0 == 0) && $0.1.width > 300 && $0.1.height > 100 }) else { throw Stop.failed("No editor window") }
    return window.1
}
func press(_ code: CGKeyCode, _ flags: CGEventFlags = [], _ delay: Double = 0.12) throws {
    try guardFocus()
    for down in [true, false] {
        let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)!
        e.flags = flags
        e.post(tap: .cghidEventTap)
    }
    settle(delay)
}
func click(_ x: CGFloat, _ y: CGFloat, right: Bool = false, count: Int = 1) throws {
    try guardFocus()
    let f = try frame()
    let pt = CGPoint(x: f.minX + x, y: f.minY + y)
    guard f.contains(pt) else { throw Stop.failed("Point outside editor") }
    try checkTarget(pt)
    CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: pt, mouseButton: .left)?.post(tap: .cghidEventTap)
    settle(0.15)
    for i in 1...count {
        try guardFocus()
        try checkTarget(pt)
        for type: CGEventType in (right ? [.rightMouseDown,.rightMouseUp] : [.leftMouseDown,.leftMouseUp]) {
            let e = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: pt, mouseButton: right ? .right : .left)!
            e.flags = []
            e.setIntegerValueField(.mouseEventClickState, value: Int64(i))
            e.post(tap: .cghidEventTap)
        }
        settle(0.08)
    }
    settle(0.35)
}
func read() -> String { (try? String(contentsOf: note, encoding: .utf8)) ?? "" }
var passed = 0
func expect(_ what: String, _ test: @autoclosure () throws -> Bool) throws {
    guard try test() else { throw Stop.failed(what) }
    print("PASS", what); passed += 1
}
func file(_ name: String) -> URL { source.appendingPathComponent(name) }
func prepareFixtures() throws {
    try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
    for (name, text) in [("Boarding [1].txt","Departure at 9 AM"), ("Pickme.txt","First stop"),
                         ("DragMe.txt","Second stop"), ("Day One.md","# Trip plan")] {
        if !FileManager.default.fileExists(atPath: file(name).path) {
            try text.write(to:file(name), atomically:true, encoding:.utf8)
        }
    }
    for (name, side, format) in [("Coast.png",128,NSBitmapImageRep.FileType.png),("Cover.png",512,.png),
                                 ("Sheet.tiff",220,.tiff),("Ridge.jpg",256,.jpeg)] {
        if FileManager.default.fileExists(atPath: file(name).path) { continue }
        guard let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0), let ctx = NSGraphicsContext(bitmapImageRep: image)?.cgContext else {
            throw Stop.failed("Could not prepare test bitmap")
        }
        ctx.setFillColor(NSColor.systemBlue.cgColor)
        ctx.fill(CGRect(x: 0,y: 0,width: side,height: side))
        ctx.setFillColor(NSColor.systemYellow.cgColor)
        ctx.fillEllipse(in: CGRect(x: side/4,y: side/4,width: side/2,height: side/2))
        guard let bytes = image.representation(using: format,properties: [:]) else { throw Stop.failed("Missing test bitmap") }
        try bytes.write(to: file(name))
    }
    if !FileManager.default.fileExists(atPath: file("Map.pdf").path) {
        var box = CGRect(x:0, y:0, width:300, height:200)
        guard let pdf = CGContext(file("Map.pdf") as CFURL, mediaBox: &box, nil) else { throw Stop.failed("Could not prepare PDF") }
        pdf.beginPDFPage(nil)
        pdf.setFillColor(NSColor.systemTeal.cgColor)
        pdf.fill(box.insetBy(dx: 30,dy: 30))
        pdf.endPDFPage()
        pdf.closePDF()
    }
}
func same(_ original: String, _ saved: String) -> Bool {
    guard let old = try? Data(contentsOf: file(original)), let new = try? Data(contentsOf: store.appendingPathComponent(saved)) else { return false }
    return old == new
}

let clipboard = NSPasteboard.general
var lastChange: Int?
func setBoard(_ objects: [NSPasteboardWriting]) throws {
    try guardFocus()
    if let last = lastChange, last != clipboard.changeCount { throw Stop.failed("Unexpected clipboard change") }
    clipboard.prepareForNewContents(with: .currentHostOnly)
    guard clipboard.writeObjects(objects) else { throw Stop.failed("Pasteboard rejected test data") }
    lastChange = clipboard.changeCount
}
func rawImage(_ name: String, type: NSPasteboard.PasteboardType = .png) throws {
    let item = NSPasteboardItem()
    item.setData(try Data(contentsOf: file(name)), forType: type)
    try setBoard([item])
}

/// Presses the real keys for some text on a US keyboard, with "\u{1b}" for Escape.
func keys(_ text: String) throws {
    let codes: [Character: CGKeyCode] = [
        "a":0,"s":1,"d":2,"f":3,"h":4,"g":5,"z":6,"x":7,"c":8,"v":9,"b":11,"q":12,"w":13,"e":14,"r":15,"y":16,"t":17,
        "1":18,"2":19,"3":20,"4":21,"6":22,"5":23,"=":24,"9":25,"7":26,"-":27,"8":28,"0":29,"]":30,"o":31,"u":32,"[":33,
        "i":34,"p":35,"\n":36,"l":37,"j":38,"'":39,"k":40,";":41,"\\":42,",":43,"/":44,"n":45,"m":46,".":47,"\t":48,
        " ":49,"`":50,"\u{1b}":53]
    let shifted: [Character: Character] = [":":";","$":"4","^":"6","*":"8","#":"3","%":"5","{":"[","}":"]","?":"/","\"":"'","~":"`","(":"9",")":"0","_":"-","|":"\\","<":",",">":".","+":"="]
    for ch in text {
        let base = shifted[ch] ?? Character(ch.lowercased())
        guard let code = codes[base] else { throw Stop.failed("No key for \(ch)") }
        try press(code, shifted[ch] != nil || ch.isUppercase ? .maskShift : [], 0.03)
    }
    settle(0.12)
}

/// Run this in a fresh test library. It turns Vim keys on and leaves them on.
func vim() throws {
    try expect("a fresh note", initial == "# Quick trip\n")
    try press(40, .maskCommand, 0.4)
    try keys("vim keys\n")
    settle(0.3)
    try keys("Goalpha one\nbeta two\ngamma three\u{1b}")
    settle(0.7)
    let base = "# Quick trip\n\nalpha one\nbeta two\ngamma three"
    try expect("real keys type in Insert mode", read() == base)
    try keys("gg0jjwx")
    settle(0.7)
    try expect("motions and x", read() == base.replacingOccurrences(of: "alpha one", with: "alpha ne"))
    try keys("u")
    settle(0.7)
    try expect("u undoes", read() == base)
    try keys("gg0/gamma\n")
    try press(31, .maskControl)
    try keys("x")
    settle(0.7)
    try expect("Control-O jumps back from a search", read() == base.replacingOccurrences(of: "# Quick", with: " Quick"))
    try press(6, .maskCommand)
    settle(0.7)
    try expect("Command-Z undoes a Vim command", read() == base)
    try keys("gg0/gamma\n")
    try press(31, .maskControl)
    try press(34, .maskControl)
    try keys("x")
    settle(0.7)
    try expect("Control-I jumps forward again", read() == base.replacingOccurrences(of: "gamma", with: "amma"))
    try keys("u")
    // A held key repeats instead of offering accents.
    try keys("gg0jj")
    try guardFocus()
    for i in 0..<5 {
        let e = CGEvent(keyboardEventSource: nil, virtualKey: 7, keyDown: true)!
        e.flags = []
        e.setIntegerValueField(.keyboardEventAutorepeat, value: i == 0 ? 0 : 1)
        e.post(tap: .cghidEventTap)
        settle(0.04)
    }
    CGEvent(keyboardEventSource: nil, virtualKey: 7, keyDown: false)!.post(tap: .cghidEventTap)
    settle(0.8)
    try expect("holding a key repeats it", read() == base.replacingOccurrences(of: "alpha", with: ""))
    try keys("5u")
    settle(0.7)
    try expect("a count on u undoes them all", read() == base)
    try keys("A and more")
    try press(13, .maskControl)
    try press(33, .maskControl)
    try keys("x")
    settle(0.7)
    try expect("Control-W and Control-[ work, and the window stays", read() == base.replacingOccurrences(of: "alpha one", with: "alpha one and"))
    // Control-W is an undo step of its own.
    try keys("uuu")
    try press(15, .maskControl)
    settle(0.7)
    try expect("Control-R redoes", read() == base.replacingOccurrences(of: "alpha one", with: "alpha one and more"))
    try keys("u\u{1b}\u{1b}\u{1b}")
    settle(0.5)
    try expect("Escape doesn't hide the window", app.isActive && !app.isHidden)
    try press(15, .maskCommand, 0.7)
    try keys("gg0jjciwomega\u{1b}")
    settle(0.7)
    try expect("the rendered page takes the same keys", read() == base.replacingOccurrences(of: "alpha", with: "omega"))
    try keys(":%s/o/0/g\n")
    settle(0.7)
    try expect(":s replaces", read() == base.replacingOccurrences(of: "alpha", with: "omega").replacingOccurrences(of: "o", with: "0"))
    try keys("u")
    settle(0.7)
}

// Run these two phases in a new test library. After "portable", quit the
// editor and move the entire notes folder before starting "moved".
func portable() throws {
    try expect("empty temporary library", initial == "# Quick trip\n")
    let shot = file("Screen Shot 14.51.png")
    let bytes = try Data(contentsOf: shot)
    let preview = file("Screen fallback.tiff")
    try Data(contentsOf: file("Sheet.tiff")).write(to: preview)
    let item = NSPasteboardItem()
    item.setData(try Data(contentsOf: preview), forType: .tiff)
    item.setData(bytes, forType: .png)
    try press(2, .maskCommand, 0.60)
    try expect("sentence focus mode active", try frame().height >= 420)
    try press(125, .maskCommand, 0.35)
    try setBoard([item])
    try paste()
    let link = "![Pasted Image.png](Attachments/Pasted-Image.png)"
    try expect("screenshot with two formats becomes one inline image", read() == initial + link + "\n")
    try expect("uses the exact PNG instead of the alternate representation", same("Screen Shot 14.51.png", "Pasted-Image.png"))
    try expect("only one copy for both formats", try FileManager.default.contentsOfDirectory(atPath:store.path).count == 1)
    try press(0, [], 0.72)
    try expect("text stays on the next line in focus mode", read() == initial + link + "\na")
    try press(6, .maskCommand, 0.7)
    try press(2, .maskCommand, 0.45)
    try press(2, .maskCommand, 0.45)
    try press(126, .maskCommand, 0.45)
    try click(180, 175)
    try press(40, .maskCommand, 0.38)
    try setBoard(["copy file" as NSString])
    try press(9, .maskCommand, 0.28)
    try press(36, [], 0.45)
    guard let address = clipboard.string(forType: .fileURL), let copy = URL(string: address),
          copy.resolvingSymlinksInPath().path == store.appendingPathComponent("Pasted-Image.png").resolvingSymlinksInPath().path
        else { throw Stop.failed("Copy File did not place the screenshot on the clipboard") }
    lastChange = clipboard.changeCount
    try expect("image Copy File yields the stored bytes", try Data(contentsOf:copy) == bytes)
    try press(45, .maskCommand, 0.55)
    try paste()
    let docs = try FileManager.default.contentsOfDirectory(at: notes, includingPropertiesForKeys: nil)
        .filter { $0.pathExtension == "md" && $0.lastPathComponent != "a.md" }
    try expect("pasting the copied image creates a second note", docs.count == 1)
    let second = try String(contentsOf:docs[0], encoding:.utf8)
    try expect("the second note has a distinct relative link", second == "![Pasted-Image.png](Attachments/Pasted-Image-2.png)\n")
    try expect("both copies are identical", same("Screen Shot 14.51.png","Pasted-Image-2.png") && same("Screen Shot 14.51.png","Pasted-Image.png"))
    try expect("original note unchanged during cross-note paste", read() == initial + link + "\n")
    try press(33, .maskCommand, 0.5)
    try press(125, .maskCommand, 0.23)
    try setBoard([file("Map.pdf") as NSURL])
    try paste()
    try expect("history returns to the original note", read() == initial + link + "\n[Map.pdf](Attachments/Map.pdf)\n")
    try expect("the note contains no absolute paths", !read().contains(root.path) && !read().contains("file://"))
    try expect("PDF copy saved exactly", same("Map.pdf","Map.pdf"))
    // Keep independent expected data outside the library so a relaunch can
    // compare it even when the fixture file is no longer at its original URL.
    try bytes.write(to:root.appendingPathComponent("expected-photo.bin"))
    try Data(contentsOf:file("Map.pdf")).write(to:root.appendingPathComponent("expected-document.bin"))
}

func moved() throws {
    try expect("original directory is gone", !FileManager.default.fileExists(atPath:root.appendingPathComponent("notes-portable").path))
    try expect("source screenshot absent", !FileManager.default.fileExists(atPath:file("Screen Shot 14.51.png").path))
    try expect("moved image intact", try Data(contentsOf:store.appendingPathComponent("Pasted-Image.png")) == Data(contentsOf:root.appendingPathComponent("expected-photo.bin")))
    try expect("moved document intact", try Data(contentsOf:store.appendingPathComponent("Map.pdf")) == Data(contentsOf:root.appendingPathComponent("expected-document.bin")))
    try expect("reopened from relative links", try frame().height >= 480)
    try press(126, .maskCommand, 0.5)
    try click(140, 176)
    try press(49, [], 0.8)
    try expect("moved image previews", hasPreview())
    try press(53, [], 0.45)
    try click(140, 406, count:2)
    try expect("moved PDF previews", hasPreview())
    try press(53, [], 0.45)
    try press(35, .maskCommand, 0.35)
    try setBoard(["Pasted-Image-2.png" as NSString])
    try press(9, .maskCommand, 0.25)
    try press(36, [], 0.65)
    try press(49, [], 0.85)
    try expect("search by filename selects the second image for preview", hasPreview())
    try press(53, [], 0.5)
    try expect("search and preview leave first note unchanged", initial == read())
    try expect("all three stored files still available", try FileManager.default.contentsOfDirectory(atPath:store.path).count == 3)
}
func paste() throws { try press(9, .maskCommand, 0.85) }
func attribute(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(e, name as CFString, &value) == .success ? value : nil
}
/// Whether a preview is open as a dialog on the note, rather than as a window of its own.
func hasPreview() -> Bool {
    let ws = attribute(AXUIElementCreateApplication(pid), kAXWindowsAttribute) as? [AXUIElement] ?? []
    return ws.contains { w in
        (attribute(w, kAXChildrenAttribute) as? [AXUIElement] ?? []).contains { attribute($0, kAXRoleAttribute) as? String == kAXSheetRole }
    }
}

func setting(_ key: String) -> Int? {
    let file = root.appendingPathComponent("home/Library/Application Support/Chum/settings.json")
    guard let data = try? Data(contentsOf: file), let all = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
    return all[key] as? Int
}
/// Takes hold of the window at a point and moves it, as someone would. `held` runs before letting go.
func pull(_ at: (CGRect) -> CGPoint, _ dx: CGFloat, _ dy: CGFloat, held: () throws -> Void = {}) throws {
    try guardFocus()
    var pt = at(try frame())
    func send(_ type: CGEventType) {
        CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: pt, mouseButton: .left)?.post(tap: .cghidEventTap)
        settle(0.03)
    }
    send(.mouseMoved)
    settle(0.2)
    send(.leftMouseDown)
    for _ in 0..<12 { pt.x += dx / 12; pt.y += dy / 12; send(.leftMouseDragged) }
    settle(0.25)
    var stop: Error?
    do { try held() } catch { stop = error }
    send(.leftMouseUp)
    settle(0.4)
    if let stop { throw stop }
}
/// Drags the bottom edge of the window by `by` points.
func dragEdge(_ by: CGFloat) throws { try pull({ CGPoint(x: $0.minX + 200, y: $0.maxY - 1) }, 0, by) }
/// Sizes the window from outside, as a window manager does.
func manage(_ size: CGSize) throws {
    guard let ws = attribute(AXUIElementCreateApplication(pid), kAXWindowsAttribute) as? [AXUIElement], let w = ws.first else { throw Stop.failed("No window to size") }
    var s = size
    guard AXUIElementSetAttributeValue(w, kAXSizeAttribute as CFString, AXValueCreate(.cgSize, &s)!) == .success else { throw Stop.failed("Could not size the window") }
    settle(0.5)
}

func resizing() throws {
    let start = try frame()
    func stays(_ h: CGFloat) throws -> Bool { abs(try frame().height - h) < 2 }
    try press(125, .maskCommand)
    try dragEdge(260)
    let tall = try frame().height
    try expect("the edge drags", tall > start.height + 200)
    for _ in 0..<4 { try press(0, [], 0.15) }
    try press(36, [], 0.3)
    try press(0, [], 0.6)
    try expect("typing keeps the height it was dragged to", try stays(tall))
    try press(51, [], 0.2)
    try press(51, [], 0.6)
    try expect("deleting keeps it too", try stays(tall))
    try manage(CGSize(width: 600, height: 420))
    try press(0, [], 0.6)
    try expect("typing keeps a height set by a window manager", try stays(420))
    try setBoard([String(repeating: "line\n", count: 20) as NSString])
    try paste()
    let grown = try frame().height
    try expect("a longer note still makes room for itself", grown > 520)
    try press(6, .maskCommand, 0.7)
    try expect("and gives back only what it took", try stays(420))
    try paste()
    try dragEdge(300 - (try frame().height))
    try press(0, [], 0.6)
    try expect("a window made shorter than its note stays short", try stays(300))
}

/// Everything here is checked while the edge is still held, because that's when it matters.
func edges() throws {
    func near(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 2 }
    // macOS remembers the window's width between runs, so start from a known one.
    try manage(CGSize(width: 600, height: try frame().height))
    try press(125, .maskCommand)
    try setBoard([String(repeating: "Words that wrap to the width of the window. ", count: 14) as NSString])
    try paste()
    let a = try frame()
    var b = a
    try pull({ CGPoint(x: $0.maxX - 1, y: $0.midY) }, -170, 0) {
        b = try frame()
        try expect("the side follows the pointer", near(b.width, a.width - 170) && near(b.minX, a.minX))
        try expect("the note wraps again before the side is let go", b.height > a.height + 40)
    }
    try expect("nothing changes on letting go", try frame() == b)
    try pull({ CGPoint(x: $0.maxX - 1, y: $0.midY) }, 170, 0) {
        try expect("and it gives the height back on the way out", near(try frame().width, a.width) && near(try frame().height, a.height))
    }
    try pull({ CGPoint(x: $0.minX + 1, y: $0.midY) }, 90, 0) {
        b = try frame()
        try expect("the left side moves and the right one stays", near(b.width, a.width - 90) && near(b.maxX, a.maxX))
    }
    try pull({ CGPoint(x: $0.midX, y: $0.maxY - 1) }, 0, 140) {
        let c = try frame()
        try expect("the bottom moves and the top stays", near(c.height, b.height + 140) && near(c.minY, b.minY))
    }
    b = try frame()
    try pull({ CGPoint(x: $0.midX, y: $0.minY + 1) }, 0, -40) {
        let c = try frame()
        try expect("the top moves and the bottom stays", near(c.height, b.height + 40) && near(c.maxY, b.maxY))
    }
    b = try frame()
    try pull({ CGPoint(x: $0.maxX - 2, y: $0.maxY - 2) }, 60, 50) {
        let c = try frame()
        try expect("a corner moves both ways", near(c.width, b.width + 60) && near(c.height, b.height + 50) && near(c.minX, b.minX) && near(c.minY, b.minY))
    }
    b = try frame()
    try press(0, [], 0.6)
    try expect("typing keeps the height it was dragged to", near(try frame().height, b.height) && read().hasSuffix("a"))
    try pull({ CGPoint(x: $0.maxX - 1, y: $0.midY) }, -700, 0) {
        let c = try frame()
        try expect("it stops at the narrowest width", near(c.width, 340) && near(c.minX, b.minX))
    }
    let before = read()
    try click(120, 100)
    try press(11, [], 0.6)
    try expect("clicks go to the note again afterwards", read() != before && read().count == before.count + 1)
}

func views() throws {
    let start = try frame()
    try press(126, .maskCommand, 0.3)
    try press(15, .maskCommand, 0.6)
    try expect("Command-R shows the rendered page", setting("mode") == 2)
    try press(0, [], 0.9)
    try expect("typing lands after the hidden heading mark", read() == initial.replacingOccurrences(of: "# Quick", with: "# aQuick"))
    try press(51, [], 0.2)
    try press(51, [], 0.9)
    try expect("Backspace at the start makes the heading plain", read() == initial.replacingOccurrences(of: "# Quick", with: "Quick"))
    try press(6, .maskCommand, 0.3)
    try press(6, .maskCommand, 0.3)
    try press(6, .maskCommand, 0.9)
    try expect("undo brings the note back", read() == initial)
    try press(15, [.maskCommand, .maskShift], 0.9)
    let split = try frame()
    try expect("Shift-Command-R splits, and the window makes room", setting("mode") == 1 && split.width >= 880)
    try expect("the split window stays on screen", NSScreen.screens.contains { $0.frame.width >= split.maxX } && split.minX >= 0)
    try click(split.width * 0.75, 72)
    try press(119, .maskCommand, 0.2)
    try press(124, .maskCommand, 0.2)
    try press(11, [], 0.9)
    try expect("the right-hand page takes typing", read() != initial && read().contains("b"))
    try press(6, .maskCommand, 0.9)
    try expect("undo works from the right-hand page", read() == initial)
    try press(15, [.maskCommand, .maskShift], 0.9)
    try expect("the width comes back after the split", setting("mode") == 2 && abs(try frame().width - start.width) < 1)
    try expect("the note floats before full screen", windows().contains { $0.0 == 3 })
    try press(3, [.maskCommand, .maskControl], 2.6)
    let screen = NSScreen.main!.frame
    try expect("Control-Command-F fills the screen", abs(try frame().width - screen.width) < 1 && (try frame().height) > screen.height - 60)
    try press(0, [], 0.9)
    try expect("full screen takes typing", read() != initial)
    try expect("full screen isn't remembered as the note's width", setting("width").map { abs(CGFloat($0) - start.width) < 2 } == true)
    try press(6, .maskCommand, 0.9)
    try press(3, [.maskCommand, .maskControl], 2.8)
    try expect("the note goes back to its size and floats again", abs(try frame().width - start.width) < 1 && windows().contains { $0.0 == 3 })
    try press(15, .maskCommand, 0.6)
    try expect("Command-R goes back to the Markdown", setting("mode") == 0 && read() == initial)
}

func hasPicker() -> Bool {
    var values: CFTypeRef?
    let target = AXUIElementCreateApplication(pid)
    _ = AXUIElementCopyAttributeValue(target, kAXWindowsAttribute as CFString, &values)
    let ws = (values as? [AXUIElement]) ?? []
    return ws.contains { w in
        var label: CFTypeRef?
        _ = AXUIElementCopyAttributeValue(w, kAXTitleAttribute as CFString, &label)
        return (label as? String)?.contains("Attach Images or Files") == true
    } || windows().contains { $0.0 == 8 && $0.1.height > 250 }
}

func picker() throws {
    try press(125, .maskCommand, 0.45)
    try press(0, [.maskShift,.maskCommand], 1.0)
    try expect("Shift-Command-A opens the picker", hasPicker())
    // The first picker in a new account is still loading when its window appears.
    settle(1.5)
    try press(53, [], 0.45)
    try expect("cancel keeps note intact", !hasPicker() && read() == initial)
    try press(40, .maskCommand, 0.45)
    try setBoard(["attach imag" as NSString])
    try press(9, .maskCommand, 0.25)
    try press(36, [], 0.7)
    try expect("action search opens picker after cancel", hasPicker())
    try press(53, [], 0.4)
    try click(134, try frame().height - 20)
    settle(0.45)
    try expect("paperclip opens picker", hasPicker())
    try press(5, [.maskCommand,.maskShift], 0.5)
    try setBoard([file("Pickme.txt").path as NSString])
    try press(9, .maskCommand, 0.55)
    try press(36, [], 0.5)
    if hasPicker() { try press(36, [], 0.5) }
    settle(0.65)
    try expect("file picked and saved", !hasPicker() && read().contains("[Pickme.txt](Attachments/Pickme.txt)"))
    try expect("picked file bytes", same("Pickme.txt", "Pickme.txt"))
    try press(0, [], 0.7)
    try expect("typing resumes after import", read().hasSuffix("\na"))
    try press(6, .maskCommand, 0.65)
    try expect("undo typing leaves file", read().hasSuffix("Attachments/Pickme.txt)\n"))
}

func contextMenu() throws {
    try press(126, .maskCommand, 0.5)
    try click(140, 300, right: true)
    try expect("right-click on an attachment opens its menu", windows().contains { $0.0 >= 100 })
    try press(125)
    try press(36, [], 0.8)
    try expect("preview from the contextual menu", hasPreview())
    try press(13, .maskCommand, 0.5)
    try expect("Command-W closes just the preview", !hasPreview() && !windows().isEmpty)
    try click(140, 300, right: true)
    try press(126)
    try press(36, [], 0.8)
    try expect("Remove from Note unlinks the file", !read().contains("Boarding") && read().contains("Cover.png"))
    try expect("the stored file still exists", same("Boarding [1].txt", "Boarding-1.txt"))
    try press(6, .maskCommand, 0.8)
    try expect("context menu removal can be undone", read() == initial)
}

func formats() throws {
    try press(125, .maskCommand, 0.5)
    for (name, type) in [("Sheet.tiff", NSPasteboard.PasteboardType.tiff), ("Ridge.jpg", .init("public.jpeg")), ("Map.pdf", .pdf)] {
        let before = Set(try FileManager.default.contentsOfDirectory(atPath: store.path))
        try rawImage(name, type: type)
        try paste()
        let after = Set(try FileManager.default.contentsOfDirectory(atPath: store.path))
        let added = after.subtracting(before)
        guard let actual = added.first, added.count == 1 else { throw Stop.failed("Expected one new file for " + name) }
        try expect("raw \(name) retains original bytes", same(name,actual))
        let prefix = type == .pdf ? "[Pasted Document.pdf]" : "![Pasted Image."
        try expect("right Markdown kind for \(name)", read().hasPrefix(initial + prefix) && read().hasSuffix("(Attachments/\(actual))\n"))
        try press(6, .maskCommand, 0.7)
        try expect("undo raw \(name)", read() == initial)
    }
    try setBoard([file("Map.pdf") as NSURL])
    try paste()
    try expect("PDF from a file URL is a document", read().hasSuffix("[Map.pdf](Attachments/Map.pdf)\n") && same("Map.pdf","Map.pdf"))
    try press(51, [], 0.25)
    try press(49, [], 0.9)
    try expect("PDF opens in a dialog", hasPreview())
    try press(53, [], 0.35)
    try press(6, .maskCommand, 0.8)
    try expect("preview preserves history", read() == initial)
}

func copyFile() throws {
    try press(126, .maskCommand, 0.5)
    try click(95, 303)
    try press(40, .maskCommand, 0.35)
    try setBoard(["copy file" as NSString])
    try press(9, .maskCommand, 0.25)
    try press(36, [], 0.45)
    guard let link = clipboard.string(forType: .fileURL), let url = URL(string:link),
        url.resolvingSymlinksInPath().path == store.appendingPathComponent("Boarding-1.txt").resolvingSymlinksInPath().path
        else { throw Stop.failed("Copy File did not put the selected local file on the clipboard") }
    lastChange = clipboard.changeCount
    try expect("Copy File produced a usable file URL", same("Boarding [1].txt", url.lastPathComponent))
    try expect("copy leaves Markdown intact", read() == initial)
}

func imports() throws {
    try press(125, .maskCommand, 0.6)
    try setBoard([file("Day One.md") as NSURL, file("absent.txt") as NSURL])
    try paste()
    try expect("a missing file does not drop the rest of the batch", read() == initial + "[Day One.md](Attachments/Day-One.md)\n")
    try expect("an attached Markdown file is kept out of the notes list", same("Day One.md","Day-One.md") && !FileManager.default.fileExists(atPath: notes.appendingPathComponent("Day-One.md").path))
    try press(6, .maskCommand, 0.65)
    try setBoard([source as NSURL])
    try paste()
    try expect("folders are not recursively imported", read() == initial)
    let invalid = NSPasteboardItem()
    invalid.setData(Data([1,2,3,4]), forType: .png)
    try setBoard([invalid])
    try paste()
    try expect("invalid image data leaves note alone", read() == initial)
    try setBoard([file("Boarding [1].txt") as NSURL])
    try paste()
    try expect("same name produces a new file", same("Boarding [1].txt","Boarding-1-2.txt") && read().contains("Attachments/Boarding-1-2.txt"))
    try press(6, .maskCommand, 0.65)
    let address = "https://example.org/notes/image.jpg"
    try setBoard([address as NSString])
    try paste()
    try expect("a web address stays plain text", read() == initial + address)
    try press(6, .maskCommand, 0.65)
    try expect("all rejected and reverted imports leave the initial note intact", read() == initial)
}

func reopen() throws {
    try expect("restored image, document and picker file", initial.contains("Pasted-Image.png") && initial.contains("Boarding-1.txt") && initial.contains("Pickme.txt"))
    try expect("saved photos match after relaunch", same("Coast.png","Pasted-Image.png") && same("Cover.png","Cover.png"))
    try expect("saved documents match after relaunch", same("Pickme.txt","Pickme.txt") && same("Boarding [1].txt","Boarding-1.txt"))
    try expect("reopened editor lays out the thumbnails", try frame().height >= 700)
    try press(126, .maskCommand, 0.5)
    for i in 1...4 {
        try click(140, 262, count: 2)
        settle(0.5)
        try expect("double-click opens the picture in a dialog \(i)", hasPreview())
        try press(53, [], 0.45)
        try expect("Escape returns to the note \(i)", !hasPreview() && !windows().isEmpty && app.isActive)
    }
    try expect("previewing never changes note text", read() == initial)
}

func basic() throws {
    try expect("small floating note", try frame().height < 250 && windows().first?.0 == 3)
    try press(125, .maskCommand)
    try setBoard(["Friday" as NSString])
    try paste()
    try expect("plain text paste", read() == initial + "Friday")
    try rawImage("Coast.png")
    try paste()
    let first = read()
    try expect("raw clipboard image becomes an inline link", first.hasPrefix(initial + "Friday\n![Pasted Image.png](Attachments/") && first.hasSuffix(")\n"))
    try expect("raw image saved byte for byte", same("Coast.png","Pasted-Image.png"))
    try expect("window grows for image", try frame().height > 320)
    try expect("paste leaves clipboard unchanged", clipboard.changeCount == lastChange)
    try press(6, .maskCommand, 0.65)
    try expect("undo removes only image", read() == initial + "Friday")
    try press(6, [.maskCommand,.maskShift], 0.7)
    try expect("redo restores link", read() == first)
    try setBoard([file("Boarding [1].txt") as NSURL, file("Cover.png") as NSURL])
    try paste()
    let multiple = read()
    try expect("mixed multi-file paste in clipboard order", multiple.hasPrefix(first + "[Boarding \\[1\\].txt](Attachments/Boarding-1.txt)\n![Cover.png](Attachments/Cover.png)\n"))
    try expect("both originals retained", same("Boarding [1].txt","Boarding-1.txt") && same("Cover.png","Cover.png"))
    try press(6, .maskCommand, 0.65)
    try expect("multi-file undo is a single step", read() == first)
    try press(6, [.maskCommand,.maskShift], 0.65)
    try expect("multi-file redo is exact", read() == multiple)
    try previews()
}

func previews() throws {
    let multiple = read()
    try press(126, .maskCommand, 0.5)
    try click(130, 152)
    try press(49, [], 0.9)
    try expect("Space on image opens the dialog", hasPreview())
    try press(53, [], 0.45)
    try expect("Escape closes only preview", !hasPreview() && app.isActive && !app.isTerminated && !windows().isEmpty)
    try click(110, 302, count: 2)
    try expect("double-click on attached document opens the dialog", hasPreview())
    try press(49, [], 0.45)
    try expect("Space dismisses the document", !hasPreview() && read() == multiple)
    try press(51, [], 0.8)
    try expect("Backspace unlinks selected document", !read().contains("Boarding") && read().contains("Cover.png"))
    try expect("unlink keeps the saved file", same("Boarding [1].txt","Boarding-1.txt"))
    try press(6, .maskCommand, 0.7)
    try expect("undo restores the document", read() == multiple)
}

// A second AppKit process owns the drag. It offers the same file URLs or PNG
// pasteboard flavor as another application, and records the actual operation.
final class DragSource: NSView, NSDraggingSource {
    var items: [NSPasteboardWriting] = []
    var started = false
    var startMotion: (() -> Void)?
    var result: NSDragOperation?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        let entries = items.enumerated().map { i, item in
            let drag = NSDraggingItem(pasteboardWriter: item)
            drag.setDraggingFrame(NSRect(x: 8 + i * 12, y: 8, width: 36, height: 36),
                                  contents: NSImage(systemSymbolName: "doc", accessibilityDescription: nil))
            return drag
        }
        started = true
        startMotion?()
        beginDraggingSession(with: entries, event: event, source: self)
    }
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }
    func draggingSession(_ session: NSDraggingSession, endedAt point: NSPoint, operation: NSDragOperation) {
        result = operation
    }
}

func dragFiles(_ raw: Bool) throws {
    try press(126, .maskCommand, 0.65)
    let f = try frame()
    let screenHeight = NSScreen.screens[0].frame.maxY
    let from = CGPoint(x: f.maxX + 60, y: f.minY + 88)
    let to = CGPoint(x: f.minX + 195, y: f.minY + 91)
    try checkTarget(to)
    let client = NSApplication.shared
    client.setActivationPolicy(.accessory)
    client.finishLaunching()
    let panel = NSPanel(contentRect: CGRect(x: from.x - 38, y: screenHeight - from.y - 32, width: 76, height: 64),
                        styleMask: [.borderless,.nonactivatingPanel], backing: .buffered, defer: false)
    let view = DragSource(frame: panel.contentView!.bounds)
    if raw {
        let item = NSPasteboardItem()
        item.setData(try Data(contentsOf: file("Coast.png")), forType: .png)
        view.items = [item]
    } else {
        view.items = [file("DragMe.txt") as NSURL, file("Coast.png") as NSURL]
    }
    panel.contentView = view
    panel.level = .floating
    panel.hidesOnDeactivate = false
    panel.orderFrontRegardless()
    let oldPoint = CGEvent(source: nil)!.location
    defer { panel.orderOut(nil); CGWarpMouseCursorPosition(oldPoint) }
    func pump(_ seconds: Double) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if let e = client.nextEvent(matching: .any, until: Date().addingTimeInterval(0.015), inMode: .default, dequeue: true) {
                client.sendEvent(e)
            }
            client.updateWindows()
        }
    }
    @Sendable func send(_ type: CGEventType, _ pt: CGPoint) {
        let e = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: pt, mouseButton: .left)!
        e.flags = []
        e.setIntegerValueField(.mouseEventClickState, value: 1)
        e.post(tap:.cghidEventTap)
    }
    pump(0.35)
    let src = NSWindow.windowNumber(at: CGPoint(x:from.x, y:screenHeight - from.y), belowWindowWithWindowNumber: 0)
    guard src == panel.windowNumber else { throw Stop.failed("Drag source occluded") }
    try guardFocus()
    try checkTarget(to)
    // AppKit can enter a nested tracking loop during mouseDown. Keep the
    // release independent of that loop so no mouse button is left held.
    view.startMotion = {
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.2) {
            for i in 1...20 {
                let t = CGFloat(i) / 20
                send(.leftMouseDragged, CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t))
                usleep(35000)
            }
            usleep(200000)
            send(.leftMouseUp, to)
        }
    }
    send(.mouseMoved, from)
    pump(0.1)
    send(.leftMouseDown, from)
    pump(0.15)
    guard view.started else {
        send(.leftMouseUp, from)
        throw Stop.failed("AppKit did not start a drag")
    }
    pump(2.2)
    try expect("AppKit accepted a copy drag", view.result == .copy)
    let added = read()
    if raw {
        try expect("image data dropped at the intended paragraph", added.contains("Friday\n![Pasted Image.png]("))
        try expect("drop did not overwrite earlier image", same("Coast.png","Pasted-Image-2.png"))
    } else {
        try expect("multiple files dropped at the intended paragraph", added.contains("Friday\n[DragMe.txt](Attachments/DragMe.txt)\n![Coast.png](Attachments/Coast.png)"))
        try expect("drag saved each original", same("DragMe.txt","DragMe.txt") && same("Coast.png","Coast.png"))
    }
    try press(6, .maskCommand, 0.8)
    try expect("drag undoes as one step", read() == initial)
}

func drive() throws {
    try guardFocus()
    if args[3] != "moved" && args[3] != "quit" { try prepareFixtures() }
    try position()
    let previous = (clipboard.pasteboardItems ?? []).map { item -> NSPasteboardItem in
        let copy = NSPasteboardItem()
        for type in item.types {
            if let bytes = item.data(forType: type) { copy.setData(bytes, forType: type) }
        }
        return copy
    }
    defer {
        if let last = lastChange, clipboard.changeCount == last {
            clipboard.prepareForNewContents(with: .currentHostOnly)
            if !previous.isEmpty { clipboard.writeObjects(previous) }
            print("Restored the temporary Mac's clipboard")
        }
    }
    switch args[3] {
        case "portable": try portable()
        case "moved": try moved()
        case "basic": try basic()
        case "views": try views()
        case "resizing": try resizing()
        case "edges": try edges()
        case "vim": try vim()
        case "preview": try previews()
        case "picker": try picker()
        case "menu": try contextMenu()
        case "imports": try imports()
        case "formats": try formats()
        case "copy": try copyFile()
        case "reopen": try reopen()
        case "drag": try dragFiles(false)
        case "rawdrag": try dragFiles(true)
        case "quit":
            try guardFocus()
            guard app.terminate() else { throw Stop.failed("Could not terminate test app") }
            settle(1)
            try expect("quit", app.isTerminated)
        default: throw Stop.failed("Unknown test")
    }
}

do {
    try drive()
    print("\(passed) checks passed")
} catch {
    print("FAIL",error,"after",passed,"checks. Test window frames",windows())
    print("Temporary note",String(read().prefix(500)))
    exit(1)
}
