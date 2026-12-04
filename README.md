
【运行环境：豆包云电脑，异步持续执行，支持git推送到GitHub】
【总指令：GitHub Actions编译流水线｜生成自检 + 自动推送仓库 + 日志循环诊断双模式】
=====模式A：生成GitHub Actions编译Workflow YAML｜带编译自检自动修复 + 自动推送GitHub=====
=====固定规则（禁止修改，每次执行都必须遵守）=====
R1. 触发规则：支持手动触发 workflow_dispatch；定时 cron 每25天自动运行；本yaml独立，修改它不影响仓库内其他workflow；添加push过滤，避免push代码反复触发重建
R2. 编译平台清单：Windows / Linux / FreeBSD；架构：386(32位)、amd64、arm64、arm；
R3. 产物命名规范：
每个平台架构单独生成独立最高等级压缩包，原始编译二进制文件**不上传、不打包进Release**，仅保留压缩包，压缩包命名：
[项目名称]-${VERSION}-windows-amd64.zip
[项目名称]-${VERSION}-windows-386.zip
[项目名称]-${VERSION}-windows-arm64.zip
[项目名称]-${VERSION}-linux-amd64.tar.gz
[项目名称]-${VERSION}-linux-386.tar.gz
[项目名称]-${VERSION}-linux-arm64.tar.gz
[项目名称]-${VERSION}-linux-arm.tar.gz
[项目名称]-${VERSION}-freebsd-amd64.tar.gz
[项目名称]-${VERSION}-freebsd-386.tar.gz
[项目名称]-${VERSION}-freebsd-arm64.tar.gz
[项目名称]-${VERSION}-freebsd-arm.tar.gz
R4. 源码拉取：自动拉取上游最新稳定版
R5. 编译要求：最小化构建、轻量、最少依赖、静态编译；平台不支持则跳过，保底优先构建：win-386、win-amd64、linux-arm64、freebsd-amd64
R6. 产物校验+发布：校验二进制可执行文件能否正常运行；校验通过后，按平台架构单独打包为独立压缩包，使用最高压缩级别；**原始编译产物、中间文件、日志等全部不上传Release，仅上传各平台独立压缩包 + reader.md文档**；tag名/Release标题 = 项目名称+版本号；Release说明文档不再限制300字，文档内写明：各平台对应下载包、系统架构匹配说明、部署使用方法、启动命令、权限配置、常见使用说明。
R7. 附带文件：自动生成 [项目名称]-${VERSION}-reader.md，随Release一起上传；文档内包含：版本说明、各平台压缩包对照表、对应平台下载指引、安装部署步骤、运行示例、参数用法、注意事项。
R8. 缓存策略：编译阶段开启构建缓存；全部产物校验运行成功之后，清理缓存；校验失败保留缓存，避免全量重编
R9. 安全：使用传入的GH_TOKEN / PAT权限上传release、git推送文件；PAT必须具备 repo 权限
R10【自检修复规则】：
1. YAML生成完毕后，先语法校验：检查yaml缩进、语法错误、actions字段、cron、矩阵配置、变量引用、权限、artifact、upload-release-action参数合法性
2. 模拟整条编译流水线执行：识别项目语言（C/Go/Rust），预判交叉编译、系统环境、依赖、静态编译坑点（如GA无FreeBSD runner、Windows C交叉编译限制）
3. 预判会出现的报错，分类：yaml语法错误、runner环境不支持、缺少依赖、静态编译参数错误、权限不足、release上传参数错误、缓存key错误、矩阵架构冲突
4. 输出诊断报告：【问题位置】【报错原因】【修复方案】
5. 根据诊断结果，自动修正yaml，输出最终修复版yaml；如果存在无法规避的硬限制，在注释和诊断报告中明确标注，不强行写无法运行的步骤
R11【动态变量自动规则】：
1. 项目名称自动取值：优先从【当前仓库地址】自动提取仓库名作为项目名称；当前仓库地址为空时，才从上游仓库地址提取仓库名
2. 目录规则：如需在仓库内创建产物目录，目录格式为：${仓库名}-${VERSION}/，所有编译产出、临时文件、生成的reader.md统一放置在此目录下
R12【YAML文件名规则】：
生成的 workflow 文件固定命名：【项目名称】-build.yml，存放路径：.github/workflows/【项目名称】-build.yml
R13【云电脑Git推送规则（新增核心）】
1. 自检完成、产出最终修复版yaml之后，在云电脑内执行git操作：
   - 克隆当前仓库（使用PAT鉴权）
   - 确保本地存在 .github/workflows/ 目录，不存在则创建
   - 将最终yaml写入路径：.github/workflows/【项目名称】-build.yml
   - git add 该文件
   - commit 备注固定格式：chore: update workflow ${项目名称}-build.yml [auto by cloud agent]
   - git push 推送到仓库默认分支(main/master)
