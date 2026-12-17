import Foundation
import CryptoKit

// Reads the log.entries array one object at a time. No whole-file JSON allocation.
enum HARStream {
    static let maxFile=Int64(1_073_741_824)
    static let maxEntry=32_000_000
    static func add(_ url:URL,to initial:Extraction,cancel:()->Bool={false}) throws ->(Extraction,Bool){
        let h=try FileHandle(forReadingFrom:url);defer{try? h.close()}
        let size=try h.seekToEnd();guard size<=UInt64(maxFile) else{throw Extraction.Failure.tooLarge};try h.seek(toOffset:0)
        var hash=SHA256();var first=true
        while let chunk=try h.read(upToCount:262144),!chunk.isEmpty{if cancel(){throw CancellationError()};if first && chunk.starts(with:[0xEF,0xBB,0xBF]){hash.update(data:Data(chunk.dropFirst(3)))}else{hash.update(data:chunk)};first=false}
        let digest=hash.finalize().map{String(format:"%02x",$0)}.joined()
        if initial.fingerprints.contains(digest){return(initial,false)}
        try h.seek(toOffset:0)
        var m=initial
        let before=(m.cards.count,m.questions.count,m.reports.count,m.images.count)
        m.sequence+=1
        var depth=0, quoted=false, escape=false, keyBytes=[UInt8](),pendingKey="",object=Data(),capturing=false,found=false,closed=false,count=0
        var logDepth:Int?=nil,awaitLog=false,awaitEntries=false
        var stack=[UInt8](),lastString="",lastWasString=false
        var batch=[Obj]()
        while let chunk=try h.read(upToCount:262144),!chunk.isEmpty{
            if cancel(){throw CancellationError()}
            for b in chunk{
                if closed{continue}
                if capturing{object.append(b);if object.count>maxEntry{throw Extraction.Failure.tooLarge}}
                if quoted{
                    if escape{escape=false;if !found && keyBytes.count<64{keyBytes.append(b)};continue}
                    if b==92{escape=true;continue}
                    if b==34{quoted=false;lastString=String(bytes:keyBytes,encoding:.utf8) ?? "";lastWasString=true;keyBytes=[]}
                    else if !found && keyBytes.count<64{keyBytes.append(b)}
                    continue
                }
                if b==34{quoted=true;keyBytes=[];continue}
                if b==32 || b==9 || b==10 || b==13{continue}
                if !found && b==58 && lastWasString{
                    awaitLog=lastString=="log" && stack.count==1 && stack.last==123
                    awaitEntries=lastString=="entries" && logDepth==stack.count && stack.last==123
                    lastWasString=false;continue
                }
                if b==123 || b==91 {
                    if awaitLog && b==123{logDepth=stack.count+1}
                    if awaitEntries && b==91{found=true;depth=stack.count+1}
                    awaitLog=false;awaitEntries=false
                    if found && stack.count==depth && b==123{capturing=true;object=Data([b])}
                    stack.append(b)
                }else if b==125 || b==93{
                    guard let top=stack.popLast(),(top==123 && b==125)||(top==91 && b==93) else{throw Extraction.Failure.invalid}
                    if capturing && stack.count==depth{
                        guard let e=try JSONSerialization.jsonObject(with:object) as? Obj else{throw Extraction.Failure.invalid}
                        batch.append(e);count+=1;object=Data();capturing=false
                        if batch.count>=16{m.processEntries(batch);batch=[]}
                    }
                    if found && stack.count==depth-1 && b==93{closed=true}
                }else if !found{awaitLog=false;awaitEntries=false}
                lastWasString=false
            }
        }
        guard found && closed && !capturing else{throw Extraction.Failure.invalid}
        m.processEntries(batch);m.files+=1;m.entries+=count;m.fingerprints.insert(digest)
        m.finishImport(beforeCards:before.0,beforeQuestions:before.1,beforeReports:before.2,oldImages:before.3,count:count)
        return(m,true)
    }
}
