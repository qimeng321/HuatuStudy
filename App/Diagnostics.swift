import Foundation
import SwiftUI
import UIKit

// Only fixed event names and integer metrics are persisted. No raw URLs,
// response bodies, file names, credentials, account or course identifiers.
final class Diagnostics: ObservableObject {
    static let shared=Diagnostics()
    struct Entry: Codable, Identifiable {
        let id:UUID
        let time:Date
        let event:String
        let metrics:[String:Int]
    }
    enum Event:String {
        case importBatch, courseSaved, sessionChecked, storageLoaded, storageSaved, storageFailure, started, loginOpened, loginReset, syncStarted, invalidCourse, requestStarted, noSession, response, unauthorized, invalidResponse, responseTooLarge, transportFailure, reportMerged, syncFinished, importSelected, importReadFailed, importFinished, exportFinished, exportFailed, dataCleared
    }
    @Published private(set) var entries:[Entry]=[]
    private let file:URL
    private init(){
        let directory=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("Diagnostics",isDirectory:true)
        try? FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        var d=directory;var values=URLResourceValues();values.isExcludedFromBackup=true;try? d.setResourceValues(values)
        file=directory.appendingPathComponent("events.json")
        if let bytes=try? Data(contentsOf:file),let old=try? JSONDecoder().decode([Entry].self,from:bytes){entries=Array(old.suffix(500))}
    }
    func add(_ event:Event,_ metrics:[String:Int]=[:]){
        // All callers use numeric, non-identifying counters and status codes.
        if !Thread.isMainThread {DispatchQueue.main.async{self.add(event,metrics)};return}
        entries.append(Entry(id:UUID(),time:Date(),event:event.rawValue,metrics:metrics))
        if entries.count>500 {entries.removeFirst(entries.count-500)}
        save()
    }
    private func save(){if let data=try? JSONEncoder().encode(entries){try? data.write(to:file,options:[.atomic,.completeFileProtectionUnlessOpen])}}
    func clear(){entries=[];save()}
    func text()->String {
        let version=Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "?"
        let build=Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? "?"
        let formatter=ISO8601DateFormatter()
        var out="HuatuStudy \(version) (\(build)) | iOS \(UIDevice.current.systemVersion)\nLocal diagnostics: timestamps, fixed event names and integer metrics only.\n"
        for e in entries {out += "\(formatter.string(from:e.time)) \(e.event) "+e.metrics.keys.sorted().map{"\($0)=\(e.metrics[$0] ?? 0)"}.joined(separator:" ")+"\n"}
        return out
    }
    func export() throws -> URL {
        let d=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:d,withIntermediateDirectories:true)
        let u=d.appendingPathComponent("HuatuStudy-diagnostics.txt")
        try text().write(to:u,atomically:true,encoding:.utf8)
        return u
    }
}
struct DiagnosticsView:View {
    @ObservedObject private var log=Diagnostics.shared
    @Environment(\.dismiss) private var dismiss
    @State private var exportURL:URL?
    @State private var failed=false
    @State private var search=""
    @State private var level="全部"
    private func severity(_ e:Diagnostics.Entry)->String{if ["storageFailure","importReadFailed","exportFailed","unauthorized","transportFailure"].contains(e.event){return "错误"};if (e.metrics["errors"] ?? 0)>0 || (e.metrics["missingBodies"] ?? 0)>0 || ["invalidResponse","noSession"].contains(e.event){return "警告"};return "信息"}
    var body:some View {
        NavigationStack {
            List {
                Section {
                    Text("仅保留最近500条本地诊断事件。不记录账号、课程编号、Cookie、Token、密码、验证码、文件名或原始响应。")
                        .font(.footnote).foregroundStyle(.secondary)
                    Button("生成诊断日志") {do{exportURL=try log.export()}catch{failed=true}}
                    if let url=exportURL {ShareLink(item:url){Label("分享日志文件",systemImage:"square.and.arrow.up")}}
                    Button("复制日志"){UIPasteboard.general.string=log.text()}
                    Button("清空日志",role:.destructive){log.clear();exportURL=nil}
                }
                Section {Picker("级别",selection:$level){ForEach(["全部","信息","警告","错误"],id:\.self){Text($0)}}}
                Section("最近事件 · \(log.entries.count)") {
                    ForEach(log.entries.reversed().filter{(level=="全部" || severity($0)==level) && (search.isEmpty || $0.event.localizedCaseInsensitiveContains(search))}){entry in
                        VStack(alignment:.leading,spacing:4){
                            Text("["+severity(entry)+"] "+entry.event).font(.system(.subheadline,design:.monospaced))
                            Text(entry.time.formatted(date:.abbreviated,time:.standard)).font(.caption).foregroundStyle(.secondary)
                            Text(entry.metrics.keys.sorted().map{"\($0)=\(entry.metrics[$0] ?? 0)"}.joined(separator:" ")).font(.caption.monospaced()).textSelection(.enabled)
                        }
                    }
                }
            }.searchable(text:$search,prompt:"搜索事件").navigationTitle("软件日志").toolbar{ToolbarItem(placement:.cancellationAction){Button("关闭"){dismiss()}}}
            .alert("无法生成日志文件",isPresented:$failed){Button("确定",role:.cancel){}}
        }
    }
}
