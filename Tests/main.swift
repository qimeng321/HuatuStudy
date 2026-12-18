import Foundation
var m=Extraction()
func entry(_ path:String,_ data:Obj) throws -> Obj {let b=try JSONSerialization.data(withJSONObject:["data":data]);return ["request":["url":"https://ns.huatu.com"+path,"headers":[["name":"token","value":"SECRET_TEST"]]],"response":["status":200,"content":["text":String(data:b,encoding:.utf8)!]]]}
let es=try [entry("/q/v4/questions",["singleQuestions":[["id":1,"stem":"示例题","choices":["甲","乙"],"answer":2,"analysis":"示例解析"]]]),entry("/p/tutorship/practice/9",["idStr":"9","userId":"SECRET_TEST","paper":["questions":[1]],"rcount":0,"wcount":1,"answers":["1"],"corrects":[2],"times":[3],"standardAnswers":[["questionId":1,"answerList":["2"]]]])]
let b=try JSONSerialization.data(withJSONObject:["log":["entries":es]]);let first=try m.add(b);let duplicate=try m.add(b);precondition(first && !duplicate && m.files==1);precondition(m.cards.count==1 && m.matchedCount==1 && m.wrongCount==1)
let data=try JSONSerialization.data(withJSONObject:m.export(wrongOnly:true));let output=String(data:data,encoding:.utf8)!;precondition(!output.contains("SECRET_TEST"));let ps=m.export(wrongOnly:true)["practices"] as! [Obj];precondition(ps.reduce(0){$0+($1["items"] as! [Obj]).count}==m.wrongCount);print("PASS")

let saved=try StudyStore.encode(m)
let restored=try StudyStore.decode(saved)
precondition(restored.cards.count==1 && restored.matchedCount==1 && restored.wrongCount==1)
precondition(!String(data:saved,encoding:.utf8)!.contains("SECRET_TEST"))
print("PASS local store round trip")

var copy=restored
let again=try copy.add(b)
precondition(!again && copy.files==1)
let chosen=copy.export(wrongOnly:true,cardIDs:["9"])
precondition((chosen["summary"] as! Obj)["questionCount"] as! Int==1)
let empty=copy.export(wrongOnly:false,cardIDs:[])
precondition((empty["practices"] as! [Obj]).isEmpty)
let noBody:Obj=["request":["url":"https://ns.huatu.com/q/v4/questions"],"response":["status":200,"content":[:]]]
let incomplete=try JSONSerialization.data(withJSONObject:["log":["entries":[noBody]]])
try copy.add(incomplete)
precondition(copy.missingBodies==1 && copy.relevant==3)
print("PASS duplicate, selected export and missing body diagnostics")

let quality=copy.quality(["9"])
precondition(quality["题目详情缺失"]==0)
precondition(copy.wrongs()["1"]==1)
copy.annotate("1","starred",true)
let ai=try JSONSerialization.data(withJSONObject:["schema":"huatustudy.analysis.v1","items":[["questionId":"1","provider":"ChatGPT","analysis":"测试","reason":"审题"]]])
let aiCount=try copy.importAI(ai);let aiAgain=try copy.importAI(ai)
precondition(aiCount==1 && aiAgain==0)
let round=try StudyStore.decode(StudyStore.encode(copy))
precondition(round.annotations["1"]?["starred"] as? Bool==true && round.imports.count==2)
print("PASS quality, annotation and AI exchange")

let baseData=try StudyStore.encode(restored)
let currentData=try StudyStore.encode(copy)
let delta=try BackupDelta.create(base:baseData,current:currentData)
let applied=try BackupDelta.apply(delta,to:baseData)
let appliedModel=try StudyStore.decode(applied)
precondition(appliedModel.annotations["1"]?["starred"] as? Bool==true)
let temp=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try b.write(to:temp);defer{try? FileManager.default.removeItem(at:temp)}
let streamed=try HARStream.add(temp,to:Extraction())
precondition(streamed.0.matchedCount==1 && streamed.0.files==1)
let zipped=temp.appendingPathExtension("zip")
try ArchiveFiles.write([("sample.har",b)],to:zipped)
defer{try? FileManager.default.removeItem(at:zipped)}
let unpacked=try ArchiveFiles.entries(zipped){$0.hasSuffix(".har")}
precondition(unpacked.count==1 && unpacked[0].1==b)
let excel=temp.appendingPathExtension("xlsx")
try Workbook.write([["日期","练习","学科","题量"],["2026-12-17","测试","判断","1"]],to:excel)
defer{try? FileManager.default.removeItem(at:excel)}
let excelEntries=try ArchiveFiles.entries(excel){$0=="xl/worksheets/sheet1.xml"}
precondition(excelEntries.count==1)
print("PASS delta backup, streaming HAR, ZIP round trip, XLSX")

