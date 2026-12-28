# 架构文档

## 1. 文档范围

本文件登记已经完成的模块、对外接口、关键数据结构和运行约束。阶段记录见 `development_log.md`。代码行号会随迭代变化，因此接口以标识符名称为主。

## 2. 文件与运行结构

| 文件/目录 | 职责 |
|---|---|
| `index.html` | 已验收的基线页面，默认文案、离线 vendor、性能降级和长文本采样修复均已包含；后续实验功能不要写到这里 |
| `index-fx.html` | 功能体验版本：基线内容 + FPS 标签 + 呼吸光晕 + 持续粒子交互 + 握拳蓄力/星爆 + HUD + 爱心形态临时特效 + 指尖烟花 + 性能模式 + R 键庆祝连发/爱心雨 |
| `vendor/` | 本地第三方依赖；版本、来源和完整性见 `vendor/README.md` |
| `启动体验.bat` | Windows 双击入口：启动本地静态服务并打开 `index-fx.html` |
| `development_log.md` | 各阶段改动、验证与遗留问题 |
| `ARCHITECTURE.md` | 本文件 |

运行方式：双击 `启动体验.bat`，访问 `http://127.0.0.1:8000/index-fx.html`。页面内含 Three.js、MediaPipe 的逻辑全部在浏览器端运行；摄像头和 wasm/模型加载需要 localhost（或 HTTPS）。不要直接用 `file://` 做完整手势验收。

### 启动器接口

- 入口：`启动体验.bat`，默认端口 `8000`，页面 `index-fx.html`。
- Python 选择：优先 `%USERPROFILE%\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe`，不存在则用 PATH 中的 `python`。
- 可选参数：`--no-open`，只启动服务不打开浏览器（自动验证用）。
- 停止：在服务窗口按 `Ctrl+C` 或关闭窗口。

## 3. 全局配置与数据

### 3.1 主粒子与背景数量

| 标识符 | 当前值 | 用途 |
|---|---:|---|
| `MAX_PARTICLES` | 15000 | 主文字粒子位置/颜色/大小缓冲区及更新循环长度 |
| `MAX_METEORS` | 25 | 背景流星粒子数量 |
| `MAX_FIREWORKS_PARTICLES` | 1200 | 背景烟花粒子池容量；每次爆炸最多生成 60 个（`count = 60` 未改） |
| `MAX_FIREWORKS...` 之外的背景数据 | `meteorData`、`fireworkData` | 背景粒子速度/生命周期状态，与主文字互不共享 |

主粒子三个 BufferAttribute：

- `position`: `Float32Array(MAX_PARTICLES * 3)`，粒子当前局部坐标，原地更新。
- `customColor`: `Float32Array(MAX_PARTICLES * 3)`，逐顶点颜色。
- `size`: `Float32Array(MAX_PARTICLES)`，点大小属性。

### 3.2 文字输入与目标点

| 标识符 | 结构/接口 | 说明 |
|---|---|---|
| `textLines` | `string[]` | 当前 8 条默认文案；html textarea 初值与脚本数组一致 |
| `currentLineIndex` | `number` | 当前显示行索引，`cycleText()` 按行数取模递增 |
| `targetPositions` | `THREE.Vector3[]` | 仅主文字的采样目标点数组；重生成时整体替换为 `[]` |
| `generateTextTargets(text)` | `void` | 画布绘字 → 采样 → 重建 `targetPositions`；不会触碰星爆池 |
| `countSamples(step)` | 局部函数，返回采样命中数 | 用于长文本预算检查 |
| `sampleStep` | `1` 或 `2` | 字号小于 100 时先尝试 1px；若 `countSamples(1) > MAX_PARTICLES` 自动回退 2px |

文字绘制：画布 600×300，初始粗体 100px；测量宽度超过 560px 时缩小字号（下限 24px）。目标点坐标按 `(x - 300) * 2.5`、`-(y - 150) * 2.5` 转到局部平面，带少量随机抖动。

实测（当前机器 Chrome，仅用于核对预算）：首行字号 60、1px 采样 14791 点；“2027 走起来”字号 97、1px 会得 23178 点，当前自动回退 2px 得 5782 点；其余六行 4935–5957 点。字体度量随环境可能变化，但预算回退规则保证不超主粒子池上限。2026-12-28 默认文案已升级为更鲜明的元旦主题（见 `development_log.md`），上述实测数字对应升级前的旧文案，仅作量级参考；新文案同样经过“字号自适应 + countSamples 预算回退”检查，不会超出主粒子池上限。

### 3.3 手势与粒子平面

| 标识符 | 结构/接口 | 说明 |
|---|---|---|
| `isHandOpen` | `boolean` | MediaPipe 结果中四个指尖到腕平均距离 `avgDist > 0.25` 时为 true |
| `wasHandOpen` | `boolean` | 上一帧张掌状态，仅用于 `isHandOpen && !wasHandOpen` 上升沿 |
| `isHandDetected` | `boolean` | 当前结果是否有手 |
| `handOpenness` | `number` 0–1 | `clamp(avgDist / 0.38, 0, 1)`；无手归零 |
| `HAND_OPENNESS_MAX_DISTANCE` | `0.38` | 张开度归一化上限 |
| `handTracking` | 对象 | tip/palm 屏幕坐标、上一采样坐标、tipSpeed/palmSpeed、lastUpdate、lastRippleTime、hasSample |
| `screenToParticlePlane(screenX, screenY, out)` | `boolean` | 相机射线与 particleSystem 局部 z=0 平面求交，返回局部坐标 |

landmark 8 = 食指指尖，landmark 9 = 手掌中心。屏幕坐标使用预览镜像后的映射：

```text
screenX = (1 - landmark.x) * innerWidth
screenY = landmark.y * innerHeight
```

## 4. 已完成模块

### 4.1 离线资源模块

