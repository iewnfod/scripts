# 任务：写一个 Vulkan Layer 抓帧探针（游戏画面 → AI 可读数据）

## 背景
我们想验证一条技术路线：在 Vulkan 层拦截游戏的 swapchain 图像（不经过合成器/录屏），把画面拷贝到 host 内存，之后喂给多模态 LLM 做游戏助手。当前目标是**最小可行性探针**，不是完整产品。

## 目标环境
- CachyOS (Arch Linux)，Wayland (GNOME)，双显卡（RTX 5080 Laptop + AMD 880M iGPU），vkcube 默认跑 NVIDIA
- 用户 shell 是 fish（写脚本时注意）
- 测试应用：`vkcube`（系统已装）、`vulkaninfo`
- Vulkan headers 系统未装 `vulkan-headers` 包（需要 `sudo pacman -S vulkan-headers` 或用 Khronos GitHub 的头文件）

## 交付物
一个 implicit Vulkan layer 项目，放在 `/tmp/vk-probe/`：
1. `vk_capture_layer.c` — layer 本体（C 即可，无需 C++）
2. `vk_capture_layer.json` — manifest
3. 一个构建脚本和运行测试命令

## 功能要求
- 拦截 `vkQueuePresentKHR`，每 N 帧（可用 env `VK_CAPTURE_INTERVAL` 控制）把 presented image 用 `vkCmdCopyImageToBuffer` 拷到 HOST_VISIBLE|HOST_COHERENT staging buffer，mmap 后写出 PPM 文件到 `VK_CAPTURE_DIR`
- swapchain 尺寸/格式在 `vkCreateSwapchainKHR` 时记录；BGRA 格式转 RGB 写 PPM
- 读回阶段（CPU mmap 部分）可放到独立线程做，避免阻塞 present 调用线程（GPU copy 在 present 前提交即可）；如果嫌复杂，至少保证崩溃级别正确性优先于性能
- 环境变量：`VK_CAPTURE_DIR`（输出目录）、`VK_CAPTURE_INTERVAL`

## 已知踩过的坑（前人经验，务必参考）
1. **不要 hook 枚举函数**。要用现代 loader 接口：manifest 里声明 `"functions": {"vkNegotiateLoaderLayerInterfaceVersion": "..."}` 并导出该函数（设置 pfnGetInstanceProcAddr / pfnGetDeviceProcAddr）。参考 MangoHud `/usr/share/vulkan/implicit_layer.d/MangoHud.x86_64.json`
2. **链信息 (VK_LAYER_LINK_INFO) 必须从 `pCreateInfo->pNext` 里找**，不是从返回的 handle 上扫。流程：找到 link info → 取 next 层的 pfnNextGetInstanceProcAddr → 推进 chain (`u.pLayerInfo = u.pLayerInfo->pNext`) → 用 next 的 CreateInstance 创建
3. **CreateDevice 同理**：link info 在 DeviceCreateInfo->pNext；CreateDevice 要通过之前保存的 instance-level GetInstanceProcAddr 解析，不能拿 NULL instance 去查
4. 所有 hook 都要"先调下层再做事"，否则要么递归要么空指针
5. 需要 `#include <vulkan/vk_layer.h>`（VkLayerInstanceCreateInfo 在这里）；lib 链接 `-lvulkan -lpthread`
6. image layout 问题：present 时图像 layout 大概率是 PRESENT_SRC_KHR，拷贝前后要做正确的 layout transition barrier。或者更稳妥——在 acquire 之后、present 之前的时点插入 copy？也讨论下两种方案的取舍
7. 参考 MangoHud 源码结构（可以 clone 到 /tmp 学习）：https://github.com/flightlessmango/MangoHud —— 看 `src/vulkan.cpp` 里的 dispatch 处理和 snapshot_swapchain_frame

## 验收标准
```bash
# 编译
cd /tmp/vk-probe && ./build.sh
# 运行 vkcube ~8 秒后，/tmp/vkcap 下应有若干 cap_*.ppm
VK_LAYER_PATH=/tmp/vk-probe VK_INSTANCE_LAYERS=VK_LAYER_Capture \
  VK_CAPTURE_INTERVAL=120 VK_CAPTURE_DIR=/tmp/vkcap timeout 8 vkcube
```
- PPM 能被 `ffplay`/GIMP 正常打开显示旋转立方体
- 无段错误，正常退出无泄漏报错（可选：valgrind 过一遍）
- 记录每个 capture 的耗时（stderr 打印 GPU submit + fence wait + mmap read 时间），便于评估性能开销

## 加分项（做完主线再做）
1. 用 frigate/discord 式方式对比：同一时刻 OBS/PipeWire 截图 vs layer 抓的帧，确认色彩一致（HDR 场景除外）
2. 测一下真实游戏负载下的帧率影响：跑 glxgears/vkcube 对比开/关 layer 的 FPS 差异
3. 给 PPM 转 PNG（引入 stb_image_write 单头文件即可），评估能否直接吐出适合喂 VLM 的尺寸（可选 720p blit 下采样）

## 汇报格式
最后给出：
- 关键实现决策（layout transition 方案、同步机制）
- 每次 capture 的实测耗时数字
- vkcube 开/关 layer 的 FPS 对比
- 已知限制 & 下一步建议（特别是要接 VLM 的话，还差什么——降采样、压缩、IPC 等）
