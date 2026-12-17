import Foundation
typealias Obj = [String: Any]
struct Extraction {
    var questions: [String: Obj] = [:]
    var cards: [String: Obj] = [:]
    var reports: [String: Obj] = [:]
    var history: [String: Obj] = [:]
    var courseNumber = ""
    var onlineRequests = 0
    var files = 0
    var entries = 0
    var skipped = 0
    var questionCount: Int { cards.values.reduce(0) { $0 + ($1["questions"] as? [String] ?? []).count } }
    var wrongCount: Int { cards.values.reduce(0) { $0 + ($1["wrong"] as? Int ?? 0) } }
    var matchedCount: Int { cards.values.reduce(0) { n,c in n + (c["questions"] as? [String] ?? []).filter { questions[$0] != nil }.count } }
    enum Failure: LocalizedError { case invalid, tooLarge; var errorDescription: String? { switch self {case .invalid: return "不是有效的 HAR 文件";case .tooLarge: return "文件超过 100 MB，请分批导入"} } }
    static func validCourse(_ s:String)->Bool { !s.isEmpty && s.count<=80 && s.range(of:"^[A-Za-z0-9_-]+$",options:.regularExpression) != nil }
    // Reuse the same allowlisted response parser for live, read-only responses.
    mutating func addOnline(url:URL, body:Data) throws {
        guard let text=String(data:body,encoding:.utf8) else {throw Failure.invalid}
        let entry:Obj=["request":["url":url.absoluteString],"response":["status":200,"content":["text":text]]]
        let wrapped=try JSONSerialization.data(withJSONObject:["log":["entries":[entry]]])
        try add(wrapped)
        files -= 1; entries -= 1; onlineRequests += 1
    }
    static func id(_ x: Any?) -> String? { if let s=x as? String, !s.isEmpty {return s}; if let n=x as? NSNumber {return n.stringValue}; return nil }
    static func pick(_ x: Obj, _ keys: [String]) -> Obj { var result=Obj(); for k in keys { if let v=x[k] {result[k]=v} }; return result }
    static let reportKeys=Set("taskInstructionMsg knowledgeInstructionMsg accuracyInstructionMsg unEveryTaskLearnMsg finishTaskCount videoMetaCount taskTotal finishQuestionCount questionTotal timeDistribute subjectDetail durationTotal taskTypeList taskType name duration answerDuration color snjName snjSubjectId subjectKnowledge questionKnowledgeStatisticList ability taskStatus finish total pointNum list knowledgeId accuracy target frequency pass knowledgeName knowledgeAccuracy answerSpeed firstKnowledgeId previous my avg star qnum rnum wnum unum times speed level children pushTime reportId pushTimeStamp type".split(separator:" ").map(String.init))
    static func clean(_ value: Any) -> Any { if let d=value as? Obj {return d.filter{reportKeys.contains($0.key)}.mapValues{clean($0)}}; if let a=value as? [Any] {return a.map{clean($0)}}; return value }
    mutating func add(_ bytes: Data) throws {
        guard bytes.count <= 100_000_000 else {throw Failure.tooLarge}
        guard let root=(try? JSONSerialization.jsonObject(with: bytes)) as? Obj, let log=root["log"] as? Obj, let es=log["entries"] as? [Obj] else {throw Failure.invalid}
        files += 1; entries += es.count
        for e in es {
            guard let req=e["request"] as? Obj, let url=req["url"] as? String, let u=URL(string:url), u.host?.lowercased()=="ns.huatu.com", let response=e["response"] as? Obj, let status=response["status"] as? Int, (200..<300).contains(status), let content=response["content"] as? Obj, let str=content["text"] as? String else {continue}
            let path=u.path
            if path=="/c/v1/stage/report/list", let value=URLComponents(url:u,resolvingAgainstBaseURL:false)?.queryItems?.first(where:{$0.name=="goodsNo"})?.value, Self.validCourse(value) {courseNumber=value}
            guard path=="/q/v4/questions" || path.hasPrefix("/p/tutorship/practice/") || path.hasPrefix("/c/v1/tutorship/report/detail/") || path=="/c/v1/stage/report/list" else {continue}
            let bytes=content["encoding"] as? String == "base64" ? Data(base64Encoded:str, options:.ignoreUnknownCharacters) : Data(str.utf8)
            guard let bytes=bytes, let root=(try? JSONSerialization.jsonObject(with:bytes)) as? Obj, let data=root["data"] as? Obj else {skipped += 1; continue}
            if path=="/q/v4/questions" {
                func collect(_ list: [Obj], material: Any? = nil) {
                    for q in list {
                        if let key=Self.id(q["id"]) {
                            var item=Self.pick(q,["stem","choices","answer","answerList","analysis","pointsName","difficult","difficultyScore","year","from","type","material","materials"])
                            if let m=material, item["material"] == nil {item["material"]=m}
                            item["id"]=key; questions[key]=item
                        }
                        if let children=q["childrens"] as? [Obj] {collect(children,material:q["material"] ?? q["stem"] ?? material)}
                    }
                }
                collect(data["singleQuestions"] as? [Obj] ?? []); collect(data["compositeQuestions"] as? [Obj] ?? [])
            } else if path.hasPrefix("/p/tutorship/practice/") {
                guard let paper=data["paper"] as? Obj, let raw=paper["questions"] as? [Any], let id=Self.id(data["idStr"]) ?? path.split(separator:"/").last.map(String.init) else {skipped += 1; continue}
                let ids=raw.compactMap(Self.id); guard ids.count==raw.count else {skipped += 1; continue}
                var card=Self.pick(data,["name","score","createTime","expendTime","answers","corrects","times","standardAnswers"])
                card["id"]=id; card["questions"]=ids; card["right"]=data["rcount"]; card["wrong"]=data["wcount"]; card["unanswered"]=data["ucount"]; card["points"]=Self.clean(data["points"] ?? [])
                cards[id]=card
            } else if path.hasPrefix("/c/v1/tutorship/report/detail/") {
                if let id=path.split(separator:"/").last.map(String.init) {reports[id]=Self.clean(data) as? Obj ?? [:]}
            } else {
                for r in data["list"] as? [Obj] ?? [] {if let id=Self.id(r["reportId"]) {history[id]=Self.clean(r) as? Obj ?? [:]}}
            }
        }
    }
    static func at(_ a: Any?, _ i: Int) -> Any? {guard let a=a as? [Any], a.indices.contains(i) else{return nil}; return a[i]}
    static func value(_ a: Any?) -> String {guard let a=a else{return "未捕获"}; if let s=a as? String {return s}; if let a=a as? [Any] {return a.map{value($0)}.joined(separator:", ")};return String(describing:a)}
    static func plain(_ s: String) -> String {
        var t=s.replacingOccurrences(of:"<img[^>]*src=[\"']([^\"']+)[\"'][^>]*>",with:"\n图片链接：$1\n",options:[.regularExpression,.caseInsensitive])
        t=t.replacingOccurrences(of:"</?(p|br|div|li)[^>]*>",with:"\n",options:[.regularExpression,.caseInsensitive]); t=t.replacingOccurrences(of:"<[^>]+>",with:"",options:.regularExpression)
        for (a,b) in [("&nbsp;"," "),("&lt;","<"),("&gt;",">"),("&quot;","\""),("&amp;","&")] {t=t.replacingOccurrences(of:a,with:b)}; return t.trimmingCharacters(in:.whitespacesAndNewlines)
    }
    func export(wrongOnly: Bool) -> Obj {
        let practices:[Obj]=cards.keys.sorted().compactMap { key in
            guard var c=cards[key] else{return nil}; let ids=c.removeValue(forKey:"questions") as? [String] ?? []; let answers=c.removeValue(forKey:"answers"), corrects=c.removeValue(forKey:"corrects"), times=c.removeValue(forKey:"times"), standards=c.removeValue(forKey:"standardAnswers") as? [Obj] ?? []
            var sm=[String:Any](); for s in standards {if let id=Self.id(s["questionId"]) {sm[id]=s["answerList"]}}
            c["questionCount"]=ids.count; c["items"]=ids.enumerated().compactMap { i,id -> Obj? in
                let status=Self.at(corrects,i) as? Int; if wrongOnly && status != 2 {return nil}
                var item:Obj=["number":i+1,"questionId":id,"questionAvailable":questions[id] != nil]
                item["myAnswer"]=Self.at(answers,i);item["correctStatus"]=status;item["seconds"]=Self.at(times,i);item["standardAnswer"]=sm[id];item["question"]=questions[id];return item
            };return c
        }
        let used=Set(cards.values.flatMap{$0["questions"] as? [String] ?? []})
        return ["schemaVersion":1,"source":"华图在线个人学习记录（本地HAR或只读同步）","wrongOnly":wrongOnly,"practices":practices,"dailyReports":reports,"reportHistory":history,"unmatchedQuestions":wrongOnly ? [] : questions.keys.sorted().filter{!used.contains($0)}.compactMap{questions[$0]},"summary":["files":files,"onlineRequests":onlineRequests,"entries":entries,"matched":matchedCount,"questionCount":questionCount,"wrongCount":wrongCount,"skippedResponses":skipped]]
    }
    func markdown(wrongOnly: Bool) -> String {
        let result=export(wrongOnly:wrongOnly);var out="# 华图个性化辅导 · 学习数据\n\n练习 \(cards.count) 套；原始题量 \(questionCount)；错题 \(wrongCount)；题目匹配 \(matchedCount)/\(questionCount)。\n答案编码保留原始值（单选 1/2/3/4 对应 A/B/C/D）；状态 1 正确、2 错误，其余保留原值。\n\n"
        for c in result["practices"] as? [Obj] ?? [] {
            out += "## \(Self.value(c["name"]))\n正确 \(Self.value(c["right"])) / 总题 \(Self.value(c["questionCount"]))；总耗时 \(Self.value(c["expendTime"])) 秒\n\n"
            for item in c["items"] as? [Obj] ?? [] {
                let q=item["question"] as? Obj ?? [:];out += "### 第\(Self.value(item["number"]))题 · ID \(Self.value(item["questionId"]))\n"
                out += Self.plain(Self.value(q["stem"]))+"\n";for (i,choice) in (q["choices"] as? [String] ?? []).enumerated(){out += "\(i+1). \(Self.plain(choice))\n"}
                out += "我的答案：\(Self.value(item["myAnswer"]))；标准答案：\(Self.value(item["standardAnswer"] ?? q["answer"]))；状态：\(Self.value(item["correctStatus"]))；用时：\(Self.value(item["seconds"]))秒\n知识点：\(Self.value(q["pointsName"]))\n解析：\(Self.plain(Self.value(q["analysis"])))\n\n"
            }
        }
        if let reportData=try? JSONSerialization.data(withJSONObject:reports,options:[.prettyPrinted,.sortedKeys,.withoutEscapingSlashes]),let s=String(data:reportData,encoding:.utf8), !reports.isEmpty {out += "## 每日辅导报告\n\n"+s+"\n"};return out
    }
}
