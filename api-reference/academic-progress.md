# 教务培养进度与校园服务接入观察

2026-11-24 使用用户授权的本科、研究生身份，在独立浏览器中只读验证。两类教务学生记录的账号字段分别与本机所选凭据一致；登录及业务响应均实际核验。原始响应、Cookie、账号和截图只在本机私有采集目录，不进入本目录。

## 本科培养完成情况

入口是“学业完成查询”，应用 `4980269146247992`，模块 `/jwapp/sys/xywccx`。

| 查询 | POST 路径（模块下） | 请求字段 | 可展示数据 |
| --- | --- | --- | --- |
| 总览 | `modules/xywccx/cxxsscfa.do` | `XH`、`SCLBDM` | 要求学分 `YQXF`、完成学分 `WCXF`、选课学分 `XKXF` |
| 对应方案 | `modules/xywccx/grpyfacx.do` | `XH` | 方案标识 `PYFADM`、最低学分 `ZSYQXF`、已完成学分 `YWCXF` |
| 详情上下文 | `modules/xywccx/cxscfa.do` | `XH`、`SCLBDM`、`PYFADM`、`BYNJDM`、`PCDM` | 详情所用方案上下文 |
| 模块进度 | `modules/xywccx/cxscfakz.do` | 上述字段及 `XNXQDM` | `KZM`、`KZH`、`YQXF`、`WCXF`、`XKXF`、`SFTG`、课程类别等 |

点击官方“查看详情”已获得 27 行模块数据。模块有层级关系，不把所有行相加当作总学分。不要用已选学分冒充已完成学分，也不以学分达标推断已通过毕业审核。

官方页面另会按模块查询 `cxfakzyxxfgj.do`，并查询 `cxfawxfms.do`。这说明页面有额外展示数据，不代表客户端也应逐模块请求：接入时先核对批量进度字段能否覆盖页面需求。逐门课程展开尚未验证。

较久未计算时会弹出建议重新计算的提示。已核对官方 `xywccx.js`：该提示的“确定”回调为空，仅关闭提示；真正“重新计算”另调 `bysc.do`。本次没有触发重新计算，不将其默认放入查询链。

本科“我的培养方案”为另一应用 `4766859113956613`，已验证 `POST /jwapp/sys/xsfacx/modules/pyfacxepg/grpyfacx.do` 返回个人方案。该入口不能与研究生应用通用。

## 研究生也有完成情况入口

“研究生学业与科研信息”应用 `6493973918958767`，模块 `/gsapp/sys/xsczsjcjglappswpu`，页面实际显示“课程（培养环节）学分修读情况”。

- `POST modules/tj/queryTableData.do`，参数 `XH`，返回 `resMap.xfwcqk`（学分完成情况）、`resMap.bxkwcqk`（必选课程与培养环节完成情况）、`resMap.cjxx`（成绩信息）。
- 学分行有 `KCLBDM_DISPLAY`、`ZDXF`、`WCXF`，本次返回“课程学分总计”和“学分总计”两类，二者存在包含关系，不能相加。
- 课程与环节行有 `KCDM`、`KCMC`、`XF`、`KCLBDM_DISPLAY`、`KCSFYX_DISPLAY`、`CJXSZ`、`CJXNXQDM_DISPLAY`、`DXZYQ`、`SFBX`。页面明确只列培养方案中标为“必选”的部分；不能称为完整成绩或全部毕业要求。
- 当前身份获得 2 条学分汇总、11 条必选课程/环节；已完成学分均为零，缺少非零已完成样本，不据此扩展成绩认定规则。
- `getLayOut.do`、`getLayoutData.do` 用于官方页面的板块配置，`getJdCjQs.do` 为成绩图表。本次图表数据为空，不建议首期复制整个门户工作台。

