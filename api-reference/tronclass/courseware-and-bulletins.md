# 畅课课件与课程公告接口参考 (`api-reference/tronclass/courseware-and-bulletins.md`)

2026-12-01 使用本人本科、研究生两个账号经 `c-identity.xmu.edu.cn` OAuth + `lnt.xmu.edu.cn/api/login?login=access_token` 只读核对以下接口。本文仅记录观察到的结构与字段类型，不包含真实课程 ID、姓名、正文或文件直链。

## 1. 抓包观察

| 能力 | 请求 | 响应结构（关键字段） | 本研核验状态 |
| --- | --- | --- | --- |
| 课程公告 | `GET /api/courses/{courseId}/bulletins` | `{ bulletins: [{ id, title, content(HTML), created_at, updated_at, created_by:{name}, uploads:[], start_time, end_time, deleted, targets_name:[] }] }` | 本科/研究生均 HTTP 200（含非空公告样本） |
| 课程章节 | `GET /api/courses/{courseId}/modules` | `{ modules: [{ id, name, sort, is_hidden, teaching_week_ids, syllabuses:[] }] }` | 本科/研究生均 HTTP 200 |
| 课程学习活动与课件 | `GET /api/courses/{courseId}/activities` | `{ activities: [{ id, course_id, module_id, title, type, created_at, updated_at, start_time, end_time, published, data:{description}, uploads:[...] }] }` | 本科/研究生均 HTTP 200（`type` 含 `material`、`homework` 等，含非空 `uploads`） |
| 附件下载/直链 | `GET /api/uploads/{uploadId}/blob` | HTTP 302 重定向至 `c-media.xmu.edu.cn` | 研究生样本实测 HTTP 302 |

补充观察：
- 全局 `/api/bulletins`、`/api/announcements` 与 `/api/courses/{courseId}/uploads` 均返回 `404`，课程公告与课件均需按课程维度读取。
- `uploads[]` 单项字段包含：`id`、`reference_id`、`name`、`size`、`type`（如 `document`）、`status`（`ready`）、`allow_download`、`origin_allow_download`、`created_at`、`updated_at`、`deleted`。
- 当 `allow_download == false` 时，`HEAD /api/uploads/reference/{referenceId}/blob` 返回 `403`；客户端应尊重 `allow_download` 标记，仅在允许下载时提供本地下载，禁止下载的课件提供校内网页预览入口。

## 2. 实现建议

- 复用现有 `TronHttpClient` 会话与 `CourseCatalogStore` 课程清单，按用户选定课程按需拉取，不在打开页面时并发遍历全部课程（遵循 KB-01 限流原则）。
- 同一课程内串行或轻量间隔请求 `bulletins`、`modules`、`activities`，局部接口失败（如 `modules` 异常）时容错降级。
- 磁盘缓存注册至 `CacheRegistry`（`CacheDomain.courseware`，前缀 `courseware_v1_`），绑定 `BrowserIdentity` 隔离。

## 3. 尚未验证事项

- 大文件下载断点续传、视频类 `videos[]` 播放直链及跨学期归档课程的权限边界尚未在真机实测。
