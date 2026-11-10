# 性能测量与结论边界

上一轮全量563590ms，native-harness-adapters为523031ms，其中hook-process阶段466289ms；复制准备约84ms。真实Hook链仍有189次Hook、28次Task和7次其他调用，本次保留原链、全部断言、单次25秒及整套共享900秒，MaxParallel仍为4。

冷加载及函数插桩区分依赖加载和分支处理。一次实际无状态读取中，JSON转换从3次减为2次，最终ALLOW/SAFE_NON_EDIT一致。插桩阶段可相互包含，不能相加为总耗时；单点剖析不能替代真实进程验收。函数查找的微基准不是实际主要开销，未据此修改命令发现行为。

Windows原PhysicalPath与AtomicFile C#代码归一化逐字一致，见evidence/native-source-equivalence.json；仅合并冷进程中的编译调用，新回归验证一次编译、只预载任一类型、重复加载及真实物理解析/原子替换。无磁盘编译缓存、无跨进程权限复用、无原生算法更改。

最终原生合并方案的baseline/candidate/candidate/baseline样本：进程总耗时1499.75/1256.08/1183.50/1242.46ms，均为ALLOW/SAFE_NON_EDIT。样本包含夹具准备与清理，各版本只有两次，区间重叠且负载有变化，不能据此认定稳定百分比提速。原始父报告及四个子报告见evidence/combined-native-measurement.json与combined-native-pair-*。最终全量耗时另在validation.md报告，不把一次观测的差值全部归因于优化。

早期只省身份解析的样本见evidence/hook-measurement.json；其父报告因输出文件命名错误由原工具输出恢复，并明确标注provenance，四份原始子报告未被覆盖。两次剖析脚本构建错误的现场引用以invalid-*材料保留，不作为引擎失败或性能依据。被否决的生命周期拆分试验另保留discarded-split与lifecycle-standalone.log，因其改变原共享超时边界，最终未交付该拆分；这些结果不替代最终全量。
最终全量49/49通过，总耗时540826ms，相比前轮563590ms减少22764ms；本轮新增一个原生加载套件，机器负载及执行顺序不能视为受控相同。native-harness-adapters为482297ms、hook-process为428714ms；原计数189次Hook、28次Task、7次其他命令保持。此为一次全量观测，不承诺稳定收益，不全部归因于编译合并。原始报告见evidence/engine-full/results.json、summary.json及0.stdout.log。
