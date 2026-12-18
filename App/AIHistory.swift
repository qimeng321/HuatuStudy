import Foundation
import CryptoKit

struct AIHistoryTurn:Codable,Identifiable,Equatable{
    var id=UUID()
    let role:String
    var text:String
    let provider:String
    let model:String
    var date=Date()
    var partial=false
}
struct AIHistoryThread:Codable,Identifiable,Equatable{
    let id:String
    var title:String
    var dateLabel:String
    var turns:[AIHistoryTurn]=[]
    var updated=Date()
    var tokenCount=0
}
struct AIHistoryDocument:Codable{
    var threads:[String:AIHistoryThread]=[:]
    var progress:[String:String]=[:]
}
// Independent local file: never part of the HAR archive, AI export, or credentials.
final class AIHistoryStore{
    let directory:URL
    init(directory:URL?=nil){
        self.directory=directory ?? FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("AIHistory",isDirectory:true)
    }
    var file:URL{directory.appendingPathComponent("history-v1.json")}
    static func identity(_ parts:[String])->String{
        let encoded=(try? JSONEncoder().encode(parts)) ?? Data()
        return SHA256.hash(data:encoded).map{String(format:"%02x",$0)}.joined()
    }
    func load()throws->AIHistoryDocument{
        guard FileManager.default.fileExists(atPath:file.path) else{return AIHistoryDocument()}
        return try JSONDecoder().decode(AIHistoryDocument.self,from:Data(contentsOf:file))
    }
    func save(_ document:AIHistoryDocument)throws{
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        let data=try JSONEncoder().encode(document)
        // Atomic replacement. Never overwrite a document whose initial read failed.
        #if os(iOS)
        try data.write(to:file,options:[.atomic,.completeFileProtectionUnlessOpen])
        #else
        try data.write(to:file,options:.atomic)
        #endif
    }
    func update(_ thread:AIHistoryThread,progressKey:String?=nil,questionID:String?=nil)throws{
        var doc=try load()
        doc.threads[thread.id]=thread
        if let key=progressKey,let question=questionID{doc.progress[key]=question}
        try save(doc)
    }
    func remember(_ scope:String,questionID:String)throws{
        var doc=try load();doc.progress[scope]=questionID;try save(doc)
    }
}
