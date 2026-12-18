import SwiftUI
import Charts
import UIKit

struct Panel<Content:View>:View{
    @ViewBuilder let content:Content
    var body:some View{VStack(alignment:.leading,spacing:12){content}.padding(15).frame(maxWidth:.infinity,alignment:.leading).background(Color(uiColor:.secondarySystemGroupedBackground),in:RoundedRectangle(cornerRadius:18)).overlay(RoundedRectangle(cornerRadius:18).strokeBorder(accent.opacity(0.07)))}
}
struct Metric:View{
    let title:String;let value:String;var color:Color = .primary
    var body:some View{VStack(spacing:5){Text(value).font(.title2.bold()).monospacedDigit().foregroundStyle(color);Text(title).font(.caption).foregroundStyle(.secondary)}.frame(maxWidth:.infinity)}
}
struct Dashboard:View{
    @ObservedObject var vm:StudyVM
    let go:(Int)->Void;let pick:()->Void
    var body:some View{
        ScrollView{
            VStack(spacing:16){
                VStack(alignment:.leading,spacing:10){
                    Label("你的公考学习档案",systemImage:"graduationcap.fill").font(.title2.bold())
                    Text("导入记录 · 整理错题 · AI协作").font(.subheadline)
                    Button(action:pick){Label("导入 HAR 文件",systemImage:"square.and.arrow.down.fill").frame(maxWidth:.infinity).padding(10).background(.white.opacity(0.2),in:RoundedRectangle(cornerRadius:12))}.disabled(vm.busy)
                }.foregroundStyle(.white).padding(20).background(LinearGradient(colors:[accent,Color.indigo.opacity(0.65)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:22))
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:10),count:3),spacing:10){
                    Button(action:pick){shortcut("导入数据","square.and.arrow.down",.blue)}.disabled(vm.busy)
                    Button{go(1)}label:{shortcut("学习档案","books.vertical",.green)}
                    NavigationLink{WrongLibrary(vm:vm)}label:{shortcut("错题管理","xmark.square",.red)}
                    Button{go(2)}label:{shortcut("统计分析","chart.bar.xaxis",accent)}
                    Button{go(3)}label:{shortcut("AI协作","sparkles",accent)}
                    NavigationLink{QualityView(vm:vm)}label:{shortcut("待补抓","checklist",.orange)}
                }.buttonStyle(.plain)
                Panel{
                    Text("今日学习概览").font(.headline)
                    let s=vm.model.stats(vm.model.selection("今天"))
                    HStack{Metric(title:"做题数",value:"\(s.total)");Metric(title:"正确率",value:s.total==0 ? "—":String(format:"%.1f%%",100*Double(s.right)/Double(s.total)),color:.green);Metric(title:"错题数",value:"\(s.wrong)",color:.red)}
                    Text("仅统计已导入且日期可识别的记录").font(.caption2).foregroundStyle(.secondary)
                }
                Panel{
                    Label("与ChatGPT开始复习",systemImage:"sparkles").font(.headline)
                    let ids=vm.model.selection("今天")
                    let refs=ImageCompletion.references(vm.model,ids:ids)
                    let cached=refs.filter{vm.model.imageBase64($0.key) != nil}.count
                    LabeledContent("今日题图缓存",value:"\(cached)/\(refs.count)")
                    Text("仅下载学习记录中的允许访问的HTTPS题图，不传输答案或登录信息。").font(.caption).foregroundStyle(.secondary)
                    Button{vm.completeReview(ids:ids,range:"今天")}label:{Label("补图并生成今日复习包",systemImage:"square.and.arrow.up").frame(maxWidth:.infinity)}.buttonStyle(.borderedProminent).disabled(vm.busy || ids.isEmpty)
                    Button{go(3)}label:{Text("选择其他日期 / 专项复习")}
                    if let u=vm.reviewFile{ShareLink(item:u){Label("分享ChatGPT复习包",systemImage:"square.and.arrow.up")}}
                    if !vm.imageFailures.isEmpty{DisclosureGroup("未补全图片 · \(vm.imageFailures.count)"){ForEach(Array(Set(vm.imageFailures.values)).sorted(),id:\.self){reason in LabeledContent(reason,value:String(vm.imageFailures.values.filter{$0==reason}.count))}}}
                }
                Panel{
                    Text("导入状态").font(.headline)
                    Text(vm.message).font(.subheadline)
                    if vm.busy{ProgressView(value:vm.progress);if ["导入","图片补全"].contains(vm.operation){Button("取消"+vm.operation,role:.destructive){vm.cancel()}}}
                    if vm.undo != nil && !vm.busy{Button("撤销最近导入"){vm.undoImport()}}
                    LabeledContent("累计文件",value:"\(vm.model.files)")
                    LabeledContent("题目匹配",value:"\(vm.model.matchedCount)/\(vm.model.questionCount)")
                    LabeledContent("缺少错题详情",value:"\(vm.model.missingWrongCount)")
                    NavigationLink("查看导入质量"){QualityView(vm:vm)}
                    NavigationLink("导入历史"){HistoryView(vm:vm)}
                    if vm.storageFailed{Text("本地存储异常，请恢复备份。").foregroundStyle(.orange)}
                }
            }.padding()
        }.background(tintBackground).navigationTitle("学情助手")
    }
    func shortcut(_ n:String,_ icon:String,_ color:Color)->some View{
        VStack(spacing:8){Image(systemName:icon).font(.title2).foregroundStyle(color);Text(n).font(.caption.bold()).foregroundStyle(.primary)}.frame(maxWidth:.infinity).padding(.vertical,16).background(Color(uiColor:.secondarySystemGroupedBackground),in:RoundedRectangle(cornerRadius:15))
    }
}
struct LibraryView:View{
    @ObservedObject var vm:StudyVM
    @State private var search=""
    @State private var subject="全部"
    @State private var scope="全部"
    var ids:[String]{vm.model.selection(scope).filter{id in guard let c=vm.model.cards[id] else{return false};return (subject=="全部" || vm.model.subject(c)==subject) && (search.isEmpty || (vm.model.titleFor(id)+" "+Extraction.value(vm.model.paperMetadata[id]?["tags"])).localizedCaseInsensitiveContains(search))}.sorted{a,b in
        let x=vm.model.dayFor(vm.model.cards[a] ?? [:]),y=vm.model.dayFor(vm.model.cards[b] ?? [:]);return x==y ? a>b:x>y
    }}
    var body:some View{
        List{
            Section{
                Picker("学科",selection:$subject){ForEach(["全部"]+Extraction.subjects,id:\.self){Text($0)}}
                Picker("日期",selection:$scope){ForEach(["全部","今天","昨天","近7天","近30天","日期未知"],id:\.self){Text($0)}}
                NavigationLink{WrongLibrary(vm:vm)}label:{Label("错题管理",systemImage:"xmark.square")}
                NavigationLink{ReportsView(vm:vm)}label:{Label("辅导报告",systemImage:"doc.text")}
            }
            Section("练习档案 · \(ids.count)"){
                ForEach(ids,id:\.self){id in if let c=vm.model.cards[id] {
                    NavigationLink{PracticeDetail(vm:vm,cardID:id)}label:{
                        HStack{
                            Image(systemName:"list.clipboard").font(.title2).foregroundStyle(accent).padding(9).background(accent.opacity(0.09),in:RoundedRectangle(cornerRadius:10))
                            VStack(alignment:.leading,spacing:5){Text(vm.model.titleFor(id)).font(.subheadline.bold());Text(vm.model.subject(c)+" · "+vm.model.dayFor(c)).font(.caption).foregroundStyle(.secondary);Text("详情 \((c["questions"] as? [String] ?? []).filter{vm.model.questions[$0] != nil}.count)/\((c["questions"] as? [String] ?? []).count)").font(.caption2)}
                            Spacer();let n=Extraction.cardTotal(c)
                            Text(n>0 ? String(format:"%.0f%%",100*Double(c["right"] as? Int ?? 0)/Double(n)):"—").foregroundStyle(.green).font(.headline.monospacedDigit())
                        }
                    }.swipeActions{Button("移至回收站",role:.destructive){vm.remove(id)}}
                }}
                if ids.isEmpty{Text("没有匹配的已导入练习").foregroundStyle(.secondary)}
            }
        }.navigationTitle("学习档案").searchable(text:$search,prompt:"搜索试卷")
    }
}
struct PracticeDetail:View{
    @ObservedObject var vm:StudyVM
    let cardID:String
    @State private var filter="全部题目"
    @State private var editPaper=false
    var card:Obj{vm.model.cards[cardID] ?? [:]}
    var ids:[String]{card["questions"] as? [String] ?? []}
    var body:some View{
        ScrollView{VStack(spacing:15){
            Panel{
                Text(vm.model.titleFor(cardID)).font(.headline)
                Button("编辑名称、标签和备注"){editPaper=true}.font(.caption)
                if let meta=vm.model.paperMetadata[cardID]{Text(Extraction.value(meta["tags"])).font(.caption);Text(Extraction.value(meta["note"])).font(.caption)}
                Text(vm.model.dayFor(card)).font(.caption).foregroundStyle(.secondary)
                HStack{Metric(title:"总题量",value:"\(Extraction.cardTotal(card))");Metric(title:"正确率",value:Extraction.cardTotal(card)==0 ? "—":String(format:"%.0f%%",100*Double(card["right"] as? Int ?? 0)/Double(Extraction.cardTotal(card))),color:.green);Metric(title:"错题数",value:Extraction.value(card["wrong"]),color:.red)}
                if card["summaryOnly"] as? Bool==true{Text("手动汇总记录，没有逐题详情，不列入补抓任务。").font(.caption).foregroundStyle(.secondary)}
                ProgressView(value:Double(card["right"] as? Int ?? 0),total:Double(max(1,Extraction.cardTotal(card)))).tint(.green)
                LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:8)){
                    ForEach(ids.indices,id:\.self){i in
                        NavigationLink{QuestionView(vm:vm,id:ids[i],cardID:cardID,index:i)}label:{
                            Text("\(i+1)").font(.caption.bold()).frame(maxWidth:.infinity).padding(.vertical,8).foregroundStyle(.white).background((Extraction.at(card["corrects"],i) as? Int==1 ? Color.green:Extraction.at(card["corrects"],i) as? Int==2 ? Color.red:Color.gray).opacity(0.85),in:RoundedRectangle(cornerRadius:6))
                        }
                    }
                }
            }
            Picker("筛选",selection:$filter){ForEach(["全部题目","错题","缺失详情"],id:\.self){Text($0)}}.pickerStyle(.segmented)
            Panel{ForEach(ids.indices.filter{i in filter=="全部题目" || (filter=="错题" && Extraction.at(card["corrects"],i) as? Int==2) || (filter=="缺失详情" && vm.model.questions[ids[i]]==nil)},id:\.self){i in
                NavigationLink{QuestionView(vm:vm,id:ids[i],cardID:cardID,index:i)}label:{VStack(alignment:.leading,spacing:5){Text("第 \(i+1) 题").bold();Text(Extraction.plain(Extraction.value(vm.model.questions[ids[i]]?["stem"]))).lineLimit(2).font(.subheadline).foregroundStyle(.secondary)}.frame(maxWidth:.infinity,alignment:.leading)};Divider()
            }}
        }.padding()}.background(tintBackground).navigationTitle("试卷详情").navigationBarTitleDisplayMode(.inline).sheet(isPresented:$editPaper){PaperEditor(vm:vm,id:cardID)}
    }
}
struct QuestionView:View{
    @ObservedObject var vm:StudyVM
    let id:String
    var cardID:String?=nil
    var index:Int?=nil
    @State private var note=""
    @State private var reason="未分类"
    @State private var guessed=false
    @State private var starred=false
    @State private var mastered=false
    var q:Obj{vm.model.questions[id] ?? [:]}
    var a:Obj{vm.model.annotations[id] ?? [:]}
    var card:Obj{vm.model.cards[cardID ?? ""] ?? [:]}
    var body:some View{
        ScrollView{VStack(spacing:14){
            Panel{
                Text("题目 "+(index.map{String($0+1)} ?? id)).font(.headline)
                Text(vm.model.category(id,card:card).joined(separator:" / ")).font(.caption).foregroundStyle(accent)
                if let source=vm.model.provenance["question:"+id]{DisclosureGroup("字段来源"){ForEach(source.keys.sorted(),id:\.self){k in LabeledContent(k,value:"导入批次 "+String(source[k] ?? 0))}}}
                if q.isEmpty{Label("缺少题目详情，请补抓",systemImage:"exclamationmark.triangle").foregroundStyle(.orange)}
                if let m=q["material"]{rich(m)}
                rich(q["stem"] ?? "未捕获")
                ForEach(Array((q["choices"] as? [String] ?? []).enumerated()),id:\.offset){i,c in HStack(alignment:.top){Text(String(UnicodeScalar(65+min(i,25))!)).bold();rich(c)}}
                if let i=index{
                    LabeledContent("我的答案",value:Extraction.answerDisplay(Extraction.at(card["answers"],i)))
                    let standard=(card["standardAnswers"] as? [Obj] ?? []).first{Extraction.id($0["questionId"])==id}
                    LabeledContent("正确答案",value:Extraction.answerDisplay(standard?["answerList"] ?? q["answerList"] ?? q["answer"]))
                    LabeledContent("用时（秒）",value:Extraction.value(Extraction.at(card["times"],i)))
                }
            }
            Panel{Text("官方解析").font(.headline);rich(q["analysis"] ?? "未捕获")}
            Panel{
                Text("个人复习记录").font(.headline)
                Toggle("重点收藏",isOn:$starred);Toggle("蒙对题目",isOn:$guessed);Toggle("已掌握 / 归档",isOn:$mastered)
                Picker("错误原因",selection:$reason){ForEach(["未分类","知识性错误","理解性错误","逻辑性错误","技巧性错误","审题错误","计算错误","时间问题","状态问题"],id:\.self){Text($0)}}
                TextEditor(text:$note).frame(minHeight:90).padding(5).background(tintBackground,in:RoundedRectangle(cornerRadius:8))
                Button("保存复习记录"){vm.annotate(id,"note",note);vm.annotate(id,"reason",reason);vm.annotate(id,"guessed",guessed);vm.annotate(id,"starred",starred);vm.annotate(id,"mastered",mastered)}.buttonStyle(.borderedProminent)
            }
            Panel{
                Text("历史作答").font(.headline)
                ForEach(vm.model.cards.keys.sorted(),id:\.self){cid in if let c=vm.model.cards[cid]{
                    ForEach((c["questions"] as? [String] ?? []).indices.filter{(c["questions"] as? [String] ?? [])[$0]==id},id:\.self){i in
                        VStack(alignment:.leading){Text(vm.model.dayFor(c)+" · "+Extraction.value(c["name"])).font(.caption);Text("答案 "+Extraction.answerDisplay(Extraction.at(c["answers"],i))+" · 状态 "+Extraction.value(Extraction.at(c["corrects"],i))).font(.subheadline)}
                    }
                }}
            }
            Panel{Text("AI分析历史").font(.headline);ForEach(Array((a["ai"] as? [Obj] ?? []).enumerated()),id:\.offset){_,entry in Text(Extraction.value(entry["provider"])).font(.caption.bold()).foregroundStyle(accent);Text(Extraction.value(entry["analysis"])).textSelection(.enabled)}}
        }.padding()}.background(tintBackground).navigationTitle("题目详情").navigationBarTitleDisplayMode(.inline).onAppear{note=a["note"] as? String ?? "";reason=a["reason"] as? String ?? "未分类";guessed=a["guessed"] as? Bool ?? false;starred=a["starred"] as? Bool ?? false;mastered=a["mastered"] as? Bool ?? false}
    }
    @ViewBuilder func rich(_ value:Any)->some View{
        let content=Extraction.value(value)
        if content.contains("<") || content.contains("$") || content.contains("\\(") || content.contains("\\["){
            let keys=Set(Extraction.imageURLs(value).map{Extraction.imageKey($0)})
            RichContent(text:content,images:vm.model.resolvedImages(keys))
        }else{Text(content).font(.body).textSelection(.enabled)}
    }
}
struct WrongLibrary:View{
    @ObservedObject var vm:StudyVM
    @State private var filter="全部错题"
    @State private var search=""
    var body:some View{
        let counts=vm.model.wrongs()
        let all=Set(counts.keys).union(vm.model.annotations.keys)
        let ids=all.filter{id in let a=vm.model.annotations[id] ?? [:];let matches=search.isEmpty || Extraction.value(vm.model.questions[id]?["stem"]).localizedCaseInsensitiveContains(search);guard matches else{return false};switch filter{case "重复错题":return counts[id,default:0]>1;case "蒙对":return a["guessed"] as? Bool==true;case "收藏":return a["starred"] as? Bool==true;case "归档":return a["mastered"] as? Bool==true;default:return counts[id,default:0]>0 && a["mastered"] as? Bool != true}}.sorted{counts[$0,default:0]>counts[$1,default:0]}
        List{Section{HStack{Metric(title:"独立错题",value:"\(counts.count)",color:.red);Metric(title:"重复错题",value:"\(counts.values.filter{$0>1}.count)")};Picker("筛选",selection:$filter){ForEach(["全部错题","重复错题","蒙对","收藏","归档"],id:\.self){Text($0)}}}
            Section("题目 · \(ids.count)"){ForEach(ids,id:\.self){id in NavigationLink{QuestionView(vm:vm,id:id)}label:{VStack(alignment:.leading){Text(Extraction.plain(Extraction.value(vm.model.questions[id]?["stem"]))).lineLimit(3);Text("错 \(counts[id,default:0]) 次 · "+Extraction.value(vm.model.questions[id]?["pointsName"])).font(.caption).foregroundStyle(.secondary)}}}}
        }.navigationTitle("错题管理").searchable(text:$search)
    }
}
struct ReportsView:View{
    @ObservedObject var vm:StudyVM
    var body:some View{
        List{ForEach(Set(vm.model.reports.keys).union(vm.model.history.keys).sorted(by:>),id:\.self){id in
            NavigationLink{ReportDetailView(report:vm.model.reports[id] ?? vm.model.history[id] ?? [:],complete:vm.model.reports[id] != nil,analysis:vm.model.reportAnnotations[id]?["ai"] as? [Obj] ?? [])}label:{VStack(alignment:.leading){Text("辅导报告 "+id).font(.headline);Text(vm.model.reports[id]==nil ? "缺少详细报告":"已捕获详细报告").font(.caption).foregroundStyle(vm.model.reports[id]==nil ? Color.orange:Color.green)}}
        }}.navigationTitle("每日辅导报告")
    }
    func render(_ obj:Obj)->String{guard let d=try? JSONSerialization.data(withJSONObject:obj,options:[.prettyPrinted,.sortedKeys,.withoutEscapingSlashes]) else{return "无法显示"};return String(data:d,encoding:.utf8) ?? ""}
}
struct QualityView:View{
    @ObservedObject var vm:StudyVM
    var body:some View{
        List{
            Section("完整性检查"){let q=vm.model.quality(Set(vm.model.cards.keys));ForEach(q.keys.sorted(),id:\.self){k in LabeledContent(k,value:"\(q[k] ?? 0)")};LabeledContent("缺失报告详情",value:"\(vm.model.history.keys.filter{vm.model.reports[$0]==nil}.count)");LabeledContent("未知业务响应",value:"\(vm.model.unknownResponses)");LabeledContent("答案或解析冲突记录",value:"\(vm.model.conflicts.count)");LabeledContent("缺少响应正文",value:"\(vm.model.missingBodies)")}
            Section("待补抓"){ForEach(vm.model.cards.keys.sorted(),id:\.self){id in if let c=vm.model.cards[id]{let missing=(c["questions"] as? [String] ?? []).filter{vm.model.questions[$0]==nil}.count;if missing>0{NavigationLink{PracticeDetail(vm:vm,cardID:id)}label:{VStack(alignment:.leading){Text(Extraction.value(c["name"]));Text("缺少 \(missing) 道详情，建议打开解析页面补抓").font(.caption).foregroundStyle(.orange)}}}}}}
            Section("冲突记录"){ForEach(Array(vm.model.conflicts.suffix(100).enumerated()),id:\.offset){_,c in VStack(alignment:.leading){Text("题目 "+Extraction.value(c["questionId"])+" · "+Extraction.value(c["field"]));Text("旧："+Extraction.plain(Extraction.value(c["previous"]))).font(.caption);Text("新："+Extraction.plain(Extraction.value(c["incoming"]))).font(.caption)}}}
        }.navigationTitle("待补抓与数据质量")
    }
}
struct StatisticsView:View{
    @ObservedObject var vm:StudyVM
    @State private var scope="近7天"
    var body:some View{
        let ids=vm.model.selection(scope);let s=vm.model.stats(ids)
        let grouped=Dictionary(grouping:ids.compactMap{vm.model.cards[$0]},by:{vm.model.dayFor($0)})
        ScrollView{VStack(spacing:14){
            Picker("范围",selection:$scope){ForEach(["近7天","近30天","全部"],id:\.self){Text($0)}}.pickerStyle(.segmented)
            Panel{HStack{Metric(title:"做题数",value:"\(s.total)");Metric(title:"正确率",value:s.total==0 ? "—":String(format:"%.1f%%",100*Double(s.right)/Double(s.total)),color:.green);Metric(title:"错题",value:"\(s.wrong)",color:.red)}
                Text("作答记录 \(s.seconds/60) 分钟 · 非总学习时间").font(.caption).foregroundStyle(.secondary)}
            Panel{Text("正确率趋势").font(.headline);Chart{ForEach(grouped.keys.filter{$0 != "日期未知"}.sorted(),id:\.self){day in let cs=grouped[day] ?? [];let n=cs.reduce(0){$0+Extraction.cardTotal($1)};let right=cs.reduce(0){$0+($1["right"] as? Int ?? 0)};if n>0{LineMark(x:.value("日期",day),y:.value("正确率",100*Double(right)/Double(n))).foregroundStyle(accent);PointMark(x:.value("日期",day),y:.value("正确率",100*Double(right)/Double(n))).foregroundStyle(accent)}}}.chartYScale(domain:0...100).frame(height:190)}
            Panel{let a=vm.model.advanced(ids);Text("答题速度与复习效果").font(.headline);LabeledContent("有效单题耗时样本",value:String(a.timed));LabeledContent("平均 / 中位用时",value:a.timed==0 ? "—":String(format:"%.1f / %.1f 秒",a.mean,a.median));LabeledContent("有日期的重复作答题",value:String(a.repeated));LabeledContent("首次错最近对",value:String(a.recovered));LabeledContent("首次及最近均错",value:String(a.persistent))}
            Panel{Text("知识点统计").font(.headline);ForEach(vm.model.knowledgeStats(ids).prefix(40),id:\.0){row in VStack(alignment:.leading){Text(row.0).font(.caption);Text("\(row.2)/\(row.1) 正确");ProgressView(value:Double(row.2),total:Double(max(1,row.1)))}}}
            Panel{Text("学科表现").font(.headline);ForEach(Extraction.subjects,id:\.self){subject in let part=ids.filter{vm.model.subject(vm.model.cards[$0] ?? [:])==subject};let st=vm.model.stats(part);if st.total>0{HStack{Text(subject);Spacer();Text("\(st.total)题 · "+String(format:"%.1f%%",100*Double(st.right)/Double(st.total))).font(.caption)};ProgressView(value:Double(st.right),total:Double(st.total))}}}
        }.padding()}.background(tintBackground).navigationTitle("统计分析")
    }
}
struct AIView:View{
    @ObservedObject var vm:StudyVM
    let importAI:()->Void
    @State private var scope="今天"
    @State private var mode="晚间复盘包"
    @State private var wrong=false
    @State private var from=Date()
    @State private var to=Date()
    @State private var cardID=""
    @State private var generated:Set<String>=[]
    @State private var generatedMode=""
    @State private var specialFilter="全部"
    @State private var topicFilter=""
    @State private var subjectFilter="全部"
    var ids:Set<String>{cardID.isEmpty ? vm.model.selection(scope,from:from,to:to):Set([cardID])}
    var body:some View{
        List{
            Section{VStack(alignment:.leading,spacing:8){Label("与 ChatGPT / DeepSeek 协同分析",systemImage:"sparkles").font(.headline);Text("完全离线文件交换，不调用AI接口").font(.caption)}.foregroundStyle(accent)}
            Section("导出 AI 数据包"){
                Picker("分析类型",selection:$mode){ForEach(["晨读复习包","错题精讲包","晚间复盘包","专项强化包","阶段分析包","完整学习档案"],id:\.self){Text($0)}}
                Picker("时间范围",selection:$scope){ForEach(["今天","昨天","近7天","近30天","全部","日期未知","自定义","新增及更新"],id:\.self){Text($0)}}
                if scope=="自定义"{DatePicker("开始",selection:$from,displayedComponents:.date);DatePicker("结束",selection:$to,displayedComponents:.date)}
                Picker("指定练习",selection:$cardID){Text("按时间范围").tag("");ForEach(vm.model.cards.keys.sorted(),id:\.self){id in Text(Extraction.value(vm.model.cards[id]?["name"])).tag(id)}}
                Picker("专项筛选",selection:$specialFilter){ForEach(["全部","重复错题","蒙对题目","重点收藏"],id:\.self){Text($0)}}
                Picker("学科筛选",selection:$subjectFilter){ForEach(["全部"]+Extraction.subjects,id:\.self){Text($0)}}
                TextField("知识点关键词（可选）",text:$topicFilter)
                Toggle("只导出错题",isOn:$wrong)
                LabeledContent("选择练习",value:"\(ids.count) 套")
                Button("补图并生成ChatGPT复习包"){vm.completeReview(ids:ids,range:cardID.isEmpty ? scope:"指定练习",from:from,to:to)}.disabled(vm.busy || ids.isEmpty)
                Button("仅补全所选题图"){vm.completeReview(ids:ids,range:cardID.isEmpty ? scope:"指定练习",from:from,to:to,export:false)}.disabled(vm.busy || ids.isEmpty)
                if let u=vm.reviewFile{ShareLink(item:u){Label("分享ChatGPT复习包",systemImage:"square.and.arrow.up")}}
                Text("快捷复习包保留选定试卷全部题目；专项筛选仅用于下方原有导出。").font(.caption).foregroundStyle(.secondary)
                Button("生成 JSON / MD / PDF / XLSX / CSV / ZIP"){generated=ids;generatedMode=mode;vm.makeExport(ids:ids,range:cardID.isEmpty ? scope:"指定练习",from:from,to:to,wrong:wrong,mode:mode,filter:specialFilter,topic:topicFilter,subject:subjectFilter)}.disabled(vm.busy || !vm.model.hasData)
                ForEach(vm.shareFiles.filter{!$0.lastPathComponent.contains("backup")},id:\.self){url in ShareLink(item:url){Label("分享 "+url.pathExtension.uppercased(),systemImage:"square.and.arrow.up")}}
                if !vm.preview.isEmpty{NavigationLink("导出预览"){ScrollView{Text(vm.preview).padding().textSelection(.enabled)}}}
                if (!vm.exportSnapshot.isEmpty || !vm.exportReportSnapshot.isEmpty) && !vm.shareFiles.isEmpty{Button("确认已发送完整数据，标记增量记录"){vm.mark(generated,mode:generatedMode);generated=[]}}
            }
            Section("导入 AI 分析结果"){
                Button(action:importAI){Label("选择分析 JSON",systemImage:"square.and.arrow.down")}
                Text("格式：schema=huatustudy.analysis.v1；items 数组包含 questionId、provider、analysis、reason。未知题号及重复解析自动跳过。").font(.caption)
                NavigationLink("分析历史"){List{ForEach(vm.model.annotations.keys.filter{vm.model.annotations[$0]?["ai"] != nil}.sorted(),id:\.self){id in NavigationLink{QuestionView(vm:vm,id:id)}label:{Text("题目 "+id)}}}}
            }
            Section{if vm.busy{ProgressView("正在处理文件")};Text(vm.message).font(.caption)}
        }.navigationTitle("AI协作").onChange(of:mode){_,v in if v=="晨读复习包"{scope="昨天";wrong=true}else if v=="错题精讲包"{wrong=true}else if v=="晚间复盘包"{scope="今天";wrong=false}else if v=="阶段分析包"{scope="近30天";wrong=false}else if v=="完整学习档案"{scope="全部";wrong=false}}
    }
}
struct TrashView:View{
    @ObservedObject var vm:StudyVM
    var body:some View{List{ForEach(vm.model.trash.keys.sorted(),id:\.self){id in HStack{Text(Extraction.value(vm.model.trash[id]?["name"]));Spacer();Button("恢复"){vm.recover(id)}}}}.navigationTitle("回收站")}
}
struct HistoryView:View{
    @ObservedObject var vm:StudyVM
    var body:some View{List{
        Section("导入历史"){ForEach(Array(vm.model.imports.reversed().enumerated()),id:\.offset){_,i in VStack(alignment:.leading){Text(Extraction.value(i["date"]));Text("新增练习 \(Extraction.value(i["newCards"])) · 题目 \(Extraction.value(i["newQuestions"])) · 报告 \(Extraction.value(i["newReports"]))").font(.caption)}}}
        Section("确认导出历史"){ForEach(Array(vm.model.exportsHistory.reversed().enumerated()),id:\.offset){_,i in VStack(alignment:.leading){Text(Extraction.value(i["format"]));Text(Extraction.value(i["date"])+" · \(Extraction.value(i["cards"])) 套").font(.caption)}}}
    }.navigationTitle("导入与导出历史")}
}
struct CaptureGuide:View{
    @Environment(\.dismiss) private var dismiss
    var body:some View{NavigationStack{List{Section("抓取步骤"){Text("在 Reqable 抓取本人已完成学习记录。依次打开辅导报告、练习答题卡及解析页面，逐页查看需要的题目和图片。");Text("导出包含响应正文的 HAR 并保存到文件；在本工具多选导入，按待补抓清单补齐。")};Section("隐私"){Text("不登录、不请求华图接口，不保存原始 HAR 或认证请求头。导出前检查个人内容，不公开传播。")}}.navigationTitle("使用指南").toolbar{Button("关闭"){dismiss()}}}}
}
