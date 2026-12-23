# 发布 macOS 更新

标准版仅面向 Apple Silicon。silence bench 空椅默录 使用 Sparkle 的签名版本清单，地址为 GitHub Releases 的 `latest/download/appcast.xml`。应用只会安装与当前应用标识匹配、构建号更高且签名验证成功的更新。

应用包名称取自 `Info.plist` 中的 `CFBundleDisplayName`。更新时保留原有应用标识和签名密钥。

## 准备

在受信任的发布 Mac 上操作。签名工具从登录钥匙串读取名为 `io.github.betacatsling.Folio` 的 Sparkle 密钥。妥善备份密钥，切勿提交私钥或把它写入日志。分支项目应使用独立的应用标识、密钥和清单地址。

1. 修改 `Info.plist` 中的展示版本和递增的 `CFBundleVersion`。先从干净的工作区构建并核对版本。
2. 运行 `./Tools/package-release.sh`。脚本执行测试、构建标准应用、验证公钥、打包、签名并复验 ZIP 和 XML。在 `.build/releases/<版本>/` 查看结果。
3. 将通过检查的提交推送到 GitHub。为该提交创建与展示版本匹配的 `v<版本>` Release 草稿，上传对应 ZIP、`appcast.xml` 和 `SHA256SUMS`。核对文件名和链接后发布为最新稳定版。已签名的 XML 和压缩包不得改写。
4. 从 GitHub 下载附件，运行 `shasum -a 256 -c SHA256SUMS`。在旧版点击「检查更新」，确认能下载、重启并显示新版本，再检查一次应提示已是最新版本。

GitHub Actions 对分支推送和拉取请求执行构建与测试。更新签名只在发布 Mac 上完成。Sparkle 的更新签名和 Apple Developer ID 签名相互独立，当前发行包使用本机临时签名，未经 Apple 公证。