- 入口脚本：`vendor/umami/script.js`、`vendor/three/three.min.js`、`vendor/three/OrbitControls.js`、`vendor/mediapipe/{camera_utils,control_utils,drawing_utils,hands}/*.js`。
- `Hands` 的 `locateFile(file)` 返回 `vendor/mediapipe/hands/${file}`。
- Hands 运行时资源全部位于 `vendor/mediapipe/hands/`，包括两套 wasm、full/lite tflite、`hands.binarypb`、packed assets loader/data、空 simd data。
- 详细版本和哈希校验方式见 `vendor/README.md`。

### 4.2 主文字着色器与材质

- 顶点着色器：属性 `size`、`customColor`，传递 `vColor`，按距离计算 `gl_PointSize`。
- 片元着色器声明：`uniform vec3 color`（原有，复用）、`uniform float uGlowIntensity`（唯一新增 uniform）；无额外颜色/时间 uniform。
- 光晕公式：`r = dot(cxy,cxy)`，`glowFalloff = pow(max(1.0 - r, 0.0), 2.0)`，`finalColor = (vColor + shine) * color * (1.0 + uGlowIntensity * glowFalloff)`；原有 alpha 软边保留。
- 常量：`GLOW_MIN_INTENSITY=0.6`、`GLOW_MAX_INTENSITY=1.0`、`GLOW_PERIOD_SECONDS=3.6`。`animate` 用 `performance.now()` 的正弦相位更新主粒子材质的 `uGlowIntensity`。
- 材质实例：
  - 主粒子：`color` + 动态 `uGlowIntensity`；
  - 背景 `effectMat`（及烟花 clone）：`uGlowIntensity=0.0` 关闭光晕；
  - 星爆独立材质：`uGlowIntensity=0.8` 固定值。

### 4.3 FPS 监控

- DOM：`#fps-label`，初始 `FPS --`，CSS 固定右下；摄像头开始后加 `.above-preview` 避免挡预览。
- 函数 `initFpsMonitor()`：独立 `requestAnimationFrame` 循环，`trackFps(now)` 累计本窗口帧数。
- 采样：`elapsed = now - firstFrameTime >= 500ms` 时更新；`fps = (frameCount - 1) * 1000 / elapsed`，重置窗口时保留边界帧。
- 低性能：每次采样 `fps < 25` 时 `lowDuration += elapsed`，否则清零；`lowDuration >= 3000ms` 给标签加 `.low`，文字改为 `FPS xx.x · 性能偏低`；恢复后清红色。
- `visibilitychange` 时清空帧计数、低性能计时并恢复 `FPS --`。不使用 Stats.js。

### 4.4 持续性粒子交互

配置对象 `INTERACTION_CONFIG` 关键字段：`GRID_CELL_PX=80`、`TIP_RADIUS_MIN_PX=80`、`TIP_RADIUS_MAX_PX=120`、`TIP_FULL_SPEED_PX_S=1200`、`TIP_STILL_STRENGTH=0.12`、`TIP_MAX_STEP=10`、`RIPPLE_TRIGGER_SPEED_PX_S=1100`、`RIPPLE_COOLDOWN_SECONDS=0.42`、`RIPPLE_SPEED_PX_S=620`、`RIPPLE_MAX_RADIUS_PX=420`、`RIPPLE_BAND_PX=42`、`RIPPLE_MAX_STEP=16`、`RIPPLE_MAX_ACTIVE=2`、`SPEED_SMOOTHING=0.35`、`POSITION_SMOOTHING=0.55`、`TRACKING_STALE_SECONDS=0.18`。

状态与数据结构：

| 标识符 | 结构/职责 |
|---|---|
| `palmRipples` | `{x, y, startTime}[]`，当前扩散中的波纹 |
| `interactionGrid` | `Map<string, number[]>`：屏幕网格键 → 目标点索引数组 |
| `interactionTargetScreenX/Y` | `Float32Array`，每个文字目标的屏幕像素坐标缓存 |
| `interactionGridReady/Targets/Width/Height` | 网格缓存有效标记、目标数组引用、宽高 |
| `interactionProjectionMatrix` / `interactionLastMatrix` | 投影矩阵和上次建索引时的矩阵（容差 `1e-4`） |
| `interactionCandidateTargets` | 当前查询复用的候选目标数组 |
| `interactionRaycaster/Plane/Ndc/World*/HitPoint`、`interactionFingerLocal/RippleLocal` | 复用的射线、平面和局部坐标临时对象 |

接口：

- `updateHandInteractionTracking(landmarks)`：更新 landmark 8/9 屏幕坐标与速度，速度阈值达标且张掌时向 `palmRipples` 推入波纹。
- `resetHandInteractionTracking()`：清样本与速度、冷却。
- `rebuildInteractionGrid()` / `ensureInteractionGrid()`：只在目标数组、视口宽高或投影矩阵变化时重建屏幕索引；只索引投影在屏幕内的目标。
- `collectInteractionTargets(centerX, centerY, innerRadius, outerRadius, out)`：查询与圆盘/环带相交的网格单元，跳过完全在洞内或圆外的单元；返回目标索引数组。
- `applyFingerRepulsion(...)`：仅张掌且指尖在屏幕附近时运行；按候选目标映射到粒子，再按真实屏幕距离二次过滤并沿指尖外侧推开，强度 `0.12 → 1.0` 随速度因子变化，半径 `80 → 120px`。
- `applyPalmRipple(...)`：按候选环带映射到粒子并精确过滤，余弦权重造成短暂径向位移；波纹到期自动移除。
- `updateParticleInteractions()`：每帧在基础主粒子更新后调用；非张掌/无手时清空 `palmRipples` 并复位冷却，不改变主粒子向目标收敛的逻辑。

候选规模（Chrome 模拟驱动、首行密集文字、约 1707×932 视口）：指尖半径 80/100/120px 分别约遍历 1780/2021/2408 个粒子；单条涟漪环带约 1549–2169 个候选粒子。原本的 `MAX_PARTICLES` 基础动画循环仍是 15000，本模块新增的力计算不做全量遍历。

### 4.5 握拳蓄力与星爆池

配置 `STARBURST_CONFIG`：

