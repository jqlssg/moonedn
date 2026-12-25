# 验证方法

`boundaries_wbtest.mbt` 复现同预算下的读取、编辑与输出边界。可用 `moon test --deny-warn --target wasm-gc` 随全套回归运行。重点覆盖：补充平面字符、原始换行、极小 token 与整体输出限额、百万字符之后的诊断、重复项位置、路径和预期值、普通 JSON 整数累计长度、超过 65,536 的精确数字和时间小数秒，以及千键配置的两种顺序。保真 JSON 额外检查浮点值在完整封装恰好放得下和少一个单元时的行为，覆盖嵌套映射、标签及负零。对无法容纳的输出，测试要求写出阶段明确返回 `Limit`，而不是接收截断或不可重读的结果。

基础测试使用手写规范案例，覆盖合法输入、坏输入、边界和资源限制。`integration_test.mbt` 使用外部包视角调用公开 API，四个 examples 有真实结果断言。

`tools/generate_differential.py` 用固定随机种子构造 200 个自有 EDN 文本，通过独立 Python `edn_format==0.7.5` 获得预期值，然后生成 MoonBit 测试。比较共同支持的基础值和容器，不把该参考实现的 ratio、namespaced maps 或宽松校验当成标准。复杂 tag、精确大整数和 Unicode 字符通过另外的规范案例检验。

`properties_wbtest.mbt` 中另有 2,000 组包含整数、大整数、精确十进制、浮点和补充平面字符的嵌套值，执行 EDN 往返、tagged JSON 往返和空事务不变性。它们补充独立预期，不替代它。

验收新增用例先证明旧实现的具体问题，再保留正确性回归；已修复公开 equality 校验绕过、手工字符代理码点及普通 JSON 数值投影不对称问题。没有性能提升或覆盖率百分比声明。

CI 固定发布工具链并运行 wasm-gc、wasm、js、native 的 check/build/test 和四个示例。每次源代码变化需以同一提交重新验证；旧 CI 不证明新提交通过。发布后在独立无凭据且无旧依赖缓存的消费者验证精确版本。

`tags_rfc3339_wbtest.mbt` 覆盖标准时间值、精确小数、偏移元信息保留、重复检测、手工 tag 写入及错误输入；`inst_oracle_wbtest.mbt` 含 435 个可由 `tools/generate_inst_vectors.py --check` 重算的独立预期，含 135 个全历史闰秒偏移案例、300 个 Python 公历计算案例。使用 `--iers-file` 可直接核对最新官方事件与实现；具体来源与边界见 inst-compatibility.md。

负零回归及独立 binary64 样本见 [数值保真说明](numeric-compatibility.md)。276 个浮点向量与 435 个时间向量、200 个 EDN 差分样本分别计数，不混同于测试组数。浮点往返以原始 64 位模式判断，补充倒数与有符号角度，避免正负零数值相等导致假阳性。生成器核对加入 CI。
