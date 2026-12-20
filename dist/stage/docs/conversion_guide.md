# 转换指南（conversion_guide）

把 MMD 的 PMX + VMD 变成 iOS 能播的 USDZ。下面全部是**在本机实测跑通**的参数，不是文档抄来的。

## 0. 环境事实（Windows 主开发机，2026-12-20）

| 项 | 值 |
| --- | --- |
| 系统 | Windows 11 企业版 LTSC，build 10.0.26100 |
| Blender | `C:\Program Files\Blender Foundation\Blender 5.3\blender.exe`（5.3.1） |
| MMD Tools | 4.5.14（extension 格式，`%APPDATA%\Blender Foundation\Blender\5.3\scripts\addons\mmd_tools`） |
| 独立 Python | `E:\ProgramData\miniconda3\python.exe`（3.13.12） |
| OpenUSD | Blender 内置 Python 自带 `pxr`（无需另装） |
| vendored 依赖 | `assets/vendor/blender_py313`（opencc_python_reimplemented 0.1.7） |

## 1. MMD Tools 的 opencc 依赖（最容易踩的坑）

症状：启用 mmd_tools 报 `ModuleNotFoundError: No module named 'opencc'`。

正确解法（三步，缺一不可）：

1. 装 addon 自带的 wheel，**不要**装 C++ 版 opencc：

```powershell
e:\ProgramData\miniconda3\python.exe -m pip install --no-deps --target `
  "assets\vendor\blender_py313" `
  "$env:APPDATA\Blender Foundation\Blender\5.3\scripts\addons\mmd_tools\wheels\opencc_python_reimplemented-0.1.7-py2.py3-none-any.whl"
```

2. 每个 Blender 脚本在 import 前把自己的 vendor 目录塞进 `sys.path`（`tools/common/mmd_env.py: add_vendor_path()` 已封装）。
3. 启用顺序必须是 **先 reset 场景，再 enable mmd_tools**——`bpy.ops.wm.read_factory_settings(use_empty=True)` 会把已启用的插件注销，顺序反了就会出现"明明装了却找不到 addon"。

为什么不用 C++ 版：`mmd_tools/operators/model_validation.py` 用 `OpenCC("<addon>/data/opencc/t2jp")` 这种配置路径调用，C++ 版 `opencc==1.4.2` 不认，直接抛 `t2jp not found or not accessible`。

无效做法（已实测，别再试）：`PYTHONPATH` 环境变量对 Blender 内嵌 Python 不起作用；`--factory-startup` 不会加载 `scripts/startup/*.py`。

## 2. PMX → Blender

```powershell
$bl = "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe"
& $bl --background --factory-startup --python tools/mmd_import/import_pmx.py -- `
  --pmx "assets\source\princess\Princess.pmx" `
  --blend assets/intermediate/samples\princess_base.blend `
  --report assets/intermediate/reports\pmx_import_princess.json `
  --scale 0.08
```

`--scale 0.08` 的含义：1 Blender 单位 = 12.5 MMD 单位，20 单位高的 MMD 人形 → 1.6 m。

报告会检查：骨骼数、顶点/三角面、材质、**贴图真实落盘**、包围盒真实高度（人形 1.2–2.0 m）、MMD 标准人形骨骼命中数（≥12 才算人形）。

## 3. VMD → 确定性烘焙

```powershell
& $bl --background --factory-startup --python tools/motion_conversion/import_vmd.py -- `
  --blend assets/intermediate/samples\princess_base.blend `
  --vmd "assets\source\motions\helltaker_like.vmd" `
  --out-blend assets/intermediate/samples\princess_baked.blend `
  --report assets/intermediate/reports\vmd_bake_princess.json `
  --motion-scale 0.08
