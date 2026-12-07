# Edgetunnel 校园网优选器

## 目标

把 CM 维护的 Cloudflare 中转 IP 池转换成 Edgetunnel 可用的优选入口，并在路由器所在的校园网环境里自动测速、筛选、回写 Cloudflare KV。

最终设备只需要订阅 Edgetunnel，不需要在每台设备上运行脚本。

## 当前架构

```text
https://zip.cm.edu.kg/all.txt
        ↓
路由器 /root/edgetunnel-optimizer.sh
        ↓
从校园网环境测速
        ↓
每个国家保留最快 3 个入口
        ↓
写入 Cloudflare KV ADD.txt
        ↓
Edgetunnel 生成订阅
        ↓
设备订阅 Edgetunnel
```

## 已完成配置

### Edgetunnel

- `订阅转换配置.SUBAPI = https://subapi.cmliussss.net`
- `订阅转换配置.SUBCONFIG = 自定义 Campus 配置`
  - gist: `https://gist.github.com/FLC-niko/ffc480b100cddca197a266f7d70083f7`
  - raw: `https://gist.githubusercontent.com/FLC-niko/ffc480b100cddca197a266f7d70083f7/raw/ACL4SSR_Online_Full_CF_Campus.ini`
- `订阅转换配置.EXPAND = false`
- `优选订阅生成.local = true`
- `优选订阅生成.SUBUpdateTime = 3`
- `ADD.txt` 由路由器自动维护，当前只包含路由器实测可用的 CM 中转 IP。

自定义配置在 `CM_Online_Full_CF` 基础上增加了：

- `🇩🇪 德国节点`
- `🇳🇱 荷兰节点`
- `🇬🇧 英国节点`
- `🇮🇹 意大利节点`

### 路由器

已安装：

- `/root/edgetunnel-optimizer.sh`
- `/root/edgetunnel-optimizer-test.sh`
- `/root/edgetunnel-optimizer-cron.sh`
- `/root/.edgetunnel-optimizer.env`

已加入 cron：

```text
7 */3 * * * /root/edgetunnel-optimizer-cron.sh
```

日志：

```text
/tmp/edgetunnel-optimizer.log
```

状态文件：

```text
/tmp/edgetunnel-optimizer/status.txt
```

## 测试路径

路由器现在用 Cloudflare 的轻量路径测试每个候选入口 IP：

```text
/cdn-cgi/trace
```

这比直接请求完整订阅更适合做延迟筛选，原因：

- 它由 CF 边缘直接应答，测的是「客户端 → 入口 IP → TLS → 边缘」这一段，
  和真实 VLESS 连接的前半段是同一条路径（同 IP、同端口、同 SNI）。
- 旧的 `/sub?token=...` 会把 Worker 执行、KV 读取、订阅转换等延迟混进来，
  这些和入口 IP 无关，反而干扰排序。

它测不到的（已知局限）：

- 吞吐量（响应只有约 300 字节，反映不了带宽拥堵）——由设备端
  OpenClash 的健康检查兜底。
- Worker 是否执行（`/cdn-cgi/*` 不经过 Worker）——这是全局状态，
  不是单个 IP 的属性，部署后用一次真实订阅请求验证即可。

阈值是两级的：

```text
优先：入口延迟 <= 500ms（MAX_ENTRY_LATENCY=0.5）
兜底：500ms ~ 1.5s 里最快的补满每国 3 个（MAX_ENTRY_LATENCY_HARD=1.5）
丢弃：> 1.5s
```

如果你以后想改阈值，在路由器上编辑：

```text
/root/.edgetunnel-optimizer.env
```

调整：

```text
MAX_ENTRY_LATENCY=0.5
MAX_ENTRY_LATENCY_HARD=1.5
```

## 当前部署状态

- 2026-11-21 已通过 `routerssh` Cloudflare Tunnel 把新版脚本部署到路由器。
- 路由器脚本与本地仓库一致：测速路径 `/cdn-cgi/trace`，两级延迟阈值。
- `/root/.edgetunnel-optimizer.env` 已清理旧的 `TEST_PATH=/sub?token=...`（它会覆盖新默认值），并新增：

