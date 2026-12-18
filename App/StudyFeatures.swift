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
        if let subject=c["subject"] as? String,Self.subjects.contains(subject){return subject}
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
        for id in ids {guard let c=cards[id] else{continue};let n=Self.cardTotal(c);t+=n;r+=c["right"] as? Int ?? 0;w+=c["wrong"] as? Int ?? 0;s+=c["expendTime"] as? Int ?? 0}
        return (t,r,w,max(0,t-r-w),s)
    }
    func wrongs()->[String:Int] {
        var out:[String:Int]=[:]
        for c in cards.values {for (i,id) in (c["questions"] as? [String] ?? []).enumerated(){if Self.at(c["corrects"],i) as? Int==2{out[id,default:0]+=1}}}
        return out
    }
    func quality(_ ids:Set<String>)->[String:Int] {
        var q=["仅汇总题量（无逐题记录）":0,"答题卡计数不一致":0,"判分与答案疑似冲突":0,"知识点缺失":0,"题目详情缺失":0,"题干缺失":0,"选项缺失":0,"答案缺失":0,"解析缺失":0,"图片缺失":0,"错题详情缺失":0,"判分缺失":0]
        var missingImages=Set<String>()
        for id in ids {guard let c=cards[id] else{continue}
            if c["summaryOnly"] as? Bool==true{q["仅汇总题量（无逐题记录）",default:0]+=Self.cardTotal(c);continue}
            let ids=c["questions"] as? [String] ?? [];if let r=c["right"] as? Int,let w=c["wrong"] as? Int,let u=c["unanswered"] as? Int,r+w+u != ids.count{q["答题卡计数不一致",default:0]+=1}
            let standards=Set((c["standardAnswers"] as? [Obj] ?? []).compactMap{Self.present($0["answerList"] ?? $0["answers"] ?? NSNull()) ? Self.id($0["questionId"]):nil})
            for (i,k) in (c["questions"] as? [String] ?? []).enumerated(){
                if Self.at(c["corrects"],i)==nil{q["判分缺失",default:0]+=1}
                guard let item=questions[k] else{q["题目详情缺失",default:0]+=1;if Self.at(c["corrects"],i) as? Int==2{q["错题详情缺失",default:0]+=1};if !standards.contains(k){q["答案缺失",default:0]+=1};continue}
                if !Self.present(item["stem"] ?? NSNull()){q["题干缺失",default:0]+=1}
                if item["answers"] == nil && !Self.present(item["choices"] ?? NSNull()){q["选项缺失",default:0]+=1}
                if !Self.present(item["analysis"] ?? NSNull()){q["解析缺失",default:0]+=1}
                if !Self.present(item["pointsName"] ?? NSNull()){q["知识点缺失",default:0]+=1}
                let standard=(c["standardAnswers"] as? [Obj] ?? []).first{Self.id($0["questionId"])==k}?["answerList"] ?? item["answerList"] ?? item["answer"]
                if let mine=Self.answerCode(Self.at(c["answers"],i)),let expected=Self.answerCode(standard),let status=Self.at(c["corrects"],i) as? Int,((status==1 && mine != expected)||(status==2 && mine==expected)){q["判分与答案疑似冲突",default:0]+=1}
                if !standards.contains(k) && !Self.present(item["answerList"] ?? item["answers"] ?? item["answer"] ?? NSNull()){q["答案缺失",default:0]+=1}
                for u in Self.imageURLs(item){let key=Self.imageKey(u);if imageBase64(key)==nil{missingImages.insert(key)}}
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
        for row in (obj["reportItems"] as? [Obj] ?? []).prefix(1000){
            guard let id=Self.id(row["reportId"]),reports[id] != nil || history[id] != nil,let text=row["analysis"] as? String,!text.isEmpty,text.count<=30000 else{continue}
            let provider=(row["provider"] as? String)=="DeepSeek" ? "DeepSeek":"ChatGPT"
            var record=reportAnnotations[id] ?? [:];var ai=record["ai"] as? [Obj] ?? []
            let item:Obj=["provider":provider,"analysis":text]
            if !ai.contains(where:{Self.equal($0,item)}){ai.append(item);record["ai"]=ai;reportAnnotations[id]=record;sequence+=1;reportRevisions[id]=sequence;count+=1}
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
            copy.reports=reports.filter{key,r in if range=="新增及更新"{return (exportedReportRevisions[key] ?? -1)<(reportRevisions[key] ?? 0)};guard let d=Self.date(r["pushTimeStamp"] ?? r["pushTime"] ?? history[key]?["pushTimeStamp"] ?? history[key]?["pushTime"]) else{return false};return matches(d)}
            copy.history=history.filter{key,r in if range=="新增及更新"{return copy.reports[key] != nil};guard let d=Self.date(r["pushTimeStamp"] ?? r["pushTime"]) else{return false};return matches(d)}
        }
        return copy
    }
}

extension Extraction {
    static func imageHost(_ host:String?)->Bool{guard let h=host?.lowercased() else{return false};return h=="huatu.com" || h.hasSuffix(".huatu.com") || h=="pandora-pro.oss-cn-beijing.aliyuncs.com" || h=="1320314099.vod-qcloud.com"}
    mutating func storeImage(key:String,raw:String,bytes:Data){
        let blob="blob:"+SHA256.hash(data:bytes).map{String(format:"%02x",$0)}.joined()
        if imageBase64(key)==raw{return}
        images[blob]=raw;images[key]="@"+blob
        for (id,c) in cards where (c["questions"] as? [String] ?? []).contains(where:{q in Self.imageURLs(questions[q] ?? [:]).contains(where:{Self.imageKey($0)==key})}){revisions[id]=sequence}
    }
    var imageCount:Int{images.keys.filter{!$0.hasPrefix("blob:")}.count}
    func imageBase64(_ key:String)->String? {
        guard let raw=images[key] else{return nil}
        if raw.hasPrefix("@"){let target=String(raw.dropFirst());guard let v=images[target],!v.hasPrefix("@") else{return nil};return v}
        return raw
    }
    func resolvedImages(_ keys:Set<String>)->[String:String]{var out=[String:String]();for k in keys{out[k]=imageBase64(k)};return out}
    mutating func pruneImages()->Int{
        let used=Set(questions.values.flatMap{Self.imageURLs($0).map{Self.imageKey($0)}})
        let old=imageCount;let kept=resolvedImages(used);images=[:]
        for (key,raw) in kept{if let bytes=Data(base64Encoded:raw),Self.validImage(bytes){storeImage(key:key,raw:raw,bytes:bytes)}}
        return max(0,old-imageCount)
    }
    static func answerCode(_ v:Any?)->String?{
        guard let v=v else{return nil}
        let list=(v as? [Any]) ?? [v]
        var out=[String]()
        for x in list{
            let s=Self.value(x).trimmingCharacters(in:.whitespacesAndNewlines).uppercased()
            if ["A","B","C","D","E"].contains(s){out.append(s)}
            else if let n=Int(s),(1...5).contains(n){out.append(String(UnicodeScalar(64+n)!))}
            else{return nil}
        }
        return out.isEmpty ? nil:out.sorted().joined()
    }
    func titleFor(_ id:String)->String{if let name=paperMetadata[id]?["name"] as? String,!name.isEmpty{return name};return Self.value(cards[id]?["name"] ?? trash[id]?["name"])}
    func topic(_ id:String)->String{let v=questions[id]?["pointsName"];let s=Self.value(v);return s=="未捕获" || s.isEmpty ? "未分类":s}
    func category(_ id:String,card:Obj)->[String]{
        let sub=subject(card);let t=topic(id)
        let candidates=["图形推理","定义判断","类比推理","逻辑判断","主旨概括","逻辑填空","语句表达","数学运算","资料分析","常识判断","政治理论"]
        return [sub,candidates.first{t.contains($0)} ?? "未细分",t]
    }
    func advanced(_ ids:Set<String>)->(timed:Int,mean:Double,median:Double,repeated:Int,recovered:Int,persistent:Int){
        var times=[Double](),history=[String:[(Date,Int)]]()
        for id in ids{guard let c=cards[id] else{continue};for (i,q) in (c["questions"] as? [String] ?? []).enumerated(){
            if let t=Double(Self.value(Self.at(c["times"],i))),t>=0,t.isFinite{times.append(t)}
            if let date=Self.date(c["createTime"]),let s=Self.at(c["corrects"],i) as? Int,s==1 || s==2{history[q,default:[]].append((date,s))}
        }}
        times.sort()
        let mid=times.count/2
        let med=times.isEmpty ? 0:(times.count%2==0 ? (times[mid-1]+times[mid])/2:times[mid])
        var repeated=0,recovered=0,persistent=0
        for h in history.values where h.count>1{let sorted=h.sorted{$0.0<$1.0};guard sorted.first!.0 != sorted.last!.0 else{continue};repeated+=1;if sorted.first!.1==2 && sorted.last!.1==1{recovered+=1};if sorted.first!.1==2 && sorted.last!.1==2{persistent+=1}}
        return (times.count,times.isEmpty ? 0:times.reduce(0,+)/Double(times.count),med,repeated,recovered,persistent)
    }
    func knowledgeStats(_ ids:Set<String>)->[(String,Int,Int)]{
        var result=[String:(Int,Int)]()
        for id in ids{guard let c=cards[id] else{continue};for (i,q) in (c["questions"] as? [String] ?? []).enumerated(){let name=category(q,card:c).joined(separator:" / ");let old=result[name] ?? (0,0);result[name]=(old.0+1,old.1+(Self.at(c["corrects"],i) as? Int==1 ? 1:0))}}
        return result.map{($0.key,$0.value.0,$0.value.1)}.sorted{$0.1>$1.1}
    }
    func specialized(_ ids:Set<String>,filter:String,topicFilter:String,subjectFilter:String)->Extraction{
        var next=self
        let wrongCounts=wrongs()
        for id in ids{guard var c=cards[id] else{continue};let qs=c["questions"] as? [String] ?? []
            if subjectFilter != "全部" && subject(c) != subjectFilter{next.cards.removeValue(forKey:id);continue}
            if c["summaryOnly"] as? Bool==true{if filter != "全部" || !topicFilter.isEmpty{next.cards.removeValue(forKey:id)};continue}
            let keep=qs.indices.filter{i in
                let q=qs[i],a=annotations[q] ?? [:]
                let topicOK=topicFilter.isEmpty || topic(q).localizedCaseInsensitiveContains(topicFilter)
                if !topicOK{return false}
                if filter=="重复错题"{return wrongCounts[q,default:0]>1 && Self.at(c["corrects"],i) as? Int==2}
                if filter=="蒙对题目"{return a["guessed"] as? Bool==true}
                if filter=="重点收藏"{return a["starred"] as? Bool==true}
                return true
            }
            if keep.isEmpty{next.cards.removeValue(forKey:id);continue}
            if keep.count==qs.count{continue}
            c["originalQuestionNumbers"]=keep.map{$0+1};c["questions"]=keep.map{qs[$0]}
            for field in ["answers","corrects","times"]{let old=c[field];c[field]=keep.map{Self.at(old,$0) ?? NSNull()}}
            c["right"]=keep.indices.filter{Self.at(c["corrects"],$0) as? Int==1}.count;c["wrong"]=keep.indices.filter{Self.at(c["corrects"],$0) as? Int==2}.count
            c.removeValue(forKey:"expendTime");c.removeValue(forKey:"score");c.removeValue(forKey:"unanswered");c.removeValue(forKey:"points")
            next.cards[id]=c
        }
        return next
    }
}

extension Extraction {
    static func redactExport(_ value:Any)->Any{
        if let s=value as? String{
            var out=s
            for u in imageURLs(s){let replacement="capture-image://"+imageKey(u);out=out.replacingOccurrences(of:u,with:replacement).replacingOccurrences(of:u.replacingOccurrences(of:"&",with:"&amp;"),with:replacement)}
            let regex=try! NSRegularExpression(pattern:"https?://[^\\s<>\"']+",options:.caseInsensitive)
            for m in regex.matches(in:out,range:NSRange(out.startIndex...,in:out)).reversed(){
                guard let range=Range(m.range,in:out),var parts=URLComponents(string:String(out[range])),parts.query != nil || parts.fragment != nil || parts.user != nil else{continue}
                parts.query=nil;parts.fragment=nil;parts.user=nil;parts.password=nil
                if let safe=parts.string{out.replaceSubrange(range,with:safe)}
            }
            return out
        }
        if let array=value as? [Any]{return array.map{redactExport($0)}}
        if let dict=value as? Obj{return dict.mapValues{redactExport($0)}}
        return value
    }
    func markdownSafe(_ text:String)->String{
        var out=text
        for q in questions.values{for url in Self.imageURLs(q){out=out.replacingOccurrences(of:url,with:"capture-image://"+Self.imageKey(url)).replacingOccurrences(of:url.replacingOccurrences(of:"&",with:"&amp;"),with:"capture-image://"+Self.imageKey(url))}}
        return Self.redactExport(out) as? String ?? out
    }
}


extension Extraction {
    // Validate structural invariants without treating legitimately missing fields as corruption.
    func validateStructure()throws{
        guard files>=0,entries>=0,sequence>=0,questions.count<=250000,cards.count+trash.count<=50000,images.count<=100000 else{throw Failure.invalid}
        guard Set(cards.keys).isDisjoint(with:trash.keys) else{throw Failure.invalid}
        for (key,c) in cards.merging(trash){a,_ in a}{
            guard let ids=c["questions"] as? [String],ids.count<=20000,!key.isEmpty,ids.allSatisfy({!$0.isEmpty}) else{throw Failure.invalid}
            for field in ["answers","corrects","times"]{if let value=c[field],!(value is NSNull),!(value is [Any]){throw Failure.invalid}}
        }
        for (key,v) in images{
            if v.hasPrefix("@"){let target=String(v.dropFirst());guard target != key,let raw=images[target],!raw.hasPrefix("@") else{throw Failure.invalid}}
        }
    }
    func analytics(_ ids:Set<String>)->Obj{
        let s=stats(ids),a=advanced(ids)
        var knownRight=0,knownWrong=0,unknown=0
        var unique=Set<String>()
        for id in ids{guard let c=cards[id] else{continue};for (i,q) in (c["questions"] as? [String] ?? []).enumerated(){unique.insert(q);switch Self.at(c["corrects"],i) as? Int{case 1:knownRight+=1;case 2:knownWrong+=1;default:unknown+=1}}}
        let knowledge=knowledgeStats(ids).map{["name":$0.0,"total":$0.1,"right":$0.2] as Obj}
        var result:Obj=["questionCount":s.total,"uniqueQuestionCount":unique.count,"knownCorrect":knownRight,"knownWrong":knownWrong,"otherOrUnknown":unknown,"reportedRight":s.right,"reportedWrong":s.wrong,"recordedSeconds":s.seconds,"timedSamples":a.timed,"repeatedWithKnownOrder":a.repeated,"recovered":a.recovered,"persistent":a.persistent,"knowledge":knowledge]
        if knownRight+knownWrong>0{result["accuracyAmongKnownGraded"]=Double(knownRight)/Double(knownRight+knownWrong)}
        if a.timed>0{result["meanSeconds"]=a.mean;result["medianSeconds"]=a.median}
        return result
    }
}

extension Extraction {
    static func answerDisplay(_ value:Any?)->String{answerCode(value) ?? Self.value(value)}
}


extension Extraction {
    func reviewDateLabel(_ ids:Set<String>)->String {
        let days=Set(ids.compactMap{cards[$0]}.map{dayFor($0)})
        let known=days.filter{$0 != "日期未知"}.sorted()
        guard let first=known.first,let last=known.last else{return "学习日期未知-导出"+Self.day(Date())}
        let period=first==last ? first:first+"至"+last
        return period+(days.contains("日期未知") ? "-含日期未知":"")
    }
    func missingQuestionRows(_ ids:Set<String>)->[Obj]{
        ids.sorted().flatMap{id -> [Obj] in
            guard let card=cards[id] else{return []}
            return (card["questions"] as? [String] ?? []).enumerated().compactMap{i,q in
                guard questions[q]==nil else{return nil}
                var row:Obj=["cardId":id,"paper":titleFor(id),"number":i+1,"questionId":q,"date":dayFor(card)]
                row["correctStatus"]=Self.at(card["corrects"],i)
                return row
            }
        }
    }
}
