import Foundation
enum ReleaseCheck {
    static func latest()async->String{
        guard let url=URL(string:"https://api.github.com/repos/qimeng321/HuatuStudy/releases/latest") else{return "无法检查"}
        do{var req=URLRequest(url:url);req.timeoutInterval=12;req.setValue("application/vnd.github+json",forHTTPHeaderField:"Accept");let (data,response)=try await URLSession.shared.data(for:req);let status=(response as? HTTPURLResponse)?.statusCode ?? 0
            if status==404{return "暂无 GitHub 正式 Release"}
            guard status==200,let obj=try JSONSerialization.jsonObject(with:data) as? Obj,let tag=obj["tag_name"] as? String else{return "检查失败（HTTP \(status)）"}
            return "最新正式发布："+tag
        }catch{return "检查失败，请确认网络连接"}
    }
}