```text
MAX_ENTRY_LATENCY=0.5
MAX_ENTRY_LATENCY_HARD=1.5
TEST_TIMEOUT=2
```

- 部署时曾两次遇到本地 DNS 瞬时污染（解析到 jsdelivr），重试即可；`curl --resolve` 锁定 CF IP 可完全绕开。

## 校园网实测延迟分布（2026-11-21）

对 120 个抽样候选实测（每国 12 个，3s 上限），仅 41 个可连通：

```text
≤500ms  ：2 个（SG 185ms、KR 260ms）
≤800ms  ：10 个
≤1000ms ：17 个
≤1200ms ：27 个
其余    ：1.2s ~ 2.6s
```

结论：校园网到 CM 中转 IP 的典型延迟是 600ms ~ 1.2s，
`≤500ms` 是稀缺品。严格执行 500ms 会让 10 个国家饿死 7 个
（首轮实测：只剩 SG×2、TW×1、KR×2 共 5 个节点）。

因此采用两级阈值：

```text
优先选 ≤500ms 的入口
不足 KEEP_PER_COUNTRY=3 时，用 500ms~1.5s 里最快的补齐
>1.5s 一律丢弃
```

## 吞吐量实测（2026-11-23）

延迟合格的节点，速度可能差 300 倍——`/cdn-cgi/trace` 的 300 字节响应对带宽完全失明。

入口路径实测（路由器直连中转 IP 下载 8MB，`speed.cloudflare.com/__down` + `--resolve`）：

```text
最快：SG 11.5 MB/s、JP 8.5、KR 8.0、SG 10.7/6.6、US 4.0、TW 3.7 …
最慢：TW 0.037、GB 0.16/0.25、IT 0.20/0.21/0.66、HK 0.37/0.42 …
分布：30 个节点中约 19 个 ≥1.3MB/s，约 11 个 <0.7MB/s
```

慢节点全部通过了延迟筛选（冷测 ≤1.5s），所以纯延迟优选器无法剔除它们。

全链路测速的坑：

- 临时 mihomo 实例（复用 OpenClash 的 clash_meta 二进制）可以正常建隧道
  （gstatic 全链路 delay 867ms 验证通过）。
- 但经隧道下载 `speed.cloudflare.com` 大文件会挂起，疑似共享出口
  `proxyip.cmliussss.net` 屏蔽了测速站的大流量（防止被当测速中继滥用）。
- 全链路吞吐改用非 CF 测速源（如 `proof.ovh.net`）可绕开，但 2026-11-23 下午
  `routerssh` 隧道连续故障，全链路 30 节点数据待隧道稳定后补测。
- 临时实例注意：SSH 断线会留下孤儿 clash_meta（占用 17895/17897/19092/19094
  端口），清理用 `for p in $(pgrep -f tptest); do kill -9 $p; done`。

### 建议的修复 —— 已实施（2026-11-23）

已部署"每 3 小时轻量吞吐复选"：

```text
选择阶段：延迟合格者按国家排序（≤500ms 优先）
  → 逐个实测入口吞吐（2MB / 7s 封顶，443 兜底）
  → ≥0.8MB/s 入选，慢的丢弃并测下一名候选
  → 每国最多测 8 个候选
  → 候选耗尽仍不足 3 个时，回退用延迟排名补位（国家组永不空）
```

相关文件与参数：

```text
/root/edgetunnel-throughput-test.sh          # 入口吞吐探针
/root/edgetunnel-optimizer.sh                # 选择逻辑升级
MIN_ENTRY_THROUGHPUT=800000                   # 及格线（B/s），在 env 里可调
THROUGHPUT_BYTES=2097152                      # 每次拉 2MB
MAX_TP_TESTS_PER_COUNTRY=8                    # 每国探针上限
```

首轮观察（2026-11-23 17:31）：

- 吞吐复选生效：42 个探针、21 个通过、21 个淘汰；淘汰日志抓出 IT 六连杀、
  GB 七连杀、TW 全灭等真慢货。整轮耗时 2 分 51 秒。
