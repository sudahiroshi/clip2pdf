// テスト用: クリップボードに図を載せる。
//
//   setclip <file.pdf>            PDF を com.adobe.pdf として載せる
//   setclip <file.pbplist>        保存しておいたクリップボード一式を復元する
//   setclip --save <file.pbplist> いまのクリップボードを .pbplist に書き出す
//
// Keynote / Numbers は図やグラフを PDF ではなく iWork の独自型
// （com.apple.iWork.TSPNativeData ほか）でしか載せない。これらは型が多く、
// 全部そろっていないと Keynote が受け取らないので、丸ごと保存・復元する。
import AppKit

let args = CommandLine.arguments
func die(_ msg: String) -> Never {
    FileHandle.standardError.write(Data((msg + "\n").utf8))
    exit(2)
}

let pb = NSPasteboard.general

/// クリップボードの全 item・全 type を [[型名: データ]] として plist に落とす
func save(to path: String) {
    let items: [[String: Data]] = (pb.pasteboardItems ?? []).map { item in
        var d: [String: Data] = [:]
        for t in item.types { d[t.rawValue] = item.data(forType: t) ?? Data() }
        return d
    }
    guard !items.isEmpty,
          let data = try? PropertyListSerialization.data(fromPropertyList: items,
                                                         format: .binary, options: 0),
          (try? data.write(to: URL(fileURLWithPath: path))) != nil
    else { die("クリップボードを保存できません") }
    print("保存: \(items.count) item / \(items.map(\.count).reduce(0, +)) type")
}

func load(from path: String) {
    guard let raw = try? Data(contentsOf: URL(fileURLWithPath: path)),
          let plist = try? PropertyListSerialization.propertyList(from: raw, format: nil),
          let items = plist as? [[String: Data]], !items.isEmpty
    else { die("\(path) を読めません") }
    pb.clearContents()
    pb.writeObjects(items.map { d -> NSPasteboardItem in
        let item = NSPasteboardItem()
        // 0 バイトの型も iWork 側の目印として意味があるので、そのまま載せる
        for (type, value) in d { item.setData(value, forType: NSPasteboard.PasteboardType(type)) }
        return item
    })
}

switch args.count {
case 3 where args[1] == "--save":
    save(to: args[2])
case 2 where args[1].hasSuffix(".pbplist"):
    load(from: args[1])
case 2:
    guard let data = FileManager.default.contents(atPath: args[1]) else {
        die("\(args[1]) を読めません")
    }
    pb.clearContents()
    pb.setData(data, forType: NSPasteboard.PasteboardType("com.adobe.pdf"))
default:
    die("使い方: setclip <file.pdf|file.pbplist> / setclip --save <file.pbplist>")
}