| 字段 | 值 | 含义 |
|---|---:|---|
| `POOL_SIZE` | 480 | 独立粒子槽数 |
| `RELEASE_COUNT` | 240 | 每次释放数量（200–300 内） |
| `CHARGE_DELAY_SECONDS` | 0.6 | 连续握拳超过此值进入蓄力 |
| `CHARGE_RAMP_SECONDS` | 0.3 | 蓄力平滑升至满的时长 |
| `CHARGE_PULL_RATE` | 5.0 | 向掌心回收的指数速率（1/s） |
| `CHARGE_COLOR_BOOST` | 0.22 | 蓄力颜色提亮系数 |
| `LIFETIME_MIN_SECONDS` / `LIFETIME_MAX_SECONDS` | 0.8 / 1.2 | 星爆寿命随机范围 |
| `SPEED_MIN` / `SPEED_MAX` | 160 / 640 | 初速度范围（局部单位/秒） |
| `DRAG` | 2.2 | 指数阻尼 |
| `GRAVITY` | -38 | 轻微下坠（局部单位/秒²） |
| `SIZE_MIN` / `SIZE_MAX` | 14 / 26 | 初始点大小范围 |

`STARBURST_COLORS` 为 4 组 RGB：暖金、深暖金、粉金、玫瑰粉金；每颗粒子释放时随机取一组并乘 0.92–1.0 明度扰动。

状态与数据结构：

| 标识符 | 结构/职责 |
|---|---|
| `starburstSystem` | 独立 `THREE.Points`；作为 `particleSystem` 子对象共享变换，`frustumCulled=false` |
| `starburstGeometry` | 独立 `BufferGeometry`，属性 `position`、`customColor`、`size` |
| `starburstPositions/Colors/Sizes` | 容量 480 的独立 `Float32Array` |
| `starburstData[i]` | `{active, birthTime, life, origin:Vector3, velocity:Vector3, baseSize, r, g, b, phase}` |
| `starburstCursor` | 下一次寻找空闲槽的起点，实现轮转复用 |
| `starburstState` | `{fistStartTime, fistDuration, isCharging, chargeLevel, originReady, originLocal}` |
| `lastFrameTimeSeconds` | 上一动画帧的 `performance.now()` 秒值，用来计算时间步 |

接口与生命周期：

- `initStarburstSystem()`：初始化独立几何/材质/数据槽；无活动粒子时不可见。
- `updateFistCharge(nowSeconds)`：握拳时按真实时间累计；超过 0.6 秒后 `chargeLevel=smoothstep(0.0→1.0)` 并更新掌心局部原点；无手或张掌时 `resetFistCharge()`。
- `resetFistCharge()`：清空计时、蓄力级别和原点就绪状态。
- `releaseStarburst(nowSeconds) → boolean`：将掌心映射到粒子局部平面；按游标找空闲槽，若全满回收最老的活动粒子；释放 240 个径向速度、寿命、颜色、大小随机的星爆粒子。只读写星爆自己的数据，不触碰 `targetPositions`。
- 触发条件：原有 `isHandOpen && !wasHandOpen` 上升沿，且 `fistStartTime >= 0`、握拳时长超过 0.6 秒；释放后先 `resetFistCharge()`，再按原流程 `cycleText()`。无手时 `onResults` 立即清蓄力，因此握拳后离开画面不会误触发。
- `updateStarburstSystem(nowSeconds)`：由 `age = nowSeconds - birthTime` 解析计算位置、大小、亮度；`age < 0 || age >= life` 时置为不活跃、移出画面并清空大小/颜色。运动使用阻尼位移公式，帧率变化不改变寿命。

蓄力主粒子效果在 `updateMainParticles` 的原有拳握爆散分支之后覆盖该帧位移：按 `1 - exp(-5 × deltaSeconds × chargeLevel)` 朝掌心回收（回收以 `deltaSeconds` 做时间基准），并乘颜色提亮系数；张掌聚字分支、目标分配、`cycleText` 条件保持原逻辑。

验证摘要：短拳 0.283 秒松开不触发；握拳约 0.817 秒进入蓄力；蓄力后张掌释放 240 颗，寿命实测在 0.8–1.2 秒内；约 1.2 秒全部回收，主粒子继续向下一行文字收敛；握拳约 0.867 秒后模拟离开画面不产生星爆。

### 4.6 HUD 面板

DOM 入口为 `aside#hud-panel`，样式类 `.hud-*`，无新库。

| DOM id / 元素 | 作用 |
|---|---|
| `#hud-panel` | 固定右上角面板；类 `is-hidden` 折叠 |
| `#hud-toggle` | `<button>`：点击切换隐藏/显示；同步 `aria-expanded` 与按钮文字 |
| `#hud-body` | 数据区容器 |
| `#hud-status` | 待机 / 握拳蓄力中 / 张掌切换 |
| `#hud-particle-count` | 初始显示 `MAX_PARTICLES`（15,000） |
| `#hud-ring` | `role=progressbar` 的 CSS 圆环；`style --openness` 决定 conic-gradient 填充，同步 `aria-valuenow` |
| `#hud-openness-value` | 手掌张开百分比文本 |

- 外观：背景 `rgba(8,11,18,0.70)`（背景不透明度约 0.70），`width:15vw`、`min-width:176px`、`max-width:320px`，`top:72px`、`right:20px`，`z-index:36`；`max-height:calc(100vh - 200px)` 并纵向滚动，避免向下碰到 `#fps-label`。
- `initHud()`：写入粒子数量，绑定 `#hud-toggle` 的 click 切换 `hudPanel.classList.toggle('is-hidden')`；隐藏时 CSS 隐藏 `.hud-title` 与 `#hud-body`，只留下“显示 HUD”按钮。
- `updateHud()`：每帧 `animate` 末尾调用，只在文本/百分比变化时更新 DOM。状态映射：
  - `!isHandDetected` → `待机`
  - `isHandDetected && isHandOpen` → `张掌切换`
  - `isHandDetected && !isHandOpen` → `握拳蓄力中`