let secretHTML="<p><img src=\"https://pandora-pro.oss-cn-beijing.aliyuncs.com/test.png?token=SECRET_TEST\"></p>"
let redacted=Extraction.redactExport(secretHTML) as! String
precondition(!redacted.contains("SECRET_TEST") && redacted.contains("capture-image://"))
precondition(Extraction.imageHost("pandora-pro.oss-cn-beijing.aliyuncs.com") && !Extraction.imageHost("example.org"))
print("PASS export URL redaction")

let dbURL=temp.appendingPathExtension("sqlite")
defer{try? FileManager.default.removeItem(at:dbURL)}
let db=try StudySQLite(url:dbURL)
try db.write(StudyStore.encode(copy),undo:StudyStore.encode(restored))
let persisted=try db.read()
let persistedUndo=try db.readUndo()
let dbOK=try db.integrity()
precondition(persisted != nil && persistedUndo != nil && dbOK)
let restoredDB=try StudyStore.decode(persisted!)
precondition(restoredDB.annotations["1"]?["starred"] as? Bool==true)
let big=temp.appendingPathExtension("large")
defer{try? FileManager.default.removeItem(at:big)}
let bigPrefix=Data("{\"padding\":\"".utf8)+Data(repeating:65,count:8_100_000)+Data("\",\"log\":{\"entries\":".utf8)
let entryBytes=try JSONSerialization.data(withJSONObject:es)
try (bigPrefix+entryBytes+Data("}}".utf8)).write(to:big)
let bigResult=try HARStream.add(big,to:Extraction())
precondition(bigResult.0.matchedCount==1)
try (bigPrefix+entryBytes).write(to:big)
do{_=try HARStream.add(big,to:Extraction());fatalError("truncated HAR accepted")}catch{}
let originalAnalytics=restored.analytics(["9"])
precondition(originalAnalytics["knownWrong"] as? Int==1)
print("PASS SQLite isolated round trip, undo, large HAR validation, statistics")

var manual=Extraction()
try manual.addManual(name:"纸质判断测评",subject:"判断推理",day:Date(),total:40,right:30,wrong:10,seconds:1800)
precondition(manual.stats(Set(manual.cards.keys)).total==40 && manual.wrongs().isEmpty)
let external:Obj=["schema":"huatustudy.practice.v1","source":"synthetic training","practices":[["id":"one","name":"练习","items":[["questionId":"1","correctStatus":2,"myAnswer":"A","standardAnswer":"B","question":["stem":"测试","choices":["甲","乙"]]]]]]]
let externalBytes=try JSONSerialization.data(withJSONObject:external)
let imported=try manual.add(externalBytes);let duplicateExternal=try manual.add(externalBytes)
precondition(imported && !duplicateExternal && manual.cards.count==2 && manual.questions.count==1)
print("PASS manual summaries and standardized practice import")

precondition(ImageCompletion.allowed(URL(string:"https://tiku.huatu.com/sample.png")!))
precondition(!ImageCompletion.allowed(URL(string:"https://tiku.huatu.com.example.org/sample.png")!))
precondition(!ImageCompletion.allowed(URL(string:"http://tiku.huatu.com/sample.png")!))
precondition(!ImageCompletion.allowed(URL(string:"https://user:secret@tiku.huatu.com/sample.png")!))
precondition(!ImageCompletion.allowed(URL(string:"https://tiku.huatu.com:8443/sample.png")!))
precondition(!ImageCompletion.checked(Data("<html>error</html>".utf8),mime:"text/html"))
precondition(!ImageCompletion.checked(Data([137,80,78,71,13,10,26,10]),mime:"image/png"))
let validPNG=Data(base64Encoded:"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aO9sAAAAASUVORK5CYII=")!
var photoModel=Extraction()
let photoURL="https://tiku.huatu.com/sample.png"
photoModel.cards["sample"]=["questions":["q1","q2"]]
photoModel.questions["q1"]=["stem":"<img src=\""+photoURL+"\">"]
photoModel.questions["q2"]=["analysis":"<img src=\""+photoURL+"\">"]
let refs=ImageCompletion.references(photoModel,ids:["sample"])
precondition(refs.count==1 && refs[0].questionIDs==["q1","q2"])
let missingManifest=ImageCompletion.manifest(photoModel,refs:refs)
precondition(missingManifest["missing"] as? Int==1)
if ImageCompletion.checked(validPNG,mime:"image/png"){
    photoModel.storeImage(key:refs[0].key,raw:validPNG.base64EncodedString(),bytes:validPNG)
    precondition(ImageCompletion.manifest(photoModel,refs:refs)["available"] as? Int==1)
}
precondition(Extraction.answerDisplay(2)=="B" && Extraction.answerDisplay([1,3])=="AC")
print("PASS image host guard, corrupt image rejection, reference deduplication, manifest, answer display")