研究生“我的培养方案”应用 `5006012186614764` 已验证：`/gsapp/sys/wdpyfaapp/modules/pyfaxq/` 下 `gjxhcxdyfadm.do`、`xslbzxfyqcx.do`、`facx.do`、`pyfakcxxcx.do` 提供对应方案、最低学分要求及课程目录；同模块外 `wdFacxPyfakclbxfyqcx.do` 批量提供课程类别要求。本次课程目录有 73 行，类别要求 16 行，不能据此断言其他方案没有分页。

“我的培养计划”应用 `4920865803299407` 下 `/gsapp/sys/wdpyjhapp/modules/wdpyjh/wdkclbtj.do` 与 `wdkcxx.do` 提供计划/已选课程及选课统计。`YXXF` 属于已选口径，不替代完成情况入口的 `WCXF`。

## 学工与接入优先级

`https://xmuxg.xmu.edu.cn/login` 的“统一身份认证”进入 IDS，经 `/login/cas/xmu` 回到 `/platform`。研究生复用教务的 IDS 会话后，`/api/currentUser/menus` 返回 `state=true`，已验证跨平台单点登录。本科身份也已取得平台业务响应。

| 候选 | 实际证据 | 建议 |
| --- | --- | --- |
| 本研培养完成情况 | 上述两套学分及明细响应 | 优先接入同一工具页，按教务身份选择数据源；保留官方口径和查询时间 |
| 培养方案/个人培养计划 | 方案学分要求、类别、课程清单均已返回 | 后续作为进度详情的参考，不把计划学分当成完成学分 |
| 学工办事进度/待办 | `GET /table-data/processEngine/myProcessInstances`、`/api/processEngine/tasks/todo/transfer/page`、`/api/processEngine/tasks/todo/apps` | 可做“我的申请”与待办列表；本次申请有一条、待办为空，分页和非空待办尚待核验 |
| 学工个人信息、奖助、宿舍 | `/api/app` 目录中出现相关入口 | 仅证明目录可见，未证明每个应用可访问、字段有效或属于所选身份；不据此直接接入 |

`/system/config`、`/firstPage/info` 在学工未登录时也会返回 JSON；不能把抓到这些配置当作业务登录成功。应用目录存在后台及不同角色入口，也不能据列表名称推断权限。

客户端已原生接入本研学分汇总、本科分类树及研究生必选课程/环节，复用 `AcademicSession`、身份隔离和缓存先显；不触发重新计算或计划修改。

真实 Dart 读取补充：研究生 `queryTableData.do` 的成功码是 `1`（配合 `resMap.xfwcqk`），不同于本科 EMAP 的 `0`。研究生当前应用环境不能复用 `/jwapp/sys/jwai/api/user/getCurrentUser.do`，改从当前应用 HTML 的 JSON `pageMeta.params.USERID` 核对身份；不执行脚本，也不遍历其他应用学籍。两类实际读取已分别通过。

## 原生明细接入与重新计算核验

本科生产读取在 cxxsscfa 后请求 cxxkxnxq.do 获得当前 XNXQDM，每个独立 PYFADM 一次 cxscfakz.do，参数另含 BYNJDM="-"、PCDM="-"、SCLBDM="04"。无需先调 cxscfa.do，也不需逐模块读取 cxfakzyxxfgj.do；真实 Dart 路径获得27条分类。KZH/FKZH 关联层级，SFTG 为满足状态，YQMS/WCMS 为要求/完成门数，CZSJ 是教务计算时间，和本机 fetchedAt 不同。严格校验本人、总行数、重复标识及层级循环。研究生同一 queryTableData.do 的 bxkwcqk 提供11条必选记录，无新增明细请求。

只读核对官方 xywccx.js 与 xywccxBS.js（HTTP200）：真正重新计算调用 bysc.do，参数 PYFADM、BYNJDM、PCDM、SCLBDM、XH，随后每2000ms向 byscjd.do 查询 ZXJDKEY="BYSC_"+userId，用 YWCS/ZS 跟踪完成度。因此是服务器任务，不是前端加总。客户端仅解释差异并打开官方入口；本次没有调用 bysc.do。官方代码来源：https://jw.xmu.edu.cn/jwapp/sys/xywccx/modules/xywccx/xywccxBS.js 。