- 圆环映射：`handOpenness = clamp(avgDist / 0.38, 0, 1)`；四舍五入为百分比后写入 `--openness`（同时作为 conic-gradient 的进度）。无手时 `handOpenness=0`。
- Chrome 实测：初始待机/0%；`avgDist=0.10 → 26%`、`0.25 → 66%`、`0.30 → 79%`、`0.45 → 100%`；隐藏后 `#hud-body display:none`、按钮变“显示 HUD”，再次点击恢复。

### 4.7 爱心形态临时特效

`HEART_EFFECT_CONFIG`：

| 字段 | 值 | 含义 |
|---|---:|---|
| `MORPH_IN_SECONDS` | 0.8 | 当前文字/当前位置收敛到爱心的时间 |
| `HOLD_SECONDS` | 2.0 | 完整爱心保持时间 |
| `MORPH_OUT_SECONDS` | 0.8 | 平滑返回当前文字的时间 |
| `COOLDOWN_SECONDS` | 3.0 | 共享触发冷却时间（秒） |
| `OPEN_HOLD_TRIGGER_SECONDS` | 1.5 | 连续张掌自动触发阈值 |
| `MORPH_RATE` | 7.5 | 位置指数收敛速率（1/s，按 `deltaSeconds` 做时间基准） |
| `PLANE_HEIGHT_RATIO` | 0.54 | 爱心目标高度占相机可见粒子平面高度的比例 |
| `RADIAL_MIN` | 0.16 | 径向填充最小缩放，避免所有粒子都在外轮廓 |

状态与数据：

| 标识符 | 结构/职责 |
|---|---|
| `heartEffectState` | `{active, phase, startTime, gestureMode, openHoldStart, holdConsumed, source, textPreview}`；`phase` 为 `idle/morphIn/hold/morphOut`；`gestureMode` 捕获触发时 `getGestureMode()` 的值（0 无手、1 张掌、2 握拳） |
| `heartCooldownUntil` | 顶层 `let`，下次允许触发的时间（`performance.now()/1000` 秒）；`startHeartEffect` 设置为 `now + 3.0` |
| `heartTargetsX/Y/Z` | 各 `Float32Array(MAX_PARTICLES)` 的独立爱心目标查找表，惰性构建、按相机平面高度缓存；不是粒子池，不赋给 `targetPositions` |
| `heartTargetsPlaneHeight` | 上次生成爱心目标时使用的平面高度，用于判断是否需要重算 |

接口：

- `getGestureMode() → 0|1|2`：仅从已有 `isHandDetected`/`isHandOpen` 映射；不新增手势布尔状态。
- `ensureHeartTargets()`：计算当前相机距离下可见平面高度 `visibleHeight = 2*tan(fov/2)*distance`，爱心高度 `planeHeight = visibleHeight * 0.54`；对 `i=0..MAX_PARTICLES-1`：
  - `t = 2π * ((i * 0.6180339887498949) % 1)`，分散参数角；
  - `rawX = 16 sin³(t)`；`rawY = 13cos(t) - 5cos(2t) - 2cos(3t) - cos(4t)`；
  - 原始 y 范围 `[-17, 11.923252410839797]`，中心 `-2.5383737945801013`，原始高度 `28.923252410839797`；
  - `radial = 0.16 + 0.84*sqrt((i+0.5)/MAX_PARTICLES)`；
  - 同一比例 `scale=planeHeight/28.923252410839797`：`heartTargetsX[i]=rawX*scale*radial`，`heartTargetsY[i]=(rawY+2.53837…)*scale*radial`，`heartTargetsZ[i]` 为小幅随机景深（±18）；
  - 该映射保持宽高比（约 1.106），填满心形内部而不仅是边界；Chrome 实测目标包围盒约 592.5×536.3（平面高约 536.8）。
- `startHeartEffect(source, nowSeconds) → boolean`：校验未激活且不在冷却；保存触发时的 `gestureMode`、`startTime`、来源（`key`/`open-hold`），设置冷却；若触发时张掌则标记 `holdConsumed=true`；清除旧 `textPreview`。
- `stopHeartEffect()`：立即结束并清 `phase='idle'`、`textPreview=false`；用于手势打断/显式取消。
- `updateHeartEffect(nowSeconds)`：维护连续张掌计时及自动触发；激活中若当前手势模式与捕获值不同立即停止；按耗时更新 `phase`，到总时长后自然结束。若触发时无手（`gestureMode=0`），自然结束后设置 `textPreview=true`，让按 H 的保底路径停留在当前文字预览。
- `initHeartEffect()`：注册 `window.keydown`，`event.code==='KeyH'` 且非 repeat/组合键/IME，焦点不在 `TEXTAREA`、`INPUT`、`contentEditable` 时调用 `startHeartEffect('key', performance.now()/1000)` 并阻止默认输入。

主循环接入：

- `updateMainParticles` 在原有手势上升沿/文字切换和 `updateFistCharge` 之后调用 `updateHeartEffect(nowSeconds)`。手势打断时先由 `onResults` 尝试停止，帧内再兜底。
- 爱心激活或处于 `textPreview` 时，主粒子循环走独立的心形覆盖分支，只使用主粒子原有 `position`、`customColor`、`size` 数组：前 0.8 秒以 `1-exp(-7.5*deltaSeconds)` 朝 `heartTargets*` 收敛，hold 保持；最后 0.8 秒改为朝当前 `targetPositions[i % numTargets]` 收敛。返回阶段不改 `targetPositions`。
- 颜色变化：`heartWeight` 在前段 smoothstep 0→1、hold 为 1、后段回到 0；心形阶段颜色趋向粉金（约 RGB `[1.0,0.52,0.64]`，逐粒子有轻微微光），返回完成后恢复该模式正常颜色。张掌模式用原金色；无手预览用文字金色；握拳时使用原拳色。
- `textPreview`：只对无手时自然结束的爱心生效，不设置 `isHandDetected`/`isHandOpen`；真实手势出现时 `onResults` 与 `updateHeartEffect` 会清除它并回归原状态机。它影响相机朝向（暂停 autoRotate、继续朝相机 slerp）以保持预览文字可读。
- 原有握拳/张掌阈值块未改；`cycleText()` 仅在原 `isHandOpen && !wasHandOpen` 边缘调用。爱心触发/结束本身不写 `currentLineIndex`、`cycleText` 或 `targetPositions`。

