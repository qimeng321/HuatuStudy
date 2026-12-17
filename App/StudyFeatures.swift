import Foundation
import CryptoKit

extension Extraction {
    static func present(_ x:Any)->Bool {
        if x is NSNull{return false}
        if let s=x as? String{return !s.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty}
        if let a=x as? [Any]{return !a.isEmpty}
        if let d=x as? Obj{return !d.isEmpty}
        return true
    }
    static func equal(_ a:Any,_ b:Any)->Bool {
        guard let x=try? JSONSerialization.data(withJSONObject:a,options:[.sortedKeys,.fragmentsAllowed]),let y=try? JSONSerialization.data(withJSONObject:b,options:[.sortedKeys,.fragmentsAllowed]) else{return false}
        return x==y
    }
    static func allowedImage(_ mime:String)->Bool {let m=mime.lowercased();return ["image/png","image/jpeg","image/gif","image/webp"].contains(where:{m.hasPrefix($0)})}
    static func validImage(_ d:Data)->Bool {
        let b=[UInt8](d.prefix(12))
        return b.starts(with:[137,80,78,71,13,10,26,10]) || b.starts(with:[255,216,255]) || b.starts(with:[71,73,70,56]) || (b.count>=12 && b.starts(with:[82,73,70,70]) && Array(b[8..<12])==[87,69,66,80])
    }
    static func imageKey(_ url:String)->String {SHA256.hash(data:Data(url.replacingOccurrences(of:"&amp;",with:"&").utf8)).map{String(format:"%02x",$0)}.joined()}
    static func imageURLs(_ obj:Any)->[String] {
        if let s=obj as? String {
            let re=try! NSRegularExpression(pattern:"<img[^>]+src\\s*=\\s*[\"']([^\"']+)[\"']",options:[.caseInsensitive])
            return re.matches(in:s,range:NSRange(s.startIndex...,in:s)).compactMap{m in Range(m.range(at:1),in:s).map{String(s[$0]).replacingOccurrences(of:"&amp;",with:"&")}}
        }
        if let a=obj as? [Any]{return a.flatMap{imageURLs($0)}}
        if let d=obj as? Obj{return d.values.flatMap{imageURLs($0)}}
        return []
    }
    static func date(_ value:Any?)->Date? {
        guard let v=value else{return nil}
        if let n=Double(Self.value(v)),n>946684800 {
            let seconds=n>100_000_000_000 ? n/1000:n
            if seconds<4102444800{return Date(timeIntervalSince1970:seconds)}
        }
        let s=Self.value(v)
        if let d=ISO8601DateFormatter().date(from:s){return d}
        let f=DateFormatter();f.locale=Locale(identifier:"en_US_POSIX");f.timeZone=TimeZone(identifier:"Asia/Shanghai")
        for format in ["yyyy-MM-dd HH:mm:ss","yyyy-MM-dd","yyyyMMddHHmmss"]{f.dateFormat=format;if let d=f.date(from:s){return d}}
        return nil
    }
    static var calendar:Calendar {var c=Calendar(identifier:.gregorian);c.timeZone=TimeZone(identifier:"Asia/Shanghai")!;return c}
    static func day(_ d:Date)->String {let f=DateFormatter();f.locale=Locale(identifier:"en_US_POSIX");f.timeZone=TimeZone(identifier:"Asia/Shanghai");f.dateFormat="yyyy-MM-dd";return f.string(from:d)}
    func dayFor(_ c:Obj)->String {Self.date(c["createTime"]).map{Self.day($0)} ?? "日期未知"}
    static let subjects=["政治理论","常识判断","言语理解","判断推理","数量关系","资料分析","未分类"]
    func subject(_ c:Obj)->String {
        let s=Self.value(c["name"])+" "+Self.value(c["points"])
        let map=[("政治","政治理论"),("常识","常识判断"),("言语","言语理解"),("判断","判断推理"),("图形","判断推理"),("类比","判断推理"),("定义","判断推理"),("数量","数量关系"),("资料","资料分析")]
        return map.first{ s.contains($0.0) }?.1 ?? "未分类"
    }
    func selection(_ scope:String,from:Date=Date(),to:Date=Date())->Set<String> {
        let cal=Self.calendar;let now=Date()
        return Set(cards.compactMap{ id,c in
            if scope=="全部"{return id}
            if scope=="新增及更新"{return (exportedRevisions[id] ?? -1)<(revisions[id] ?? 0) ? id:nil}
            guard let d=Self.date(c["createTime"]) else{return scope=="日期未知" ? id:nil}
            let day=cal.startOfDay(for:d)
            switch scope {
            case "今天":return cal.isDate(d,inSameDayAs:now) ? id:nil
            case "昨天":return cal.isDateInYesterday(d) ? id:nil
            case "近7天","近30天":
                let start=cal.date(byAdding:.day,value:scope=="近7天" ? -6:-29,to:cal.startOfDay(for:now))!
                return day>=start && day<=cal.startOfDay(for:now) ? id:nil
            case "自定义":return day>=cal.startOfDay(for:from) && day<=cal.startOfDay(for:to) ? id:nil
            default:return nil
            }
        })
    }
    func stats(_ ids:Set<String>)->(total:Int,right:Int,wrong:Int,other:Int,seconds:Int) {
        var t=0,r=0,w=0,s=0
        for id in ids {guard let c=cards[id] else{continue};let n=(c["questions"] as? [String] ?? []).count;t+=n;r+=c["right"] as? Int ?? 0;w+=c["wrong"] as? Int ?? 0;s+=c["expendTime"] as? Int ?? 0}
        return (t,r,w,max(0,t-r-w),s)
    }
    func wrongs()->[String:Int] {
        var out:[String:Int]=[:]
        for c in cards.values {for (i,id) in (c["questions"] as? [String] ?? []).enumerated(){if Self.at(c["corrects"],i) as? Int==2{out[id,default:0]+=1}}}
        return out
    }
    func quality(_ ids:Set<String>)->[String:Int] {
        var q=["题目详情缺失":0,"题干缺失":0,"选项缺失":0,"答案缺失":0,"解析缺失":0,"图片缺失":0,"错题详情缺失":0,"判分缺失":0]
        var missingImages=Set<String>()
        for id in ids {guard let c=cards[id] else{continue}
            let standards=Set((c["standardAnswers"] as? [Obj] ?? []).compactMap{Self.present($0["answerList"] ?? NSNull()) ? Self.id($0["questionId"]):nil})
            for (i,k) in (c["questions"] as? [String] ?? []).enumerated(){
                if Self.at(c["corrects"],i)==nil{q["判分缺失",default:0]+=1}
                guard let item=questions[k] else{q["题目详情缺失",default:0]+=1;if Self.at(c["corrects"],i) as? Int==2{q["错题详情缺失",default:0]+=1};if !standards.contains(k){q["答案缺失",default:0]+=1};continue}
                if !Self.present(item["stem"] ?? NSNull()){q["题干缺失",default:0]+=1}
                if !Self.present(item["choices"] ?? NSNull()){q["选项缺失",default:0]+=1}
                if !Self.present(item["analysis"] ?? NSNull()){q["解析缺失",default:0]+=1}
                if !standards.contains(k) && !Self.present(item["answerList"] ?? item["answer"] ?? NSNull()){q["答案缺失",default:0]+=1}
                for u in Self.imageURLs(item){let key=Self.imageKey(u);if images[key]==nil{missingImages.insert(key)}}
            }
        }
        q["图片缺失"]=missingImages.count;return q
    }
    mutating func annotate(_ id:String, _ key:String,_ value:Any){var a=annotations[id] ?? [:];a[key]=value;annotations[id]=a;sequence+=1;for (cid,c) in cards where (c["questions"] as? [String] ?? []).contains(id){revisions[cid]=sequence}}
    mutating func importAI(_ data:Data) throws ->Int {
        guard let obj=try JSONSerialization.jsonObject(with:data) as? Obj,obj["schema"] as? String=="huatustudy.analysis.v1",let rows=obj["items"] as? [Obj],rows.count<=10000 else{throw Failure.invalid}
        var count=0
        let known=Set(cards.values.flatMap{$0["questions"] as? [String] ?? []}).union(questions.keys)
        for row in rows {
            guard let id=Self.id(row["questionId"]),known.contains(id),let analysis=row["analysis"] as? String,!analysis.isEmpty,analysis.count<=20000 else{continue}
            let provider=(row["provider"] as? String)=="DeepSeek" ? "DeepSeek":"ChatGPT"
            var a=annotations[id] ?? [:];var history=a["ai"] as? [Obj] ?? []
            let item:Obj=["provider":provider,"analysis":analysis,"reason":String((row["reason"] as? String ?? "").prefix(2000))]
            if !history.contains(where:{Self.equal($0,item)}){history.append(item);annotate(id,"ai",history);count+=1}
        }
        return count
    }
    mutating func markExported(_ ids:Set<String>,format:String){for id in ids{exportedRevisions[id]=revisions[id] ?? 0};exportsHistory.append(["date":ISO8601DateFormatter().string(from:Date()),"format":format,"cards":ids.count])}
    func scoped(_ ids:Set<String>,range:String,from:Date,to:Date)->Extraction {
        var copy=self;copy.cards=cards.filter{ids.contains($0.key)}
        if range != "全部" {
            let days=Set(copy.cards.values.map{dayFor($0)})
            let cal=Self.calendar
            func matches(_ d:Date)->Bool {
                let day=cal.startOfDay(for:d),today=cal.startOfDay(for:Date())
                switch range {
                case "今天":return day==today
                case "昨天":return cal.isDateInYesterday(d)
                case "近7天","近30天":return day >= cal.date(byAdding:.day,value:range=="近7天" ? -6:-29,to:today)! && day<=today
                case "自定义":return day>=cal.startOfDay(for:from) && day<=cal.startOfDay(for:to)
                default:return days.contains(Self.day(d))
                }
            }
            copy.reports=reports.filter{key,r in guard let d=Self.date(r["pushTimeStamp"] ?? r["pushTime"] ?? history[key]?["pushTimeStamp"] ?? history[key]?["pushTime"]) else{return false};return matches(d)}
            copy.history=history.filter{_,r in guard let d=Self.date(r["pushTimeStamp"] ?? r["pushTime"]) else{return false};return matches(d)}
        }
        return copy
    }
}
