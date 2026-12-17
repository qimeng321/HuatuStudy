import SwiftUI
import UniformTypeIdentifiers

@main struct HuatuStudyApp: App { var body: some Scene { WindowGroup { ContentView() } } }
struct ContentView: View {
    @State private var model=Extraction()
    @State private var importing=false
    @State private var busy=false
    @State private var wrongOnly=true
    @State private var message="导入 Reqable 导出的 HAR，可一次选择多份文件。"
    @State private var exports:[URL]=[]
    var body: some View {
        NavigationStack {
            List {
                Section { VStack(alignment:.leading,spacing:10) {
                    Text("把刷题记录交给 ChatGPT").font(.title2.bold())
                    Text("本地解析 · 无需账号密码 · 不连接服务器").font(.subheadline).foregroundStyle(.secondary)
                    Button { importing=true } label:{ Label("导入抓包文件",systemImage:"square.and.arrow.down").frame(maxWidth:.infinity) }.buttonStyle(.borderedProminent).disabled(busy)
                    if busy {ProgressView("正在处理")}; Text(message).font(.footnote).foregroundStyle(.secondary)
                }.padding(.vertical,8) }
                Section("提取结果") {
                    LabeledContent("已导入文件",value:"\(model.files)")
                    LabeledContent("练习套数",value:"\(model.cards.count)")
                    LabeledContent("答题记录",value:"\(model.questionCount)")
                    LabeledContent("错题",value:"\(model.wrongCount)")
                    LabeledContent("题目匹配",value:"\(model.matchedCount)/\(model.questionCount)")
                    LabeledContent("独立题目",value:"\(model.questions.count)")
                    LabeledContent("每日报告",value:"\(model.reports.count)")
                    if model.matchedCount < model.questionCount {Label("部分题目详情未捕获，可补充导入其他HAR。",systemImage:"exclamationmark.triangle").font(.footnote).foregroundStyle(.orange)}
                }
                Section("练习列表") { ForEach(model.cards.keys.sorted(),id:\.self) { id in
                    if let c=model.cards[id] { VStack(alignment:.leading,spacing:5) {Text(Extraction.value(c["name"])).font(.headline);Text("正确 \(Extraction.value(c["right"])) · 错误 \(Extraction.value(c["wrong"])) · \(Extraction.value(c["expendTime"])) 秒").font(.caption).foregroundStyle(.secondary)} }
                } }
                Section("导出") {
                    Toggle("仅导出错题（每日报告仍保留）",isOn:$wrongOnly).onChange(of:wrongOnly){_ in exports=[]}
                    Button("生成 JSON + Markdown") { makeExport() }.disabled(busy || model.files==0)
                    ForEach(exports,id:\.self) { url in ShareLink(item:url) { Label("分享 \(url.pathExtension.uppercased()) 至 ChatGPT",systemImage:"square.and.arrow.up") } }
                    Text("分享时选择 ChatGPT；如果未出现，先存储到文件，再在项目聊天中上传。图片保留链接，尚未下载。请仅用于自己的学习。") .font(.footnote).foregroundStyle(.secondary)
                }
                Section { Button("清空本次数据",role:.destructive){model=Extraction();exports=[];message="已清空内存中的提取结果。"}.disabled(busy) }
            }.navigationTitle("学情助手").fileImporter(isPresented:$importing,allowedContentTypes:[.item],allowsMultipleSelection:true){ result in
                switch result {case .failure(let e):message=e.localizedDescription;case .success(let urls): load(urls)}
            }
        }
    }
    func load(_ urls:[URL]) {
        busy=true;exports=[];let initial=model
        Task { let result=await Task.detached(priority:.userInitiated) { () -> (Extraction,[String]) in
            var m=initial;var errors=[String]();for u in urls {let access=u.startAccessingSecurityScopedResource();defer {if access {u.stopAccessingSecurityScopedResource()}};do {let size=try u.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0;guard size<=100_000_000 else {throw Extraction.Failure.tooLarge};try m.add(Data(contentsOf:u))}catch{errors.append(u.lastPathComponent+": "+error.localizedDescription)}};return (m,errors)
        }.value;model=result.0;message=result.1.isEmpty ? "导入完成；重复答题卡和题目按ID合并。" : result.1.joined(separator:"\n");busy=false }
    }
    func makeExport(){do {let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true);try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true);let j=dir.appendingPathComponent("华图学习数据.json"),m=dir.appendingPathComponent("华图学习报告.md");try JSONSerialization.data(withJSONObject:model.export(wrongOnly:wrongOnly),options:[.prettyPrinted,.sortedKeys,.withoutEscapingSlashes]).write(to:j,options:.atomic);try model.markdown(wrongOnly:wrongOnly).write(to:m,atomically:true,encoding:.utf8);exports=[j,m];message="导出完成，选择文件分享。"}catch{message=error.localizedDescription}}
}