var dated=Extraction()
dated.cards["yesterday"]=["name":"测试","questions":["missing"],"corrects":[2],"createTime":"2026-12-17 09:00:00"]
precondition(dated.reviewDateLabel(["yesterday"])=="2026-12-17")
precondition(dated.missingQuestionRows(["yesterday"]).count==1)
dated.cards["today"]=["questions":[String](),"createTime":"2026-12-18 08:00:00"]
precondition(dated.reviewDateLabel(["yesterday","today"])=="2026-12-17至2026-12-18")
print("PASS date-based export name and missing-question manifest")


// Synthetic daily test shape: two repeated responses, choice and blank question.
// No real HAR, personal answers, credentials or question bank committed.
let dailyEntries=try [
    entry("/q/v4/questions",["singleQuestions":[["id":101,"type":99,"stem":"测试选择","choices":["甲","乙"],"answerList":["2"]],["id":102,"type":137,"stem":"测试填空","answers":[["示例"]],"blankNum":1]]]),
    entry("/p/v1/practices/123456",["idStr":"123456","name":"每日测试","createTime":1797166240153 as Int64,"paper":["questions":[101,102]],"rcount":0,"wcount":1,"ucount":1,"answers":["1","0"],"corrects":[2,0],"subAnswers":[[],[""]],"standardAnswers":[["questionId":101,"answerList":["2"]],["questionId":102,"answers":[["示例"]]]]]),
    entry("/p/v1/practices/reportReadyFlag",["answerId":"123456"])
]
let dailyBytes=try JSONSerialization.data(withJSONObject:["log":["entries":dailyEntries+dailyEntries]])
var daily=Extraction()
let dailyAdded=try daily.add(dailyBytes)
precondition(dailyAdded && daily.cards.count==1 && daily.matchedCount==2 && daily.wrongCount==1)
let dailyItems=(daily.export(wrongOnly:false)["practices"] as! [Obj])[0]["items"] as! [Obj]
precondition(dailyItems[0]["myAnswerLabel"] as? String=="A")
precondition(dailyItems[1]["standardAnswer"] as? [[String]] == [["示例"]])
precondition(dailyItems[1]["correctStatus"] as? Int==0 && dailyItems[1]["mySubAnswers"] != nil)
let dailyRepeat=try daily.add(dailyBytes)
precondition(!dailyRepeat)
var replay=daily
replay.cards=[:]
replay.fingerprints=Set(replay.fingerprints.filter{!$0.hasPrefix("parser13:")})
let repaired=try replay.add(dailyBytes)
precondition(repaired && replay.cards.count==1 && replay.files==1)
let replayAgain=try replay.add(dailyBytes)
precondition(!replayAgain)
print("PASS daily test endpoint, fill blanks, duplicate replay and unanswered status")


// Endpoint-independent regression: arbitrary URL paths and nested wrappers.
let movedEntries=try [
    entry("/future/v99/content",["payload":["nested":["questions":[["questionId":501,"stem":"内容识别","choices":["甲","乙"],"answerList":["1"]]]]]]),
    entry("/future/v99/result",["payload":["attempt":["answerCardId":"future-attempt","paper":["questions":[501]],"answers":["2"],"corrects":[2],"name":"新接口"]]]),
    entry("/future/v99/irrelevant",["id":"not-a-question","name":"无关数据","answers":["1"],"questions":[501]]),
    entry("/future/v99/paper-only",["id":"not-an-attempt","paper":["questions":[501]],"name":"试卷元数据"])
]
var moved=Extraction()
let movedBytes=try JSONSerialization.data(withJSONObject:["log":["entries":movedEntries]])
let movedAdded=try moved.add(movedBytes)
precondition(movedAdded && moved.cards.count==1 && moved.questions.count==1 && moved.matchedCount==1 && moved.wrongCount==1)
precondition(moved.cards["future-attempt"] != nil && moved.unknownResponses==2)
let movedDuplicate=try moved.add(movedBytes)
precondition(!movedDuplicate)
print("PASS content-based recognition, changed endpoint paths, nested wrappers and false-positive rejection")


