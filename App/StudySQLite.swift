import Foundation
import SQLite3

// One transaction replaces normalized records plus metadata and the optional undo snapshot.
final class StudySQLite {
    private var db:OpaquePointer?
    private let transient=unsafeBitCast(-1,to:sqlite3_destructor_type.self)
    enum Failure:Error{case database}
    init(url customURL:URL?=nil) throws {
        let url:URL
        if let customURL=customURL{url=customURL}else{url=try StudyStore.location().deletingLastPathComponent().appendingPathComponent("study-v2.sqlite")}
        guard sqlite3_open_v2(url.path,&db,SQLITE_OPEN_CREATE|SQLITE_OPEN_READWRITE|SQLITE_OPEN_FULLMUTEX,nil)==SQLITE_OK else{if let db=db{sqlite3_close(db)};db=nil;throw Failure.database}
        sqlite3_busy_timeout(db,5000)
        try exec("PRAGMA journal_mode=DELETE; PRAGMA synchronous=FULL; PRAGMA secure_delete=ON; CREATE TABLE IF NOT EXISTS meta (key TEXT PRIMARY KEY, payload BLOB NOT NULL); CREATE TABLE IF NOT EXISTS records (kind TEXT NOT NULL, id TEXT NOT NULL, payload BLOB NOT NULL, PRIMARY KEY(kind,id));")
    }
    deinit{if let db=db{sqlite3_close(db)}}
    private func exec(_ sql:String)throws{guard sqlite3_exec(db,sql,nil,nil,nil)==SQLITE_OK else{throw Failure.database}}
    private func statement(_ sql:String)throws->OpaquePointer{var st:OpaquePointer?;guard sqlite3_prepare_v2(db,sql,-1,&st,nil)==SQLITE_OK,let st=st else{throw Failure.database};return st}
    private func bind(_ s:String,_ st:OpaquePointer,_ i:Int32)throws{guard s.withCString({sqlite3_bind_text(st,i,$0,-1,transient)})==SQLITE_OK else{throw Failure.database}}
    private func bind(_ d:Data,_ st:OpaquePointer,_ i:Int32)throws{guard d.count<=Int(Int32.max),d.withUnsafeBytes({sqlite3_bind_blob(st,i,$0.baseAddress,Int32(d.count),transient)})==SQLITE_OK else{throw Failure.database}}
    private func blob(_ st:OpaquePointer,_ i:Int32)->Data{let n=Int(sqlite3_column_bytes(st,i));guard n>0,let p=sqlite3_column_blob(st,i) else{return Data()};return Data(bytes:p,count:n)}
    private func put(_ key:String,_ payload:Data)throws{let st=try statement("INSERT OR REPLACE INTO meta VALUES(?,?)");defer{sqlite3_finalize(st)};try bind(key,st,1);try bind(payload,st,2);guard sqlite3_step(st)==SQLITE_DONE else{throw Failure.database}}
    private func meta(_ key:String)throws->Data?{let st=try statement("SELECT payload FROM meta WHERE key=?");defer{sqlite3_finalize(st)};try bind(key,st,1);let code=sqlite3_step(st);if code==SQLITE_DONE{return nil};guard code==SQLITE_ROW else{throw Failure.database};return blob(st,0)}
    static let groups=["questions","cards","reports","history","images","annotations","trash","provenance","paperMetadata","reportAnnotations"]
    func write(_ data:Data,undo:Data?)throws{
        guard var root=try JSONSerialization.jsonObject(with:data) as? Obj else{throw Failure.database}
        try exec("BEGIN IMMEDIATE")
        do{
            try exec("DELETE FROM records; DELETE FROM meta;")
            let st=try statement("INSERT INTO records VALUES(?,?,?)");defer{sqlite3_finalize(st)}
            for group in Self.groups{
                let values=root.removeValue(forKey:group) as? Obj ?? [:]
                for (id,value) in values{
                    sqlite3_reset(st);sqlite3_clear_bindings(st)
                    try bind(group,st,1);try bind(id,st,2);try bind(JSONSerialization.data(withJSONObject:value,options:.fragmentsAllowed),st,3)
                    guard sqlite3_step(st)==SQLITE_DONE else{throw Failure.database}
                }
            }
            try put("state",JSONSerialization.data(withJSONObject:root))
            if let undo=undo{try put("undo",undo)}
            try exec("COMMIT")
        }catch{try? exec("ROLLBACK");throw error}
    }
    func read()throws->Data?{
        guard let bytes=try meta("state") else{return nil}
        guard var root=try JSONSerialization.jsonObject(with:bytes) as? Obj else{throw Failure.database}
        var groups=[String:Obj]();for g in Self.groups{groups[g]=[:]}
        let st=try statement("SELECT kind,id,payload FROM records");defer{sqlite3_finalize(st)}
        while true{let code=sqlite3_step(st);if code==SQLITE_DONE{break};guard code==SQLITE_ROW,let k=sqlite3_column_text(st,0),let i=sqlite3_column_text(st,1) else{throw Failure.database}
            let kind=String(cString:k),id=String(cString:i)
            if groups[kind] != nil{groups[kind]?[id]=try JSONSerialization.jsonObject(with:blob(st,2),options:.fragmentsAllowed)}
        }
        for (key,value) in groups{root[key]=value}
        return try JSONSerialization.data(withJSONObject:root)
    }
    func readUndo()throws->Data?{try meta("undo")}
    func integrity()throws->Bool{let st=try statement("PRAGMA integrity_check");defer{sqlite3_finalize(st)};guard sqlite3_step(st)==SQLITE_ROW,let v=sqlite3_column_text(st,0) else{throw Failure.database};return String(cString:v)=="ok"}
}