验证摘要（Chrome，模拟逐帧）：H 触发时目标数组引用与 `currentLineIndex=0` 不变；0.8 秒进入 hold、约 2.0 秒后转出、3.6 秒回到文字（返回阶段到文字的粒子平均偏差约 1.0，进入预览后 15 帧约 0.139）；粉金色峰值约 `[1,0.52,0.64]`；张掌时返回后索引不变（1→1），颜色恢复 `[1,0.8,0]`；手势打断立即 `active=false` 且下一帧照常执行原文字切换；取消后 2.783 秒按 H 被冷却阻止；连续张掌约 1.533 秒自动触发；在 textarea 中按 H 不触发。心形截图确认形状清晰且不与 HUD 重叠。

### 4.8 指尖发射烟花

独立的全屏 Canvas 2D 覆盖层，DOM 为 `<canvas id="fingertip-firework-canvas" aria-hidden="true">`，CSS `position:fixed; inset:0; z-index:3; pointer-events:none; width:100vw; height:100vh`。不使用 Three.js 主粒子几何、主颜色/大小数组或 `targetPositions`。`maxNumHands` 保持 1。

`FINGERTIP_FIREWORK_CONFIG`：

| 字段 | 值 | 含义 |
|---|---:|---|
| `POOL_SIZE` | 720 | 固定粒子对象槽总数（只复用，不增长） |
| `MAX_ACTIVE` | 3 | 同时存在的烟花事件硬上限（上升段+爆炸段合计） |
| `ASCENT_MIN_SECONDS` / `ASCENT_MAX_SECONDS` | 0.3 / 0.5 | 上升段时长范围 |
| `BURST_MIN` / `BURST_MAX` | 80 / 120 | 每枚爆炸粒子数范围 |
| `LIFE_MIN_SECONDS` / `LIFE_MAX_SECONDS` | 0.8 / 1.2 | 爆裂粒子寿命范围 |
| `COOLDOWN_SECONDS` | 1.5 | F 与手势共享冷却（秒） |
| `GESTURE_UP_SPEED_PX_S` | 750 | landmark 8 向上速度阈值（屏幕像素/秒） |
| `RISE_MIN_HEIGHT_RATIO` / `RISE_MAX_HEIGHT_RATIO` | 0.38 / 0.52 | 上升高度占视口高度的随机范围 |
| `GRAVITY_PX_S2` | 180 | Canvas 粒子向下加速度 |
| `DRAG` | 1.4 | 速度指数阻尼（1/s） |
| `SPEED_MIN_PX_S` / `SPEED_MAX_PX_S` | 55 / 300 | 爆炸初速范围 |
| `SIZE_MIN_PX` / `SIZE_MAX_PX` | 1.5 / 3.4 | 爆裂粒子基础光斑半径范围 |

`FINGERTIP_FIREWORK_COLORS`：5 组 RGB 调色板——暖金 `(255,196,92)`、琥珀 `(255,158,72)`、珊瑚暖红 `(255,104,78)`、玫红 `(255,86,96)`、粉金 `(255,150,174)`；初始化时各预渲染成 48×48 径向渐变 Sprite，火箭头另用暖白金色 Sprite。

状态与数据结构：

| 标识符 | 结构/职责 |
|---|---|
| `fingertipFireworkCanvas/Context` | 独立 Canvas 层及 2D 上下文 |
| `fingertipFireworkDpr/Width/Height` | 设备像素比（上限2）与 CSS 像素逻辑尺寸 |
| `fingertipFireworkPool` | 固定 720 个对象：`{active,eventId,x,y,vx,vy,birthTime,life,size,sprite,phase}` |
| `fingertipFireworkFreeSlots` | 空闲槽索引栈；初始 720 个 |
| `fingertipFireworkActiveSlots` | 当前存活粒子槽索引（≤360）；每帧只遍历此数组 |
| `fingertipFireworkEvents` | 活跃烟花事件队列（≤3）：`{id,stage,source,startTime,ascentDuration,originX/Y,apexX/Y,burstStartTime,endTime}`；`stage` 为 `ascend/burst` |
| `fingertipFireworkNextId` | 事件 id 递增计数（仅测试/调试用途） |
| `fingertipFireworkCooldownUntil` | **共享冷却变量**：下次允许触发的时间（秒） |
| `fingertipFireworkSprites` / `fingertipFireworkRocketSprite` | 预渲染径向渐变 Canvas Sprite，不逐帧创建渐变 |
| `fingertipFireworkLayerDirty` | 空闲时只清一次 Canvas 的脏标记 |
| `fingertipFireworkRocketPosition/Trail` | 火箭当前位置/尾迹复用的 `{x,y}` 临时对象 |
| `handTracking.tipUpSpeed` | landmark 8 向上速度的平滑记录值（状态变量，供触发/调试）；用于阈值判断的是同函数内原始 `upwardSpeed` |

接口：

- `createFingertipFireworkSprite(rgb)` → Canvas：生成径向渐变光斑。
- `resizeFingertipFireworkLayer()`：按当前视口×`min(devicePixelRatio,2)` 调整 Canvas，设置 2D transform；`onWindowResize` 调用。
- `initFingertipFireworks()`：拿 Canvas/Context，创建 Sprite，初始化 720 个槽和空闲栈，绑定 `window.keydown` 的 F 快捷键。
- `launchFingertipFirework(screenX, screenY, nowSeconds, source) → boolean`：
  - 若未初始化或 `nowSeconds < fingertipFireworkCooldownUntil` 返回 false；成功时设 `cooldownUntil=now+1.5`。
  - 若事件队列已 3 个，`shift` 最旧事件并 `releaseFingertipFireworkSlots(old.id)`，再创建新 ascent 事件（实现最旧复用）。
  - 起点夹在视口内；上升高度为视口高度×0.38–0.52，`apexY=max(height*0.07, originY-rise)`，顶点 x 轻微水平漂移（限制在 8%–92% 宽度）。
  - `endTime` 初始为 `nowSeconds`（仅 ascent 占位）；上升时长随机 0.3–0.5 秒。
