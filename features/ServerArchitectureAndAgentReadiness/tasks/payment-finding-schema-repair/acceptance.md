# 关闭记录 Schema 修正

T2，依据用户复核修复 PAYMENT-TRIAL-GIT-ENV-001 的关闭记录必填结构。保留原Git隔离修复提交及真实回归编号；补齐repair.feature、repair.regressionRunIds和closure，不改运行器、Schema或导出实现，不增加门禁。

验收使用实际 finding.schema.json 和 export-review.ps1：修复前记录不合法、目标被跳过并有FINDING_UNREADABLE/INCOMPLETE；修复后合法、目标恰好出现一次且关闭依据完整，findingCoverage恢复DECLARED_PATH_SCOPE_ONLY。逐个核对回归编号在原修复任务中真实通过且输入一致、关闭证据文件存在。旧导出保留，新的纠正导出放在本任务。
