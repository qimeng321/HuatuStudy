import SwiftUI

// A single daily workflow, with advanced tools behind Settings.
struct SimpleHome:View{
    @ObservedObject var vm:StudyVM
    let pick:()->Void
    @State private var chosen=""
    var days:[String]{Set(vm.model.cards.values.map{vm.model.dayFor($0)}).filter{$0 != "日期未知"}.sorted(by:>)}
    var today:String{Extraction.day(Date())}
    var day:String{if !chosen.isEmpty{return chosen};return days.contains(today) ? today:days.first ?? (vm.model.cards.isEmpty ? today:"日期未知")}
    var ids:Set<String>{Set(vm.model.cards.compactMap{key,c in day=="全部" || vm.model.dayFor(c)==day ? key:nil})}
    var scope:String{day=="全部" ? "全部":day=="日期未知" ? "日期未知":"自定义"}
    var selectedDate:Date{Extraction.date(day) ?? Date()}
    var stats:(total:Int,right:Int,wrong:Int,other:Int,seconds:Int){vm.model.stats(ids)}
    var matched:Int{ids.reduce(0){sum,key in sum+(vm.model.cards[key]?["questions"] as? [String] ?? []).filter{vm.model.questions[$0] != nil}.count}}
    var refs:[ImageCompletion.Reference]{ImageCompletion.references(vm.model,ids:ids)}
    var cached:Int{refs.filter{vm.model.imageBase64($0.key) != nil}.count}
    var options:[String]{[today]+days.filter{$0 != today}+(vm.model.cards.values.contains{vm.model.dayFor($0)=="日期未知"} ? ["日期未知"]:[])+["全部"]}
    var body:some View{
        ScrollView{
            VStack(alignment:.leading,spacing:20){
                HStack(alignment:.center){
                    VStack(alignment:.leading,spacing:4){Text("学情助手").font(.largeTitle.bold());Text("试题抓包 · 一键复习").font(.subheadline).foregroundStyle(.secondary)}
                    Spacer()
                    Text("B13").font(.caption2.monospaced()).foregroundStyle(.secondary)
                }
                VStack(alignment:.leading,spacing:18){
                    HStack{
                        Text("学习记录").font(.headline)
                        Spacer()
                        Menu{
                            ForEach(options,id:\.self){d in Button(d==today ? "今天 · "+d:d){chosen=d;vm.reviewFile=nil;vm.imageFailures=[:]}}
                        }label:{HStack(spacing:6){Image(systemName:"calendar");Text(day==today ? "今天":day);Image(systemName:"chevron.down").font(.caption2)}.font(.subheadline.bold()).padding(9).background(.white.opacity(0.15),in:Capsule())}.disabled(vm.busy)
                    }
                    HStack{
                        number("题量",String(stats.total))
                        number("错题",String(stats.wrong))
                        number("正确率",stats.total==0 ? "—":String(format:"%.0f%%",100*Double(stats.right)/Double(stats.total)))
                    }
                    Text("\(ids.count) 套练习 · \(day=="全部" ? "全部日期":day)").font(.caption).foregroundStyle(.white.opacity(0.78))
                }.padding(22).foregroundStyle(.white).background(LinearGradient(colors:[Color(red:0.31,green:0.25,blue:0.70),Color(red:0.49,green:0.39,blue:0.88)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:24)).shadow(color:accent.opacity(0.16),radius:12,y:6)
                Button(action:pick){
                    HStack(spacing:14){Image(systemName:"tray.and.arrow.down.fill").font(.title2).foregroundStyle(accent).frame(width:46,height:46).background(accent.opacity(0.10),in:RoundedRectangle(cornerRadius:14));VStack(alignment:.leading,spacing:4){Text("导入学习记录").font(.headline).foregroundStyle(.primary);Text("选择 Reqable 的 HAR 或 ZIP 文件").font(.caption).foregroundStyle(.secondary)};Spacer();Image(systemName:"chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)}.padding(15).background(Color(uiColor:.secondarySystemGroupedBackground),in:RoundedRectangle(cornerRadius:19))
                }.buttonStyle(.plain).disabled(vm.busy)
                Panel{
                    HStack{Label("复习包",systemImage:"sparkles").font(.headline);Spacer();Text(matched<stats.total ? "有待补抓":stats.total==0 ? "暂无记录":"题目已匹配").font(.caption).foregroundStyle(matched<stats.total ? .orange:.secondary)}
                    coverage("题目详情",matched,stats.total)
                    coverage("已知题图",cached,refs.count)
                    if stats.total>matched{Text("还有 \(stats.total-matched) 道题缺详情。图片数量仅统计已取得的题目。").font(.caption).foregroundStyle(.orange)}
                    if !vm.imageFailures.isEmpty{
                        DisclosureGroup("\(vm.imageFailures.count) 张图片未补全"){
                            ForEach(Array(Set(vm.imageFailures.values)).sorted(),id:\.self){reason in
                                LabeledContent(reason,value:String(vm.imageFailures.values.filter{$0==reason}.count)).font(.caption)
                            }
                        }.font(.caption).foregroundStyle(.orange)
                    }
                    if let u=vm.reviewFile{
                        ShareLink(item:u){Label("分享给 ChatGPT",systemImage:"square.and.arrow.up").font(.headline).frame(maxWidth:.infinity).padding(.vertical,9)}.buttonStyle(.borderedProminent)
                        Button("重新补图并生成"){generate()}.font(.subheadline).frame(maxWidth:.infinity).disabled(vm.busy)
                    }else{
                        Button(action:generate){Label("补图并生成复习包",systemImage:"sparkles").font(.headline).frame(maxWidth:.infinity).padding(.vertical,9)}.buttonStyle(.borderedProminent).disabled(vm.busy || ids.isEmpty)
                    }
                    if vm.busy{ProgressView(value:vm.progress);if ["图片补全","导入"].contains(vm.operation){Button("取消",role:.cancel){vm.cancel()}.font(.caption)}}
                    if !vm.message.isEmpty{Text(vm.message).font(.caption).foregroundStyle(.secondary)}
                    if vm.storageFailed{Text("本地存储异常，原数据已保护，请勿卸载。").font(.caption).foregroundStyle(.orange)}
                    if matched<stats.total{Text("在华图打开缺失试卷的解析页面，再导入抓包。").font(.caption).foregroundStyle(.secondary)}
                }
                HStack{
                    Text("学习日期可在上方切换").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    if vm.undo != nil{Button("撤销导入"){vm.undoImport();vm.reviewFile=nil}.font(.subheadline).disabled(vm.busy)}
                }.padding(.horizontal,4)
            }.padding(20).frame(maxWidth:560).frame(maxWidth:.infinity)
        }.background(tintBackground).toolbar(.hidden,for:.navigationBar)
        .onChange(of:vm.model.sequence){_,_ in if vm.operation != "图片补全" && vm.operation != "复习包"{chosen="";vm.reviewFile=nil}}
    }
    func generate(){vm.completeReview(ids:ids,range:scope,from:selectedDate,to:selectedDate)}
    func number(_ label:String,_ value:String)->some View{VStack(alignment:.leading,spacing:6){Text(value).font(.system(size:32,weight:.semibold,design:.rounded)).monospacedDigit();Text(label).font(.caption).foregroundStyle(.white.opacity(0.8))}.frame(maxWidth:.infinity,alignment:.leading)}
    func coverage(_ title:String,_ count:Int,_ total:Int)->some View{VStack(spacing:5){HStack{Text(title).font(.subheadline);Spacer();Text(total==0 ? "—": "\(count)/\(total)").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)};ProgressView(value:Double(count),total:Double(max(1,total))).tint(count==total && total>0 ? .green:accent)}}
}