- `explodeFingertipFirework(event, nowSeconds)`：随机释放 80–120 个池内粒子，方向全圆、速度 `55 + (300-55)*rand^0.55 - 18(向上偏置)` px/s，随机寿命 0.8–1.2s、随机调色板；记录 `event.endTime=now+maxLife`。若空闲槽为 0 则停止（720 对3×120足够，正常不会发生）。
- `releaseFingertipFireworkSlots(eventId)`：回收某事件的所有活跃槽，swap-pop 保持活跃数组连续。
- `updateFingertipFireworks(nowSeconds, deltaSeconds)`：每帧在 `animate` 末尾 `renderer.render` 前调用：
  1. 无事件且无活跃槽时只按脏标记清一次 Canvas，直接返回。
  2. 反向遍历 `activeSlots`，`now - birthTime >= life` 的粒子置 inactive、push 回空闲栈、swap-pop 出活跃数组。
  3. 仅遍历存活 `activeSlots` 用 delta 积分位置/速度：`x+=vx*dt; y+=vy*dt; vx*=e^(-1.4dt); vy=vy*e^(-1.4dt)+180dt`。
  4. 最多3个事件：ascend 年龄到达 ascentDuration 即爆炸；burst 到 `now>=endTime` 从队列移除。
  5. `clearRect` 全画布后用 `globalCompositeOperation='lighter'`；上升事件用解析缓出位置 `eased=1-(1-progress)^2` 画尾迹线与火箭 Sprite；爆裂粒子仅遍历存活槽，按 `remaining^(1.3)` 与微闪烁设 `globalAlpha`，用预渲染 Sprite 缩放绘制。
- 键盘：`event.code==='KeyF'`，忽略 repeat/组合键/IME 及 TEXTAREA/INPUT/contentEditable。若有手 `isHandDetected && handTracking.hasSample`，起点取 `handTracking.tipX/tipY`（镜像并平滑后的 landmark 8）；否则 `(innerWidth*0.5, innerHeight-6)`。
- 手指向上快速移动：`updateHandInteractionTracking` 内以相邻 landmark 8 的原始屏幕 y 计算 `upwardSpeed=(prevTipY-rawTipY)/dt`（屏幕 y 向下，故向上为正），同时把它以 0.35 系数平滑存入 `handTracking.tipUpSpeed`；当原始 `upwardSpeed > 750px/s` 时调用 `launchFingertipFirework(smoothedTipX, smoothedTipY, now,'gesture')`。冷却由 launch 共享校验，`resetHandInteractionTracking` 将 `tipUpSpeed` 归零。

验证摘要（Chrome 1707×932 逻辑视口，模拟按键/landmark/逐帧）：

- 无手 F：起点 `(853.5,926)` 符合预期；1.5s 冷却；上升 0.393s，期间火箭由 y926 上移；到顶爆出113粒，寿命0.813–1.198s，5套配色均用到；0.5/0.79s粒子仍全活，寿命结束后活跃0、事件0、空闲720。
- 有手 F：起点精确取设置指尖 `(321,234)`。
- 向上速度420px/s不触发；900px/s触发 `source=gesture`，冷却1.5s内1080px/s不追加；textarea中F不触发。
- 上限：3枚爆裂中活跃槽358；强制第4次（测试中清零冷却）移除最旧事件 [4,5,6]→[5,6,7]，活跃槽即刻降到238，新事件爆开后峰值344（≤360）；最终回到720空闲，且 `active+free==720`。每帧仅遍历活跃槽（最多360）与最多3个事件，非全池/主粒子扫描。
- `targetPositions` 引用与 `currentLineIndex` 全程未变；`maxNumHands` 仍为1。截图确认独立Canvas层上暖金/红/粉金烟花可见。

### 4.9 性能模式与庆祝连发/爱心雨

**FPS 模块**复用 4.3 的 `#fps-label` / `initFpsMonitor`，本轮未改写。**彩带层**：本仓库当前页面不存在 `彩带/confetti/ribbon` 层或变量，故没有可隐藏对象，未创建占位实现。

#### 性能模式 DOM 与运行时变量

- 按钮：`<button id="performance-mode-toggle" type="button" aria-pressed="false">性能模式：关</button>`，左上角 `top:84px; left:20px; z-index:37`，在摄像头提示下方。点击由 `initPerformanceMode()` 绑定，调用 `setPerformanceMode(!performanceModeEnabled)`；开时文本“性能模式：开”、加 `.is-on`、`aria-pressed=true`；状态只在内存，刷新默认关。
- `PERFORMANCE_MODE_CONFIG`：`MAIN_PARTICLE_LIMIT=6000`、`MAIN_COUNT_RATE_PER_SECOND=18000`、`STARBURST_POOL_LIMIT=240`、`FINGERTIP_FIREWORK_POOL_LIMIT=360`、`CELEBRATION_FIREWORK_LIMIT=1`、`HEART_DURATION_SCALE=1/(0.8+2.0+0.8)=0.277777…`。
- `PERFORMANCE_OFF_STATE`：正常档恢复目标 `STARBURST_POOL_LIMIT=480`、`FINGERTIP_FIREWORK_POOL_LIMIT=720`、`CELEBRATION_FIREWORKS=5`。

