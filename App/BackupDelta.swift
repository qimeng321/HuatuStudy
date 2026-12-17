import Foundation
import CryptoKit

enum BackupDelta {
    static func canonical(_ obj:Obj)throws->Data{try JSONSerialization.data(withJSONObject:obj,options:[.sortedKeys,.withoutEscapingSlashes])}
    static func hash(_ obj:Obj)throws->String{SHA256.hash(data:try canonical(obj)).map{String(format:"%02x",$0)}.joined()}
    static func object(_ data:Data)throws->Obj{guard let o=try JSONSerialization.jsonObject(with:data) as? Obj else{throw Extraction.Failure.invalid};return o}
    static func create(base:Data,current:Data)throws->Data{
        let a=try object(base),b=try object(current)
        _=try StudyStore.decode(base);_=try StudyStore.decode(current)
        var set=Obj(),remove=[String](),groups=Obj()
        for k in Set(a.keys).union(b.keys){
            guard let new=b[k] else{remove.append(k);continue}
            if let old=a[k],Extraction.equal(old,new){continue}
            if let old=a[k] as? Obj,let next=new as? Obj{
                var changes=Obj();var deleted=[String]()
                for id in Set(old.keys).union(next.keys){
                    guard let v=next[id] else{deleted.append(id);continue}
                    if old[id].map({!Extraction.equal($0,v)}) ?? true{changes[id]=v}
                }
                groups[k]=["set":changes,"remove":deleted]
            }else{set[k]=new}
        }
        return try canonical(["schema":"huatustudy.delta.v1","base":try hash(a),"result":try hash(b),"set":set,"remove":remove,"groups":groups])
    }
    static func apply(_ delta:Data,to base:Data)throws->Data{
        let d=try object(delta);var root=try object(base)
        guard d["schema"] as? String=="huatustudy.delta.v1",d["base"] as? String == (try hash(root)) else{throw Extraction.Failure.invalid}
        for k in d["remove"] as? [String] ?? []{root.removeValue(forKey:k)}
        for (k,v) in d["set"] as? Obj ?? [:]{root[k]=v}
        for (k,v) in d["groups"] as? [String:Obj] ?? [:]{var g=root[k] as? Obj ?? [:];for id in v["remove"] as? [String] ?? []{g.removeValue(forKey:id)};for (id,value) in v["set"] as? Obj ?? [:]{g[id]=value};root[k]=g}
        guard d["result"] as? String == (try hash(root)) else{throw Extraction.Failure.invalid}
        let bytes=try canonical(root);_=try StudyStore.decode(bytes);return bytes
    }
}
