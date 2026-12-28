# 离线依赖清单

本目录保存页面运行所需的第三方浏览器脚本和 MediaPipe Hands 运行时资源。页面通过相对路径引用这些文件，不需要从公共 CDN 加载脚本。

## 脚本来源

| 本地文件 | 版本 | index.html 原先引用的 URL |
|---|---|---|
| `umami/script.js` | Umami 网站提供的脚本 | `https://cloud.umami.is/script.js` |
| `three/three.min.js` | Three.js r128 | `https://cdnjs.cloudflare.com/ajax/libs/three.js/r128/three.min.js` |
| `three/OrbitControls.js` | three@0.128.0 | `https://cdn.jsdelivr.net/npm/three@0.128.0/examples/js/controls/OrbitControls.js` |
| `mediapipe/camera_utils/camera_utils.js` | @mediapipe/camera_utils@0.3.1675466862 | `https://cdn.jsdelivr.net/npm/@mediapipe/camera_utils/camera_utils.js` |
| `mediapipe/control_utils/control_utils.js` | @mediapipe/control_utils@0.6.1675466023 | `https://cdn.jsdelivr.net/npm/@mediapipe/control_utils/control_utils.js` |
| `mediapipe/drawing_utils/drawing_utils.js` | @mediapipe/drawing_utils@0.3.1675466124 | `https://cdn.jsdelivr.net/npm/@mediapipe/drawing_utils/drawing_utils.js` |
| `mediapipe/hands/*` | @mediapipe/hands@0.4.1675469240 | `https://cdn.jsdelivr.net/npm/@mediapipe/hands/*` |

下载时 `cdn.jsdelivr.net` 在当前网络环境中重置了连接，因此 MediaPipe 文件和 OrbitControls 改从 jsDelivr 的 `fastly.jsdelivr.net` 镜像下载，并使用上表所列的固定版本号路径。下载内容已与 jsDelivr 包元数据中的文件大小和 SHA-256 哈希逐项核对；`three.min.js` 已与 cdnjs API 提供的 SHA-512 SRI 核对。

## MediaPipe Hands 运行时文件

`mediapipe/hands/` 中的以下文件由 `hands.js`、`hands_solution_packed_assets_loader.js` 和 wasm 加载器按需读取，不能只保留 `hands.js`：

- `hands.js`
- `hands.binarypb`
- `hand_landmark_full.tflite`
- `hand_landmark_lite.tflite`
- `hands_solution_packed_assets.data`
- `hands_solution_packed_assets_loader.js`
- `hands_solution_simd_wasm_bin.data`
- `hands_solution_simd_wasm_bin.js`
- `hands_solution_simd_wasm_bin.wasm`
- `hands_solution_wasm_bin.js`
- `hands_solution_wasm_bin.wasm`

页面的 `locateFile` 返回 `vendor/mediapipe/hands/${file}`，因此上述资源会从本目录加载。当前 `modelComplexity` 为 `1`，对应 `hand_landmark_full.tflite`；同时保留了 lite 模型和 SIMD/非 SIMD 两套 wasm，兼容不同浏览器。

非 SIMD 的 js 仅使用 `hands_solution_wasm_bin.wasm`，上游包中没有也不请求 `hands_solution_wasm_bin.data`。`hands_solution_simd_wasm_bin.data` 是上游包提供的 0 字节文件，也一并保留。

## 注意事项

- `umami/script.js` 是原页面的访问统计脚本，不属于特效运行依赖；脚本加载已本地化，但脚本内部在满足域名条件时仍可能向 `gateway.umami.is` 发送统计请求。
- `mediapipe/control_utils/control_utils.js` 内含可选的 Google Material Icons 地址，只有显式调用其 UI 工具时才会用到；本页面没有调用 `ControlUtils`，不会请求这些图标。
- 建议通过本地 HTTP 服务器访问页面，而不是直接双击以 `file://` 打开，以允许浏览器读取 wasm、模型文件并授予摄像头权限。
