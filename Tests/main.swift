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
