# GPU 服务器运维踩坑清单（全部真实事故复盘）

> 按"症状 → 根因 → 解法"组织。本地 AI 服务器的运维坑和算法无关，
> 但每一条都能让服务停摆——而且往往在你最不想停的时候。

## 一、NVIDIA 驱动 / 内核

### 1. Driver/library version mismatch
- **症状**：`nvidia-smi` 报 `Failed to initialize NVML: Driver/library version mismatch`
- **判据**：`dkms status` 显示新版本已 installed，但 `/proc/driver/nvidia/version` 还是旧版 = 只需卸载重载，**不用重编译**
- **解法**：
  ```bash
  systemctl stop <推理服务>        # 先让 GPU 空出来
  modprobe -r nvidia_uvm nvidia_drm nvidia_modeset nvidia
  modprobe nvidia && modprobe nvidia_uvm nvidia_modeset nvidia_drm
  systemctl start <推理服务>
  ```
- **坑**：推理服务占着 GPU 不放时 `modprobe -r` 卸不掉，必须先停服务

### 2. 内核升级后驱动掉队
- **症状**：推理服务 `active (exited)`、端口无监听、日志 "no graphics card found"、NVML 通信失败
- **排查顺序**：`uname -r` 与 `dkms status` 是否匹配 → 不匹配就是此坑
- **解法**：
  ```bash
  apt install -y linux-headers-$(uname -r)
  sudo dkms install --force -m nvidia -v <版本> -k $(uname -r)   # 不加 --force 会 skip
  sudo modprobe nvidia && systemctl restart <推理服务>
  ```
- **变体**：linux-modules-nvidia 包"已安装但 .ko 文件缺失"（只有 .sig），
  `dpkg --configure -a` / `--reinstall` 都报错 → 直接走上面的 DKMS 手动编译

## 二、systemd / 进程管理

### 3. exit 0 陷阱（最阴险的坑）
- **症状**：命令链 `systemctl restart xxx && 验证` 顺利走完，但服务根本没重启
- **根因**：无 sudo 的 `systemctl restart` 失败但脚本继续跑（或被 `;` 连接）
- **铁律**：**重启后必须 pgrep 核验进程和参数，不能信命令链返回值**
  ```bash
  pgrep -af "推理服务进程关键词"   # 核验进程存在 + 参数正确
  ```
- **连带坑**：`pgrep -f` 会匹配到自己的命令行，加 `grep -v grep` 或用精确模式

### 4. launch 层枚举 < 引擎层能力
- **症状**：给启动层传一个引擎明明支持的参数，服务直接拒启（停机！）
- **根因**：启动包装层（launcher）有自己的合法值枚举，比引擎二进制窄
- **铁律**：改参数前先查 **launcher 层** 的 --help 合法值，不是引擎的；
  生产服务改参一律先在测试环境过一遍启动

### 5. 环境变量覆盖代码默认值
- **症状**：改了代码里的默认值，运行时还是旧值
- **根因**：systemd unit / docker-compose environment 里同名变量优先级更高
- **解法**：改环境变量所在层，别只改代码

## 三、日志与排查

### 6. 日志不在你以为的地方
- systemd 服务查 `journalctl -u <服务名>`——但如果服务把 stdout 重定向到文件，
  journalctl 可能是空的，真身在服务自己的日志目录
- **排查顺序**：journalctl → 服务配置里的重定向路径 → `ss -tlnp` 确认端口在听
- docker 容器：`docker logs` **重启不清空**，`grep | tail` 会混新旧日志，
  重要结论要带时间过滤

### 7. 错误计数虚高
- **案例**：日志里 814 条 "error"，全量归类后发现全是健康检查/探活的预期输出
- **铁律**：错误率统计前先按错误类型分组，别被裸计数吓到

## 四、存储与 I/O

### 8. 断电后遗症三连
- **下载文件截断**：大文件（模型 GGUF 等）断电后不完整 → 用预期字节数校验，
  `curl -C -` 续传；服务启动前校验完整性
- **镜像损坏**：docker 镜像 exec format error（连纯 CPU 镜像也复现）→ `docker rmi` 重拉
- **构建依赖半装**：apt 中断导致包不完整，编译期连环报错 → 先 `dpkg --configure -a` 清场

### 9. SSD spill 不背锅（但也不白干）
- KV cache 溢出到 SSD 是后台写，通常不阻塞请求；但单次 spill 十万 token 级会占 I/O 数秒
- 频繁 spill = 缓存预算不足的信号，结合命中率决定是否加预算

## 五、SSH / 远程操作

### 10. 远端后台任务卡死通道
- **症状**：SSH 跑 `command &`（远端后台）后通道 100% 卡住
- **根因**：远端进程继承了 SSH 通道的 stdout/stderr，通道等 EOF 等不到
- **解法**：`setsid nohup command >log 2>&1 &` 完全脱离会话；
  自动化场景推荐"启动即断开，新连接查状态"模式

### 11. 嵌套引号炸命令
- **症状**：`ssh host "cmd with 'nested' quotes"` 各种诡异的解析错误
- **解法**：复杂命令写脚本文件推送过去再执行，**不硬拼一行命令**

---

*持续更新。每条都是生产环境真实踩过、付出过停机时间的坑。*
