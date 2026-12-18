import SwiftUI

struct ReviewScope:Equatable{
    var mode="单日"
    var start:String
    var end:String
    var label:String{mode=="全部" ? "全部日期":mode=="日期未知" ? "日期未知":mode=="日期范围" ? min(start,end)+" 至 "+max(start,end):start}
    var range:String{mode=="全部" ? "全部":mode=="日期未知" ? "日期未知":"自定义"}
    var from:Date{Extraction.date(min(start,end)) ?? Date()}
    var to:Date{Extraction.date(mode=="日期范围" ? max(start,end):start) ?? Date()}
    func includes(_ day:String)->Bool{
        switch mode{case "全部":return true;case "日期未知":return day=="日期未知";case "日期范围":return day != "日期未知" && day>=min(start,end) && day<=max(start,end);default:return day==start}
    }
}
struct ReviewCalendar:View{
    let days:Set<String>
    let onApply:(ReviewScope)->Void
    @Environment(\.dismiss) private var dismiss
    @State private var selection:ReviewScope
    @State private var month:Date
    @State private var awaitingEnd=false
    let cal=Extraction.calendar
    init(days:Set<String>,selection:ReviewScope,onApply:@escaping(ReviewScope)->Void){
        self.days=days;self.onApply=onApply;_selection=State(initialValue:selection);_month=State(initialValue:Extraction.date(selection.start) ?? Date())
    }
    var first:Date{cal.dateInterval(of:.month,for:month)?.start ?? month}
    var offset:Int{(cal.component(.weekday,from:first)+5)%7}
    var count:Int{cal.range(of:.day,in:.month,for:month)?.count ?? 30}
    var today:String{Extraction.day(Date())}
    var body:some View{
        VStack(spacing:14){
            Capsule().fill(Color.secondary.opacity(0.35)).frame(width:34,height:4).padding(.top,8)
            HStack{Text("选择学习日期").font(.title2.bold());Spacer();Button("关闭"){dismiss()}}
            Picker("范围",selection:$selection.mode){Text("单日").tag("单日");Text("日期范围").tag("日期范围");Text("全部").tag("全部")}.pickerStyle(.segmented)
                .onChange(of:selection.mode){_,_ in awaitingEnd=false;selection.end=selection.start}
            if selection.mode=="单日" || selection.mode=="日期范围"{
                HStack{
                    Button{shift(-1)}label:{Image(systemName:"chevron.left").frame(width:40,height:36)}
                    Spacer();Text("\(cal.component(.year,from:month))年\(cal.component(.month,from:month))月").font(.headline);Spacer()
                    Button{shift(1)}label:{Image(systemName:"chevron.right").frame(width:40,height:36)}
                }
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:3),count:7),spacing:4){
                    ForEach(["一","二","三","四","五","六","日"],id:\.self){Text($0).font(.caption).foregroundStyle(.secondary)}
                    ForEach(0..<offset,id:\.self){_ in Color.clear.frame(height:37)}
                    ForEach(1...count,id:\.self){d in
                        let date=cal.date(byAdding:.day,value:d-1,to:first) ?? first
                        let key=Extraction.day(date)
                        let endpoint=key==selection.start || (selection.mode=="日期范围" && key==selection.end)
                        let inside=selection.includes(key)
                        Button{choose(key)}label:{
                            VStack(spacing:3){Text(String(d)).font(.system(size:15,weight:endpoint ? .bold:.medium));Circle().fill(days.contains(key) ? (endpoint ? Color.white:accent):Color.clear).frame(width:4,height:4)}
                                .foregroundStyle(endpoint ? Color.white:days.contains(key) ? Color.primary:Color.secondary)
                                .frame(maxWidth:.infinity,minHeight:37).background(endpoint ? accent:inside ? accent.opacity(0.12):Color.clear,in:RoundedRectangle(cornerRadius:9))
                        }.buttonStyle(.plain).accessibilityLabel(key+(days.contains(key) ? "，有记录":"，无记录"))
                    }
                }
                HStack{Circle().fill(accent).frame(width:5,height:5);Text("有学习记录").font(.caption);Spacer();if selection.mode=="日期范围"{Text(awaitingEnd ? "请选择结束日期":"请选择起始日期").font(.caption)}}
                HStack{Button("今天"){jump(today)};Spacer();Button("最近学习日"){jump(days.filter{$0 != "日期未知"}.sorted().last ?? today)}}.font(.subheadline)
            }else{Text(selection.mode=="全部" ? "导出全部已导入的学习记录":"仅选择未取得作答日期的记录").font(.subheadline).foregroundStyle(.secondary).padding()}
            if days.contains("日期未知"){Button("选择日期未知的记录"){selection.mode="日期未知"}.font(.caption)}
            Text(selection.label).font(.caption).foregroundStyle(.secondary)
            Button{onApply(selection);dismiss()}label:{Text("确定").font(.headline).frame(maxWidth:.infinity).padding(.vertical,8)}.buttonStyle(.borderedProminent)
            Spacer(minLength:0)
        }.padding(20).presentationDetents([.large]).presentationDragIndicator(.hidden)
    }
    func shift(_ n:Int){month=cal.date(byAdding:.month,value:n,to:first) ?? month}
    func jump(_ day:String){selection.mode="单日";selection.start=day;selection.end=day;awaitingEnd=false;month=Extraction.date(day) ?? Date()}
    func choose(_ key:String){if selection.mode=="日期范围" && awaitingEnd{selection.end=key;awaitingEnd=false}else{selection.start=key;selection.end=key;awaitingEnd=selection.mode=="日期范围"}}
}
