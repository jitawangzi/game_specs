// 独立引用检查沿用主生成入口的线程池收尾，避免检查结束后进程继续驻留。
class ConfigReferenceRetry {
    public static void main(String[] args) throws Exception {
        try {
            x.dic.check.DataChecker.main(args);
        } finally {
            x.util.TaskManager.getInstance().shutdown();
        }
    }
}
