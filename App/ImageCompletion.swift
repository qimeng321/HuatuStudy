import Foundation
import ImageIO

// Only user-requested retrieval of original HTTPS image references. No cookies,
// auth headers, credential storage, redirects or retries of denied access.
enum ImageCompletion {
    static let hosts:Set<String>=["pandora-pro.oss-cn-beijing.aliyuncs.com","1320314099.vod-qcloud.com","oss-xcp-backend.huatu.com","tiku.huatu.com"]
    static let maxBytes=8_000_000
    static let cacheLimit=80_000_000
    static func allowed(_ url:URL)->Bool{
        guard let c=URLComponents(url:url,resolvingAgainstBaseURL:false),c.scheme?.lowercased()=="https",let h=c.host?.lowercased(),hosts.contains(h),c.user==nil,c.password==nil,c.port==nil || c.port==443,c.fragment==nil else{return false}
        return true
    }
    // Upgrade only the observed legacy public image host. Never send HTTP requests,
    // never rewrite the original reference or its cache key.
    static func requestURL(_ original:URL)->URL?{
        if allowed(original){return original}
        guard var c=URLComponents(url:original,resolvingAgainstBaseURL:false),
              c.scheme?.lowercased()=="http",c.host?.lowercased()=="tiku.huatu.com",
              c.user==nil,c.password==nil,c.port==nil || c.port==80,c.fragment==nil else{return nil}
        c.scheme="https";c.port=nil
        guard let u=c.url,allowed(u) else{return nil}
        return u
    }
    static func checked(_ data:Data,mime:String?)->Bool{
        guard data.count<=maxBytes,Extraction.validImage(data),mime.map({Extraction.allowedImage($0) || $0.lowercased()=="application/octet-stream"}) ?? true,
              let source=CGImageSourceCreateWithData(data as CFData,nil),CGImageSourceGetCount(source)>0,
              CGImageSourceGetStatus(source) == .statusComplete,
              let props=CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
              let w=props[kCGImagePropertyPixelWidth] as? Int,let h=props[kCGImagePropertyPixelHeight] as? Int,w>0,h>0,w<=12000,h<=12000,Int64(w)*Int64(h)<=24_000_000 else{return false}
        return CGImageSourceCreateImageAtIndex(source,0,nil) != nil
    }
    struct Reference{
        let key:String
        let url:String
        let questionIDs:[String]
    }
    static func references(_ m:Extraction,ids:Set<String>)->[Reference]{
        let qids=Set(ids.flatMap{m.cards[$0]?["questions"] as? [String] ?? []})
        var map=[String:(String,Set<String>)]()
        for q in qids.sorted(){for u in Extraction.imageURLs(m.questions[q] ?? [:]){
            let key=Extraction.imageKey(u)
            var entry=map[key] ?? (u,Set<String>());entry.1.insert(q);map[key]=entry
        }}
        return map.keys.sorted().compactMap{k in map[k].map{Reference(key:k,url:$0.0,questionIDs:$0.1.sorted())}}
    }
    static func manifest(_ model:Extraction,refs:[Reference],failures:[String:String]=[:])->Obj{
        let rows:[Obj]=refs.map{r in
            let raw=model.imageBase64(r.key)
            let data=raw.flatMap{Data(base64Encoded:$0)}
            let valid=data.map{checked($0,mime:nil)} ?? false
            var row:Obj=["imageKey":r.key,"questionIds":r.questionIDs,"status":valid ? "available":"missing"]
            if valid,let d=data{row["file"]="images/"+r.key+"."+fileExtension(d);row["bytes"]=d.count}
            else{row["reason"]=failures[r.key] ?? "未捕获或尚未下载"}
            return row
        }
        let count=rows.filter{$0["status"] as? String=="available"}.count
        let missing=rows.filter{$0["status"] as? String=="missing"}
        return ["required":rows.count,"available":count,"missing":rows.count-count,"affectedQuestionIds":Set(missing.flatMap{$0["questionIds"] as? [String] ?? []}).sorted(),"images":rows]
    }
    static func fileExtension(_ data:Data)->String{data.starts(with:[137,80]) ? "png":data.starts(with:[255,216]) ? "jpg":data.starts(with:[71,73]) ? "gif":"webp"}
    enum Result{case data(Data);case failure(String)}
    final class NoRedirect:NSObject,URLSessionTaskDelegate{
        func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping(URLRequest?)->Void){completionHandler(nil)}
    }
    static func session()->URLSession{
        let cfg=URLSessionConfiguration.ephemeral
        cfg.httpCookieStorage=nil;cfg.httpShouldSetCookies=false;cfg.urlCredentialStorage=nil;cfg.urlCache=nil
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.timeoutIntervalForRequest=10;cfg.timeoutIntervalForResource=18;cfg.httpMaximumConnectionsPerHost=4
        return URLSession(configuration:cfg,delegate:NoRedirect(),delegateQueue:nil)
    }
    static func fetch(_ ref:Reference,session:URLSession)async->Result{
        guard let original=URL(string:ref.url),let url=requestURL(original) else{return .failure("不支持的图片地址")}
        let upgraded=original.scheme?.lowercased()=="http"
        let prefix=upgraded ? "HTTP转HTTPS后：":""
        var req=URLRequest(url:url);req.httpMethod="GET";req.setValue("image/png,image/jpeg,image/gif,image/webp,application/octet-stream",forHTTPHeaderField:"Accept")
        do{
            let (stream,response)=try await session.bytes(for:req)
            guard let http=response as? HTTPURLResponse else{return .failure("无HTTP响应")}
            guard http.statusCode==200 else{return .failure(prefix+"HTTP \(http.statusCode)")}
            guard response.expectedContentLength<=Int64(maxBytes) else{return .failure("超过单张8MB限制")}
            var data=Data()
            for try await b in stream{if Task.isCancelled{return .failure("已取消")};guard data.count<maxBytes else{return .failure("超过单张8MB限制")};data.append(b)}
            guard checked(data,mime:response.mimeType) else{return .failure("图片格式、尺寸或完整性校验失败")}
            return .data(data)
        }catch let e as URLError{return .failure(prefix+"网络错误 \(e.code.rawValue)")}
        catch{return .failure("下载失败")}
    }
    static func batch(_ refs:[Reference],session:URLSession)async->[(Reference,Result)]{
        await withTaskGroup(of:(Reference,Result).self){group in
            for ref in refs{group.addTask{(ref,await fetch(ref,session:session))}}
            var results=[(Reference,Result)]();for await r in group{results.append(r)};return results
        }
    }
}
