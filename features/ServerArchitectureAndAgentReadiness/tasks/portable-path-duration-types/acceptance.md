# 范围与验收

默认T2，修复用户对87cc166指出的P2/P3，不新增门禁、不减少测试或放宽超时。

P2：附件绝对路径反例从当前临时目录生成，再用ConvertTo-Json序列化数组，Assert本机IsPathRooted成立。保留所有非法清单和越界断言。Unix Path.IsPathRooted只检查开头目录分隔符，C:/escape不能作为跨平台绝对路径；依据用户给出的.NET源码：https://raw.githubusercontent.com/dotnet/runtime/main/src/libraries/System.Private.CoreLib/src/System/IO/Path.Unix.cs 。本轮未实际运行Linux/macOS，不把源码审查当平台实测。

P3：DurationMs拒绝bool，true/false均走无效报告提示和名称顺序回退。回归检查输出警告、schedule.json策略/诊断、所有原测试仍执行且真实失败退出码保留。仅排序提示受影响，不改900秒默认预算或测试结果语义。

旧87cc166运行器配新回归在隔离目录复现布尔问题；当前定向、冻结全量、安装后与干净检出验证分别记录。独立审核通过后按既有授权分仓交付。
