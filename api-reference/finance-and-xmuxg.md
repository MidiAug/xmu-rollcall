# 财务处与学工平台统一认证接口观察 (`api-reference/finance-and-xmuxg.md`)

2026-12-01 使用本人本科、研究生两个账号经统一身份认证（`ids.xmu.edu.cn/authserver/login`）只读探测，未触发任何写入/支付/提交操作。本文仅记录路径、重定向链路与结构字段，不含任何个人身份、余额、缴费金额、单号或 Cookie。

## 1. 厦门大学校园缴费平台 (`cwcxsjf.xmu.edu.cn`)

从财务处官网（`https://cwc.xmu.edu.cn/`）提取的学生收费入口为 `https://cwcxsjf.xmu.edu.cn/wsyh/`，支持直接统一身份认证登录：

- **CAS 登录入口**：`GET https://cwcxsjf.xmu.edu.cn/wsyh/CasLogin.aspx`
  - 复用 `ids.xmu.edu.cn` 会话自动换票，重定向链可能包含 `https -> http` 跳转，客户端接入需自动升级为 HTTPS 或在白名单主机内允许跳转；登录成功后返回 `<script>window.location.href='main.aspx?ReferUrl=...'</script>`。
- **主工作台**：`GET https://cwcxsjf.xmu.edu.cn/wsyh/main.aspx`（HTTP 200，已验证登录态有效）
- **已验证的只读业务页面与 HTML 表格结构**：

| 模块 | 路径（`/wsyh/` 下） | 核心表格与表头字段 | 说明 |
| --- | --- | --- | --- |
| 当前费用 | `Modules/xmcx/xmcx.aspx` | `table#table_xm`：`收费期间 \| 收费项目 \| 收费起始 \| 收费终止 \| 收费状态 \| 收费类型 \| 应缴金额 \| 实缴金额 \| 欠费金额 \| 支付状态` | 当前待缴/应缴项目总览；分页表展示 `总共 N 条记录` |
| 学宿费缴费 | `Modules/qfcx/xf/QfjeSelect.aspx?type=0` | 内嵌/跳转 `qfje.aspx?reqType=`（`fx` / `W` / `sfmx`） | 学费、住宿费待缴入口；实际缴费统一跳转官方页面 |
| 其他费用 | `Modules/qfcx/qfje.aspx?type=0` | 无欠费时返回 `没有欠费！` | 其他杂项/代收费欠费查询 |
| 已交费信息 | `Modules/xmcx/jfxx.aspx` | `table#Table1`：`收费单号 \| 收费日期 \| 制单人 \| 电子票据 \| 操作列 \| 票据申请及查询` | 下拉筛选 `drop_nr`（学费交费/其他费用/生活缴费）；票据链接形如 `../../BillView.aspx?pid=<id>` |
| 银行交易记录 | `Modules/ddcx/jyjl.aspx?type=0` | `table#table`：`银行订单 \| 订单日期 \| 订单时间 \| 交易银行 \| 订单金额 \| 手续费 \| 交易金额 \| 支付成功 \| 操作列` | 下拉筛选 `drop_ddlx` / `drop_zfzt`；展示支付渠道、金额与成功状态 |
| 生活缴费 | `modules/life/Info.aspx` | — | 校内生活类缴费（跳转官方页） |
| 报名信息 | `Modules/bm/bmxx.aspx?type=1` | — | 考试/项目报名缴费（跳转官方页） |

## 2. 厦门大学网上财务平台 (`cwc2.xmu.edu.cn`)

- **CAS 登录入口**：`GET https://cwc2.xmu.edu.cn/dlpt/caslogin.aspx`
  - 重定向链中存在 `https -> http` 跳转至 `http://ids.xmu.edu.cn/authserver/login` 再回到 `https://cwc2.xmu.edu.cn/dlpt/Newindex.aspx`（标题「欢迎使用厦门大学网上财务平台」）。
- **内嵌子页**：`get_xmje.aspx`（项目经费/金额）、`modacc.aspx`（银行卡号维护）。
- 面向普通学生的日常高频查询（学费/住宿费待缴、已交费记录与银行流水）主要在 **`cwcxsjf.xmu.edu.cn/wsyh/`**，原生「财务缴费」模块优先对接 `cwcxsjf` 并严格只读，缴费与电子票据查看跳转内置官方网页。

## 3. 学工平台 (`xmuxg.xmu.edu.cn`) 补充核验

- 本科、研究生两个账号经 `https://xmuxg.xmu.edu.cn/login/cas/xmu` 均可稳定单点登录（移动端落地 `/mobile`）。
- 已验证的只读 JSON 接口：
  - **`GET /table-data/processEngine/myProcessInstances?page=1&size=20`**（我的申请/办事进度）：
    - 返回 `{ "state": true, "total": <int>, "data": [ ... ] }`。
    - 单条结构包含：`id`, `appId`, `businessId`, `appName`, `businessName`, `appIcon`, `currentNode: { id, category, name, isAgree }`, `status`（如 `END` / `RUNNING`）, `result`（如 `SUCCESS`）, `lastAction`（如 `agree`）, `lastMessage`, `createTime`, `updateTime`。
    - 说明：该接口在高峰时段可能较慢，客户端统一设置 35s 接收超时并走 SWR 缓存先显。
  - **`GET /api/processEngine/tasks/todo/transfer/page?page=1&size=20`**（待办事项分页）：
    - 返回标准 Spring Page：`{ "state": true, "data": { "content": [...], "totalElements": <int>, "totalPages": <int>, "size": <int>, "number": <int> } }`。
  - **`GET /api/processEngine/tasks/todo/apps`**（含待办的应用清单）：
    - 返回 `{ "state": true, "data": [...] }`。
  - **`GET /api/currentUser/menus`**（当前身份可见服务菜单树）：
    - 返回 `{ "state": true, "data": [{ "id", "code", "name", "url", "level", "sort", "subMenus": [...] }] }`（包含 `MESSAGE_BOX` 消息盒子 `/messageBox/myMessage`、`MENTALITY_RESERVATION` 心理预约、`WORK_STUDY` 勤工助学、`I_SIGN` i签到等）。

## 4. 尚未验证事项

- `cwcxsjf.xmu.edu.cn/wsyh/Modules/xmcx/xmcx.aspx` 在存在未缴学费/住宿费时的非空行样本（当前两账号均已缴清，已按实测表头实现解析并覆盖单元测试样本）。
- `xmuxg.xmu.edu.cn` 消息盒子（`/messageBox/myMessage`）的后端分页 API 尚未单独暴露为 `/api/messageBox/*`，原生「学工办事」模块在「快捷服务」及顶栏提供直达官方消息盒子内置网页的入口。
