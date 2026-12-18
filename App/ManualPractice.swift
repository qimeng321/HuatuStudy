import Foundation
import CryptoKit

extension Extraction {
    static func cardTotal(_ card:Obj)->Int{
        if card["summaryOnly"] as? Bool==true{return max(0,card["reportedTotal"] as? Int ?? 0)}
        return (card["questions"] as? [String] ?? []).count
    }
    static func localKey(_ namespace:String,_ id:String)->String{
        namespace+":"+SHA256.hash(data:Data(id.utf8)).map{String(format:"%02x",$0)}.joined()
    }
    mutating func addManual(name:String,subject:String,day:Date,total:Int,right:Int,wrong:Int,seconds:Int?)throws{
        guard !name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,name.count<=300,Self.subjects.contains(subject),total>0,total<=20000,right>=0,wrong>=0,right<=total,wrong<=total-right,seconds.map({$0>=0 && $0<=10_000_000}) ?? true else{throw Failure.invalid}
        let id=Self.localKey("manual",UUID().uuidString)
        var card:Obj=["id":id,"name":name,"subject":subject,"source":"纸质试卷 / 手动汇总","createTime":ISO8601DateFormatter().string(from:day),"summaryOnly":true,"reportedTotal":total,"questions":[String](),"right":right,"wrong":wrong,"unanswered":total-right-wrong]
        if let seconds=seconds{card["expendTime"]=seconds}
        sequence+=1;cards[id]=card;revisions[id]=sequence;track("practice:"+id,old:[:],new:card)
    }
    // Explicit interchange schema for completed practice records, not raw platform responses.
    @discardableResult mutating func importPractice(_ bytes:Data)throws->Bool{
        guard let root=try JSONSerialization.jsonObject(with:bytes) as? Obj,root["schema"] as? String=="huatustudy.practice.v1",let source=root["source"] as? String,!source.isEmpty,source.count<=100,let records=root["practices"] as? [Obj],records.count<=1000 else{throw Failure.invalid}
        let digest=SHA256.hash(data:bytes).map{String(format:"%02x",$0)}.joined()
        if fingerprints.contains(digest){return false}
        let before=(cards.count,questions.count,reports.count,images.count)
        sequence+=1
        for record in records{
            guard let external=Self.id(record["id"]),let name=record["name"] as? String,!name.isEmpty,name.count<=300,let items=record["items"] as? [Obj],!items.isEmpty,items.count<=20000 else{throw Failure.invalid}
            let id=Self.localKey("external",source+"\u{1f}"+external)
            var ids=[String](),answers=[Any](),corrects=[Any](),times=[Any](),standards=[Obj](),right=0,wrong=0,unknown=0
            for row in items{
                guard let externalQ=Self.id(row["questionId"]) else{throw Failure.invalid}
                let qid=Self.localKey("question",source+"\u{1f}"+externalQ)
                ids.append(qid);answers.append(row["myAnswer"] ?? NSNull())
                let state=row["correctStatus"] as? Int
                switch state{case 1:right+=1;case 2:wrong+=1;default:unknown+=1}
                corrects.append(state.map{$0 as Any} ?? NSNull())
                if let t=row["seconds"] as? Double,t.isFinite,t>=0,t<=10_000_000{times.append(t)}else{times.append(NSNull())}
                if let answer=row["standardAnswer"]{standards.append(["questionId":qid,"answerList":answer])}
                if let raw=row["question"] as? Obj{
                    var q=Self.pick(raw,["stem","choices","answer","answerList","analysis","pointsName","difficult","difficultyScore","year","from","type","material","materials"])
                    q["id"]=qid
                    let old=questions[qid] ?? [:],new=old.merging(q.filter{Self.present($0.value)}){_,n in n}
                    track("question:"+qid,old:old,new:new);questions[qid]=new
                    if !Self.equal(old,new){for (cid,c) in cards where (c["questions"] as? [String] ?? []).contains(qid){revisions[cid]=sequence}}
                }
            }
            var card:Obj=["id":id,"name":name,"source":source,"questions":ids,"answers":answers,"corrects":corrects,"times":times,"standardAnswers":standards,"right":right,"wrong":wrong]
            if let date=record["createTime"],Self.date(date) != nil{card["createTime"]=date}
            if let subject=record["subject"] as? String,Self.subjects.contains(subject){card["subject"]=subject}
            // Unknown grading is not the same thing as unanswered.
            card["unknownStatus"]=unknown
            let old=cards[id] ?? trash[id] ?? [:],new=old.merging(card){_,n in n}
            track("practice:"+id,old:old,new:new)
            if trash[id] != nil{trash[id]=new}else{cards[id]=new}
            if !Self.equal(old,new){revisions[id]=sequence}
        }
        fingerprints.insert(digest);files+=1
        finishImport(beforeCards:before.0,beforeQuestions:before.1,beforeReports:before.2,oldImages:before.3,count:0)
        return true
    }
}
