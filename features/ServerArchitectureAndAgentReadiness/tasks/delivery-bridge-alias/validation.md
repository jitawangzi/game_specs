# 工作区别名交付衔接
默认T2。用户真实junction反例见evidence/user-reproduction.json。工作区已物理化而包仍保留别名，导致词法相对路径越界。补修对已发布输出目录逐级解析物理身份，再计算清单相对路径，仍由原Resolve-AiSopReviewChild检查范围。
真实回归创建工作区别名，从别名路径打包，提交临时Git后直接使用返回参数核对COMMITTED；真正外部包仍available=false、arguments=null。保留原污染Git、链接、清单、并发发布和输入稳定测试。当前Windows定向通过，Linux/macOS未实跑。全量、双审和安装交付结果待完成后记录。
