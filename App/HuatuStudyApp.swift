import SwiftUI
import UniformTypeIdentifiers
import UIKit

@main struct HuatuStudyApp: App { var body: some Scene { WindowGroup { ContentView() } } }
struct ContentView: View {
    @State private var model=Extraction()
    @State private var importing=false
    @State private var busy=false
    @State private var wrongOnly=true
    @State private var message="导入 Reqable 导出的 HAR，可一次选择多份文件。"
    @State private var exports:[URL]=[]
    @State private var pending:[(String,Data)]=[]
    @State private var importErrors:[String]=[]
    @State private var showError=false
    @State private var showLogin=false
    @State private var showLogs=false
    @AppStorage("huatuCourseNumber") private var courseNumber=""
    var body: some View {
        NavigationStack {
            List {
                Section { VStack(alignment:.leading,spacing:10) {
                    Text("把刷题记录交给 ChatGPT").font(.title2.bold())
                    Text("本地解析 · 官方网页授权测试").font(.subheadline).foregroundStyle(.secondary)
                    Button { importing=true } label:{ Label("导入抓包文件",systemImage:"square.and.arrow.down").frame(maxWidth:.infinity) }.buttonStyle(.borderedProminent).disabled(busy)
                    if busy {ProgressView("正在处理")}; Text(message).font(.footnote).foregroundStyle(.secondary)
                    Text("支持 .har、.json 及无扩展名文件；先在 Reqable 中保存到「文件」。").font(.caption).foregroundStyle(.secondary)
                }.padding(.vertical,8) }
                Section("软件诊断") {
                    Button {showLogs=true} label:{Label("查看 / 导出软件日志",systemImage:"doc.text.magnifyingglass")}
                }
                Section("华图账号 · 实验功能") {
                    Button { showLogin=true } label:{Label("官方网页登录 / 同步测试",systemImage:"person.crop.circle.badge.checkmark")}.disabled(busy)
                    Text("仅通过官方网页正常登录，测试读取本人辅导报告。若官方会话不适用，停止同步并继续使用 HAR。").font(.caption).foregroundStyle(.secondary)
                }
                Section("提取结果") {
                    LabeledContent("在线读取请求",value:"\(model.onlineRequests)")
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
                    Button("生成 JSON + Markdown") { makeExport() }.disabled(busy || (model.files==0 && model.onlineRequests==0))
                    ForEach(exports,id:\.self) { url in ShareLink(item:url) { Label("分享 \(url.pathExtension.uppercased()) 至 ChatGPT",systemImage:"square.and.arrow.up") } }
                    Text("分享时选择 ChatGPT；如果未出现，先存储到文件，再在项目聊天中上传。图片保留链接，尚未下载。请仅用于自己的学习。") .font(.footnote).foregroundStyle(.secondary)
                }
                Section { Button("清空本次数据",role:.destructive){model=Extraction();exports=[];pending=[];importErrors=[];Diagnostics.shared.add(.dataCleared);message="已清空内存中的提取结果。"}.disabled(busy) }
            }.navigationTitle("学情助手").sheet(isPresented:$importing) {
                DocumentPicker(onPick: { urls in
                    importErrors=[]
                    importing=false
                    load(urls)
                }, onCancel: { importing=false; message="已取消选择文件" })
                .ignoresSafeArea()
            }
            .sheet(isPresented:$showLogs) {DiagnosticsView()}
            .onAppear {Diagnostics.shared.add(.started)}
            .sheet(isPresented:$showLogin) {
                LoginSyncView(courseNumber:$courseNumber, onResult:{ responses in
                    exports=[]
                    do { for response in responses {try model.addOnline(url:response.0,body:response.1)}; message="在线报告已合并：\(model.reports.count) 份" } catch {message="报告导入失败：\(error.localizedDescription)"}
                })
            }
            .onOpenURL { url in if url.isFileURL { if !busy {importErrors=[]}; load([url]) } }
            .alert("导入提示",isPresented:$showError) { Button("确定",role:.cancel){} } message:{ Text(importErrors.joined(separator:"\n")) }
        }
    }
    // Copy bytes while the picker/open-in URL is still valid. Raw HAR never leaves memory.
    func load(_ urls:[URL]) {
        exports=[]
        Diagnostics.shared.add(.importSelected,["count":urls.count])
        for u in urls {
            let access=u.startAccessingSecurityScopedResource()
            defer { if access { u.stopAccessingSecurityScopedResource() } }
            do {
                let values=try u.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey])
                if values.isRegularFile == false { throw CocoaError(.fileReadUnsupportedScheme) }
                if let size=values.fileSize, size > 100_000_000 {throw Extraction.Failure.tooLarge}
                let bytes=try Data(contentsOf:u)
                if bytes.count > 100_000_000 {throw Extraction.Failure.tooLarge}
                pending.append((u.lastPathComponent,bytes))
            } catch {
                Diagnostics.shared.add(.importReadFailed,["code":(error as NSError).code])
                importErrors.append("\(u.lastPathComponent)：读取失败（\(error.localizedDescription)）")
            }
        }
        processPending()
    }
    func processPending() {
        guard !busy else{return}
        guard !pending.isEmpty else {
            if !importErrors.isEmpty {message=importErrors.joined(separator:"\n");showError=true}
            return
        }
        busy=true
        let batch=pending; pending=[]
        let initial=model
        Task {
            let result=await Task.detached(priority:.userInitiated) { () -> (Extraction,[String]) in
                var m=initial; var errors=[String]()
                for (name,bytes) in batch {
                    do {
                        var clean=bytes
                        if clean.starts(with:[0xEF,0xBB,0xBF]) {clean=Data(clean.dropFirst(3))}
                        try m.add(clean)
                    } catch {errors.append("\(name)：解析失败（\(error.localizedDescription)）")}
                }
                return (m,errors)
            }.value
            model=result.0
            Diagnostics.shared.add(.importFinished,["files":model.files,"entries":model.entries,"cards":model.cards.count,"matched":model.matchedCount,"questions":model.questionCount,"wrong":model.wrongCount,"reports":model.reports.count,"skipped":model.skipped,"errors":result.1.count])
            if !model.courseNumber.isEmpty {courseNumber=model.courseNumber}
            importErrors.append(contentsOf:result.1)
            busy=false
            if !importErrors.isEmpty {message=importErrors.joined(separator:"\n");showError=true}
            else if model.cards.isEmpty && model.questions.isEmpty && model.reports.isEmpty {message="文件已读取，但未发现支持的华图报告或试题响应。请确认导出含 HTTPS 响应正文的 HAR。"}
            else {message="导入完成：\(model.files) 份文件，\(model.entries) 条请求，\(model.skipped) 条响应未解析。"}
            if !pending.isEmpty {processPending()}
        }
    }
    func makeExport(){do {let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true);try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true);let j=dir.appendingPathComponent("华图学习数据.json"),m=dir.appendingPathComponent("华图学习报告.md");try JSONSerialization.data(withJSONObject:model.export(wrongOnly:wrongOnly),options:[.prettyPrinted,.sortedKeys,.withoutEscapingSlashes]).write(to:j,options:.atomic);try model.markdown(wrongOnly:wrongOnly).write(to:m,atomically:true,encoding:.utf8);exports=[j,m];Diagnostics.shared.add(.exportFinished,["wrongOnly":wrongOnly ? 1:0,"matched":model.matchedCount,"questions":model.questionCount]);message="导出完成，选择文件分享。"}catch{Diagnostics.shared.add(.exportFailed,["code":(error as NSError).code]);message=error.localizedDescription}}
}

struct DocumentPicker: UIViewControllerRepresentable {
    let onPick: ([URL])->Void
    let onCancel: ()->Void
    func makeCoordinator()->Coordinator {Coordinator(parent:self)}
    func makeUIViewController(context:Context)->UIDocumentPickerViewController {
        let har=UTType(filenameExtension:"har") ?? .data
        let controller=UIDocumentPickerViewController(forOpeningContentTypes:[.data,.item,.json,har],asCopy:true)
        controller.allowsMultipleSelection=true
        controller.delegate=context.coordinator
        return controller
    }
    func updateUIViewController(_ uiViewController:UIDocumentPickerViewController,context:Context) {}
    final class Coordinator:NSObject,UIDocumentPickerDelegate {
        var parent:DocumentPicker
        init(parent:DocumentPicker){self.parent=parent}
        func documentPicker(_ controller:UIDocumentPickerViewController,didPickDocumentsAt urls:[URL]){parent.onPick(urls)}
        func documentPickerWasCancelled(_ controller:UIDocumentPickerViewController){parent.onCancel()}
    }
}