```

流程：`mmd_tools.import_vmd` → 生成 source action → **逐帧 `scene.frame_set()` 采样 pose bone 的 location / rotation_quaternion** → 四元数半球修正 → 写成 LINEAR fcurve。

为什么不用 MMD 的插值曲线直接导出：MMD 的 Bezier/补间插值与 USD 的时间采样语义不同，逐帧采样是唯一能保证"iOS 播出来和 Blender 里一致"的做法；代价是 key 变多（气球样本 1803 帧 × 21 曲线 = 37863 keys）。

匹配率 `< 0.85` 直接判失败：不允许"骨骼对不上也硬烘"。

### 3.1 slotted action 陷阱（必读，本项目踩过）

Blender 4.4+ 的 action 是 layered/slotted 的。**只做 `animation_data.action = action` 而不绑定 `animation_data.action_slot`，动作不会求值**：姿态停在 rest pose，USD 导出会写一个**空的 `SkelAnimation`（rotations/translations 0 个采样）**，但导出阶段依然返回成功、validate 若只看"有没有时间采样"还会误判通过（morph/blendShapeWeights 采样会把检查骗过去）。

三道防线（都已实现）：

1. `import_vmd.bind_action_slot()`：`ad.action = action` 之后 `ad.action_slot = action.slots[0]`，并检查 `action_slot_bound`。
2. `export_usd.py`：导出前在起止帧各取一次姿态，若全程无非 rest 骨骼 → `armature_animation_evaluates` 失败，直接停。
3. `validate_usd.py`：单独统计 `SkelAnimation` 上 `rotations/translations` 的采样数（`skeleton_joint_samples`），为 0 即失败；pytest 里有对应回归用例。

实测数据：修复前 0 个关节采样（且曾误判 passed）；修复后气球样本 1803、54 骨骼人形舞蹈 3604。

## 4. Blender → USDZ
```powershell
& $bl --background --factory-startup --python tools/usd_export/export_usd.py -- `
  --blend assets/intermediate/samples\princess_baked.blend `
  --out-usdz assets\export\princess.usdz `
  --report assets/intermediate/reports\usd_export_princess.json
```

关键参数（**Blender 5.3 的真实名字，4.x 的叫法已变**）：

| 语义 | 5.3 参数 | 4.x 旧名 |
| --- | --- | --- |
| 导出动画 | `export_animation` | `export_animations` |
| 导出骨骼 | `export_armatures` | `export_skels` |
| Y-up | `convert_orientation=True` + `export_global_up_selection='Y'` | `export_yup` |

`export_usd.py` 用 `OPTION_CANDIDATES` 做语义→参数名映射，并记录哪些语义选项在该版本不支持（报告里 `usd_export_options_unsupported` 为空才算干净）。

三个减体重的开关（默认关闭，按模型情况开）：

| 开关 | 作用 | 实测（安娜丝塔夏 828 骨） |
| --- | --- | --- |
| `--only-deform-bones` | 只导形变骨，丢掉 IK/物理辅助骨 | 828 → 772 关节 |
| `--resample-fps 15` | 把已烘焙关键帧整体重定时到 15 fps（时长不变，采样数减半） | 1802 帧 → 901 帧，时长仍 60.0 s |
| `--shape-keys` | 打开 morph/blendshape 导出（**默认关闭**） | 打开后 10.5 MB → 64.9 MB |

`--shape-keys` 是最大的体积来源：MMD 模型几十个 morph 铺在 7.5 万点的网格上，光 blendshape 就比整套骨骼动画大。AR MVP 不驱动表情，所以默认不导；要做眨眼/口型再开（P4）。

Blender 5.3 支持直接写 `.usdz`（自带打包）；老版本会退回到 `UsdUtils.CreateNewUsdzPackage` 打包 `.usdc`。

## 5. USDZ 结构校验（不能只看扩展名）

```powershell
& $bl --background --factory-startup --python tools/validation/validate_usd.py -- `
  --usdz assets\export\princess.usdz `
  --report assets/intermediate/reports\usd_validate_princess.json `
  --expected-frames 1801
```

检查项：stage 可打开 / 默认 prim / Mesh 数 / 点数 / 三角面 / `UsdSkelSkeleton`+`SkelRoot`+关节数 / 时间轴采样数与动画属性 / 材质数与绑定 / 帧跨度与 VMD 一致。

**通过结构校验 ≠ 真机可用**。最终验收必须在 iPhone 上用 RealityKit 播一遍并留记录（P2）。

## 6. 端到端一条命令

```powershell
e:\ProgramData\miniconda3\python.exe scripts\convert_assets.py `
  --pmx <model.pmx> --vmd <motion.vmd> --name <sample_id> --out-dir <dir>
```

任一段 `failed` 即停（加 `--continue-on-failure` 才继续），汇总报告 `assets/intermediate/reports/convert_<sample_id>.json`。

## 7. 已知限制

