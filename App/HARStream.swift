import Foundation
import CryptoKit

// For ordinary HARs validate the complete JSON. For large files, scan a
// bounded object at a time, requiring a complete log.entries array and root.
enum HARStream {
    static let maxFile=Int64(1_073_741_824)
    static let maxEntry=32_000_000
    static func add(_ url:URL,to initial:Extraction,cancel:()->Bool={false}) throws ->(Extraction,Bool){
        let h=try FileHandle(forReadingFrom:url);defer{try? h.close()}
        let size=try h.seekToEnd();guard size<=UInt64(maxFile) else{throw Extraction.Failure.tooLarge};try h.seek(toOffset:0)
        if size<=8_000_000{
            if cancel(){throw CancellationError()}
            var next=initial
            let added=try next.add(h.readToEnd() ?? Data())
            if cancel(){throw CancellationError()}
            return(next,added)
        }
        var hash=SHA256(),first=true
        while let chunk=try h.read(upToCount:262144),!chunk.isEmpty{
            if cancel(){throw CancellationError()}
            hash.update(data:first && chunk.starts(with:[0xEF,0xBB,0xBF]) ? Data(chunk.dropFirst(3)):chunk);first=false
        }
        let digest=hash.finalize().map{String(format:"%02x",$0)}.joined()
        if initial.fingerprints.contains(Extraction.replayKey(digest)){return(initial,false)}
        let replay=initial.fingerprints.contains(digest)
        try h.seek(toOffset:0)
        var m=initial
        let before=(m.cards.count,m.questions.count,m.reports.count,m.images.count)
        m.sequence+=1
        var depth=0,quoted=false,escape=false,keyBytes=[UInt8](),object=Data(),capturing=false,found=false,closed=false,count=0
        var logDepth:Int?=nil,awaitLog=false,awaitEntries=false,started=false,finished=false
        var stack=[UInt8](),lastString="",lastWasString=false
        var expectEntry=true,allowArrayEnd=true
        first=true
        while let chunk=try h.read(upToCount:262144),!chunk.isEmpty{
            if cancel(){throw CancellationError()}
            let bytes=first && chunk.starts(with:[0xEF,0xBB,0xBF]) ? Data(chunk.dropFirst(3)):chunk;first=false
            for b in bytes{
                if capturing{object.append(b);if object.count>maxEntry{throw Extraction.Failure.tooLarge}}
                if quoted{
                    if escape{escape=false;continue}
                    if b==92{escape=true;continue}
                    if b==34{quoted=false;lastString=String(bytes:keyBytes,encoding:.utf8) ?? "";lastWasString=true;keyBytes=[]}
                    else if !found && keyBytes.count<64{keyBytes.append(b)}
                    continue
                }
                if b==32 || b==9 || b==10 || b==13{continue}
                guard !finished else{throw Extraction.Failure.invalid}
                if !started{guard b==123 else{throw Extraction.Failure.invalid};started=true}
                if found && !closed && stack.count==depth && !capturing{
                    if expectEntry{
                        if b==123{capturing=true;object=Data([b]);stack.append(b);expectEntry=false;allowArrayEnd=false;continue}
                        if b==93 && allowArrayEnd{stack.removeLast();closed=true;continue}
                        throw Extraction.Failure.invalid
                    }else{
                        if b==44{expectEntry=true;allowArrayEnd=false;continue}
                        if b==93{stack.removeLast();closed=true;continue}
                        throw Extraction.Failure.invalid
                    }
                }
                if b==34{quoted=true;keyBytes=[];continue}
                if !found && b==58 && lastWasString{
                    awaitLog=lastString=="log" && stack.count==1 && stack.last==123
                    awaitEntries=lastString=="entries" && logDepth==stack.count && stack.last==123
                    lastWasString=false;continue
                }
                if b==123 || b==91 {
                    if awaitLog && b==123{logDepth=stack.count+1}
                    if awaitEntries && b==91{found=true;depth=stack.count+1}
                    awaitLog=false;awaitEntries=false;stack.append(b)
                    guard stack.count<=512 else{throw Extraction.Failure.invalid}
                }else if b==125 || b==93{
                    guard let top=stack.popLast(),(top==123 && b==125)||(top==91 && b==93) else{throw Extraction.Failure.invalid}
                    if capturing && stack.count==depth{
                        guard let entry=try JSONSerialization.jsonObject(with:object) as? Obj else{throw Extraction.Failure.invalid}
                        m.processEntries([entry]);count+=1;object=Data();capturing=false
                    }
                    if let ld=logDepth,stack.count<ld{logDepth=nil}
                    if stack.isEmpty{finished=true}
                }else if !found{awaitLog=false;awaitEntries=false}
                lastWasString=false
            }
        }
        guard found && closed && finished && stack.isEmpty && !quoted && !capturing else{throw Extraction.Failure.invalid}
        if cancel(){throw CancellationError()}
        if !replay{m.files+=1;m.entries+=count};m.fingerprints.insert(digest);m.fingerprints.insert(Extraction.replayKey(digest))
        m.finishImport(beforeCards:before.0,beforeQuestions:before.1,beforeReports:before.2,oldImages:before.3,count:count)
        return(m,true)
    }
}
