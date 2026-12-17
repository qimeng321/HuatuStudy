# 学情助手 · HuatuStudy 0.1.1

个人学习数据本地整理工具，与华图及 ChatGPT 无官方隶属关系。

- 从“文件”选择一份或多份 Reqable HAR（支持无扩展名的 HAR）。
- 合并已完成练习答题卡、试题详情、每日报告及历史列表。按题目 ID 和答题卡 ID 匹配。
- JSON / Markdown 导出；可仅导出错题；通过系统分享菜单发送文件。
- 不连接华图接口，不索取账号密码，不上传 HAR。图片暂保留链接，不下载。
- 导出前请核对正文与链接是否包含隐私信息。仅用于本人学习，勿公开传播题库。
- 会话内保留数据，关闭 App 后需重新导入。

## 编译与安装

GitHub Actions 的 Build unsigned iOS IPA 工作流在推送 main 时运行，也可手动运行。成功后在运行页面 Artifacts 下载 HuatuStudy-unsigned-ipa，解压取得 IPA。需自行合法签名后安装。最低 iOS 17。

本地需要 macOS、Xcode 与 XcodeGen。运行 xcodegen generate 后打开生成的工程。CI 仅使用人工构造测试样本。

## 0.1.1

修复文件导入：使用 UIKit 复制式文件选择器，支持无扩展名、HAR、JSON；注册 HAR/JSON 文档入口；在授权范围内及时读取文件，增加失败提示及无有效数据提示。真实设备导入待验收。