// Legacy image links retain their exact original cache key, while the outgoing
// request uses HTTPS and the original path/query. Do not permit HTTP networking.
let legacyURL=URL(string:"http://tiku.huatu.com/images/sample%20image.png?width=200&height=90")!
let upgradedURL=ImageCompletion.requestURL(legacyURL)
precondition(upgradedURL?.absoluteString=="https://tiku.huatu.com/images/sample%20image.png?width=200&height=90")
precondition(ImageCompletion.requestURL(URL(string:"http://tiku.huatu.com:80/sample.png")!)?.absoluteString=="https://tiku.huatu.com/sample.png")
precondition(ImageCompletion.requestURL(URL(string:"http://tiku.huatu.com.example.org/sample.png")!)==nil)
precondition(ImageCompletion.requestURL(URL(string:"http://user:secret@tiku.huatu.com/sample.png")!)==nil)
precondition(ImageCompletion.requestURL(URL(string:"http://tiku.huatu.com:8080/sample.png")!)==nil)
precondition(ImageCompletion.requestURL(URL(string:"http://example.org/sample.png")!)==nil)
precondition(Extraction.imageKey(legacyURL.absoluteString) != Extraction.imageKey(upgradedURL!.absoluteString))
var legacyImageModel=Extraction()
legacyImageModel.processEntries([["request":["url":legacyURL.absoluteString],"response":["status":200,"content":["mimeType":"image/png","encoding":"base64","text":validPNG.base64EncodedString()]]]])
precondition(legacyImageModel.imageBase64(Extraction.imageKey(legacyURL.absoluteString))==validPNG.base64EncodedString())
print("PASS legacy HTTP image HTTPS upgrade, original cache key and captured image reuse")


// Offline AI contract tests: never call a live endpoint or use real secrets.
let aiRoot=try AIClient.endpoint("https://example.org","models")
precondition(aiRoot.absoluteString=="https://example.org/v1/models")
let aiVersioned=try AIClient.endpoint("https://example.org/v1/","chat/completions")
precondition(aiVersioned.absoluteString=="https://example.org/v1/chat/completions")
let aiFull=try AIClient.endpoint("https://example.org/custom/v1/chat/completions","models")
precondition(aiFull.absoluteString=="https://example.org/custom/v1/models")
precondition((try? AIClient.endpoint("http://example.org","models"))==nil)
precondition((try? AIClient.endpoint("https://user:pass@example.org","models"))==nil)
precondition(AIClient.modelIDs(["data":[["id":"model-z"],["id":"model-a"],["id":"model-a"]]])==["model-a","model-z"])
precondition(AIClient.piece(["choices":[["delta":["content":"你好"]]]],stream:true)=="你好")
precondition(AIClient.piece(["choices":[["message":["content":"OK"]]]],stream:false)=="OK")
let aiRows=AIQuestion.rows(daily,ids:Set(daily.cards.keys))
precondition(aiRows.count==1 && aiRows[0].status==2)
let aiText=try aiRows[0].userContent("讲题",vision:false)
precondition(aiText is String)
print("PASS AI endpoint normalization, dynamic model list, streaming chunks, question scope and unanswered filtering")


// History must survive re-opening, preserve per-question isolation and progress,
// and replace streamed checkpoints rather than duplicate completed turns.
let historyDir=FileManager.default.temporaryDirectory.appendingPathComponent("huatu-ai-history-"+UUID().uuidString)
defer{try? FileManager.default.removeItem(at:historyDir)}
let history=AIHistoryStore(directory:historyDir)
let historyA=AIHistoryStore.identity(["question","paper-A:15","q15"])
let historyB=AIHistoryStore.identity(["question","paper-A:16","q16"])
let progressKey=AIHistoryStore.identity(["progress","paper-A"])
let userTurn=AIHistoryTurn(role:"user",text:"讲题",provider:"DeepSeek",model:"fixture")
var reply=AIHistoryTurn(role:"assistant",text:"正在",provider:"DeepSeek",model:"fixture",partial:true)
var threadA=AIHistoryThread(id:historyA,title:"第15题",dateLabel:"2026-12-13",turns:[userTurn,reply])
try history.update(threadA,progressKey:progressKey,questionID:historyA)
try history.update(AIHistoryThread(id:historyB,title:"第16题",dateLabel:"2026-12-13",turns:[userTurn]),progressKey:progressKey,questionID:historyB)
reply.text="完整解析";reply.partial=false;threadA.turns=[userTurn,reply]
try history.update(threadA)
let reopenedHistory=try AIHistoryStore(directory:historyDir).load()
precondition(reopenedHistory.threads[historyA]?.turns.count==2 && reopenedHistory.threads[historyA]?.turns.last?.text=="完整解析")
precondition(reopenedHistory.threads[historyB]?.turns.count==1 && reopenedHistory.progress[progressKey]==historyB)
precondition(reopenedHistory.threads[historyA]?.turns.last?.model=="fixture")
let badHistory=Data("invalid json".utf8);try badHistory.write(to:history.file)
do{try history.update(threadA);preconditionFailure("must not overwrite corrupt history")}catch{}
let protectedHistory=try Data(contentsOf:history.file);precondition(protectedHistory==badHistory)
print("PASS persistent isolated AI history, resume progress, checkpoint replacement and corruption protection")
