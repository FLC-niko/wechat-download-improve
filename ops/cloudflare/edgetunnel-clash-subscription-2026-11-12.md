# Edgetunnel Clash 订阅修复与公共备用源（2026-11-12）

## 现象
- FlClash 更新订阅失败；`?clash` 返回 `400 订阅转换后端异常：Bad Request`。
- 不带 `&clash` 的 mixed 订阅可正常返回，但偶发 `503 / error code: 1102`。
- 自定义域名的 `/sub` 偶发 502、TLS reset。
- 原有公共源 ripaojiedian 的节点在 FlClash 中几乎全部 Timeout。

## 根因 1：ECH 导致 Clash 转换失败
Edgetunnel 配置开启了 `ECH`，生成的 VLESS 链接带 `ech=...` 参数。
`?clash` 走外部订阅转换后端（`api.v1.mk`，subconverter v2.1.0），该后端拒绝带 ECH 的链接：

`target=clash: explicit Shadowrocket URI ECH resolver has no verified target representation.`

因此整个 Clash 转换返回 400。

处理：关闭 Edgetunnel 配置中的 `ECH`。配置备份在 `.secrets/`。

## 根因 2：Pages Free 的 10ms CPU 限制
`/sub` 生成订阅本身就在 CPU 限制边缘，偶发 `503 / error code: 1102`。
实测与节点数量不严格成正比，属于 Pages Free 的固有限制。

缓解：把 `订阅转换配置.EXPAND` 从 `true` 改为 `false`。
Clash 输出从约 716KB / 12000+ 条规则降到约 53KB / 114 条规则，降低 Worker 热补丁 CPU 和 FlClash 解析压力。

## 当前订阅源
`ADD.txt`：

```text
sub://sub.xdu.qzz.io?port=443#XDU
https://cdn.jsdelivr.net/gh/Pawdroid/Free-servers@main/sub#Paw
https://cdn.jsdelivr.net/gh/snakem982/proxypool@main/source/v2ray-2.txt#Snake
```

三个源都是 Edgetunnel 可消费的格式（`sub://` 生成器 / base64 链接列表），不是 Clash YAML。

## 验证
- mixed：83 条链接（XDU 14 + Paw ~7 + Snake 61）。
- `?clash`：82 个 proxies、8 个分组、114 条规则，连续 3 次 200。
- 校园网实测可用的公共节点（mihomo delay + Cloudflare trace + ChatGPT/Antigravity）：
  - US：`美国 | USA [Snake] 5`、`美国 | USA [Snake]`、`北京市 惟译天创信息技术有限公司 [Paw] 3`（us22，US 出口）。
  - IT：`新西兰 V2CROSS.COM [Paw]` 1/2/3、`意大利 | ITA [Snake]` 1-5。
  - SG：`新加坡 | SGP [Snake]` 当前超时。
  - XDU：`US-美国 [XDU] 4/6/1/5` 正常（178–307ms）。

## 测试过但未加入的源
- `free18/v2ray`（461 节点）：US 节点从香港可达，但校园网超时；体积过大。
- `ermaozi/get_subscribe`（520 节点）、`peasoft/NoMoreWalls`（421 节点）：部分节点短暂可用，随后超时；体积过大。
- `mahdibland/V2RayAggregator`（4452 节点）：过大。
- `passcro`（22）、`vxiaov`（10）：实测无可达节点。
- `ripaojiedian`：仅意大利 SS 可用，US/SG 基本不可用，已移出。

## 已知限制
- 公共节点寿命很短，今天可用不代表明天可用。
- `api.v1.mk` 按请求 URL 缓存转换结果；改配置后可能短时间仍返回旧 YAML（约 15 分钟）。
- `/sub` 仍会偶发 503/1102（Pages Free CPU 限制），客户端重试通常可成功。
- 公共免费节点仅作备用，不要用于登录 ChatGPT / Google / Claude 等重要账号。
- 长期稳定 US/SG 出口仍需 Oracle/AWS VPS 或付费机场。

## 回滚
- ECH / EXPAND / SUBAPI：使用 `.secrets/edgetunnel-config-backup*.json` 重新保存配置。
- ADD.txt：改回仅 `sub://sub.xdu.qzz.io?port=443#XDU`。
