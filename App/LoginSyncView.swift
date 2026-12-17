import SwiftUI
import WebKit
import Foundation

struct OfficialLoginBrowser: UIViewRepresentable {
    let browser:WKWebView
    func makeUIView(context:Context)->WKWebView {browser}
    func updateUIView(_ uiView:WKWebView,context:Context) {}
}

final class NoRedirectDelegate:NSObject,URLSessionTaskDelegate {
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping (URLRequest?)->Void) { completionHandler(nil) }
}

@MainActor final class LoginSession:ObservableObject {
    let browser:WKWebView
    @Published var status="请在华图官方网页登录，完成后点击测试。"
    @Published var busy=false
    @Published var denied=false
    @Published var checkResult="尚未检查网页会话"
    init() {
        let config=WKWebViewConfiguration()
        config.websiteDataStore = .default()
        browser=WKWebView(frame:.zero,configuration:config)
        browser.load(URLRequest(url:URL(string:"https://m.v.huatu.com/")!))
        Diagnostics.shared.add(.loginOpened)
    }
    enum SyncError:LocalizedError {
        case course, noSession, rejected(Int), invalid, denied, tooLarge
        var errorDescription:String? {
            switch self {
            case .course:return "请先手动设置课程编号，或从已有 HAR 识别。登录检查不需要课程编号。"
            case .noSession:return "官方网页未提供适用于报告域名的登录会话，暂无法独立同步。"
            case .rejected(let n):return "服务器返回 HTTP \(n)，停止读取。请勿尝试绕过验证。"
            case .invalid:return "服务器未返回预期的报告 JSON，可能是网页登录和 App 授权不兼容。"
            case .denied:return "服务器未授权此请求，已停止同步。"
            case .tooLarge:return "响应过大，已停止同步。"
            }
        }
    }
    func reset() async {
        busy=true
        await withCheckedContinuation { (c:CheckedContinuation<Void,Never>) in
            browser.configuration.websiteDataStore.removeData(ofTypes:WKWebsiteDataStore.allWebsiteDataTypes(),modifiedSince:.distantPast){c.resume()}
        }
        browser.load(URLRequest(url:URL(string:"https://m.v.huatu.com/")!))
        Diagnostics.shared.add(.loginReset)
        denied=false;checkResult="尚未检查网页会话"
        status="本工具内的网页会话已清除。";busy=false
    }
    private func cookies() async -> [HTTPCookie] {
        await withCheckedContinuation { c in browser.configuration.websiteDataStore.httpCookieStore.getAllCookies {c.resume(returning:$0)} }
    }
    // Local session inspection only; does not assert that the user is authenticated.
    func checkSession() async {
        guard !busy else{return}
        busy=true;defer{busy=false}
        let all=await cookies()
        let count=all.filter{c in
            let d=c.domain.lowercased().trimmingCharacters(in:CharacterSet(charactersIn:"."))
            return (d=="huatu.com" || d.hasSuffix(".huatu.com")) && (c.expiresDate.map{$0>Date()} ?? true)
        }.count
        let host=browser.url?.host?.lowercased() ?? ""
        let official=browser.url?.scheme=="https" && (host=="huatu.com" || host.hasSuffix(".huatu.com"))
        Diagnostics.shared.add(.sessionChecked,["webCookies":count,"officialPage":official ? 1:0])
        checkResult=count==0 ? "未发现有效的华图网页会话，请先网页登录。" : "发现 \(count) 个未过期的华图网页 Cookie；是否登录及报告授权仍需官网确认。"
    }
    private func get(_ path:String, _ query:[URLQueryItem]=[]) async throws -> (URL,Data,Obj) {
        var parts=URLComponents();parts.scheme="https";parts.host="ns.huatu.com";parts.path=path
        if !query.isEmpty {parts.queryItems=query}
        guard let url=parts.url else {throw SyncError.invalid}
        // Only reuse cookies belonging to this tool's official web login and
        // matching the exact destination. No HAR credentials, token scraping,
        // client spoofing, certificate bypass, redirects or write requests.
        let allowed=await cookies().filter { c in
            let domain=c.domain.lowercased()
            let host="ns.huatu.com"
            let domainOK=domain==host || (domain.hasPrefix(".") && host.hasSuffix(domain))
            let pathOK=path==c.path || path.hasPrefix(c.path.hasSuffix("/") ? c.path : c.path+"/")
            return domainOK && pathOK && (c.expiresDate.map{$0>Date()} ?? true)
        }
        let endpoint=path=="/c/v1/stage/report/list" ? 1:2
        Diagnostics.shared.add(.requestStarted,["endpoint":endpoint,"matchingCookies":allowed.count])
        guard !allowed.isEmpty else {Diagnostics.shared.add(.noSession,["endpoint":endpoint]);throw SyncError.noSession}
        let cfg=URLSessionConfiguration.ephemeral
        cfg.httpShouldSetCookies=false;cfg.httpCookieStorage=nil;cfg.timeoutIntervalForRequest=20;cfg.timeoutIntervalForResource=30
        let session=URLSession(configuration:cfg,delegate:NoRedirectDelegate(),delegateQueue:nil)
        defer {session.finishTasksAndInvalidate()}
        var request=URLRequest(url:url);request.httpMethod="GET"
        request.setValue("application/json",forHTTPHeaderField:"Accept")
        for (k,v) in HTTPCookie.requestHeaderFields(with:allowed) {request.setValue(v,forHTTPHeaderField:k)}
        let started=Date()
        let (bytes,response)=try await session.data(for:request)
        guard let http=response as? HTTPURLResponse else{throw SyncError.invalid}
        Diagnostics.shared.add(.response,["endpoint":endpoint,"status":http.statusCode,"ms":Int(Date().timeIntervalSince(started)*1000),"bytes":bytes.count,"isJSON":http.mimeType?.lowercased().contains("json")==true ? 1:0])
        guard http.statusCode==200 else{if http.statusCode==401 || http.statusCode==403 {denied=true;Diagnostics.shared.add(.unauthorized,["status":http.statusCode])};throw SyncError.rejected(http.statusCode)}
        guard bytes.count<=10_000_000 else{Diagnostics.shared.add(.responseTooLarge);throw SyncError.tooLarge}
        guard let root=(try? JSONSerialization.jsonObject(with:bytes)) as? Obj else{Diagnostics.shared.add(.invalidResponse);throw SyncError.invalid}
        guard Extraction.id(root["code"])=="1000000" else{denied=true;Diagnostics.shared.add(.unauthorized);throw SyncError.denied}
        guard let data=root["data"] as? Obj else{Diagnostics.shared.add(.invalidResponse);throw SyncError.invalid}
        return (url,bytes,data)
    }
    func sync(course:String,receive:([(URL,Data)])->Void) async {
        guard !busy && !denied else{return}
        busy=true;Diagnostics.shared.add(.syncStarted);defer{busy=false}
        do {
            let number=course.trimmingCharacters(in:.whitespacesAndNewlines)
            guard Extraction.validCourse(number) else{Diagnostics.shared.add(.invalidCourse);throw SyncError.course}
            status="正在测试官方网页会话…"
            let list=try await get("/c/v1/stage/report/list",[.init(name:"goodsNo",value:number),.init(name:"size",value:"20"),.init(name:"page",value:"1")])
            guard let rows=list.2["list"] as? [Obj] else{throw SyncError.invalid}
            receive([(list.0,list.1)])
            let ids=Array(rows.compactMap{Extraction.id($0["reportId"])}.filter{!$0.isEmpty && $0.count<=24 && $0.allSatisfy{$0.isASCII && $0.isNumber}}.prefix(3))
            if ids.isEmpty {Diagnostics.shared.add(.syncFinished,["reports":0]);status="报告列表读取成功，但未找到可同步的报告。";return}
            var completed=0
            for id in ids {
                status="正在读取报告 \(completed+1)/\(ids.count)…"
                let detail=try await get("/c/v1/tutorship/report/detail/"+id)
                guard detail.2["subjectDetail"] != nil || detail.2["finishTaskCount"] != nil else {throw SyncError.invalid}
                receive([(detail.0,detail.1)]);completed += 1;Diagnostics.shared.add(.reportMerged,["count":completed])
                try await Task.sleep(nanoseconds:350_000_000)
            }
            Diagnostics.shared.add(.syncFinished,["reports":completed])
            status="只读同步成功：已读取最近 \(completed) 份辅导报告。逐题练习暂使用 HAR 导入。"
        } catch let error as SyncError {status=error.localizedDescription}
        catch {Diagnostics.shared.add(.transportFailure,["code":(error as NSError).code]);status="连接失败或请求超时，已停止。可继续使用 HAR 导入。"}
    }
}
struct LoginSyncView:View {
    @Environment(\.dismiss) private var dismiss
    @Binding var courseNumber:String
    let onResult:([(URL,Data)])->Void
    @StateObject private var session=LoginSession()
    @State private var showLogs=false
    var body:some View {
        NavigationStack {
            VStack(spacing:8) {
                VStack(alignment:.leading,spacing:8) {
                    Text("官方网页登录 · 只读验证").font(.headline)
                    Text("在下方华图官网正常登录。工具不会读取密码、验证码或其他 App 的登录信息。").font(.caption).foregroundStyle(.secondary)
                    Button("独立检查网页登录会话"){Task{await session.checkSession()}}.buttonStyle(.borderedProminent).disabled(session.busy)
                    Text(session.checkResult).font(.caption).foregroundStyle(.secondary)
                    Divider()
                    TextField("本人课程编号（自动保存，可手动填写）",text:$courseNumber).textInputAutocapitalization(.never).autocorrectionDisabled().textFieldStyle(.roundedBorder)
                    HStack {
                        Button("同步最近报告") {Task {await session.sync(course:courseNumber,receive:onResult)}}.buttonStyle(.bordered).disabled(session.busy || session.denied || !Extraction.validCourse(courseNumber))
                        Button("退出会话",role:.destructive){Task {await session.reset()}}.buttonStyle(.bordered).disabled(session.busy)
                    }
                    if session.denied {Text("报告接口拒绝了本次授权，已停止重复同步。可继续导入 HAR；重新登录后才能再次测试。").font(.caption).foregroundStyle(.orange)}
                    if session.busy {ProgressView()}
                    Button("查看 / 导出软件日志"){showLogs=true}.font(.footnote)
                    Text(session.status).font(.footnote).foregroundStyle(.secondary).textSelection(.enabled)
                }.padding(.horizontal)
                OfficialLoginBrowser(browser:session.browser)
            }.sheet(isPresented:$showLogs){DiagnosticsView()}.navigationTitle("账号连接测试").navigationBarTitleDisplayMode(.inline).toolbar {ToolbarItem(placement:.cancellationAction){Button("关闭"){dismiss()}.disabled(session.busy)}}
        }
    }
}
