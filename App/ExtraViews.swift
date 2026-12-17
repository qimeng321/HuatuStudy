import SwiftUI
import Charts

struct PaperEditor:View{
    @ObservedObject var vm:StudyVM
    let id:String
    @Environment(\.dismiss) private var dismiss
    @State private var name=""
    @State private var tags=""
    @State private var note=""
    var body:some View{NavigationStack{Form{TextField("自定义名称",text:$name);TextField("标签（逗号分隔）",text:$tags);TextField("备注",text:$note,axis:.vertical);Button("保存"){vm.savePaper(id,name:name,tags:tags,note:note);dismiss()}}.navigationTitle("编辑试卷档案").toolbar{Button("取消"){dismiss()}}}.onAppear{name=vm.model.titleFor(id);tags=vm.model.paperMetadata[id]?["tags"] as? String ?? "";note=vm.model.paperMetadata[id]?["note"] as? String ?? ""}}
}

struct ReportDetailView:View{
    let report:Obj
    let complete:Bool
    static let labels=["finishTaskCount":"已完成任务","taskTotal":"任务总数","finishQuestionCount":"已完成题量","questionTotal":"任务题量","durationTotal":"总记录时长（原始单位）","videoMetaCount":"视频数量","answerDuration":"作答时长（原始单位）","accuracy":"正确率（原始值）","knowledgeAccuracy":"知识点正确率","name":"名称","knowledgeName":"知识点","snjName":"学科","qnum":"题量","rnum":"正确","wnum":"错误","unum":"未答","avg":"平均值","target":"目标","my":"个人值","previous":"上次","taskInstructionMsg":"任务建议","knowledgeInstructionMsg":"知识点建议","accuracyInstructionMsg":"正确率建议","unEveryTaskLearnMsg":"任务提醒"]
    var barData:[(String,Double)]{
        let pairs=[("完成任务","finishTaskCount"),("任务总数","taskTotal"),("完成题量","finishQuestionCount"),("任务题量","questionTotal")]
        return pairs.compactMap{label,key in guard let v=Double(Extraction.value(report[key])),v.isFinite,v>=0 else{return nil};return(label,v)}
    }
    var body:some View{ScrollView{VStack(spacing:14){
        Panel{Text("每日辅导报告").font(.title2.bold());if !complete{Label("只有历史索引，详细内容未抓取",systemImage:"exclamationmark.triangle").foregroundStyle(.orange)};ForEach(["finishTaskCount","taskTotal","finishQuestionCount","questionTotal","durationTotal"],id:\.self){k in if let v=report[k]{LabeledContent(Self.labels[k] ?? k,value:Extraction.value(v))}}}
        if !barData.isEmpty{Panel{Text("任务与题量").font(.headline);Chart{ForEach(barData,id:\.0){r in BarMark(x:.value("项目",r.0),y:.value("数量",r.1)).foregroundStyle(accent)}}.frame(height:190)}}
        Panel{Text("报告内容").font(.headline);ForEach(report.keys.sorted(),id:\.self){key in if let v=report[key]{DisclosureGroup(Self.labels[key] ?? key){ReportValue(value:v)}}}}
    }.padding()}.background(tintBackground).navigationTitle("报告详情")}
}
struct ReportValue:View{
    let value:Any
    var body:some View{
        if let dict=value as? Obj{VStack(alignment:.leading,spacing:8){ForEach(dict.keys.sorted(),id:\.self){k in Text(ReportDetailView.labels[k] ?? k).font(.caption.bold()).foregroundStyle(.secondary);ReportValue(value:dict[k] ?? NSNull())}}.padding(.leading,6)}
        else if let rows=value as? [Any]{VStack(alignment:.leading,spacing:6){ForEach(rows.indices,id:\.self){i in ReportValue(value:rows[i]);Divider()}}}
        else{Text(Extraction.plain(Extraction.value(value))).font(.subheadline).textSelection(.enabled)}
    }
}