| 运行时变量 | 关（默认） | 开 | 作用 |
|---|---:|---:|---|
| `performanceModeEnabled` | false | true | 总开关；刷新不持久化 |
| `activeMainParticleCount` | 15000 | 平滑→6000 | 连续值；每帧供主粒子更新循环、drawRange、HUD 使用 |
| `particleInteractionEnabled` | true | false | 关闭 `updateParticleInteractions`（指尖斥力和手掌涟漪一起停）；开时立即 false，关时等主粒子数回升满 15000 才恢复 true |
| `starburstPoolLimit` | 480 | 240 | `releaseStarburst` 只在前 limit 槽寻找/回收；启用时把索引≥240的活跃星爆槽清空 |
| `fingertipFireworkPoolLimit` | 720 | 360 | `setFingertipFireworkPoolLimit` 重建 `fingertipFireworkFreeSlots`；启用时回收索引≥360的活跃烟花槽 |
| `heartDurationScale` | 1 | 0.277777… | 乘到 `MORPH_IN_SECONDS/HOLD_SECONDS/MORPH_OUT_SECONDS` 三段，爱心总时长 3.6→1.0s |
| `celebrationFireworkLimit` | 5 | 1 | `startCelebration` 取随机3–5后截断；开时只发1枚 |
| `heartRainEnabled` | true | false | 性能模式下不生成爱心雨并清空现有爱心雨 |

- `updatePerformanceMode(deltaSeconds)` 每帧在 `animate` 开始调用：目标=`performanceModeEnabled?6000:MAX_PARTICLES`，以 `MAIN_COUNT_RATE_PER_SECOND*deltaSeconds` 向目标平滑推进 `activeMainParticleCount`，设置 `particleSystem.geometry.setDrawRange(0, round(activeMainParticleCount))`；HUD `updateHud` 显示该舍入值（性能稳态6,000）。关闭时到达15000才重新设置 `particleInteractionEnabled=true`。
- 目标索引分配：`activeParticleCount===MAX_PARTICLES && !performanceModeEnabled` 时保留原先 `targetPositions[targetIndex % numTargets]`；处于性能模式/数量过渡期用 `Math.floor(i * numTargets / activeParticleCount)` 均匀铺满当前文字目标，避免只覆盖前半段字形。爱心目标数组 `ensureHeartTargets` 也按当前 `activeMainParticleCount` 生成径向分层（`heartTargetsCount` 记录），返回阶段使用同一均匀分配。
- `initPerformanceMode` 只绑定 click 并设置初始 drawRange；不调用 `location.reload`、不改 URL、不写 localStorage。`setPerformanceMode(true)` 同时清空 `palmRipples`、调用 `cancelCelebration()`。

#### 庆祝连发与爱心雨

`CELEBRATION_CONFIG`：`FIREWORK_WINDOW_SECONDS=2.0`、`MIN_FIREWORKS=3`、`MAX_FIREWORKS=5`、`HEART_RAIN_MIN=180`、`HEART_RAIN_MAX=260`、`HEART_RAIN_POOL_SIZE=260`、`HEART_RAIN_FALL_SECONDS=5.0`、`HEART_RAIN_FADE_SECONDS=0.8`、`GESTURE_DOWN_SPEED_PX_S=800`。

`HEART_RAIN_COLORS`：8种——热粉 `(255,103,148)`、玫瑰粉 `(255,132,156)`、浅粉 `(255,170,184)`、暖金 `(255,190,104)`、珊瑚红 `(255,82,110)`、香槟金 `(255,204,128)`、莓果粉 `(255,120,190)`、蜜桃金 `(255,214,170)`；各预渲染为 Canvas 小爱心 Sprite（贝塞尔心形路径 + 阴影微光）。

| 标识符 | 结构/职责 |
|---|---|
| `celebrationState` | `{active,startTime,launchTimes[],nextLaunch,totalFireworks,launched,rainCount}`；`active` 期间忽略重复 R，全部烟花结束且爱心雨回收后回 false |
| `#heart-rain-canvas` | 独立全屏 Canvas；`position:fixed; inset:0; z-index:0; pointer-events:none`，位于 `#canvas-container`（z-index1、透明 WebGL）下方，所以爱心雨从文字后面经过，不遮挡主粒子文字主体 |
| `heartRainCanvas/Context/Dpr/Width/Height` | 独立画布、上下文与 DPR（上限2）逻辑尺寸 |
| `heartRainPool` | 固定260个对象：`{active,birthTime,startX,startY,speedY,driftAmp,driftFreq,phase,rotation,rotationSpeed,size,sprite}` |
| `heartRainFreeSlots` / `heartRainActiveSlots` | 固定池空闲栈与活跃槽；初始空闲260，活跃每帧仅遍历活跃槽 |
| `heartRainSprites` / `heartRainLayerDirty` | 预渲染爱心 Sprite 数组与空层只清一次的脏标记 |
| `handTracking.palmDownSpeed` | landmark 9 向下速度的平滑记录值；触发判断使用同函数原始 `downwardSpeed` |

接口：

- `initCelebration()`：拿 `#heart-rain-canvas`/2D Context，生成8种 Sprite，初始化260槽与空闲栈，绑定 R 键（同 H/F 的 repeat/组合键/IME/输入框保护）。
- `startHeartRain(nowSeconds) → count`：若 `!heartRainEnabled` 则清空并返回0；否则从池中弹出 **180–260** 个粒子，起始 x 随机3%–97%宽，y在顶部上方 `-12 − 0.08H`；下落速度 `H*(0.25+0.45*rand)/5.0` px/s（5秒基准），横向正弦漂移16–52px，旋转−0.5–0.5rad、旋转速度±0.65rad/s，大小13–28px，随机精灵。
- `updateHeartRain(nowSeconds)`：仅遍历 `heartRainActiveSlots`；年龄≥`5.0+0.8` 时回收空闲栈；alpha 前0.25s淡入、下落5.0秒期间可见、之后0.8s线性淡出至0（总寿命5.8s）；位置/旋转按年龄解析计算后 `drawImage`。无活跃且脏标记false时零绘制。
- `startCelebration(nowSeconds) → boolean`：若 `celebrationState.active` 返回false。正常随机3–5，`count=min(count,celebrationFireworkLimit)`并至少1；生成 `count` 个错峰发射延时：单枚随机0–0.3s，多枚第i枚 `i*(1.72/(count−1)) + 抖动`（i=0加0–0.08s，其余±0.08s）并排序，全部<2s；设置状态；若 `heartRainEnabled` 调 `startHeartRain`，否则 rainCount=0。性能模式下即1枚烟花、无爱心雨。
- `updateCelebration(nowSeconds)`：到发射时刻用当前窗口底部随机 x∈[8%,92%]、y=`innerHeight−6` 调 `launchFingertipFirework(x,y,nowSeconds,'celebration',true)`；`ignoreCooldown=true` 不占指尖烟花 F/手势冷却也不被其阻止。待全部已发射、爱心雨空且队列中无 `source='celebration'` 的事件时置 active=false。爱心雨独立于彩带层与指尖烟花池。
- 手势入口：`updateHandInteractionTracking` 计算相邻 landmark 9（掌心）原始屏幕 y 的向下速度 `downwardSpeed=(rawPalmY-prevPalmY)/dt`（屏幕 y 向下为正），将其以0.35系数平滑存入 `handTracking.palmDownSpeed`；当 `isHandOpen && downwardSpeed > 800px/s` 时调用 `startCelebration(now)`。不额外设冷却，靠 `celebrationState.active` 防重入（正常庆祝持续到烟花与爱心雨全部结束）；R 键仍是保底方式。闭拳向下不触发，张掌慢速（实测试650px/s）不触发。
- `cancelCelebration()`：回收并移除所有 `source='celebration'` 的指尖烟花事件与槽，清空 `celebrationState`，调用 `clearHeartRain()`；性能模式打开时立即调用，保证运行中庆祝也按降级配置停下。
- `clearHeartRain()`：活跃槽全部归还空闲栈并清空 Canvas。`cancelCelebration` 清活动槽并归还全部120空闲。

