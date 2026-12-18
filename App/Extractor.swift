import Foundation
import CryptoKit
typealias Obj = [String: Any]
struct Extraction {
    var questions: [String: Obj] = [:]
    var cards: [String: Obj] = [:]
    var reports: [String: Obj] = [:]
    var history: [String: Obj] = [:]
    var fingerprints:Set<String> = []
    var reportRevisions:[String:Int]=[:]
    var exportedReportRevisions:[String:Int]=[:]
    var images:[String:String]=[:]
    var annotations:[String:Obj]=[:]
    var imports:[Obj]=[]
    var exportsHistory:[Obj]=[]
    var trash:[String:Obj]=[:]
    var unknownResponses=0
    var conflicts:[Obj]=[]
    var revisions:[String:Int]=[:]
    var exportedRevisions:[String:Int]=[:]
    var sequence=0
    var provenance:[String:[String:Int]]=[:]
    var paperMetadata:[String:Obj]=[:]
    var reportAnnotations:[String:Obj]=[:]
    var relevant = 0
    var missingBodies = 0
    var rejectedResponses = 0
    var missingWrongCount:Int {cards.values.reduce(0){ n,c in n + (c["questions"] as? [String] ?? []).enumerated().filter{Self.at(c["corrects"],$0.offset) as? Int == 2 && questions[$0.element]==nil}.count}}
    var hasData:Bool {!cards.isEmpty || !questions.isEmpty || !reports.isEmpty || !history.isEmpty}
    var files = 0
    var entries = 0
    var skipped = 0
    var questionCount: Int { cards.values.reduce(0) { $0 + Self.cardTotal($1) } }
    var wrongCount: Int { cards.values.reduce(0) { $0 + ($1["wrong"] as? Int ?? 0) } }
    var matchedCount: Int { cards.values.reduce(0) { n,c in n + (c["questions"] as? [String] ?? []).filter { questions[$0] != nil }.count } }
    enum Failure: LocalizedError { case invalid, tooLarge; var errorDescription: String? { switch self {case .invalid: return "不是有效的 HAR 文件";case .tooLarge: return "文件或单条记录超出安全处理上限，请分批导入"} } }
    static func id(_ x: Any?) -> String? { if let s=x as? String, !s.isEmpty {return s}; if let n=x as? NSNumber {return n.stringValue}; return nil }
    static func pick(_ x: Obj, _ keys: [String]) -> Obj { var result=Obj(); for k in keys { if let v=x[k] {result[k]=v} }; return result }
    static let reportKeys=Set("taskInstructionMsg knowledgeInstructionMsg accuracyInstructionMsg unEveryTaskLearnMsg finishTaskCount videoMetaCount taskTotal finishQuestionCount questionTotal timeDistribute subjectDetail durationTotal taskTypeList taskType name duration answerDuration color snjName snjSubjectId subjectKnowledge questionKnowledgeStatisticList ability taskStatus finish total pointNum list knowledgeId accuracy target frequency pass knowledgeName knowledgeAccuracy answerSpeed firstKnowledgeId previous my avg star qnum rnum wnum unum times speed level children pushTime reportId pushTimeStamp type".split(separator:" ").map(String.init))
    static func clean(_ value: Any) -> Any { if let d=value as? Obj {return d.filter{reportKeys.contains($0.key)}.mapValues{clean($0)}}; if let a=value as? [Any] {return a.map{clean($0)}}; return value }
    static func practicePath(_ path:String)->Bool{
        if path.hasPrefix("/p/tutorship/practice/"){return true}
        let prefix="/p/v1/practices/"
        guard path.hasPrefix(prefix) else{return false}
        let id=path.dropFirst(prefix.count)
        return !id.isEmpty && id.utf8.allSatisfy{(48...57).contains($0)}
    }
    static func replayKey(_ digest:String)->String{"parser13:"+digest}
    @discardableResult mutating func add(_ bytes: Data) throws -> Bool {
        guard bytes.count <= 100_000_000 else {throw Failure.tooLarge}
        let cleanBytes=bytes.starts(with:[0xEF,0xBB,0xBF]) ? Data(bytes.dropFirst(3)):bytes
        if let root=(try? JSONSerialization.jsonObject(with:cleanBytes)) as? Obj,root["schema"] as? String=="huatustudy.practice.v1"{var next=self;let added=try next.importPractice(cleanBytes);self=next;return added}
        let digest=SHA256.hash(data:cleanBytes).map{String(format:"%02x",$0)}.joined()
        if fingerprints.contains(Self.replayKey(digest)){return false}
        guard let root=(try? JSONSerialization.jsonObject(with: cleanBytes)) as? Obj, let log=root["log"] as? Obj, let es=log["entries"] as? [Obj] else {throw Failure.invalid}
        return try ingest(es,digest:digest)
    }
    @discardableResult mutating func ingest(_ es:[Obj],digest:String) throws -> Bool {
        guard !fingerprints.contains(Self.replayKey(digest)) else{return false}
        let replay=fingerprints.contains(digest)
        fingerprints.insert(digest);fingerprints.insert(Self.replayKey(digest));if !replay{files += 1; entries += es.count}
        let beforeCards=cards.count,beforeQuestions=questions.count,beforeReports=reports.count
        sequence += 1
        let oldImages=images.count
        processEntries(es)
        finishImport(beforeCards:beforeCards,beforeQuestions:beforeQuestions,beforeReports:beforeReports,oldImages:oldImages,count:es.count)
        return true
    }
    mutating func processEntries(_ es:[Obj]) {
        for e in es {
            guard let req=e["request"] as? Obj,let url=req["url"] as? String,let u=URL(string:url) else{continue}
            let path=u.path
            if (u.scheme=="https" && Self.imageHost(u.host)) || (u.scheme=="http" && u.host?.lowercased()=="tiku.huatu.com" && ImageCompletion.requestURL(u) != nil),let response=e["response"] as? Obj,let status=response["status"] as? Int,(200..<300).contains(status),let content=response["content"] as? Obj,let mime=content["mimeType"] as? String,Self.allowedImage(mime),content["encoding"] as? String=="base64",let raw=content["text"] as? String,raw.count<12_000_000,let decoded=Data(base64Encoded:raw),Self.validImage(decoded),images.values.reduce(0,{$0+$1.utf8.count})+raw.utf8.count<80_000_000 {storeImage(key:Self.imageKey(url),raw:raw,bytes:decoded);continue}
            guard u.scheme=="https",let host=u.host?.lowercased(),host=="huatu.com" || host.hasSuffix(".huatu.com") else{continue}
            let reportPath=path=="/c/v1/tutorship/today/report" || path.hasPrefix("/c/v1/tutorship/report/detail/") || path=="/c/v1/stage/report/list"
            let known=path=="/q/v4/questions" || Self.practicePath(path) || reportPath
            guard let response=e["response"] as? Obj,let status=response["status"] as? Int,(200..<300).contains(status) else{if known{relevant+=1;rejectedResponses+=1};continue}
            guard let content=response["content"] as? Obj,let str=content["text"] as? String,!str.isEmpty else{if known{relevant+=1;missingBodies+=1};continue}
            let bytes=content["encoding"] as? String == "base64" ? Data(base64Encoded:str, options:.ignoreUnknownCharacters) : Data(str.utf8)
            guard let bytes=bytes,bytes.count<=32_000_000,let root=try? JSONSerialization.jsonObject(with:bytes) else{if known{relevant+=1;skipped+=1};continue}
            // The URL path is diagnostic only for questions and answer cards.
            // Recognize payloads recursively, with strict field combinations.
            let body=(root as? Obj)?["data"] ?? root
            let recognized=recognizeStudyContent(body,path:path)
            if known || recognized{relevant+=1}else{unknownResponses+=1}
            if !reportPath{
                if known && !recognized{skipped+=1}
                continue
            }
            guard let data=body as? Obj else{skipped+=1;continue}
            if path=="/c/v1/tutorship/today/report" {
                let clean=Self.clean(data) as? Obj ?? [:]
                if !clean.isEmpty {
                    let id=Self.id(data["reportId"]) ?? Self.date(data["pushTimeStamp"] ?? data["pushTime"]).map{"daily:"+Self.day($0)} ?? "undated:"+SHA256.hash(data:(try? JSONSerialization.data(withJSONObject:clean,options:.sortedKeys)) ?? Data()).map{String(format:"%02x",$0)}.joined()
                    let old=reports[id] ?? [:];let merged=old.merging(clean){old,new in Self.present(new) ? new:old};track("report:"+id,old:old,new:merged);if !Self.equal(old,merged){reportRevisions[id]=sequence};reports[id]=merged
                }else{skipped+=1}
            } else if path.hasPrefix("/c/v1/tutorship/report/detail/") {
                if let id=path.split(separator:"/").last.map(String.init) {let old=reports[id] ?? [:];let merged=old.merging(Self.clean(data) as? Obj ?? [:]){old,new in Self.present(new) ? new:old};track("report:"+id,old:old,new:merged);if !Self.equal(old,merged){reportRevisions[id]=sequence};reports[id]=merged}
            } else {
                for r in data["list"] as? [Obj] ?? [] {if let id=Self.id(r["reportId"]) {let old=history[id] ?? [:];let merged=old.merging(Self.clean(r) as? Obj ?? [:]){old,new in Self.present(new) ? new:old};track("history:"+id,old:old,new:merged);history[id]=merged}}
            }
        }
    }
    // Recognize known field shapes even when an endpoint or JSON wrapper changes.
    // Never persist unknown objects, request headers, account fields or raw bodies.
    mutating func recognizeStudyContent(_ body:Any,path:String)->Bool{
        var found=false
        var budget=100_000
        var stack:[(Any,Int,Any?)]=[(body,0,nil)]
        let childKeys=Set(["childrens","children","subQuestions"])
        while let (node,depth,material)=stack.popLast(){
            guard budget>0 else{break};budget-=1
            guard depth<=24 else{continue}
            if let list=node as? [Any]{
                for item in list.reversed() where item is Obj || item is [Any]{
                    if stack.count>=100_000{break}
                    stack.append((item,depth+1,material))
                }
                continue
            }
            guard let obj=node as? Obj else{continue}
            if let key=Self.id(obj["id"] ?? obj["questionId"]),
               let stem=obj["stem"] as? String,!stem.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
               (obj["choices"] is [Any] || obj["answers"] is [Any] || obj["answerList"] is [Any] || Self.present(obj["answer"] ?? NSNull()) || childKeys.contains(where:{obj[$0] is [Any]}) || (Self.present(obj["analysis"] ?? NSNull()) && obj["type"] != nil)){
                var item=Self.pick(obj,["stem","choices","answer","answerList","answers","blankNum","blankIndexList","answerSortFlag","unSortBlanks","analysis","referAnalysis","solvingIdea","pointsName","difficult","difficultyScore","year","from","type","material","materials"])
                if let m=material,item["material"]==nil{item["material"]=m}
                item["id"]=key
                let old=questions[key] ?? [:]
                for field in ["answer","answerList","answers","analysis"]{if let a=old[field],let b=item[field],Self.present(b),!Self.equal(a,b),conflicts.count<1000{conflicts.append(["questionId":key,"field":field,"previous":a,"incoming":b,"import":sequence])}}
                let merged=old.merging(item.filter{Self.present($0.value)}){_,new in new}
                track("question:"+key,old:old,new:merged)
                if !Self.equal(old,merged){questions[key]=merged;for (cid,c) in cards where (c["questions"] as? [String] ?? []).contains(key){revisions[cid]=sequence}}
                found=true
            }
            // A paper by itself is not an attempt. Require its question order,
            // an aligned answer or grading array, and a stable attempt identifier.
            let paper=obj["paper"] as? Obj
            if let raw=paper?["questions"] as? [Any] ?? obj["questions"] as? [Any],
               !raw.isEmpty,raw.count<=20_000,
               let id=Self.id(obj["idStr"] ?? obj["answerCardId"] ?? obj["practiceId"] ?? obj["id"]) ?? (Self.practicePath(path) ? path.split(separator:"/").last.map(String.init):nil){
                let ids=raw.compactMap{v -> String? in
                    if let q=v as? Obj{return Self.id(q["questionId"] ?? q["id"])}
                    return Self.id(v)
                }
                let answers=obj["answers"] as? [Any]
                let corrects=obj["corrects"] as? [Any]
                let gradingAligned=corrects?.count==raw.count
                let answersAligned=answers?.count==raw.count
                let hasGradeEvidence=gradingAligned || obj["rcount"] != nil || obj["wcount"] != nil
                if ids.count==raw.count && ((paper != nil && (gradingAligned || answersAligned)) || (gradingAligned && answersAligned)) && hasGradeEvidence{
                    var card=Self.pick(obj,["name","score","createTime","expendTime","answers","corrects","times","subAnswers","subCorrects","subScores","standardAnswers"])
                    if !Self.present(card["name"] ?? NSNull()),let name=paper?["name"]{card["name"]=name}
                    if card["createTime"]==nil{card["createTime"]=obj["cardCreateTime"]}
                    if path.hasPrefix("/p/v1/practices/"){card["sourceType"]="每日测试卷"}
                    else if path.hasPrefix("/p/tutorship/practice/"){card["sourceType"]="个性化辅导"}
                    else if cards[id]?["sourceType"]==nil && trash[id]?["sourceType"]==nil{card["sourceType"]="内容识别"}
                    card["id"]=id;card["questions"]=ids;card["right"]=obj["rcount"];card["wrong"]=obj["wcount"];card["unanswered"]=obj["ucount"]
                    if let statuses=corrects,gradingAligned,statuses.allSatisfy({v in guard let n=v as? Int else{return false};return [0,1,2].contains(n)}){
                        if card["right"]==nil{card["right"]=statuses.filter{($0 as? Int)==1}.count}
                        if card["wrong"]==nil{card["wrong"]=statuses.filter{($0 as? Int)==2}.count}
                        if card["unanswered"]==nil{card["unanswered"]=statuses.filter{($0 as? Int)==0}.count}
                    }
                    card["points"]=Self.clean(obj["points"] ?? [])
                    let old=cards[id] ?? trash[id] ?? [:]
                    let merged=old.merging(card.filter{Self.present($0.value)}){_,new in new}
                    track("practice:"+id,old:old,new:merged)
                    if trash[id] != nil{trash[id]=merged}else{cards[id]=merged}
                    if !Self.equal(old,merged){revisions[id]=sequence}
                    found=true
                }
            }
            for (key,value) in obj.sorted(by:{$0.key<$1.key}) where value is Obj || value is [Any]{
                if stack.count>=100_000{break}
                let inherited=childKeys.contains(key) ? (obj["material"] ?? obj["stem"] ?? material):nil
                stack.append((value,depth+1,inherited))
            }
        }
        return found
    }
    mutating func finishImport(beforeCards:Int,beforeQuestions:Int,beforeReports:Int,oldImages:Int,count:Int){
        if images.count != oldImages {for key in cards.keys {revisions[key]=sequence}}
        imports.append(["date":ISO8601DateFormatter().string(from:Date()),"files":1,"requests":count,"newCards":cards.count-beforeCards,"newQuestions":questions.count-beforeQuestions,"newReports":reports.count-beforeReports,"sequence":sequence])
    }
    mutating func track(_ key:String,old:Obj,new:Obj){var sources=provenance[key] ?? [:];for (field,value) in new where old[field].map({!Self.equal($0,value)}) ?? true{sources[field]=sequence};provenance[key]=sources}
    static func at(_ a: Any?, _ i: Int) -> Any? {guard let a=a as? [Any], a.indices.contains(i) else{return nil}; return a[i]}
    static func value(_ a: Any?) -> String {guard let a=a,!(a is NSNull) else{return "未捕获"}; if let s=a as? String {return s}; if let a=a as? [Any] {return a.map{value($0)}.joined(separator:", ")};return String(describing:a)}
    static func plain(_ s: String) -> String {
        var t=s.replacingOccurrences(of:"<img[^>]*src=[\"']([^\"']+)[\"'][^>]*>",with:"\n图片链接：$1\n",options:[.regularExpression,.caseInsensitive])
        t=t.replacingOccurrences(of:"</?(p|br|div|li)[^>]*>",with:"\n",options:[.regularExpression,.caseInsensitive]); t=t.replacingOccurrences(of:"<[^>]+>",with:"",options:.regularExpression)
        for (a,b) in [("&nbsp;"," "),("&lt;","<"),("&gt;",">"),("&quot;","\""),("&amp;","&")] {t=t.replacingOccurrences(of:a,with:b)}; return t.trimmingCharacters(in:.whitespacesAndNewlines)
    }
    func export(wrongOnly: Bool, cardIDs:Set<String>?=nil) -> Obj {
        let practices:[Obj]=cards.keys.sorted().filter{cardIDs?.contains($0) ?? true}.compactMap { key in
            guard var c=cards[key] else{return nil}; let ids=c.removeValue(forKey:"questions") as? [String] ?? []; let answers=c.removeValue(forKey:"answers"), corrects=c.removeValue(forKey:"corrects"), times=c.removeValue(forKey:"times"), standards=c.removeValue(forKey:"standardAnswers") as? [Obj] ?? [], subAnswers=c.removeValue(forKey:"subAnswers"),subCorrects=c.removeValue(forKey:"subCorrects"),subScores=c.removeValue(forKey:"subScores")
            var sm=[String:Any](); for s in standards {if let id=Self.id(s["questionId"]) {sm[id]=s["answerList"] ?? s["answers"]}}
            let originalNumbers=c.removeValue(forKey:"originalQuestionNumbers");c["localMetadata"]=paperMetadata[key];c["questionCount"]=Self.cardTotal(cards[key] ?? [:]); c["items"]=ids.enumerated().compactMap { i,id -> Obj? in
                let status=Self.at(corrects,i) as? Int; if wrongOnly && status != 2 {return nil}
                var item:Obj=["number":(Self.at(originalNumbers,i) as? Int ?? i+1),"questionId":id,"questionAvailable":questions[id] != nil]
                item["myAnswer"]=Self.at(answers,i);if questions[id]?["answers"] == nil{item["myAnswerLabel"]=Self.answerCode(Self.at(answers,i))};if questions[id]?["answers"] == nil{item["standardAnswerLabel"]=Self.answerCode(sm[id] ?? questions[id]?["answerList"] ?? questions[id]?["answer"])};item["correctStatus"]=status;item["seconds"]=Self.at(times,i);item["standardAnswer"]=sm[id] ?? questions[id]?["answerList"] ?? questions[id]?["answers"] ?? questions[id]?["answer"];item["mySubAnswers"]=Self.at(subAnswers,i);item["subCorrects"]=Self.at(subCorrects,i);item["subScores"]=Self.at(subScores,i);item["question"]=questions[id];item["annotation"]=annotations[id];item["fieldSources"]=provenance["question:"+id];return item
            };return c
        }
        let selectedCards=cards.filter{cardIDs?.contains($0.key) ?? true}
        let count=selectedCards.values.reduce(0){$0+Self.cardTotal($1)}
        let matched=selectedCards.values.reduce(0){n,c in n+(c["questions"] as? [String] ?? []).filter{questions[$0] != nil}.count}
        let used=Set(cards.values.flatMap{$0["questions"] as? [String] ?? []})
        return ["schemaVersion":1,"dataCoverage":"缺失不等于未学习；作答用时不是总学习时长。","reportAnnotations":reportAnnotations.filter{reports[$0.key] != nil || history[$0.key] != nil},"source":"学情助手个人学习记录（离线导入）","wrongOnly":wrongOnly,"practices":practices,"dailyReports":reports,"reportHistory":history,"unmatchedQuestions":(wrongOnly || cardIDs != nil) ? [] : questions.keys.sorted().filter{!used.contains($0)}.compactMap{questions[$0]},"summary":["files":files,"entries":entries,"matched":matched,"questionCount":count,"wrongCount":selectedCards.values.reduce(0){$0+($1["wrong"] as? Int ?? 0)},"skippedResponses":skipped,"relevantResponses":relevant,"missingBodies":missingBodies,"rejectedResponses":rejectedResponses]]
    }
    func markdown(wrongOnly: Bool, cardIDs:Set<String>?=nil) -> String {
        let result=export(wrongOnly:wrongOnly,cardIDs:cardIDs);let summary=result["summary"] as? Obj ?? [:];var out="# 华图个性化辅导 · 学习数据\n\n练习 \((result["practices"] as? [Obj] ?? []).count) 套；原始题量 \(Self.value(summary["questionCount"]))；错题 \(Self.value(summary["wrongCount"]))；题目匹配 \(Self.value(summary["matched"]))/\(Self.value(summary["questionCount"]))。\n答案编码保留原始值（单选 1/2/3/4 对应 A/B/C/D）；状态 0 未答、1 正确、2 错误。填空题保留逐空答案。\n\n"
        for c in result["practices"] as? [Obj] ?? [] {
            out += "## \(Self.value(c["name"]))\n正确 \(Self.value(c["right"])) / 总题 \(Self.value(c["questionCount"]))；总耗时 \(Self.value(c["expendTime"])) 秒\n\n"
            for item in c["items"] as? [Obj] ?? [] {
                let q=item["question"] as? Obj ?? [:];out += "### 第\(Self.value(item["number"]))题 · ID \(Self.value(item["questionId"]))\n"
                if q.isEmpty {out += "【缺少试题详情，请补抓解析页面】\n"}
                if let material=q["material"] {out += "材料："+Self.plain(Self.value(material))+"\n"}
                out += Self.plain(Self.value(q["stem"]))+"\n";for (i,choice) in (q["choices"] as? [String] ?? []).enumerated(){out += "\(i+1). \(Self.plain(choice))\n"}
                if let a=item["annotation"] as? Obj {out += "个人与AI记录："+Self.value(a)+"\n"}
                out += "我的答案：\(q["answers"] != nil ? Self.value(item["mySubAnswers"]):Self.answerDisplay(item["myAnswer"]))；标准答案：\(Self.answerDisplay(item["standardAnswer"] ?? q["answerList"] ?? q["answer"]))；状态：\(Self.value(item["correctStatus"]))；用时：\(Self.value(item["seconds"]))秒\n知识点：\(Self.value(q["pointsName"]))\n解析：\(Self.plain(Self.value(q["analysis"])))\n\n"
            }
        }
        if let reportData=try? JSONSerialization.data(withJSONObject:reports,options:[.prettyPrinted,.sortedKeys,.withoutEscapingSlashes]),let s=String(data:reportData,encoding:.utf8), !reports.isEmpty {out += "## 每日辅导报告\n\n"+s+"\n"};return out
    }
}
