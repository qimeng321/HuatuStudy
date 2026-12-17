import Foundation
import zlib

// Restricted ZIP reader: central directory, stored/raw DEFLATE, CRC and limits.
// Never trusts entry paths or extracts arbitrary paths; callers use generated file names.
enum ArchiveFiles {
    enum Failure:Error{case invalid,tooLarge,unsupported}
    static let limit=256_000_000
    static func u16(_ d:Data,_ i:Int)throws->Int{guard i>=0,i+2<=d.count else{throw Failure.invalid};return Int(d[i])|Int(d[i+1])<<8}
    static func u32(_ d:Data,_ i:Int)throws->Int{guard i>=0,i+4<=d.count else{throw Failure.invalid};return Int(d[i])|Int(d[i+1])<<8|Int(d[i+2])<<16|Int(d[i+3])<<24}
    static func crc(_ d:Data)->UInt32{d.withUnsafeBytes{UInt32(crc32(0,$0.bindMemory(to:UInt8.self).baseAddress,uInt(d.count)))}}
    static func inflateRaw(_ d:Data,size:Int)throws->Data{
        guard size>=0,size<=limit,d.count<=Int(UInt32.max) else{throw Failure.tooLarge}
        var stream=z_stream()
        guard inflateInit2_(&stream,-15,ZLIB_VERSION,Int32(MemoryLayout<z_stream>.size))==Z_OK else{throw Failure.invalid}
        defer{inflateEnd(&stream)}
        var output=Data(count:max(1,size))
        let outCount=output.count
        let code=d.withUnsafeBytes{input in output.withUnsafeMutableBytes{out in
            stream.next_in=UnsafeMutablePointer(mutating:input.bindMemory(to:UInt8.self).baseAddress)
            stream.avail_in=uInt(d.count);stream.next_out=out.bindMemory(to:UInt8.self).baseAddress;stream.avail_out=uInt(outCount)
            return inflate(&stream,Z_FINISH)
        }}
        guard code==Z_STREAM_END,Int(stream.total_out)==size else{throw Failure.invalid}
        return Data(output.prefix(size))
    }
    static func entries(_ url:URL,accept:(String)->Bool)throws->[(String,Data)]{
        let size=try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0
        guard size<=limit else{throw Failure.tooLarge}
        let d=try Data(contentsOf:url,options:.mappedIfSafe);guard d.count>=22 else{throw Failure.invalid}
        var end:Int?=nil
        for i in stride(from:d.count-22,through:max(0,d.count-65557),by:-1){if try u32(d,i)==0x06054b50{end=i;break}}
        guard let end=end,try u16(d,end+4)==0,try u16(d,end+6)==0 else{throw Failure.unsupported}
        let count=try u16(d,end+10);guard count<=2000 else{throw Failure.tooLarge}
        var pos=try u32(d,end+16),total=0,out=[(String,Data)]()
        for _ in 0..<count{
            guard try u32(d,pos)==0x02014b50 else{throw Failure.invalid}
            let flags=try u16(d,pos+8),method=try u16(d,pos+10),expectedCRC=try u32(d,pos+16),compressed=try u32(d,pos+20),expanded=try u32(d,pos+24),n=try u16(d,pos+28),extra=try u16(d,pos+30),comment=try u16(d,pos+32),local=try u32(d,pos+42)
            guard pos+46+n+extra+comment<=d.count else{throw Failure.invalid}
            let name=String(data:d.subdata(in:pos+46..<pos+46+n),encoding:.utf8) ?? ""
            pos+=46+n+extra+comment
            if !accept(name) || name.hasSuffix("/"){continue}
            guard flags&1==0,expanded<=limit,total+expanded<=limit else{throw Failure.tooLarge}
            guard try u32(d,local)==0x04034b50 else{throw Failure.invalid}
            let start=try local+30+u16(d,local+26)+u16(d,local+28)
            guard start>=0,compressed>=0,start+compressed<=d.count else{throw Failure.invalid}
            let bytes=d.subdata(in:start..<start+compressed)
            let body:Data
            if method==0{body=bytes}else if method==8{body=try inflateRaw(bytes,size:expanded)}else{throw Failure.unsupported}
            guard body.count==expanded,Int(crc(body))==expectedCRC else{throw Failure.invalid}
            total+=body.count;out.append((name,body))
        }
        return out
    }
    static func write(_ entries:[(String,Data)],to url:URL)throws{
        guard entries.count<65535 else{throw Failure.tooLarge}
        var body=Data(),directory=Data()
        for (name,data) in entries{
            let n=Data(name.utf8),offset=body.count,c=crc(data)
            guard n.count<=65535,data.count<=limit,offset+data.count<=limit else{throw Failure.tooLarge}
            body.le32(0x04034b50);body.le16(20);body.le16(0x800);body.le16(0);body.le16(0);body.le16(33);body.le32(c);body.le32(UInt32(data.count));body.le32(UInt32(data.count));body.le16(UInt16(n.count));body.le16(0);body.append(n);body.append(data)
            directory.le32(0x02014b50);directory.le16(20);directory.le16(20);directory.le16(0x800);directory.le16(0);directory.le16(0);directory.le16(33);directory.le32(c);directory.le32(UInt32(data.count));directory.le32(UInt32(data.count));directory.le16(UInt16(n.count));directory.le16(0);directory.le16(0);directory.le16(0);directory.le16(0);directory.le32(0);directory.le32(UInt32(offset));directory.append(n)
        }
        let offset=body.count;body.append(directory);body.le32(0x06054b50);body.le16(0);body.le16(0);body.le16(UInt16(entries.count));body.le16(UInt16(entries.count));body.le32(UInt32(directory.count));body.le32(UInt32(offset));body.le16(0)
        try body.write(to:url,options:.atomic)
    }
}
private extension Data{
    mutating func le16(_ n:UInt16){append(UInt8(truncatingIfNeeded:n));append(UInt8(truncatingIfNeeded:n>>8))}
    mutating func le32(_ n:UInt32){le16(UInt16(truncatingIfNeeded:n));le16(UInt16(truncatingIfNeeded:n>>16))}
}
enum Workbook {
    static func xml(_ s:String)->String{
        String(s.unicodeScalars.filter{$0.value==9 || $0.value==10 || $0.value==13 || $0.value>=32}).replacingOccurrences(of:"&",with:"&amp;").replacingOccurrences(of:"<",with:"&lt;").replacingOccurrences(of:">",with:"&gt;").replacingOccurrences(of:"\"",with:"&quot;")
    }
    static func write(_ rows:[[String]],to url:URL)throws{
        let content=#"<?xml version="1.0" encoding="UTF-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>"#
        let rel=#"<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>"#
        let book=#"<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="学习统计" sheetId="1" r:id="rId1"/></sheets></workbook>"#
        let bookrel=#"<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/></Relationships>"#
        var sheet=#"<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>"#
        for (i,row) in rows.enumerated(){sheet += "<row r=\"\(i+1)\">";for (j,value) in row.enumerated(){let col=String(UnicodeScalar(65+j)!);let ref=col+String(i+1);if i>0,j>=3,let n=Double(value),n.isFinite{sheet+="<c r=\"\(ref)\"><v>\(n)</v></c>"}else{sheet+="<c r=\"\(ref)\" t=\"inlineStr\"><is><t xml:space=\"preserve\">\(xml(value))</t></is></c>"}};sheet+="</row>"}
        sheet+="</sheetData></worksheet>"
        try ArchiveFiles.write([("[Content_Types].xml",Data(content.utf8)),("_rels/.rels",Data(rel.utf8)),("xl/workbook.xml",Data(book.utf8)),("xl/_rels/workbook.xml.rels",Data(bookrel.utf8)),("xl/worksheets/sheet1.xml",Data(sheet.utf8))],to:url)
    }
}
