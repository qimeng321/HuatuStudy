import Foundation
import UIKit
import WebKit

// Render the same sanitized local HTML/MathJax used in question details,
// then paginate with UIKit's print formatter. No remote resources are needed.
@MainActor final class RichPDF: NSObject, WKNavigationDelegate {
    private var loaded:CheckedContinuation<Void,Error>?
    private var web:WKWebView?
    enum Failure:Error{case render,timeout}
    static func document(_ output:Obj,images:[String:String])->String{
        var html="<h1>学情助手 · 学习报告</h1>"
        func text(_ label:String,_ value:Any?)->String{"<p><b>"+RichDocument.escape(label)+"：</b>"+RichDocument.escape(Extraction.value(value))+"</p>"}
        for card in output["practices"] as? [Obj] ?? []{
            html+="<h2>"+RichDocument.escape(Extraction.value(card["name"]))+"</h2>"
            html+=text("题量",card["questionCount"])+text("正确",card["right"])+text("错误",card["wrong"])
            for row in card["items"] as? [Obj] ?? []{
                let q=row["question"] as? Obj ?? [:]
                html+="<hr><h3>第 "+RichDocument.escape(Extraction.value(row["number"]))+" 题 · "+RichDocument.escape(Extraction.value(row["questionId"]))+"</h3>"
                if q.isEmpty{html+="<p>题目详情未捕获。</p>"}
                if let material=q["material"]{html+="<div>"+Extraction.value(material)+"</div>"}
                html+="<div>"+Extraction.value(q["stem"])+"</div>"
                for (i,c) in (q["choices"] as? [String] ?? []).enumerated(){html+="<p><b>"+String(UnicodeScalar(65+min(i,25))!)+".</b> "+c+"</p>"}
                html+=text("我的答案",row["myAnswerLabel"] ?? row["myAnswer"])+text("正确答案",row["standardAnswerLabel"] ?? row["standardAnswer"] ?? q["answer"])+text("作答秒数",row["seconds"])+text("知识点",q["pointsName"])
                html+="<h4>官方解析</h4><div>"+Extraction.value(q["analysis"])+"</div>"
                if let a=row["annotation"] as? Obj{html+=text("个人与AI记录",a)}
            }
        }
        for (id,report) in (output["dailyReports"] as? [String:Obj] ?? [:]).sorted(by:{$0.key<$1.key}){
            html+="<h2>辅导报告 "+RichDocument.escape(id)+"</h2>"
            if let b=try? JSONSerialization.data(withJSONObject:Extraction.redactExport(report),options:[.prettyPrinted,.sortedKeys]),let s=String(data:b,encoding:.utf8){html+="<pre>"+RichDocument.escape(s)+"</pre>"}
        }
        return RichDocument.html(html,images:images,dark:false).replacingOccurrences(of:"</style>",with:"@media print{body{font-size:12px;line-height:1.45}h2,h3,h4{break-after:avoid}tr,img{break-inside:avoid}img{max-height:600px;object-fit:contain}pre{white-space:pre-wrap}} </style>")
    }
    func render(_ html:String,to url:URL)async throws{
        let web=WKWebView(frame:CGRect(x:0,y:0,width:515,height:762),configuration:RichDocument.configuration())
        self.web=web;web.navigationDelegate=self
        defer{web.stopLoading();web.navigationDelegate=nil;self.web=nil}
        try await withCheckedThrowingContinuation{(c:CheckedContinuation<Void,Error>) in
            loaded=c;web.loadHTMLString(html,baseURL:nil)
            DispatchQueue.main.asyncAfter(deadline:.now()+20){[weak self] in self?.finish(Failure.timeout)}
        }
        let ready=try await web.callAsyncJavaScript("if (!window.MathJax || !MathJax.startup || !MathJax.startup.promise) return false; await MathJax.startup.promise; return true;",arguments:[:],in:nil,contentWorld:.page)
        guard ready as? Bool==true else{throw Failure.render}
        let renderer=StudyPrintRenderer();renderer.addPrintFormatter(web.viewPrintFormatter(),startingAtPageAt:0)
        let pages=renderer.numberOfPages
        guard pages>0,pages<=1500 else{throw Failure.render}
        renderer.prepare(forDrawingPages:NSRange(location:0,length:pages))
        let pdf=UIGraphicsPDFRenderer(bounds:renderer.paperRect)
        try pdf.writePDF(to:url){context in for i in 0..<pages{context.beginPage();renderer.drawPage(at:i,in:renderer.paperRect)}}
    }
    private func finish(_ error:Error?=nil){guard let c=loaded else{return};loaded=nil;if let error=error{c.resume(throwing:error)}else{c.resume()}}
    func webView(_ webView:WKWebView,didFinish navigation:WKNavigation!){finish()}
    func webView(_ webView:WKWebView,didFail navigation:WKNavigation!,withError error:Error){finish(error)}
    func webView(_ webView:WKWebView,didFailProvisionalNavigation navigation:WKNavigation!,withError error:Error){finish(error)}
    func webView(_ webView:WKWebView,decidePolicyFor action:WKNavigationAction,decisionHandler:@escaping(WKNavigationActionPolicy)->Void){
        let scheme=action.request.url?.scheme
        decisionHandler(scheme==nil || scheme=="about" || scheme=="data" ? .allow:.cancel)
    }
}
private final class StudyPrintRenderer:UIPrintPageRenderer{
    override var paperRect:CGRect{CGRect(x:0,y:0,width:595,height:842)}
    override var printableRect:CGRect{paperRect.insetBy(dx:40,dy:40)}
}