同时存活粒子上限：

- 爱心雨轻量池独立上限 **260**（每次180–260；寿命5.8秒）；性能模式 **0**。
- 庆祝烟花复用 `fingertipFireworkPool`，不另建烟花池；受 `MAX_ACTIVE=3` 事件×每枚≤120爆裂粒子硬限制，同时存活爆裂粒子 **≤360**（性能池限制360且庆祝只发1枚，但 F/手势仍可触发其它指尖烟花，故指尖烟花池整体硬上限仍≤360）。上升火箭是事件绘制，不占池粒子。
- 正常庆祝同时新增存活粒子上限：烟花爆裂≤360＋爱心雨≤260＝**620**；本次实测一次3枚烟花场景指尖烟花爆裂槽峰值198、爱心雨232，合计峰值 **430**。性能模式的新庆祝最多1枚≤120、无爱心雨。

验证摘要：性能点击后按钮开、0.53秒主粒子15000→6000且drawRange/HUD为6,000、斥力与涟漪停用、星爆槽高索引清空、指尖烟花空闲槽360；性能下H心形总时长1.0s且目标数6000、R只发1枚无雨；关闭后约0.53秒恢复15000与全部配置。正常R本次抽到3枚（另一轮抽到4枚），发射约0.067/0.867/1.667s均<2s；升级后爱心雨232个（180–260内），8套Sprite全部用到、尺寸13.054–27.878px，在0.1/2.917/5.05/5.65/5.75s仍活跃232个，约5.817s全部结束、空闲槽回260、事件0，烟花爆裂槽峰值198、合计430。张掌掌心向下900px/s的合成样本触发R庆祝（4枚、爱心雨198个），庆祝进行中再次同速挥动不重入（startTime/总数/雨数不变）；闭拳向下900px/s不触发；张掌650px/s不触发；性能模式下同手势只发1枚、无爱心雨。真实截图确认更密集的多色爱心雨仍位于主粒子层后方。性能模式在庆祝中开启后进行中的庆祝事件与爱心雨立即清0。`targetPositions`引用与 `currentLineIndex`未因庆祝改变。

## 5. 动画调用顺序

`animate()` 每帧：

1. `requestAnimationFrame(animate)`；
2. 取 `nowSeconds=performance.now()/1000`，`deltaSeconds=min(0.05, now-lastFrameTimeSeconds)`，更新 `lastFrameTimeSeconds`，调用 `updatePerformanceMode(deltaSeconds)` 平滑推进活跃主粒子数与 drawRange；
3. `time += 0.005`；用 `nowSeconds` 更新主粒子呼吸光晕；
4. 张掌、爱心激活或文字预览时暂停自动旋转并让主粒子系统朝向相机 slerp，否则 `controls.autoRotate=true`；
5. `updateMainParticles(deltaSeconds, nowSeconds)`：处理文字切换上升沿与星爆/蓄力，调用 `updateHeartEffect(nowSeconds)`；爱心激活/文字预览时走爱心覆盖分支，否则执行原主粒子更新与蓄力位移；随后调用 `updateParticleInteractions()`；
6. `updateStarburstSystem(nowSeconds)`、`updateHud()`、`updateCelebration(nowSeconds)`（按计划发R庆祝烟花）、`updateFingertipFireworks(nowSeconds, deltaSeconds)`、`updateHeartRain(nowSeconds)`、`updateBackground()`；
7. `controls.update()`、`renderer.render(scene,camera)`。独立 Canvas 烟花层（z3）在上层、爱心雨层（z0）在主粒子 WebGL 层下方，均不受 WebGL 渲染顺序影响；主粒子文字始终在爱心雨之上。

FPS 监控有独立 rAF 循环，不与上述渲染循环互改状态。

## 6. 测试与已知边界

- 已做：Node 内联脚本语法检查；Python 对常量/接口/默认列表的静态校验；本地 HTTP 访问检查；Chrome 模拟驱动验证 FPS、光晕参数、指尖/涟漪数值、蓄力/星爆生命周期、HUD 状态/切换/布局。
- 未做：真实摄像头连续手势、不同人的手型/摄像头分辨率的完整端到端人工验收；页面中 Umami 统计上报在满足域名条件时可能仍产生外网请求。
- 运行约束：静态服务端口默认 8000；直接 `file://` 打开时 MediaPipe 的本地 fetch 可能受浏览器同源策略影响，应使用 `启动体验.bat` 或本地 HTTP 服务。
- 性能边界：文字目标点采样受 `MAX_PARTICLES` 预算约束；新增力计算只遍历网格候选，但基础 15000 粒子动画循环以及背景特效更新仍存在。
