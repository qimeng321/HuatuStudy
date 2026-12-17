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
    @State private var restored=false
    @State private var storageFailed=false
    @State private var confirmClear=false
    @State private var showCourse=false
    @State private var courseDraft=""
    @AppStorage("huatuCourseNumber") private var courseNumber=""
    var body: some View {
        NavigationStack {
            List {
                Section { VStack(alignment:.leading,spacing:10) {
                    Text("把刷题记录交给 ChatGPT").font(.title2.bold())
                    Text("本地保存 · 独立账号检查").font(.subheadline).foregroundStyle(.secondary)
                    Button { importing=true } label:{ Label("导入抓包文件",systemImage:"square.and.arrow.down").frame(maxWidth:.infinity) }.buttonStyle(.borderedProminent).disabled(busy)
                    if busy {ProgressView("正在处理")}; Text(message).font(.footnote).foregroundStyle(.secondary)
                    Text("支持 .har、.json 及无扩展名文件；先在 Reqable 中保存到「文件」。").font(.caption).foregroundStyle(.secondary)
                }.padding(.vertical,8) }
                Section("软件诊断") {
                    Button {showLogs=true} label:{Label("查看 / 导出软件日志",systemImage:"doc.text.magnifyingglass")}
                }
                Section("华图账号 · 实验功能") {
                    Button { showLogin=true } label:{Label("账号管理 / 登录检查",systemImage:"person.crop.circle.badge.checkmark")}.disabled(busy)
                    Text("登录检查不需要课程编号或 HAR；网页会话存在不代表已获得辅导报告授权。").font(.caption).foregroundStyle(.secondary)
                }
                Section("课程管理") {
                    LabeledContent("绑定课程",value:courseNumber.isEmpty ? "未设置":courseNumber)
                    Button("设置 / 修改课程编号"){courseDraft=courseNumber;showCourse=true}.disabled(busy)
                    Text("可手动设置，也可首次导入报告 HAR 自动识别。编号保存在本机，无需反复导入。").font(.caption).foregroundStyle(.secondary)
                }
                Section("提取结果 · 本地累计") {
                    if storageFailed {Label("本地存储异常，请先导出备份。",systemImage:"exclamationmark.triangle").foregroundStyle(.orange)}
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
                Section { Button("清空本地学习数据",role:.destructive){confirmClear=true}.disabled(busy) }
            }.navigationTitle("学情助手").sheet(isPresented:$importing) {
                DocumentPicker(onPick: { urls in
                    importErrors=[]
                    importing=false
                    load(urls)
                }, onCancel: { importing=false; message="已取消选择文件" })
                .ignoresSafeArea()
            }
            .sheet(isPresented:$showLogs) {DiagnosticsView()}
            .onAppear {restore()}
            .alert("设置课程编号",isPresented:$showCourse){
                TextField("课程编号",text:$courseDraft).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("保存"){let value=courseDraft.trimmingCharacters(in:.whitespacesAndNewlines);if Extraction.validCourse(value){courseNumber=value;Diagnostics.shared.add(.courseSaved);message="课程编号已保存。"}else{message="课程编号无效，未修改原设置。";importErrors=[message];showError=true}}
                Button("取消",role:.cancel){}
            } message:{Text("填写你自己的课程编号。无需导入文件。")}
            .confirmationDialog("删除所有本地学习记录？课程设置及网页登录状态不受影响。",isPresented:$confirmClear,titleVisibility:.visible){
                Button("确认删除",role:.destructive){do{try StudyStore.clear();model=Extraction();exports=[];pending=[];importErrors=[];storageFailed=false;Diagnostics.shared.add(.dataCleared);message="已清空本地学习数据。"}catch{storageFailed=true;message="删除失败，原数据保留。"}}
            }
            .sheet(isPresented:$showLogin) {
                LoginSyncView(courseNumber:$courseNumber, onResult:{ responses in
                    exports=[]
                    do { for response in responses {try model.addOnline(url:response.0,body:response.1)}; message="在线报告已合并：\(model.reports.count) 份";persist() } catch {message="报告导入失败：\(error.localizedDescription)"}
                })
            }
            .onOpenURL { url in if url.isFileURL { if !busy {importErrors=[]}; load([url]) } }
            .alert("导入提示",isPresented:$showError) { Button("确定",role:.cancel){} } message:{ Text(importErrors.joined(separator:"\n")) }
        }
    }
    // Copy bytes while the picker/open-in URL is still valid. Raw HAR never leaves memory.
    func load(_ urls:[URL]) {
        restore()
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
            persist()
            if !pending.isEmpty {processPending()}
        }
    }
    func restore(){
        guard !restored else{return};restored=true;Diagnostics.shared.add(.started)
        do {model=try StudyStore.load();Diagnostics.shared.add(.storageLoaded,["cards":model.cards.count,"reports":model.reports.count]);if model.files>0 || model.onlineRequests>0 {message="已恢复本地学习数据。"}}
        catch {storageFailed=true;Diagnostics.shared.add(.storageFailure,["code":(error as NSError).code]);message="本地记录无法读取，为防止覆盖旧数据，暂不自动保存。"}
    }
    func persist(){
        guard !storageFailed else{return}
        do {try StudyStore.save(model);Diagnostics.shared.add(.storageSaved,["cards":model.cards.count,"reports":model.reports.count])}
        catch {storageFailed=true;Diagnostics.shared.add(.storageFailure,["code":(error as NSError).code]);message="本地保存失败，请立即导出备份。"}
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