- 测量口径修正（同日 18:00 前部署）：`%{speed_download}` 把 TCP/TLS 握手时间
  也摊进平均速度，高延迟入口被低估（165.232.99.206 真速 2~3MB/s 被误判 0.76
  淘汰）。探针 v2 改用纯传输段速度
  `size / (time_total - time_starttransfer)`，冒烟实测：
  SG 节点 6.07MB/s、GB 节点 1.34MB/s（平反）、TW 死慢节点 0.36MB/s（照淘汰）。
- 仍有慢条目属于"回退补位"：该轮抽样里该国没有更快的合格候选。
  TW / IT / HK 尤其明显——CM 池子里这些国家本来货源就少
  （TW 全池仅 16 个 IP，IT 基本全是 194.87.47.x 同一慢段），
  属于池子质量问题，筛选器无米之炊。
- 同一节点的吞吐在早晨与傍晚可差 3~10 倍（校园网波动），3 小时周期重测
  正好自适应。
- 运行日志会记录每次淘汰：`drop slow entry IP:PORT#CC (Bps)`，
  status.txt 新增 `tp_tests` / `tp_passed` 计数。

成本与周期变化：

```text
每轮耗时：25s → 约 3~5 分钟（吞吐探针串行执行，避免抢带宽）
测速流量：约 50~70MB/轮 ≈ 400~550MB/天
```

锁清理 trap 已加入 HUP 信号，SSH 断线不再留死锁。

## 两种延迟口径（重要）

优选器测出的"延迟"和客户端面板显示的"延迟"不是同一把尺子。
2026-11-21 在校园网对同一批 28 个节点做了对照实测：

| 口径 | 测法 | 实测范围 |
|---|---|---|
| 冷连接入口（优选器） | 新建 TCP+TLS+HTTP，约 3~4 个往返，只测入口段 | 180ms ~ 1.2s |
| 全链路复用（Clash/OpenClash 面板、FlClash 延迟测试） | 复用已建立的隧道发一次请求 | 59ms ~ 395ms |

比值约 1/3，且排序基本一致（例：SG 冷 180ms → 面板 60ms；
KR 冷 240ms → 110ms；HK2 冷 1218ms → 395ms）。

结论：

- 冷连接 1.5s 硬顶 ≈ 面板显示约 400ms，符合"实际体验别高于 500ms"的本意。
- 设备实际体验看面板数字；入口筛选用冷连接口径即可，两种口径排序一致。
- 在 Mac 上做本地对照时，若 FlClash 等 TUN 代理正在运行，所有测试会被套一层
  （TCP 握手 0ms 是它的特征），数据失真；干净的对照要在路由器上做。

## 事件记录：2026-11-23 夜间 crond 假死

- 21:07 / 00:07 / 03:07 三轮 cron 周期消失（crond 进程活着、cron 表完好、
  未重启、/tmp 仅用 1% 无写满迹象）。
- 06:07 周期自行恢复；08:13 手动 `/etc/init.d/cron restart` 后，09:07 周期
  正常派发完成（35 探针 / 28 通过），watchdog 的 */5 任务也在 logread 中
  恢复可见。判定为 crond 内部假死，与当晚校园网/cloudflared 的大规模故障
  时间重合。
- 同期 cloudflared 断连（530）整夜，cf-watchdog 每次重启都没能根治，
  需要到路由器手动 `/etc/init.d/cloudflared restart`。
- 若再次出现周期消失，修复命令：

```sh
/etc/init.d/cron restart
```

## 当前结果

最近一次运行（两级阈值版本）：

```text
耗时：约 24 秒
选中：28 个入口
国家：US×3 SG×3 JP×2 HK×2 TW×3 KR×3 DE×3 NL×3 GB×3 IT×3
```

Cloudflare KV `ADD.txt` 当前包含 28 条 `IP:PORT#国家` 记录。

订阅输出：

```text
?clash = HTTP 200
约 42KB
28 个 proxies
34 个分组（含 10 个国家分组）
```

国家分组：

- 香港
- 日本
- 美国
- 台湾
- 新加坡
- 韩国
- 德国
- 荷兰
- 英国
- 意大利

## 性能与长期风险

### 实测

