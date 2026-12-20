# 参考素材评估：紫发少女（glb + usdz）

用户上传的 `waifu122.glb`（57 MB）与 `Purple-Haired_Anime_Lady…usdz`（41 MB）是**同一个角色的两种格式**：三角面数都是 1,805,492，都只有一张 2048×2048 的 baseColor 图集、一个材质、**没有骨骼也没有动画**。所以能借鉴的是**工具链能力**、**材质做法**和**性能标尺**，不是动作。

授权未确认（`assets/licenses/_pending_user_supplied_purple_lady.json`，`release_blocking: true`），因此它们只留在 `assets/source/reference/`（已 gitignore），**不进仓库、不进 App 包**。

## 1. 实测数据

| 指标 | `waifu122.glb` | `Purple-Haired…usdz` | 我们的 `PrincessAnastasia.usdz` |
| --- | --- | --- | --- |
| 三角面 | 1,805,492 | 1,805,492 | 83,493（21.6× 更轻） |
| 顶点 | 972,706（网格层级） | 1,094,122（17 个 65k 分块） | 74,904 |
| 材质 | 1 个（`Material_0`） | 1 个（`material_0`） | 45 个（平涂，无贴图） |
| 贴图 | 1 张 PNG 2048×2048 | 1 张 JPG 2048×2048 | 0 |
| 骨骼 / 动画 | 无 / 无 | 无 / 无 | 772 关节 / 3 个动画资源（舞蹈 + idle + walk） |
| 高度 | Y 轴 1.904 m | Y 轴 1.905 m | 1.6001 m |
| 转成 USDZ 后 | 101.0 MB | 41.1 MB（原始） | 10.76 MB |

## 2. 借到的三样东西

### 2.1 工具链补上了"精非 Blender 输入"这一段

原来管线只能吃 `.blend`。新增 `tools/usd_export/import_gltf.py`：

- 支持 `.glb/.gltf`（`bpy.ops.import_scene.gltf`）、`.usdz/.usd/.usdc`（`bpy.ops.wm.usd_import`）、`.obj`、`.stl`；
- 导入即出一份报告（网格数、顶点、三角、骨骼、动作、材质、贴图尺寸与打包状态、是否有 UV）；
- 可选 `--decimate-triangles N` 就地减面；
- 之后可直接接既有的 `export_usd.py` 出 USDZ。

实测两条路径都通：

```
glb  → waifu122.blend → waifu122.usdz          1,805,492 三角 / 101.0 MB
usdz → purple_lady.blend（17 个网格 / 1,094,122 顶点 / 1 材质 / 1 贴图）
glb  → 减面 20,000 → waifu122_lod.blend → .usdz  7.3 MB（贴图占 5.9 MB）
```

**贴图确实被带进了 USDZ**：包内是 `waifu122.usdc` + `textures/Image_0.png`，材质链为 `_materials/Material_0/Image_Texture → @./textures/Image_0.png@`。也就是说"glb 带贴图 → 可被 RealityKit 读取的 USDZ"这条我们之前没走过的路，现在是**结构上已验证**的（真机上材质是否显示正常仍需一次真机确认）。

### 2.2 材质做法：单张图集 + 单材质

这两个资产都是"一张 2048 图集 + 一个材质"，而不是我们公主现在的 45 个平涂材质。这正是公主观感最弱的一环（原贴图 21 张全缺，只能按材质名平涂）。要走这条路需要给 654 个网格做 **UV 展开 + 图集烘焙**，是独立的工程量，不是"换个素材"就能解决的。

### 2.3 性能标尺：1.8M 三角不能照抄

| 版本 | 三角 | USDZ |
| --- | --- | --- |
| 原始 | 1,805,492 | 101.0 MB |
| 减面到 2 万 | 20,000 | 7.3 MB（其中贴图 5.9 MB） |

我们在 AR 场景里的公主是 8.3 万三角。把 180 万三角的模型塞进 iPhone 的 AR 会话（还要叠加平面检测和 60 s 舞蹈）必然掉帧，所以这个资产**只能当标尺，不能当内容**。注意减面到 2 万后头部细丝出现了裂缝（见下图），说明这类"发丝靠细条几何堆出来"的模型不适合暴力减面，要减也得按材质/部位分开减。

## 3. 渲染核对（WORKBENCH/EEVEE，非真机）

- 原面数：`assets/intermediate/previews/waifu122_full_front.png` —— 贴图正确、发丝完整、单材质；
- 减面 2 万：`assets/intermediate/previews/waifu122_lod_front.png` —— 轮廓还在，但头饰与发梢出现明显破面。

两个渲染都只用于核对"贴图是否跟着几何走"，**不代表 RealityKit 的显示效果**。

## 4. 结论（能借鉴与不能借鉴）

- ✅ 能借鉴：输入格式的兼容层（`import_gltf.py`）、单图集单材质的组织方式、180 万三角这个"太重"的现实标尺。
- ❌ 不能借鉴：它的几何（授权未确认 + 太重）、它的贴图（是另一个角色）、它没有骨骼和动画，帮不到 §4.2 的动作。
- ⏳ 若要拿它做内容（第二角色/雕像道具），必须先解决两件事：授权确认，以及按部位减面到 5 万三角以内并重新烘焙 1024 贴图。

## 5. 相关文件

| 类型 | 路径 |
| --- | --- |
| 工具 | `tools/usd_export/import_gltf.py`、`tools/usd_export/render_preview.py` |
| 报告 | `assets/intermediate/reports/{import_waifu122,export_waifu122,import_waifu122_lod,export_waifu122_lod,import_purple_lady}.json` |
| 中间产物 | `assets/intermediate/reference/*.blend`、`*.usdz`（gitignore） |
| 授权记录 | `assets/licenses/_pending_user_supplied_purple_lady.json` |
