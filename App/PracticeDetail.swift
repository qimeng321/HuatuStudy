import SwiftUI

struct PracticeDetail:View {
    let card:Obj
    let questions:[String:Obj]
    @State private var wrongOnly=true
    @State private var missingOnly=false
    var ids:[String]{card["questions"] as? [String] ?? []}
    var body:some View {
        List {
            Section {
                Text(Extraction.value(card["name"])).font(.headline)
                LabeledContent("总题量",value:"\(ids.count)")
                LabeledContent("已匹配",value:"\(ids.filter{questions[$0] != nil}.count)")
                LabeledContent("正确 / 错误",value:"\(Extraction.value(card["right"])) / \(Extraction.value(card["wrong"]))")
                Toggle("只看错题",isOn:$wrongOnly)
                Toggle("只看缺失详情",isOn:$missingOnly)
            }
            Section("题目"){
                ForEach(ids.indices.filter{i in
                    (!wrongOnly || Extraction.at(card["corrects"],i) as? Int == 2) && (!missingOnly || questions[ids[i]]==nil)
                },id:\.self){i in
                    VStack(alignment:.leading,spacing:6){
                        let q=questions[ids[i]]
                        Text("第 \(i+1) 题").font(.headline)
                        if let q=q {Text(Extraction.plain(Extraction.value(q["stem"]))).font(.subheadline).lineLimit(5)}
                        else {Label("缺少题目详情，需补抓解析页面",systemImage:"exclamationmark.triangle").font(.caption).foregroundStyle(.orange)}
                        Text("我的答案：\(Extraction.value(Extraction.at(card["answers"],i)))").font(.caption)
                        Text("题目 ID：\(ids[i])").font(.caption2).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                }
            }
        }.navigationTitle("练习详情")
    }
}

struct CaptureGuide:View {
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        NavigationStack {
            List {
                Section("抓取流程"){
                    Text("1. 在 Reqable 开始你本人学习记录的抓取。")
                    Text("2. 打开华图个性化辅导的每日报告、已完成的练习报告和题目解析页面。")
                    Text("3. 如果题目分批显示，逐页查看需要导出的题目。")
                    Text("4. 停止抓取，导出包含响应正文的 HAR，保存到文件。")
                    Text("5. 回到学情助手，多选导入。若题目缺失，补充导入新的 HAR 即可。")
                }
                Section("隐私与限制"){
                    Text("本工具不登录、不请求华图接口。只处理你主动导入的学习记录；不要公开原始 HAR，其中可能有登录凭据。")
                    Text("目前只保留题目图片链接，不主动联网下载。")
                }
            }.navigationTitle("抓包导入指南").toolbar{ToolbarItem(placement:.cancellationAction){Button("关闭"){dismiss()}}}
        }
    }
}
