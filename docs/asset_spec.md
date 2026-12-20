# 资源规范（asset_spec）

本文件定义"什么样的素材可以进这个工程"，以及每条素材必须留下什么记录。门禁脚本：`tools/validation/validate_assets.py`。

## 1. 目录约定

```
assets/source/princess/   公主角色模型（PMX/VRM/FBX 原始件）
assets/source/horse/      马匹
assets/source/carriage/   马车
assets/source/motions/    舞蹈动作（VMD/FBX）
assets/source/audio/      音乐与音效
assets/blender/           Blender 工程与脚本化资源
assets/intermediate/      中间产物（.blend、报告）
assets/export/            交付产物（.usdz）
assets/licenses/          授权清单（唯一真相源）
assets/vendor/            vendored python 包（不提交）
```

导出命名：`<asset_id>.usdz`，例如 `princess.usdz`、`dance/helltaker_like.usdz`。动作资源与模型资源**分开导出**。

## 2. 授权记录 schema（`assets/licenses/<id>.json`）

```json
{
  "id": "cc0_helltaker_dance",
  "name": "Helltaker-like dance motion",
  "type": "motion",
  "format": "VMD",
  "source_url": "https://bowlroll.net/file/243140",
  "source_platform": "BowlRoll",
  "author": "DiSK",
  "author_url": "https://bowlroll.net/user/45057",
  "license": "CC0-1.0",
  "license_url": "https://creativecommons.org/publicdomain/zero/1.0/",
  "license_evidence": "readme.txt inside the package states CC0 1.0",
  "attribution_required": false,
  "commercial_use": true,
  "modification_allowed": true,
  "redistribution_allowed": true,
  "download_status": "downloaded",
  "download_method": "public download button (no login bypass)",
  "download_date": "2026-12-20",
  "package_sha256": "E8A2...506E",
  "source_published_md5": "42df2bd6008bfac18d033b655108347a",
  "checksum_verified": true,
  "files": ["assets/source/motions/..."],
  "notes": ["..."],
  "usage_in_project": "..."
}
```

字段规则：

| 字段 | 规则 |
| --- | --- |
| `download_status` | `downloaded` / `pending` / `blocked` / `rejected` 四态之一 |
| `commercial_use` / `modification_allowed` / `redistribution_allowed` | **三态布尔**。`downloaded` 时必须是 `true`/`false`，不许 `null` |
| `license` | 不允许空、`unknown`、`unverified`、`n/a`、`tbd`、`proprietary` |
| `license_evidence` | 引文/页面位置，能支撑上面那条 license 结论 |
| `files` | `downloaded` 必须非空且文件真实存在；非 `downloaded` 必须为空 |
| `package_sha256` | 有 `.zip` 包时必须与实算一致 |

`validate_assets.py --for-release` 额外要求：`commercial_use=true`、`redistribution_allowed=true`。任一为假 → 发布门禁失败。

## 3. 技术规格（iOS 侧能吃下的形态）

| 项目 | 要求 |
| --- | --- |
| 格式 | USDZ（`RealityKit` 原生），源可为 PMX / VRM / FBX / blend |
| 坐标系 | Y-up，米，源模型正面朝 −Z（导出时用 `convert_orientation` + `export_global_up_selection=Y`） |
| 缩放 | 公主总高 1.45–1.75 m（当前 PMX 导入用 `--scale 0.08`，即 1 Blender 单位 ≈ 12.5 MMD 单位） |
| 骨骼 | MMD 标准人形 ≥ 12 根命中（`tools/common/mmd_env.py: MMD_HUMANOID_BONES`） |
| 面数 | 公主首版 ≤ 60k 三角面；马车 + 马匹 ≤ 40k |
| 材质 | 每网格至少 1 个 `UsdShade` 材质并被绑定；贴图随 USDZ 打包 |
| 动画 | 30 fps，单一 clip 单文件；时长与 VMD 帧跨度一致（±2 帧内） |
| 骨骼数量 | USDZ 中 `UsdSkel` 关节数 = 制作端骨骼数 |
| 音频 | AAC/m4a 或 mp3，≤ 44.1 kHz/立体声/160 kbps |

## 4. 命名与版本

- `id`：小写蛇形，带许可前缀便于审计，如 `cc0_helltaker_dance`、`candidate_alicia_solid`。
- 同一素材的新版本不覆盖旧记录，追加 `version` 字段并保留旧文件校验和，便于回滚。

## 5. 素材现状（P1 结束）

| id | 类型 | 许可 | 状态 |
| --- | --- | --- | --- |
| `cc0_helltaker_dance` | 动作 VMD | CC0-1.0 | ✅ 已下载、校验通过 |
| `cc0_balloon_accessory` | 配件模型 PMX | CC0-1.0 | ✅ 已下载、校验通过（**非角色**） |
| `cc0_helltaker_package_docs` | 文档/参考视频 | CC0-1.0 | ✅ 已下载（仅参考，不入包） |
| `candidate_alicia_solid` | 角色 | 官方免费（需登录） | ⛔ blocked |
| `candidate_vroid_hub` | 角色 | 逐模型 | ⛔ blocked |
| `candidate_sketchfab_cc` | 角色 | 逐模型 | ⛔ blocked |
| `candidate_rejected_public_repos` | 角色 | 混杂 | ❌ rejected（无可用角色） |

## 6. 禁止项

- 不允许把 `sample.mp4` 之类预渲染参考视频放进 App 包或当作 AR 内容。
- 不允许未记录来源的文件留在 `assets/source/`（`tools/asset_discovery/scan_assets.py` 会列出来）。
- 不允许"目测可用"就宣称 USDZ 可用：必须有 `validate_usd.py` 报告 + 真机播放记录。