- VMD 里的 IK（`右足ＩＫ` 等）在烘焙阶段依赖 Blender 求解结果，若模型缺 IK 关联骨骼，脚会滑——导入时 `fix_ik_links=True` 已自动修复，但模型本身缺无法补。
- 表情 morph（`morph_tracks`）当前只记录不导出：RealityKit 侧用 `AnimationResource` 播 blendshape 需要额外验证，属 P4。
- `2026-12-20` 实测：气球配件 3 骨骼 / 1803 帧链路全绿；自建人形 rig（52 轨、54 关节）全绿；真实 PMX（安娜丝塔夏，828 骨）已跑通 PMX → Blender → VMD 烘焙 → USDZ → 结构校验（见下节）。

## 8. 真实 PMX 走过的两个命名坑（重要）

1. **骨骼命名两套写法**：同一根骨头，PMX 里可能叫 `腕.L`，而几乎所有 VMD 里叫 `左腕`。`mmd_env.MMD_HUMANOID_BONES` 两种都收，人形命中用 `humanoid_hits()` 归一化比对，否则会出现"命中 6/20"的假警报。
2. **`bone_mapper` 选错 = 静默只动半个身子**：
   - `bone_mapper="PMX"`（`makePmxBoneMap`）按 PMX 原始骨名**精确匹配**。模型骨名是 `腕.L` 时，VMD 的 `左腕` 匹配不上，52 条轨只进去 8 条，动作看起来"只有腰在动"，而且导入不报错。
   - 正确做法是 `bone_mapper="RENAMED_BONES"` + `rename_bones=True`：它内部走 `utils.convertNameToLR`，把 `左腕`→`腕.L`，等于内置了一张重定向表。
   - **不要改模型骨名来迁就动作**：MMD Tools 的顶点绑定挂在骨名上，改骨名会让几何与骨骼脱钩（本项目实测该模型 654 个网格的 `vertex_groups` 计数为 0，改名必炸）。

`import_vmd.py` 现在把"原始匹配 + alias 计划"两个数一起报：`matched_raw` / `alias_bones` / `match_rate`（有效匹配率），验收看 `match_rate`。

实测（安娜丝塔夏 + CC0 Helltaker 舞蹈）：

| 项 | 数值 |
| --- | --- |
| 有效骨骼匹配 | 52/52 = 1.0（原始精确匹配只有 8 条） |
| 烘焙骨骼 / fcurve / 关键帧 | 52 / 364 / 655,928 |
| 动作中段非 rest 骨骼 | 48 |
| USDZ 关节 / 三角面 | 772（`--only-deform-bones`）/ 83,493 |
| SkelAnimation 采样 | 901（15 fps 重采样，时长 60.0 s） |
| 文件体积 | 10.5 MB（开 morph 时 64.9 MB） |

## 9. 无贴图模型的平涂配色（`apply_flat_palette.py`）

只拿到 `.pmx`、`tex/` 与 `spa/` 全缺时，网格会以纯白进入引擎；`apply_flat_palette.py` 用**按材质名平涂**给出可读配色，而不是伪造贴图。

```powershell
& "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" --background --factory-startup `
  --python tools\mmd_import\apply_flat_palette.py -- `
  --blend assets\intermediate\princess\anastasia_dance.blend `
  --out-blend assets\intermediate\princess\anastasia_palette.blend `
  --palette tools\mmd_import\flat_palette.json `
  --report assets\intermediate\reports\flat_palette_anastasia.json
```

两个必须知道的实现点：

- **mmd_tools 材质不是 Principled**，而是 `mmd_shader` 节点组，改 `Base Color` 无效。工具会先 `rebuild_as_principled()` 清空节点树重建 Principled + Output——顺带让 USD 导出得到干净的 `UsdPreviewSurface`。
- **不要在重建前判断"有没有 Principled"**：重建时材质本来就还没有，判断会把所有材质 skip 掉（表现为 `painted=0` 但 `status=passed`）。

调色板是普通 JSON（材质名 → `#RRGGBB`），缺失材质走 `fallback`。想换角色气质只改这个文件，然后**从上色后的 blend 重新导出 USDZ**：

```powershell
--python tools\usd_export\export_usd.py -- --blend ...\anastasia_palette.blend --out-usdz ...\AnastasiaDance.usdz `
  --report ...\usd_export_anastasia_palette.json --only-deform-bones --resample-fps 15
```

预览渲染注意：Blender 4.x 默认 AgX 会把浅色洗成白，判断配色要临时用 `scene.view_settings.view_transform = 'Standard'` 并把灯光能量降到 40 W 量级，否则"看着很白"其实是过曝。
