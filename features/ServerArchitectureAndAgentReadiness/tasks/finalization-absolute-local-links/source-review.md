# 源码审核与反例

根因：外部协议正则将 Windows 盘符视作 scheme，跳过整条链接；原来的 Join-Path 也不能可靠保持绝对目标语义。修复先区分本地盘符/file URI与外部协议，再用显式文档目录作为相对路径基准。网络路径在文件查询前拒绝，工作区及链接后代限制沿用现有解析器。

新增真实绝对路径回归在旧实现失败，见 [RED](evidence/absolute-links-red.log)，错误为本地绝对链接被跳过。首次修复 [GREEN](evidence/absolute-links-green.log) 通过；独立审核建议后加入带空格文件和localhost拒绝用例，[最终 GREEN](evidence/absolute-links-final-green.log) 通过。之前的全量通过不被用来覆盖本次反例。

review_cleanup 与 review_baseline_delivery 均只读复审 PASS。二者核对盘符/协议分类、本机绝对解析、URI解码后网络检查、工作区边界，以及本机路径/非Windows盘符分支。第一轮建议空格编码和澄清file URI主机名，均已落实并增量复审通过。

最终正式语法 Run ef45510010a04e8a8a230e2e15f6bc3d：101脚本解析通过，退出0、inputsStable=true；命令与原始日志引用在task.json。最终冻结树3dcf3a5f9f16f551807d1a4005c80c1283273047，共235文件，二者逐项摘要核对无漂移。源码PASS不替代后续全量、宿主安装及提交字节检查。

仅Windows真实运行，不声称Linux/macOS实跑；非Windows对Windows盘符返回不可检查是代码及分支契约。正文链接解析仍是有限语法，不承诺完整Markdown。
