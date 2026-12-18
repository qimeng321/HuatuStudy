import SwiftUI
import UniformTypeIdentifiers
import UIKit

let accent=Color(red:0.39,green:0.27,blue:0.91)
let tintBackground=Color(uiColor:.systemGroupedBackground)
@main struct HuatuStudyApp:App {var body:some Scene{WindowGroup{ContentView().tint(accent)}}}

final class ImportCancellation:@unchecked Sendable{
    private let lock=NSLock()
    private var value=false
    func cancel(){lock.lock();value=true;lock.unlock()}
    func isCancelled()->Bool{lock.lock();defer{lock.unlock()};return value}
}
@MainActor final class StudyVM:ObservableObject {
    @Published var model=Extraction()
    @Published var busy=false
    @Published var message="选择 Reqable 导出的 HAR 文件"
    @Published var progress=0.0
    @Published var operation=""
    @Published var imageFailures:[String:String]=[:]
    @Published var reviewFile:URL?
    @Published var error=""
    @Published var storageFailed=false
    @Published var shareFiles:[URL]=[]
    @Published var preview=""
    @Published var undo:Extraction?
    @Published var pendingImport:Extraction?
    @Published var pendingAI:Extraction?
    @Published var pendingSummary=""
    @Published var pendingAISummary=""
    private var loaded=false
    private var cancelled=false
    private var pendingStatus=""
    private var token=ImportCancellation()
    @Published var exportSnapshot:[String:Int]=[:]
    @Published var exportReportSnapshot:[String:Int]=[:]
    func restore(){
        guard !loaded else{return};loaded=true;Diagnostics.shared.add(.started)
        do{model=try StudyStore.load();undo=try StudyStore.loadUndo();Diagnostics.shared.add(.storageLoaded,["cards":model.cards.count,"reports":model.reports.count])}
        catch{storageFailed=true;self.error="本地记录读取失败，已保护原文件。请通过备份恢复。"}
    }
    func commit(_ next:Extraction,undoSnapshot:Extraction?=nil)->Bool {
        guard !busy && pendingImport==nil && pendingAI==nil else{error="请先完成当前导入预览。";return false}
        guard !storageFailed else{error="本地存储异常，请先恢复备份。";return false}
        do{try StudyStore.save(next,undo:undoSnapshot);model=next;Diagnostics.shared.add(.storageSaved,["cards":model.cards.count,"reports":model.reports.count]);return true}
        catch{self.error="保存失败，原记录保留。";Diagnostics.shared.add(.storageFailure,["code":(error as NSError).code]);return false}
    }
    func cancel(){cancelled=true;token.cancel();message="正在取消，本批未提交"}
    func load(_ urls:[URL]){
        restore();guard !busy && pendingImport==nil && pendingAI==nil else{error="已有导入任务，请完成后再导入。";return}
        busy=true;operation="导入";cancelled=false;token=ImportCancellation();let cancellation=token;progress=0;shareFiles=[];reviewFile=nil;error=""
        Diagnostics.shared.add(.importSelected,["count":urls.count])
        Task {
            var staged=model;let prior=model;var dup=0;var failures=[String]()
            for (i,u) in urls.enumerated(){
                if cancelled{break}
                message="正在处理 \(i+1)/\(urls.count)"
                let snapshot=staged
                do{
                    let result=try await Task.detached(priority:.userInitiated){() throws -> (Extraction,Bool) in
                        let access=u.startAccessingSecurityScopedResource();defer{if access{u.stopAccessingSecurityScopedResource()}}
                        let attrs=try u.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey])
                        guard attrs.isRegularFile != false else{throw Extraction.Failure.invalid}
                        if u.pathExtension.lowercased()=="zip" {
                            var m=snapshot,changed=false
                            let parts=try ArchiveFiles.entries(u){name in let ext=(name as NSString).pathExtension.lowercased();return ext=="har" || ext=="json" || ext.isEmpty}
                            guard !parts.isEmpty else{throw Extraction.Failure.invalid}
                            for (_,bytes) in parts{if cancellation.isCancelled(){throw CancellationError()}
                                let temp=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                                try bytes.write(to:temp,options:[.atomic,.completeFileProtectionUnlessOpen])
                                defer{try? FileManager.default.removeItem(at:temp)}
                                let result=try HARStream.add(temp,to:m,cancel:{cancellation.isCancelled()});m=result.0;changed=changed || result.1
                            }
                            return (m,changed)
                        }
                        return try HARStream.add(u,to:snapshot,cancel:{cancellation.isCancelled()})
                    }.value
                    staged=result.0;if !result.1{dup+=1}
                }catch{failures.append("第\(i+1)份：\(error.localizedDescription)")}
                progress=Double(i+1)/Double(max(1,urls.count))
            }
            busy=false;operation=""
            if cancelled{message="已取消，本批未保存"}
            else if staged.files==prior.files{message=failures.isEmpty ? "全部文件已导入过，无新增记录":(dup>0 ? "部分文件已存在，其余未成功导入":"没有成功导入的文件");if !failures.isEmpty{error=message+"\n"+failures.joined(separator:"\n")}}
            else{
                pendingSummary="新增 \(staged.files-prior.files) 份文件 · 重复 \(dup) 份 · 失败 \(failures.count) 份\n新增试卷 \(staged.cards.count-prior.cards.count) 套 · 题目 \(staged.questions.count-prior.questions.count) 道 · 报告 \(staged.reports.count-prior.reports.count) 份"
                pendingStatus=failures.isEmpty ? "导入成功":"部分导入成功（\(failures.count)份文件未成功）"
                if !failures.isEmpty{pendingSummary+="\n"+failures.joined(separator:"\n")}
                pendingImport=staged;message="导入预览已生成，确认后保存"
            }
            Diagnostics.shared.add(.importBatch,["added":staged.files-prior.files,"duplicates":dup,"errors":failures.count])
            busy=false
        }
    }
    func confirmImport(){
        guard let next=pendingImport else{return};pendingImport=nil;let previous=model
        if commit(next,undoSnapshot:previous){undo=previous;error="";message=pendingStatus+"\n"+pendingSummary}
    }
    func discardImport(){guard pendingImport != nil else{return};pendingImport=nil;message="已取消导入，原记录未修改"}
    func confirmAI(){guard let next=pendingAI else{return};pendingAI=nil;if commit(next){undo=nil;message=pendingAISummary}}
    func savePaper(_ id:String,name:String,tags:String,note:String){var next=model;next.paperMetadata[id]=["name":name,"tags":tags,"note":note];next.sequence+=1;next.revisions[id]=next.sequence;if commit(next){undo=nil}}
    func cleanupImages(){var next=model;let n=next.pruneImages();if commit(next){undo=nil;message="已清理 \(n) 项未关联图片"}}
    func checkDatabase(){do{message=try StudyStore.integrity() ? "SQLite 完整性检查通过":"SQLite 完整性检查异常"}catch{self.error="无法检查数据库"}}
    func deltaBackup(_ baseURL:URL){
        let access=baseURL.startAccessingSecurityScopedResource();defer{if access{baseURL.stopAccessingSecurityScopedResource()}}
        do{let delta=try BackupDelta.create(base:Data(contentsOf:baseURL),current:StudyStore.encode(model));let url=try directory().appendingPathComponent("HuatuStudy-delta-backup.json");try delta.write(to:url,options:.atomic);shareFiles=[url];message="增量备份已生成，恢复时须先恢复所选基础备份。"}catch{self.error="无法生成增量备份，请选择本工具生成的完整备份。"}
    }
    func addManual(name:String,subject:String,date:Date,total:Int,right:Int,wrong:Int,seconds:Int?)->Bool{do{var next=model;try next.addManual(name:name,subject:subject,day:date,total:total,right:right,wrong:wrong,seconds:seconds);if commit(next){undo=nil;return true}}catch{self.error="请检查名称、题量、正确数及错误数"};return false}
    func undoImport(){if let old=undo,commit(old){undo=nil;message="已撤销最近导入"}}
    func annotate(_ id:String,_ key:String,_ value:Any){var next=model;next.annotate(id,key,value);if commit(next){undo=nil}}
    func remove(_ id:String){var next=model;next.trash[id]=next.cards.removeValue(forKey:id);if commit(next){undo=nil}}
    func recover(_ id:String){var next=model;if let c=next.trash.removeValue(forKey:id){next.cards[id]=c};if commit(next){undo=nil}}
    func clear(){if commit(Extraction()){undo=nil;shareFiles=[];message="已清空学习记录"}}
    func readSpecial(_ url:URL,backup:Bool){
        guard !busy && pendingImport==nil && pendingAI==nil else{error="请先完成导入";return}
        let access=url.startAccessingSecurityScopedResource();defer{if access{url.stopAccessingSecurityScopedResource()}}
        do{
            let size=try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0
            guard size<=150_000_000 else{throw Extraction.Failure.tooLarge}
            let b=try Data(contentsOf:url)
            if backup{let obj=try BackupDelta.object(b);let next=try StudyStore.decode(obj["schema"] as? String=="huatustudy.delta.v1" ? BackupDelta.apply(b,to:StudyStore.encode(model)):b);try StudyStore.save(next);model=next;storageFailed=false;undo=nil;message="备份已恢复"}
            else{var next=model;let n=try next.importAI(b);pendingAISummary="可新增 \(n) 条AI分析；未知ID及重复项未计入。确认后才保存。";pendingAI=next}
        }catch{self.error="文件无法导入：\(error.localizedDescription)"}
    }
    func directory() throws->URL {let d=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true);try FileManager.default.createDirectory(at:d,withIntermediateDirectories:true);return d}
    func backup(){do{let u=try directory().appendingPathComponent("HuatuStudy-backup.json");try StudyStore.encode(model).write(to:u,options:[.atomic,.completeFileProtectionUnlessOpen]);shareFiles=[u]}catch{self.error="备份生成失败"}}
    func completeReview(ids:Set<String>,range:String,from:Date=Date(),to:Date=Date(),download:Bool=true,export:Bool=true){
        guard !busy && pendingImport==nil && pendingAI==nil && !storageFailed else{return}
        busy=true;operation="图片补全";cancelled=false;token=ImportCancellation();progress=0;error="";reviewFile=nil;imageFailures=[:]
        let original=model
        let scoped=original.scoped(ids,range:range,from:from,to:to)
        let refs=ImageCompletion.references(scoped,ids:ids)
        let missing=refs.filter{r in
            guard let raw=scoped.imageBase64(r.key),let d=Data(base64Encoded:raw) else{return true}
            return !ImageCompletion.checked(d,mime:nil)
        }
        Task{
            defer{busy=false;operation=""}
            var next=original,added=0
            let maxBatch=200
            var failures=[String:String]()
            if download && !missing.isEmpty{
                let session=ImageCompletion.session();defer{session.invalidateAndCancel()}
                let chosen=Array(missing.prefix(maxBatch))
                for r in missing.dropFirst(maxBatch){failures[r.key]="超出本批200张限制，请再次补图"}
                next.sequence+=1
                var stored=next.images.values.reduce(0){$0+$1.utf8.count}
                for start in stride(from:0,to:chosen.count,by:4){
                    if cancelled{message="已取消，本批图片未保存";return}
                    let end=min(start+4,chosen.count)
                    message="正在补全题图 \(start)/\(chosen.count)"
                    let results=await ImageCompletion.batch(Array(chosen[start..<end]),session:session)
                    if cancelled{message="已取消，本批图片未保存";return}
                    for (ref,result) in results{
                        switch result{
                        case .data(let d):
                            let raw=d.base64EncodedString()
                            guard stored+raw.utf8.count+100<=ImageCompletion.cacheLimit else{failures[ref.key]="本地图片缓存达到80MB上限";continue}
                            let before=next.images.values.reduce(0){$0+$1.utf8.count}
                            next.storeImage(key:ref.key,raw:raw,bytes:d)
                            stored += next.images.values.reduce(0){$0+$1.utf8.count}-before
                            added+=1
                        case .failure(let reason):failures[ref.key]=reason
                        }
                    }
                    progress=Double(end)/Double(max(1,chosen.count))
                }
            }
            imageFailures=failures
            if cancelled{message="已取消，本批图片未保存";return}
            if added>0{
                do{try StudyStore.save(next,undo:undo);model=next}
                catch{self.error="图片保存失败，原学习记录未修改";return}
            }
            let m=model.scoped(ids,range:range,from:from,to:to)
            let manifest=ImageCompletion.manifest(m,refs:refs,failures:failures)
            let total=manifest["required"] as? Int ?? 0,available=manifest["available"] as? Int ?? 0
            let quality=m.quality(ids)
            let missingDetails=quality["题目详情缺失"] ?? 0
            let questionCount=m.stats(ids).total
            let status="题目详情 \(questionCount-missingDetails)/\(questionCount)；已知题图 \(available)/\(total)；本次补全 \(added) 张"
            if !export{progress=1;message=status;return}
            operation="复习包";message="正在生成ChatGPT复习包"
            do{
                let output=m.export(wrongOnly:false,cardIDs:ids)
                var root=output;root["schema"]="huatustudy.review.v2";root["scope"]=range
                root["imageManifest"]=manifest;root["statistics"]=m.analytics(ids);root["quality"]=quality
                root["studyDateLabel"]=m.reviewDateLabel(ids);root["exportedAt"]=ISO8601DateFormatter().string(from:Date())
                root["missingQuestions"]=m.missingQuestionRows(ids)
                root["coverageNote"]="图片完整率仅针对已取得题目详情中的图片引用，不代表缺失题目也已补全。"
                root["instructions"]="先讲错题，未做跳过，保留原题号。缺图时明确提示，不能凭答案倒推图片。报告题量不等于实际答题卡题量。"
                let directory=try self.directory()
                let zip=directory.appendingPathComponent("ChatGPT-复习包-"+m.reviewDateLabel(ids)+".zip")
                let body="# ChatGPT复习包 · "+m.reviewDateLabel(ids)+"\n"+status+"\n\n"+m.markdownSafe(m.markdown(wrongOnly:false,cardIDs:ids))
                var contents=[("study.json",try JSONSerialization.data(withJSONObject:Extraction.redactExport(root),options:[.sortedKeys,.withoutEscapingSlashes])),("image-manifest.json",try JSONSerialization.data(withJSONObject:manifest,options:[.sortedKeys])),("复习说明.md",Data(body.utf8)),("missing-questions.json",try JSONSerialization.data(withJSONObject:m.missingQuestionRows(ids),options:[.sortedKeys]))]
                for r in refs{if let raw=m.imageBase64(r.key),let d=Data(base64Encoded:raw),ImageCompletion.checked(d,mime:nil){contents.append(("images/"+r.key+"."+ImageCompletion.fileExtension(d),d))}}
                try ArchiveFiles.write(contents,to:zip)
                reviewFile=zip;progress=1;message=status+((available<total || missingDetails>0) ? "；缺失已在清单标记":"；复习包已生成")
            }catch{self.error="复习包生成失败：\(error.localizedDescription)"}
        }
    }
    func makeExport(ids:Set<String>,range:String,from:Date,to:Date,wrong:Bool,mode:String,filter:String="全部",topic:String="",subject:String="全部"){
        guard !busy && pendingImport==nil && pendingAI==nil else{return}
        shareFiles=[];preview="";exportSnapshot=[:];exportReportSnapshot=[:];busy=true;operation="其他导出";message="正在生成导出文件"
        Task { defer{busy=false;operation=""}
        do{
            let d=try directory();let m=model.scoped(ids,range:range,from:from,to:to).specialized(ids,filter:filter,topicFilter:topic,subjectFilter:subject)
            var output=m.export(wrongOnly:wrong,cardIDs:ids)
            output["quality"]=m.quality(ids);output["statistics"]=m.analytics(ids);output["scope"]=range;output["analysisTask"]=mode
            output["reportScopeNote"]="日期未知的报告仅在全部范围导出；不能据此判断当日没有学习。"
            let items=(output["practices"] as? [Obj] ?? []).flatMap{$0["items"] as? [Obj] ?? []}
            let keys=Set(items.flatMap{Extraction.imageURLs($0["question"] ?? [:]).map{Extraction.imageKey($0)}})
            output["capturedImages"]=m.resolvedImages(keys)
            output["imageEncoding"]="base64；键为原始图片URL的SHA256（HTML &amp; 已还原）"
            let dateLabel=m.reviewDateLabel(ids)
            let json=d.appendingPathComponent("学情数据-"+dateLabel+".json")
            try JSONSerialization.data(withJSONObject:Extraction.redactExport(output),options:[.prettyPrinted,.sortedKeys,.withoutEscapingSlashes]).write(to:json,options:.atomic)
            let md=d.appendingPathComponent("学习报告-"+dateLabel+".md")
            let body="# 分析任务：\(mode)\n\n请按原始题号分析，不补造缺失题目。保留官方解析与个人作答差异。若需要回传，使用 schema=huatustudy.analysis.v1，items 为 questionId、provider、analysis、reason。\n\n"+m.markdownSafe(m.markdown(wrongOnly:wrong,cardIDs:ids))
            try body.write(to:md,atomically:true,encoding:.utf8)
            let csv=d.appendingPathComponent("练习统计-"+dateLabel+".csv")
            func quote(_ s:String)->String{let safe=(s.first.map{"=+-@\t\r".contains($0)} ?? false) ? "'"+s:s;return "\""+safe.replacingOccurrences(of:"\"",with:"\"\"")+"\""}
            let values=m.cards.keys.sorted().compactMap{id -> [String]? in guard let c=m.cards[id] else{return nil};return [m.dayFor(c),Extraction.value(c["name"]),m.subject(c),String(Extraction.cardTotal(c)),Extraction.value(c["right"]),Extraction.value(c["wrong"]),Extraction.value(c["expendTime"]) ]}
            let rows=values.map{$0.map(quote).joined(separator:",")}
            try ("\u{FEFF}日期,练习,学科,题量,正确,错误,作答秒数\n"+rows.joined(separator:"\n")).write(to:csv,atomically:true,encoding:.utf8)
            let pdf=d.appendingPathComponent("学习报告-"+dateLabel+".pdf")
            var richPDF=true
            do{try await RichPDF().render(RichPDF.document(output,images:m.resolvedImages(keys)),to:pdf)}catch{richPDF=false;try ReportPDF.write(body,items:items,images:m.resolvedImages(keys),to:pdf)}
            let xlsx=d.appendingPathComponent("练习统计-"+dateLabel+".xlsx")
            try Workbook.write([["日期","练习","学科","题量","正确","错误","作答秒数"]]+values,to:xlsx)
            let zip=d.appendingPathComponent("AI学情分析包-"+dateLabel+".zip")
            var contents=[("manifest.json",try JSONSerialization.data(withJSONObject:["schema":"huatustudy.bundle.v1","scope":range,"analysisTask":mode,"quality":m.quality(ids)])),("practices.json",try JSONSerialization.data(withJSONObject:Extraction.redactExport(output["practices"] ?? []))),("reports.json",try JSONSerialization.data(withJSONObject:Extraction.redactExport(m.reports))),("analysis.md",Data(body.utf8)),("statistics.json",try JSONSerialization.data(withJSONObject:m.analytics(ids))),("data-quality.json",try JSONSerialization.data(withJSONObject:m.quality(ids)))]
            for (key,raw) in m.resolvedImages(keys){if let bytes=Data(base64Encoded:raw){let ext=bytes.starts(with:[137,80]) ? "png":bytes.starts(with:[255,216]) ? "jpg":bytes.starts(with:[71,73]) ? "gif":"webp";contents.append(("images/"+key+"."+ext,bytes))}}
            try ArchiveFiles.write(contents,to:zip)
            shareFiles=[json,md,pdf,csv,xlsx,zip];preview=body
            if !wrong && filter=="全部" && topic.isEmpty && subject=="全部"{exportSnapshot=Dictionary(uniqueKeysWithValues:m.cards.keys.map{($0,model.revisions[$0] ?? 0)});exportReportSnapshot=Dictionary(uniqueKeysWithValues:m.reports.keys.map{($0,model.reportRevisions[$0] ?? 0)})}
            message=richPDF ? "已生成6种文件，含图文公式PDF。分享成功后可标记。":"已生成6种文件；富文本PDF渲染未成功，已使用基础图文PDF，请检查公式。"
            Diagnostics.shared.add(.exportFinished,["cards":ids.count,"wrongOnly":wrong ? 1:0])
        }catch{self.error="导出失败：\(error.localizedDescription)";Diagnostics.shared.add(.exportFailed)}
        }
    }
    func mark(_ ids:Set<String>,mode:String){
        guard !exportSnapshot.isEmpty || !exportReportSnapshot.isEmpty else{return}
        var next=model
        for (id,rev) in exportSnapshot where (next.revisions[id] ?? 0)==rev{next.exportedRevisions[id]=rev}
        for (id,rev) in exportReportSnapshot where (next.reportRevisions[id] ?? 0)==rev{next.exportedReportRevisions[id]=rev}
        next.exportsHistory.append(["date":ISO8601DateFormatter().string(from:Date()),"format":mode,"cards":exportSnapshot.count,"reports":exportReportSnapshot.count])
        if commit(next){undo=nil;exportSnapshot=[:];exportReportSnapshot=[:];message="已标记完整导出；生成后有变化的记录仍待导出"}
    }
}
struct ContentView:View {
    @StateObject var vm=StudyVM()
    @State private var showSettings=false
    @State private var picker=false
    @State private var special=0
    @State private var showLogs=false
    @State private var guide=false
    @State private var manual=false
    @State private var confirm=false
    @State private var restoreURL:URL?
    @State private var restoreConfirm=false
    @AppStorage("appearance") private var appearance="跟随系统"
    @State private var versionCheck="未检查"
    var body:some View{
        NavigationStack{
            SimpleHome(vm:vm,pick:{special=0;picker=true},settings:{showSettings=true})
        .navigationDestination(isPresented:$showSettings){
            Group{
                List{
                    Section("进阶功能"){
                        NavigationLink("学习档案"){LibraryView(vm:vm)}
                        NavigationLink("详细统计"){StatisticsView(vm:vm)}
                        NavigationLink("错题管理"){WrongLibrary(vm:vm)}
                        NavigationLink("其他导出与AI回传"){AIView(vm:vm,importAI:{special=1;picker=true})}
                    }
                    Section("数据管理"){
                        Button("录入纸质试卷成绩"){manual=true}
                        Button{vm.backup()}label:{Label("生成完整备份",systemImage:"externaldrive.badge.plus")}
                        Button{special=2;picker=true}label:{Label("恢复备份",systemImage:"arrow.counterclockwise")}
                        Button{special=3;picker=true}label:{Label("生成增量备份（选择基础备份）",systemImage:"externaldrive.badge.plus")}
                        Button("数据库完整性检查"){vm.checkDatabase()}
                        Button("清理未关联图片"){vm.cleanupImages()}
                        Text(vm.message).font(.caption).foregroundStyle(.secondary)
                        NavigationLink{TrashView(vm:vm)}label:{Label("回收站",systemImage:"trash")}
                        NavigationLink{HistoryView(vm:vm)}label:{Label("导入与导出历史",systemImage:"clock.arrow.circlepath")}
                        LabeledContent("已捕获图片",value:"\(vm.model.imageCount) 张")
                        LabeledContent("图片编码大小",value:ByteCountFormatter.string(fromByteCount:Int64(vm.model.images.values.reduce(0){$0+$1.utf8.count}),countStyle:.file))
                    }
                    Section("帮助与诊断"){
                        Button{showLogs=true}label:{Label("软件日志",systemImage:"doc.text.magnifyingglass")}
                        Button{guide=true}label:{Label("使用指南",systemImage:"questionmark.circle")}
                        Picker("外观",selection:$appearance){ForEach(["跟随系统","浅色","深色"],id:\.self){Text($0)}}
                        LabeledContent("版本",value:"1.0.0 · Build 10")
                        Button("检查 GitHub 正式发布版本"){Task{versionCheck=await ReleaseCheck.latest()}}
                        Text(versionCheck).font(.caption)
                        Link("查看发布页面",destination:URL(string:"https://github.com/qimeng321/HuatuStudy/releases")!)
                        Button("清空全部学习记录",role:.destructive){confirm=true}
                    }
                    Section{ForEach(vm.shareFiles,id:\.self){u in if u.lastPathComponent.contains("backup"){ShareLink(item:u){Label("分享备份",systemImage:"square.and.arrow.up")}}}}
                }.navigationTitle("设置")
                .toolbar{ToolbarItem(placement:.confirmationAction){Button("完成"){showSettings=false}}}
            }
        }
        }
.preferredColorScheme(appearance=="浅色" ? .light:appearance=="深色" ? .dark:nil).onAppear{vm.restore()}
        .sheet(isPresented:$picker){DocumentPicker(onPick:{urls in picker=false;if special==0{vm.load(urls)}else if let u=urls.first{if special==1{vm.readSpecial(u,backup:false)}else if special==3{vm.deltaBackup(u)}else{restoreURL=u;restoreConfirm=true}}},onCancel:{picker=false}).ignoresSafeArea()}
        .sheet(isPresented:$showLogs){DiagnosticsView()}
        .sheet(isPresented:$guide){CaptureGuide()}
        .sheet(isPresented:$manual){ManualPracticeView(vm:vm)}
        .sheet(isPresented:Binding(get:{vm.pendingImport != nil},set:{if !$0{vm.discardImport()}})){NavigationStack{List{Text(vm.pendingSummary);if let n=vm.pendingImport{let q=n.quality(Set(n.cards.keys));ForEach(q.keys.sorted(),id:\.self){k in LabeledContent(k,value:String(q[k] ?? 0))}};Button("确认保存"){vm.confirmImport()}.buttonStyle(.borderedProminent);Button("取消",role:.cancel){vm.discardImport()}}.navigationTitle("导入前预览")}.interactiveDismissDisabled()}
        .sheet(isPresented:Binding(get:{vm.pendingAI != nil},set:{if !$0{vm.pendingAI=nil}})){NavigationStack{List{Text(vm.pendingAISummary);Button("确认导入AI分析"){vm.confirmAI()}.buttonStyle(.borderedProminent);Button("取消",role:.cancel){vm.pendingAI=nil}}.navigationTitle("AI导入预览")}.interactiveDismissDisabled()}
        .onOpenURL{u in if u.isFileURL{showSettings=false;vm.load([u])}}
        .alert("操作提示",isPresented:Binding(get:{!vm.error.isEmpty},set:{if !$0{vm.error=""}})){Button("确定"){vm.error=""}}message:{Text(vm.error)}
        .confirmationDialog("清空本地学习数据？",isPresented:$confirm,titleVisibility:.visible){Button("确认清空",role:.destructive){vm.clear()}}
        .confirmationDialog("备份将替换本机学习记录，确认恢复？",isPresented:$restoreConfirm,titleVisibility:.visible){Button("确认恢复",role:.destructive){if let u=restoreURL{vm.readSpecial(u,backup:true)}}}
    }
}
struct DocumentPicker:UIViewControllerRepresentable {
    let onPick:([URL])->Void
    let onCancel:()->Void
    func makeCoordinator()->Coordinator{Coordinator(self)}
    func makeUIViewController(context:Context)->UIDocumentPickerViewController{
        let c=UIDocumentPickerViewController(forOpeningContentTypes:[.data,.item,.json,.zip,UTType(filenameExtension:"har") ?? .data],asCopy:true);c.allowsMultipleSelection=true;c.delegate=context.coordinator;return c
    }
    func updateUIViewController(_ uiViewController:UIDocumentPickerViewController,context:Context){}
    final class Coordinator:NSObject,UIDocumentPickerDelegate{
        let parent:DocumentPicker;init(_ p:DocumentPicker){parent=p}
        func documentPicker(_ controller:UIDocumentPickerViewController,didPickDocumentsAt urls:[URL]){parent.onPick(urls)}
        func documentPickerWasCancelled(_ controller:UIDocumentPickerViewController){parent.onCancel()}
    }
}
