import SwiftUI
import WebKit
import Foundation

// Captured HTML is rebuilt from a small allowlist. No original URL,
// script, event handler, form, style attribute or executable content survives.
enum RichDocument {
    static let tags=Set("p br div span strong b em i u s del sub sup h1 h2 h3 h4 h5 h6 ul ol li table thead tbody tfoot tr th td caption blockquote pre code hr math mrow mi mn mo mfrac msqrt mroot msup msub msubsup munder mover munderover mtext mtable mtr mtd mfenced mspace mstyle merror menclose semantics annotation".split(separator:" ").map(String.init))
    static let void=Set(["br","hr","mspace"])
    static func escape(_ s:String)->String{s.replacingOccurrences(of:"&",with:"&amp;").replacingOccurrences(of:"<",with:"&lt;").replacingOccurrences(of:">",with:"&gt;").replacingOccurrences(of:"\"",with:"&quot;")}
    static func text(_ s:String)->String{
        var out=escape(s)
        for e in ["amp","lt","gt","quot","apos","nbsp","times","divide","minus","plusmn","le","ge","ne","alpha","beta","gamma","pi","theta","radic","hellip"]{out=out.replacingOccurrences(of:"&amp;"+e+";",with:"&"+e+";")}
        return out.replacingOccurrences(of:"&amp;(#(?:[0-9]{1,7}|x[0-9a-fA-F]{1,6}));",with:"&$1;",options:.regularExpression)
    }
    static func sanitized(_ input:String,images:[String:String])->String{
        let source=input.replacingOccurrences(of:"(?is)<(script|style|iframe|object|embed|svg|template|noscript)\\b[^>]*>.*?</\\1\\s*>",with:"",options:.regularExpression)
        let pattern=try! NSRegularExpression(pattern:"<\\s*(/?)\\s*([A-Za-z][A-Za-z0-9:-]*)\\b([^<>]*)>",options:.caseInsensitive)
        var output="",cursor=source.startIndex
        for m in pattern.matches(in:source,range:NSRange(source.startIndex...,in:source)){
            guard let range=Range(m.range,in:source),let nr=Range(m.range(at:2),in:source),let ar=Range(m.range(at:3),in:source),let cr=Range(m.range(at:1),in:source) else{continue}
            output+=text(String(source[cursor..<range.lowerBound]));cursor=range.upperBound
            let tag=source[nr].lowercased(),attrs=String(source[ar]),close=source[cr]=="/"
            if tag=="img" && !close{
                if let url=Extraction.imageURLs(String(source[range])).first,let raw=images[Extraction.imageKey(url)],let bytes=Data(base64Encoded:raw),Extraction.validImage(bytes){
                    let type=bytes.starts(with:[137,80]) ? "png":bytes.starts(with:[255,216]) ? "jpeg":bytes.starts(with:[71,73]) ? "gif":"webp"
                    output+="<img alt=\"已捕获题图\" src=\"data:image/"+type+";base64,"+raw+"\">"
                }else{output+="<span class=\"missing\">【图片未捕获】</span>"}
                continue
            }
            guard tags.contains(tag) else{continue}
            if close{if !void.contains(tag){output+="</"+tag+">"};continue}
            var safe=""
            if ["th","td"].contains(tag){
                for key in ["colspan","rowspan"]{if let r=attrs.range(of:key+"\\s*=\\s*[\"']?[0-9]{1,2}",options:[.regularExpression,.caseInsensitive]),let n=attrs[r].split(whereSeparator:{$0=="=" || $0=="\"" || $0=="'" || $0==" "}).last,let v=Int(n),(1...30).contains(v){safe+=" "+key+"=\""+String(v)+"\""}}
            }
            if tag=="annotation"{safe+=" encoding=\"application/x-tex\""}
            output+="<"+tag+safe+">"
        }
        output+=text(String(source[cursor...]));return output
    }
    static func html(_ s:String,images:[String:String],dark:Bool)->String{
        let fg=dark ? "#f1f1f4":"#171722",border=dark ? "#45454e":"#d9d9e4"
        return """
        <!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1"><meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; style-src 'unsafe-inline'; font-src data:; connect-src 'none'; frame-src 'none'; object-src 'none'; base-uri 'none'; form-action 'none'"><style>
        html,body{margin:0;padding:0;background:transparent;color:\(fg);font:16px -apple-system,BlinkMacSystemFont,sans-serif;line-height:1.6;overflow-wrap:anywhere}p{margin:0 0 .6em}img{max-width:100%;height:auto;display:block;margin:8px auto}table{border-collapse:collapse;max-width:100%;font-size:14px}td,th{border:1px solid \(border);padding:5px}th{font-weight:600}pre{white-space:pre-wrap}math,mjx-container{max-width:100%;overflow-x:auto}.missing{color:#d28b1d;font-size:13px}
        </style></head><body>\(sanitized(s,images:images))</body></html>
        """
    }
    static let mathScript:String?={guard let u=Bundle.main.url(forResource:"tex-svg",withExtension:"js") else{return nil};return try? String(contentsOf:u,encoding:.utf8)}()
    static let setup=#"""
    window.MathJax={tex:{inlineMath:[['\\(','\\)'],['$','$']],displayMath:[['\\[','\\]'],['$$','$$']],packages:['base','ams','newcommand','noundefined','textmacros']},svg:{fontCache:'local'},options:{enableMenu:false},startup:{typeset:true}};
    """#
    static func configuration()->WKWebViewConfiguration{
        let c=WKWebViewConfiguration();c.websiteDataStore = .nonPersistent();c.preferences.javaScriptCanOpenWindowsAutomatically=false
        c.userContentController.addUserScript(WKUserScript(source:setup,injectionTime:.atDocumentStart,forMainFrameOnly:true))
        if let js=mathScript{c.userContentController.addUserScript(WKUserScript(source:js,injectionTime:.atDocumentEnd,forMainFrameOnly:true))}
        return c
    }
}
struct RichContent:View{
    let text:String
    let images:[String:String]
    @Environment(\.colorScheme) var scheme
    @State private var height:CGFloat=60
    var body:some View{RichBrowser(html:RichDocument.html(text,images:images,dark:scheme == .dark),height:$height).frame(height:max(28,min(height,20000)))}
}
private struct RichBrowser:UIViewRepresentable{
    let html:String
    @Binding var height:CGFloat
    func makeCoordinator()->Coordinator{Coordinator(height:$height)}
    func makeUIView(context:Context)->WKWebView{
        let web=WKWebView(frame:.zero,configuration:RichDocument.configuration())
        web.isOpaque=false;web.backgroundColor = .clear;web.scrollView.backgroundColor = .clear;web.scrollView.isScrollEnabled=false;web.navigationDelegate=context.coordinator
        return web
    }
    func updateUIView(_ web:WKWebView,context:Context){context.coordinator.height=$height;if context.coordinator.last != html{context.coordinator.last=html;web.loadHTMLString(html,baseURL:nil)}}
    final class Coordinator:NSObject,WKNavigationDelegate{
        var height:Binding<CGFloat>;var last=""
        init(height:Binding<CGFloat>){self.height=height}
        func webView(_ webView:WKWebView,decidePolicyFor action:WKNavigationAction,decisionHandler:@escaping(WKNavigationActionPolicy)->Void){let scheme=action.request.url?.scheme;decisionHandler(scheme==nil || scheme=="about" || scheme=="data" ? .allow:.cancel)}
        func webView(_ webView:WKWebView,didFinish navigation:WKNavigation!){
            func measure(){webView.evaluateJavaScript("Math.max(document.body.scrollHeight,document.documentElement.scrollHeight)"){value,_ in if let n=value as? NSNumber{DispatchQueue.main.async{self.height.wrappedValue=CGFloat(truncating:n)+4}}}}
            measure();DispatchQueue.main.asyncAfter(deadline:.now()+0.3){measure()};DispatchQueue.main.asyncAfter(deadline:.now()+1.5){measure()}
        }
    }
}
