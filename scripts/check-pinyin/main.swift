// Run by the GitHub Actions build: types Pinyin and checks the first candidate.
//   swiftc Keyboard/Dictionary.swift Keyboard/PinyinEngine.swift scripts/check-pinyin/main.swift -o check
//   ./check Keyboard/Languages/zh-Hans.dict.txt

import Foundation

guard let engine = PinyinEngine(dictionary: URL(fileURLWithPath: CommandLine.arguments[1])) else {
    fatalError("Could not open the dictionary")
}

var failures = 0
func check(_ name: String, _ got: String, _ want: String) {
    if got != want { failures += 1 }
    print(got == want ? "ok  " : "FAIL", name, got, got == want ? "" : "(expected \(want))")
}
func type(_ text: String) {
    engine.clear()
    text.utf8.forEach { engine.append($0) }
}

let expected = [
    "nihao": "你好", "woshi": "我是", "zhongguo": "中国", "xian": "先", "xi'an": "西安",
    "nh": "你好", "zg": "这个", "zhongg": "中国", "nvhai": "女孩", "lve": "略",
    "malaixiya": "马来西亚", "womenquchifanba": "我们去吃饭吧",
    "jintiantianqihenhao": "今天天气很好", "iuv": "iuv",
]
for (typed, want) in expected.sorted(by: { $0.key < $1.key }) {
    type(typed)
    check(typed, engine.best, want)
}

// Picking a word for the start keeps the rest of the letters.
type("nihaoma")
let index = engine.candidates.firstIndex { $0.text == "你好" } ?? 0
check("pick a part", engine.choose(index) ?? "-", "-")
check("rest", engine.marked, "你好ma")
check("finish", engine.choose(0) ?? "-", "你好吗")
check("empty after finishing", String(engine.isEmpty), "true")

// Delete, and the slowest kind of input.
type("nihaoo")
engine.deleteLast()
check("delete", engine.best, "你好")
let start = Date()
type("shshshshshshshshshshshshshshshshshshshsh")
print("40 initials: \(Int(Date().timeIntervalSince(start) * 1000 / 40)) ms per key")

exit(failures == 0 ? 0 : 1)
