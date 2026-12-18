import Foundation

// Store only the parsed, allowlisted study model. Never persist raw HAR or headers.
enum StudyStore {
    static func location() throws -> URL {
        var dir=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("StudyData",isDirectory:true)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        var values=URLResourceValues();values.isExcludedFromBackup=true;try dir.setResourceValues(values)
        return dir.appendingPathComponent("study-v1.json")
    }
    static func load() throws -> Extraction {
        let db=try StudySQLite()
        if let bytes=try db.read(){return try decode(bytes)}
        let url=try location()
        guard FileManager.default.fileExists(atPath:url.path) else{return Extraction()}
        let m=try decode(Data(contentsOf:url))
        try db.write(encode(m),undo:nil)
        return m
    }
    static func loadUndo() throws -> Extraction? {guard let bytes=try StudySQLite().readUndo() else{return nil};return try decode(bytes)}
    static func integrity() throws -> Bool {try StudySQLite().integrity()}
    static func encode(_ m:Extraction) throws -> Data {
        try JSONSerialization.data(withJSONObject:["version":1,"questions":m.questions,"cards":m.cards,"reports":m.reports,"history":m.history,"files":m.files,"entries":m.entries,"skipped":m.skipped,"fingerprints":m.fingerprints.sorted(),"relevant":m.relevant,"missingBodies":m.missingBodies,"rejectedResponses":m.rejectedResponses,"images":m.images,"annotations":m.annotations,"imports":m.imports,"exportsHistory":m.exportsHistory,"trash":m.trash,"unknownResponses":m.unknownResponses,"conflicts":m.conflicts,"revisions":m.revisions,"exportedRevisions":m.exportedRevisions,"sequence":m.sequence,"provenance":m.provenance,"paperMetadata":m.paperMetadata,"reportAnnotations":m.reportAnnotations,"reportRevisions":m.reportRevisions,"exportedReportRevisions":m.exportedReportRevisions])
    }
    static func decode(_ bytes:Data) throws -> Extraction {
        guard let d=try JSONSerialization.jsonObject(with:bytes) as? Obj, d["version"] as? Int==1,
              let q=d["questions"] as? [String:Obj],let c=d["cards"] as? [String:Obj],
              let r=d["reports"] as? [String:Obj],let h=d["history"] as? [String:Obj] else{throw Extraction.Failure.invalid}
        var m=Extraction();m.questions=q;m.cards=c;m.reports=r;m.history=h
        m.files=d["files"] as? Int ?? 0;m.entries=d["entries"] as? Int ?? 0;m.skipped=d["skipped"] as? Int ?? 0;m.fingerprints=Set(d["fingerprints"] as? [String] ?? []);m.relevant=d["relevant"] as? Int ?? 0;m.missingBodies=d["missingBodies"] as? Int ?? 0;m.rejectedResponses=d["rejectedResponses"] as? Int ?? 0
        m.images=d["images"] as? [String:String] ?? [:];m.annotations=d["annotations"] as? [String:Obj] ?? [:];m.imports=d["imports"] as? [Obj] ?? [];m.exportsHistory=d["exportsHistory"] as? [Obj] ?? [];m.trash=d["trash"] as? [String:Obj] ?? [:];m.unknownResponses=d["unknownResponses"] as? Int ?? 0;m.conflicts=d["conflicts"] as? [Obj] ?? [];m.revisions=d["revisions"] as? [String:Int] ?? [:];m.exportedRevisions=d["exportedRevisions"] as? [String:Int] ?? [:];m.sequence=d["sequence"] as? Int ?? 0
        m.provenance=d["provenance"] as? [String:[String:Int]] ?? [:];m.paperMetadata=d["paperMetadata"] as? [String:Obj] ?? [:];m.reportAnnotations=d["reportAnnotations"] as? [String:Obj] ?? [:];m.reportRevisions=d["reportRevisions"] as? [String:Int] ?? [:];m.exportedReportRevisions=d["exportedReportRevisions"] as? [String:Int] ?? [:]
        try m.validateStructure()
        return m
    }
    static func save(_ m:Extraction,undo:Extraction?=nil) throws {
        try StudySQLite().write(encode(m),undo:try undo.map{try encode($0)})
    }
    static func clear() throws {try save(Extraction())}
}
