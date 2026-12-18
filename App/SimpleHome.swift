import SwiftUI

struct SimpleHome:View{
    @ObservedObject var vm:StudyVM
    let pick:()->Void
    @State private var chosen:ReviewScope?
    @State private var provider:AIProvider = .chatGPT
    @State private var calendar=false
    @State private var configuring=false
    @State private var reviewing=false
    @State private var historyOpen=false
    @State private var pendingAI=false
    @State private var configurationRevision=0
    var days:Set<String>{Set(vm.model.cards.values.map{vm.model.dayFor($0)})}
    var today:String{Extraction.day(Date())}
    var scope:ReviewScope{
        if let chosen=chosen{return chosen}
        let d=days.contains(today) ? today:days.filter{$0 != "日期未知"}.sorted().last ?? today
        return ReviewScope(mode:days==["日期未知"] ? "日期未知":"单日",start:d,end:d)
    }
    var ids:Set<String>{Set(vm.model.cards.compactMap{key,c in scope.includes(vm.model.dayFor(c)) ? key:nil})}
    var stats:(total:Int,right:Int,wrong:Int,other:Int,seconds:Int){vm.model.stats(ids)}
    var matched:Int{ids.reduce(0){sum,key in sum+(vm.model.cards[key]?["questions"] as? [String] ?? []).filter{vm.model.questions[$0] != nil}.count}}
    var refs:[ImageCompletion.Reference]{ImageCompletion.references(vm.model,ids:ids)}
    var cached:Int{refs.filter{vm.model.imageBase64($0.key) != nil}.count}
    var profile:AIProfile{_ = configurationRevision;return AIProfile.load(provider)}
    var configured:Bool{!profile.model.isEmpty && !AIKeychain.load(provider).isEmpty}
    var summaryTitle:String{"\(scope.label) · \(ids.count) 套 · \(stats.total) 题 · 错 \(stats.wrong)"}
    var summary:String{
        let a=vm.model.analytics(ids)
        let clean=Extraction.redactExport(a)
        let s=(try? JSONSerialization.data(withJSONObject:clean,options:[.sortedKeys])).flatMap{String(data:$0,encoding:.utf8)} ?? ""
        return "学习日期 \(scope.label)；\(ids.count) 套练习，\(stats.total) 题，正确 \(stats.right)，错误 \(stats.wrong)，其他或未答 \(stats.other)。\n统计：\(String(s.prefix(20000)))"
    }
    var body:some View{
        ScrollView{
            VStack(alignment:.leading,spacing:15){
                HStack{
                    VStack(alignment:.leading,spacing:4){Text("学情助手").font(.system(size:30,weight:.bold));Text("专注学习，告别重复整理。").font(.caption).foregroundStyle(.secondary)}
                    Spacer()
                    Button{historyOpen=true}label:{Image(systemName:"clock.arrow.circlepath").font(.title2).foregroundStyle(accent).frame(width:44,height:44).background(accent.opacity(0.11),in:RoundedRectangle(cornerRadius:15))}.accessibilityLabel("AI历史记录")
                }
                VStack(alignment:.leading,spacing:12){
                    HStack{
                        VStack(alignment:.leading,spacing:3){Text("学习日期").font(.caption).foregroundStyle(.secondary);Text(scope.label).font(.headline).lineLimit(1).minimumScaleFactor(0.7)}
                        Spacer()
                        Button{calendar=true}label:{Image(systemName:"calendar").font(.title3).frame(width:42,height:42).background(accent.opacity(0.13),in:RoundedRectangle(cornerRadius:13))}.disabled(vm.busy).accessibilityLabel("选择学习日期")
                    }
                    HStack{number("总题量",String(stats.total));number("错题",String(stats.wrong));number("作答正确率",stats.right+stats.wrong==0 ? "—":String(format:"%.0f%%",100*Double(stats.right)/Double(stats.right+stats.wrong)))}
                    GeometryReader{g in HStack(spacing:0){Color.green.opacity(0.65).frame(width:g.size.width*CGFloat(stats.right)/CGFloat(max(1,stats.total)));Color.red.opacity(0.60).frame(width:g.size.width*CGFloat(stats.wrong)/CGFloat(max(1,stats.total)));Color.secondary.opacity(0.20)}}.frame(height:6).clipShape(Capsule())
                    HStack{Text("正确 \(stats.right)").foregroundStyle(.green);Spacer();Text("错误 \(stats.wrong)").foregroundStyle(.red);Spacer();Text("未答/其他 \(stats.other)").foregroundStyle(.secondary)}.font(.caption2)
                }.padding(17).background(accent.opacity(0.10),in:RoundedRectangle(cornerRadius:23))
                Button(action:pick){
                    HStack(spacing:12){Image(systemName:"tray.and.arrow.down.fill").font(.title3).foregroundStyle(accent).frame(width:42,height:42).background(accent.opacity(0.10),in:RoundedRectangle(cornerRadius:13));VStack(alignment:.leading,spacing:3){Text("导入学习记录").font(.headline).foregroundStyle(.primary);Text("HAR / ZIP · 自动识别与保存").font(.caption).foregroundStyle(.secondary)};Spacer();Image(systemName:"chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)}.padding(13).background(Color(uiColor:.secondarySystemGroupedBackground),in:RoundedRectangle(cornerRadius:18))
                }.buttonStyle(.plain).disabled(vm.busy)
                Panel{
                    HStack{Text("复习准备").font(.headline);Spacer();Text(ids.isEmpty ? "暂无记录":matched<stats.total || cached<refs.count ? "待补全":"已匹配").font(.caption).foregroundStyle(matched<stats.total || cached<refs.count ? Color.orange:Color.secondary)}
                    coverage("题目详情",matched,stats.total,"doc.text")
                    coverage("已知题图",cached,refs.count,"photo.on.rectangle")
                    if matched<stats.total{Text("还有 \(stats.total-matched) 道题待补抓，题图仅统计已取得详情。").font(.caption).foregroundStyle(.orange)}
                    if !vm.imageFailures.isEmpty{
                        DisclosureGroup("\(vm.imageFailures.count) 张题图未补全"){ForEach(Array(Set(vm.imageFailures.values)).sorted(),id:\.self){reason in LabeledContent(reason,value:String(vm.imageFailures.values.filter{$0==reason}.count)).font(.caption)}}.font(.caption).foregroundStyle(.orange)
                    }
                    Divider()
                    Picker("复习方式",selection:$provider){ForEach(AIProvider.allCases){p in Text(p.rawValue).tag(p)}}.pickerStyle(.segmented).disabled(vm.busy)
                    if provider != .chatGPT{
                        HStack{Text(configured ? profile.model:"尚未配置接口").font(.caption).lineLimit(1).foregroundStyle(.secondary);Spacer();Button("配置"){configuring=true}.font(.caption).disabled(vm.busy)}
                    }
                    if vm.busy{
                        ProgressView(value:vm.progress)
                        Text(vm.message).font(.caption).foregroundStyle(.secondary)
                        if ["图片补全","导入"].contains(vm.operation){Button("取消",role:.cancel){pendingAI=false;vm.cancel()}.font(.caption)}
                    }else if provider == .chatGPT,let u=vm.reviewFile{
                        ShareLink(item:u){Label("分享给 ChatGPT",systemImage:"square.and.arrow.up").font(.headline).frame(maxWidth:.infinity).padding(.vertical,7)}.buttonStyle(.borderedProminent)
                        Button("重新补图并生成"){generate()}.font(.caption).frame(maxWidth:.infinity)
                    }else{
                        Button{if provider == .chatGPT{generate()}else if !configured{configuring=true}else{pendingAI=true;vm.completeReview(ids:ids,range:scope.range,from:scope.from,to:scope.to,export:false)}}label:{
                            Label(provider == .chatGPT ? "补图并生成复习包":configured ? "补图并开始复习":"配置 "+provider.rawValue,systemImage:"sparkles").font(.headline).frame(maxWidth:.infinity).padding(.vertical,7)
                        }.buttonStyle(.borderedProminent).disabled((ids.isEmpty && (provider == .chatGPT || configured)) || vm.storageFailed)
                    }
                    if !vm.busy && !vm.message.isEmpty && vm.reviewFile==nil{Text(vm.message).font(.caption2).foregroundStyle(.secondary)}
                    if vm.storageFailed{Text("本地存储异常，原数据已保护，请勿卸载。").font(.caption).foregroundStyle(.orange)}
                }
                HStack{Text("V1.0.0 · B15").font(.caption2).foregroundStyle(.secondary);Spacer();if vm.undo != nil{Button("撤销导入"){vm.undoImport();vm.reviewFile=nil;chosen=nil}.font(.caption).disabled(vm.busy)}}
            }.padding(18).frame(maxWidth:560).frame(maxWidth:.infinity)
        }.background(tintBackground)
        .sheet(isPresented:$calendar){ReviewCalendar(days:days,selection:scope){s in chosen=s;vm.reviewFile=nil;vm.imageFailures=[:]}}
        .sheet(isPresented:$configuring){AIConfigSheet(provider:provider){configurationRevision+=1}}
        .fullScreenCover(isPresented:$reviewing){AIReviewSheet(provider:provider,profile:profile,questions:AIQuestion.rows(vm.model,ids:ids),summary:summary,summaryTitle:summaryTitle,scopeID:AIHistoryStore.identity(ids.sorted()),dateLabel:scope.label)}
        .sheet(isPresented:$historyOpen){AIHistoryBrowser(onSelect:nil)}
        .onChange(of:vm.busy){_,busy in if !busy && pendingAI{pendingAI=false;if vm.progress==1 && vm.error.isEmpty{reviewing=true}}}
        .onChange(of:vm.model.sequence){_,_ in if vm.operation != "图片补全" && vm.operation != "复习包"{chosen=nil;vm.reviewFile=nil}}
    }
    func generate(){vm.completeReview(ids:ids,range:scope.range,from:scope.from,to:scope.to)}
    func number(_ label:String,_ value:String)->some View{VStack(alignment:.leading,spacing:4){Text(value).font(.system(size:28,weight:.semibold,design:.rounded)).monospacedDigit();Text(label).font(.caption2).foregroundStyle(.secondary)}.frame(maxWidth:.infinity,alignment:.leading)}
    func coverage(_ title:String,_ count:Int,_ total:Int,_ icon:String)->some View{
        HStack(spacing:9){
            Image(systemName:icon).foregroundStyle(accent).frame(width:32,height:32).background(accent.opacity(0.08),in:RoundedRectangle(cornerRadius:9))
            VStack(spacing:4){HStack{Text(title).font(.subheadline);Spacer();Text(total==0 ? "—":"\(count)/\(total)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)};ProgressView(value:Double(count),total:Double(max(1,total))).tint(count==total && total>0 ? .green:accent)}
        }
    }
}