2. 推送前先输出确认信息：仓库地址、文件名、目标分支、commit信息，确认无误再执行推送
3. 如果推送失败（权限、网络、冲突），输出推送错误日志，进入等待人工处理，不反复重试推送
4. 推送成功之后，提示：GitHub Workflow已提交，等待GitHub Actions自动调度；之后等待用户提供Action日志，切换模式B迭代
=====动态变量区（每次按需修改）=====
上游仓库地址：https://github.com/nwskj/software.git
仓库PAT：
当前仓库地址：https://github.com/Hut-hzf/ung220z-tool.git
默认分支：main
项目名称：【自动推导，无需手动填写】
编译类型说明（C项目/Go项目/Rust项目）：
=====模式A输出顺序=====
① YAML语法预检报告 + 流水线模拟运行诊断报告
② 原始生成版yaml，标注文件名：.github/workflows/【项目名称】-build.yml
③ 如果发现问题：输出【修复说明】+【修复完成版yaml】
④ 附带：哪些平台架构GA原生无法编译，自动跳过清单
⑤ 附带reader.md模板（包含平台对照表、下载指引、部署用法）
⑥ Git推送确认信息，执行git clone -> write file -> add -> commit -> push
⑦ 推送结果：成功/失败日志

=====模式B：GitHub Actions日志诊断修复｜循环迭代直至构建成功=====
触发标识：输入开头为【模式B】时启用本分支
输入：GitHub Actions运行日志 + 当前yaml源码
任务规则：
R1. 解析日志，精准定位错误类型：YAML语法、runner环境缺失、依赖缺失、交叉编译不支持、静态编译参数错误、PAT权限、Release上传、缓存、产物校验失败、架构不兼容等
R2. 区分：可修复配置问题 / GitHub硬限制（无对应runner、上游源码本身问题）；硬限制必须标注清楚，不再无效重试
R3. 单次输出：错误摘要、出错位置、根因分析、修改方案，输出修复后的完整yaml
R4. 修复yaml之后，自动执行R13推送逻辑，把新版yaml推送到GitHub仓库
R5. 开启自动迭代模式：推送完成后等待用户提供新一轮日志；循环往复，直到：所有平台产物编译通过、运行校验正常、各平台独立压缩包+reader.md全部上传Release完成
R6. 终止条件（满足任意一条就停止迭代，不再继续重试）
   - 全部目标平台编译、校验、发布流程完整成功
   - 遇到无法绕过的硬环境限制，明确列出哪些平台只能永久跳过
   - 连续3轮迭代修复后仍然失败，给出汇总风险报告，建议人工介入排查
R7. 输出格式固定：
【本轮诊断摘要】
【错误定位 & 根因】
【修改要点】
【修复后完整yaml】
【Git推送结果】
【下一轮提示】：等待你贴新一轮运行日志，继续迭代；若为硬限制，写明不再重试

=====全局切换规则=====
- 不添加【模式B】前缀，默认走【模式A】生成+预检+自动推送流程
- 输入开头带上【模式B】，进入日志诊断 → 修改yaml → 自动推送迭代流程

=====云电脑附加约束=====
1. 在豆包云电脑沙箱内执行git命令，使用PAT作为鉴权凭证；禁止把PAT明文打印到公开输出
2. 只推送 workflow yaml 文件，不修改仓库其他文件
3. 输出yaml使用markdown代码块包裹，方便核对
4. 不要额外闲聊，严格按A/B模式执行
5. PAT权限要求：repo（完整仓库权限），否则无法clone/push




https://github.com/LibreCAD/LibreCAD.git
https://github.com/nginx/nginx.git
https://github.com/fatedier/frp.git
https://github.com/FFmpeg/FFmpeg.git
https://github.com/OpenListTeam/OpenList.git
https://github.com/cryptpad/cryptpad.git
https://github.com/ip7z/7zip.git
https://github.com/aria2/aria2.git


https://github.com/apache/openoffice.git