一次完整筛选：

```text
路由器内存变化：约 10~15MB
CPU 峰值：低
耗时：约 23~27 秒
残留进程：无
锁文件：自动清理
日志：限制为最近 300 行
```

### 为什么没有长期内存风险

- 只下载约 270KB 的 `all.txt`
- 每个国家只随机抽 12 个候选
- 每轮总测试约 120 次
- 使用 `curl` 短超时，不会挂死
- 每轮结束后清理锁和临时 country 文件
- 日志由 cron wrapper 截断到 300 行

### 如果以后想更保守

可以把 `/root/.edgetunnel-optimizer.env` 里的：

```text
SAMPLE_PER_COUNTRY=12
```

降到：

```text
SAMPLE_PER_COUNTRY=6
```

或者把 cron 从 3 小时改成 6 小时。

### 入口延迟阈值

两级阈值：

```text
MAX_ENTRY_LATENCY=0.5      # 优先档：≤500ms 的入口优先入选
MAX_ENTRY_LATENCY_HARD=1.5 # 兜底档：500ms~1.5s 里最快的补满每国 3 个
```

校园网实测（2026-11-21）：≤500ms 的入口很稀缺，严格 500ms 会让大部分
国家没有节点，所以保留兜底档。两个阈值都可以在
`/root/.edgetunnel-optimizer.env` 里单独调整；例如把优先档放宽到 800ms：

```text
MAX_ENTRY_LATENCY=0.8
```

## 长期可用性验证

已连续手动执行多轮，结果：

```text
每轮耗时：约 23~27 秒
每轮内存增量：约 10~15MB
运行后残留进程：0
运行后锁文件：无
日志上限：300 行
订阅输出：连续 3 次 HTTP 200，30 proxies / 34 groups
mihomo 配置测试：successful
```

Cloudflare 请求增量估算：

```text
每轮测试约 120 次
每 3 小时 1 轮
每天约 960 次
```

远低于 Cloudflare Pages Free 的 100,000 次/天。

## 更好的出口 IP 订阅

当前 `zip.cm.edu.kg` 只是 **CF 入口/中转 IP 池**，不是出口 IP 池。

如果你需要“名字和真实出口一致”的免费方案，可以看这个项目：

```text
https://github.com/hezhanleiok/gate
```

它用 VPN Gate 的 SSTP 家宽节点做真实出口，并生成 Edgetunnel 可直接使用的：

```text
入口域名:端口#国家-住宅-01$sstp://vpn:vpn@节点域名:端口
```

公开实例：

```text
https://zf158338-eng.github.io/gate/nodes.txt
https://alxsgit.github.io/gate/nodes.txt
```

优点：

- 真实出口
- 家宽/住宅属性更好
- 节点名和出口国家基本一致

缺点：

- SSTP 链路延迟通常在 1.5–4 秒
- 不适合追求 500ms 内总延迟的场景
- 当前公开实例主要是日本 / 韩国，少量其他地区

如果你要 **500ms 内**，更现实的方案是：

1. 继续用 CM 入口 IP 做前置
2. 用一台低延迟 VPS / 住宅 SOCKS5 做固定出口

## 回滚

1. 停止自动更新：

```sh
crontab -l | grep -v edgetunnel-optimizer-cron.sh | crontab -
```

2. 恢复 Edgetunnel 原来的订阅源：

```text
sub://sub.xdu.qzz.io?port=443#XDU
https://cdn.jsdelivr.net/gh/Pawdroid/Free-servers@main/sub#Paw
https://cdn.jsdelivr.net/gh/snakem982/proxypool@main/source/v2ray-2.txt#Snake
```

3. 如需恢复旧的订阅转换后端：

```text
SUBAPI=https://api.v1.mk
SUBCONFIG=ACL4SSR_Online_Mini_MultiMode_CF.ini
```

4. 如需恢复“10 国家分组”配置：

```text
SUBAPI=https://subapi.cmliussss.net
SUBCONFIG=https://gist.githubusercontent.com/FLC-niko/ffc480b100cddca197a266f7d70083f7/raw/ACL4SSR_Online_Full_CF_Campus.ini
```
