# 校园网续作提示词：Edgetunnel / FlClash 订阅与节点验证

> 这份提示词是给远程桌面里的 DeepSeek 的。默认远程桌面是 macOS；如果是 Windows，请优先在 WSL2 里执行，路径按实际调整。

---

你现在在我的远程桌面中工作，网络是 GDUT 校园网。请接着我上一台 Mac 上已经完成的工作继续，不要从零重做。

## 一、目标

1. 在校园网中验证 Edgetunnel 的 mixed 订阅和 `?clash` 订阅是否可用。
2. 用真实代理拨号测试当前订阅里的节点，找出校园网可用的 US / SG / IT 节点。
3. 更新 FlClash 订阅，并把自动组/故障转移组收敛到真正可用的节点。
4. 把校园网复测结果写回报告。
5. 如果订阅再次出现 400 / 503，按下面已知根因排查，不要重新做一遍源筛选。

## 二、当前基线（2026-11-12）

项目目录（远程桌面路径可能不同，先找到实际目录）：

```text
~/wechat-download-improve
# 或
/Users/halo/Public/projects/Topview/wechat-download-improve
```

当前 Edgetunnel 的 `ADD.txt` 只有三个源：

```text
sub://sub.xdu.qzz.io?port=443#XDU
https://cdn.jsdelivr.net/gh/Pawdroid/Free-servers@main/sub#Paw
https://cdn.jsdelivr.net/gh/snakem982/proxypool@main/source/v2ray-2.txt#Snake
```

三个源都是 Edgetunnel 能直接消费的格式（`sub://` 生成器 / base64 链接列表），不是 Clash YAML。

当前 Edgetunnel 配置关键值：

```text
ECH = false
订阅转换配置.EXPAND = false
SUBAPI = https://api.v1.mk
```

最近一次验证结果：

```text
mixed 订阅：83 条链接（XDU 14 + Paw ~7 + Snake 61）
?clash：82 个 proxies、8 个 groups、114 条 rules、约 53KB
连续 3 次请求：HTTP 200
```

已知问题：

- `?clash` 曾经返回 400，根因是 ECH：VLESS 链接里的 `ech=...` 被 `api.v1.mk` 的 subconverter 拒绝，报错关键词是 `explicit Shadowrocket URI ECH resolver has no verified target representation`。已关闭 ECH。
- `/sub` 偶发 `503 / error code: 1102`，是 Cloudflare Pages Free 的 10ms CPU 限制，不是节点全死。客户端重试通常可成功。
- `api.v1.mk` 会按请求 URL 缓存转换结果，改配置后可能短时间仍返回旧 YAML，约 15 分钟。
- 自定义域名偶发 502 / TLS reset，可用 pages.dev 备用地址对比。
- Edgetunnel 的后台 admin cookie 已过期，访问会 302；不要依赖 cookie，必要时用 Cloudflare KV API 读写 `ADD.txt` / `config.json`。
- 我这边原 Mac 的 FlClash 仍是旧的 34 节点订阅，需要更新；远程桌面如果也用 FlClash，以实际 profile 为准。

## 三、必须存在的文件

请先检查以下文件是否存在。缺失就停下来告诉我，不要猜 URL、token 或 UUID。

```text
.secrets/edgetunnel-sub-url                 # 自定义域名的 Edgetunnel Clash 订阅地址
.secrets/edgetunnel-sub-url-pagesdev        # pages.dev 备用 Clash 订阅地址
.secrets/cloudflare-debug.json              # Cloudflare API token / account
.secrets/edgetunnel-config-backup-*.json    # ECH / EXPAND / SUBAPI 修改前备份
.secrets/edgetunnel.cookies                 # 可能已过期，仅作参考
.secrets/azure_password                     # 可选：Azure 门户/账号相关
.secrets/router_password                    # 可选：路由器相关
.local/cloudflare-20261111/proxy_link_parser.py
ops/cloudflare/edgetunnel-clash-subscription-2026-11-12.md
```

`.secrets/` 和 `.local/cloudflare-20261111/` 都在 `.gitignore` 里。复制到远程桌面后保持仅当前用户可读：

```bash
chmod 700 .secrets
chmod 600 .secrets/*
```

Cloudflare KV 信息（token 在 `.secrets/cloudflare-debug.json`，不要打印到报告里）：

```text
Pages 项目：989gdut989v2
KV namespace：301b9fc553014449b213a0faed96bc16
KV keys：ADD.txt、config.json
```

## 四、SSH 密钥（远程桌面可能没有）

如果任务需要 SSH 到 Azure / Oracle / 路由器，请先把下面这些文件从我的原 Mac 复制到远程桌面的 `~/.ssh/`。这些是我自己的机器，不需要额外申请权限；但不要提交到 git，也不要把私钥内容发到聊天或报告里。

| 原 Mac 路径 | 用途 |
|---|---|
| `~/.ssh/ctf-cpa-mac.pem` | `ctf-cpa` 主机（Azure 香港，`azureuser`），用于香港出口对比；如果 openclaw 在这台机上，也用它 |
| `~/.ssh/oracle-2026-10-19.key` | Oracle 实例；继续 Oracle A1 相关操作时用 |
| `~/.ssh/id_ed25519` + `~/.ssh/id_ed25519.pub` | 默认密钥，GitHub / 其他主机可能用到 |
| `~/.ssh/uu_windows` + `~/.ssh/uu_windows.pub` | 如果还需要访问那台 Windows 主机再复制；不确定就先别用 |
| `~/.ssh/config` | 包含 `ctf-cpa`、校园内主机、`routerssh` 三个 Host 配置 |
| `~/.ssh/known_hosts` | 避免 `ctf-cpa` 的 StrictHostKeyChecking 首次连接失败 |

复制后设置权限：

```bash
chmod 700 ~/.ssh
chmod 600 ~/.ssh/ctf-cpa-mac.pem
chmod 600 ~/.ssh/oracle-2026-10-19.key
chmod 600 ~/.ssh/id_ed25519
chmod 600 ~/.ssh/uu_windows
chmod 644 ~/.ssh/*.pub
chmod 600 ~/.ssh/config
chmod 600 ~/.ssh/known_hosts
```

注意：

- `ctf-cpa` 的配置使用 `StrictHostKeyChecking yes`，如果没有复制 `known_hosts`，连接会失败。不要直接关掉校验；可以先复制 `known_hosts`，或者确认指纹后改成 `accept-new`。
- `routerssh` 使用 `cloudflared access ssh`，不是普通 SSH 端口。远程桌面需要安装 `cloudflared`，并把 `~/.ssh/config` 里的 `ProxyCommand` 路径改成实际路径（macOS Homebrew 通常是 `/opt/homebrew/bin/cloudflared`）。
- 如果远程桌面是 Windows：优先用 WSL2；SSH 文件放 `C:\Users\<你>\.ssh\`，在 WSL 里对应 `/mnt/c/Users/<你>/.ssh/`，也可以直接复制到 WSL 的 `~/.ssh/`。FlClash 的配置路径不要硬编码 macOS 路径，按实际安装位置找。
- 不要生成新密钥覆盖原文件，也不要往服务器的 `authorized_keys` 里追加新 key，除非我明确同意。

## 五、安全边界

- 不创建 Azure 付费资源；Azure for Students 余额约 $16.64。
- 不反复重试 Oracle A1；容量问题不是靠高频重试解决的。
- 公共免费节点只用于连通性和网页可达性测试，不要用来登录 ChatGPT / Google / Claude 等重要账号。
- 不要把 token、UUID、订阅 token、完整服务器 IP 写进报告或聊天；用节点名代替。
- 涉及 Cloudflare 配置、`ADD.txt`、`config.json` 的写操作，先说明理由并等我确认。
- 不要重新开启 `ECH`，也不要把 `订阅转换配置.EXPAND` 改回 `true`；前者会导致 `?clash` 400，后者会把 YAML 从约 53KB 涨到约 716KB / 12000+ 条规则。
- FlClash 本地配置可以改，但修改前先导出/备份当前 profile。
- 不覆盖旧报告；在现有报告里追加“校园网复测”小节。

## 六、执行步骤

### Step 1：确认环境和校园网出口

```bash
cd <实际项目目录>
uname -a
command -v curl python3 ruby mihomo cloudflared
curl -sS --max-time 10 https://www.cloudflare.com/cdn-cgi/trace | grep -E '^(loc|colo)='
```

记录校园网直连的 `loc` / `colo`。这只是对照，不代表代理出口。

### Step 2：验证订阅

```bash
SUB=$(cat .secrets/edgetunnel-sub-url)
SUB_DEV=$(cat .secrets/edgetunnel-sub-url-pagesdev)

for i in 1 2 3 4 5; do
  code=$(curl -sS -L --http1.1 --max-time 90 \
    -A 'FlClash/0.8.80 clash.meta' \
    -o /tmp/edge-clash.yaml \
    -w '%{http_code}' "$SUB")
  echo "try $i: $code"
  [ "$code" = "200" ] && break
  sleep 2
done
```

检查 YAML：

```bash
ruby -ryaml -e '
  d = YAML.load_file("/tmp/edge-clash.yaml")
  ps = d["proxies"] || []
  puts "proxies=#{ps.size} groups=#{(d["proxy-groups"] || []).size} rules=#{(d["rules"] || []).size}"
'
```

如果 Ruby 不可用，用 Python + PyYAML 或 `yq` 做同样的检查。

判断标准：

- HTTP 200 且能解析出 proxies / groups / rules，算正常。
- 数量不必严格等于 82/8/114；上游源每天会变。若差异很大（例如少于 40 个 proxies），先检查三个源是否都成功返回。
- 如果返回 400：先在响应里搜 `ECH`。确认 `config.json` 中 `ECH=false`，并检查源里是否又出现了带 `ech=` 的 VLESS 链接。不要通过关闭 TLS 来绕过。
- 如果返回 503 / 1102：重试 3–5 次；再用 pages.dev 备用地址对比；记录成功率。不要因为一次 503 就改 `ADD.txt`。
- 如果怀疑 `api.v1.mk` 缓存：在 URL 后追加 `&_t=$(date +%s)` 再请求，或等约 15 分钟。注意 URL 已有 `?` 时用 `&`。

### Step 3：用 mihomo 做真实拨号测试

不要只看节点列表，也不要用 FlClash 的“延迟数字”直接当结论。用订阅里的 proxies 生成一个临时 mihomo 配置：

```bash
mkdir -p /tmp/edge-campus
```

可以用 Ruby 从 `/tmp/edge-clash.yaml` 抽取 `proxies`，生成最小配置：

```bash
ruby -ryaml -rjson -e '
  d = YAML.load_file("/tmp/edge-clash.yaml")
  ps = d["proxies"] || []
  cfg = {
    "mixed-port" => 17895,
    "allow-lan" => false,
    "mode" => "rule",
    "log-level" => "warning",
    "external-controller" => "127.0.0.1:19095",
    "proxies" => ps,
    "proxy-groups" => [{
      "name" => "PROXY",
      "type" => "select",
      "proxies" => ps.map { |p| p["name"] }
    }],
    "rules" => ["MATCH,PROXY"]
  }
  puts JSON.generate(cfg)
' > /tmp/edge-campus/config.yaml
```

如果 Ruby 不可用，用 Python 读写 YAML；不要直接改生产 FlClash 配置。

启动 mihomo（路径按实际安装位置调整）：

```bash
mihomo -d /tmp/edge-campus -f /tmp/edge-campus/config.yaml \
  > /tmp/edge-campus/log.txt 2>&1 &
curl -sS --max-time 5 http://127.0.0.1:19095/version
```

测试所有节点：

- 延迟接口：`GET /proxies/<urlencoded-name>/delay?url=http://www.gstatic.com/generate_204&timeout=5000`
- 并发 16–24，超时 5 秒。
- 对延迟成功的节点，切换 `PROXY` 到该节点，然后依次请求：
  - `https://www.cloudflare.com/cdn-cgi/trace`，记录 `loc`
  - `https://chatgpt.com`，只记录 HTTP 状态，不登录
  - `https://antigravity.google`，只记录 HTTP 状态，不登录
- 结果表至少包含：节点名、类型、延迟、`loc`、ChatGPT 状态、Antigravity 状态、时间。
- 对准备保留的节点，隔 3–5 分钟再测一次，避免把“刚好活着”当成稳定。

判定：

- `loc=US` / `SG` / `IT` 且 trace 200，算出口正确。
- ChatGPT / Antigravity 返回 200 优先；403 标记为“受限”；000 / 超时标记为“不可达”。
- 公共节点寿命很短，今天可用不代表明天可用。不要把一次成功当成长期结论。

### Step 4：重点检查这些节点

之前校园网测过的结果如下，只作为起点，必须重新测：

**美国**

- `US-美国 [XDU] 4` / `6` / `1` / `5`，之前 178–307ms。
- `美国 | USA [Snake] 5`
- `美国 | USA [Snake]`
- `北京市 惟译天创信息技术有限公司 [Paw] 3`（us22，之前是 US 出口）

**意大利（稳定备用）**

- `新西兰 V2CROSS.COM [Paw]` 1 / 2 / 3
- `意大利 | ITA [Snake]` 1–5

**新加坡**

- `新加坡 | SGP [Snake]` 之前超时；只有这次实测通过才加入自动组。

注意：

- 不要被节点名骗了。`美国 Amazon EC2服务器 [Paw]`、`美国 Xerox [Paw]` 之前延迟测试失败或实际出口不是 US，不能直接当美国节点。
- XDU 是美国主力，公共节点只是备用。
- 不要再次把 free18 / ermaozi / NoMoreWalls / mahdi 加进 `ADD.txt`，除非这次校园网实测证明它们稳定；它们之前的问题是校园网到节点 IP 超时，而且体积太大。
- 如果 `snakem982` 的 jsDelivr 地址偶发 404，先重试或换 `fastly.jsdelivr.net`，不要立刻删源。

### Step 5：更新 FlClash

1. 先备份/导出当前 FlClash profile。
2. 用 `.secrets/edgetunnel-sub-url` 更新订阅；如果失败，用 pages.dev 备用地址。
3. 确认订阅更新后至少有接近 82 个 proxies；遇到 503/1102 就重试，不要改源。
4. 更新会覆盖旧的手动筛选，这是正常的。
5. 如果 UI 支持编辑代理组，按下面收敛；如果不确定，只输出建议，不要盲改：

```text
US-AUTO（url-test / fallback，interval 1800）
  优先：US-美国 [XDU] 4/6/1/5
  备用：美国 | USA [Snake] 5 / 美国 | USA [Snake]
  备用：北京市 惟译天创信息技术有限公司 [Paw] 3

IT-BACKUP（fallback，interval 1800）
  新西兰 V2CROSS.COM [Paw] 1/2/3
  意大利 | ITA [Snake] 1–5

SG（仅实测通过后加入）
  新加坡 | SGP [Snake]
```

不要把全部 82 个节点塞进一个自动组；很多节点会 Timeout，会把切换拖慢。

### Step 6：可选：检查 Cloudflare 用量

如果还有时间，用 `.secrets/cloudflare-debug.json` 里的 API token 只读查询 Pages 请求量 / CPU 使用情况，确认 `EXPAND=false` 后是否下降。不要改配置，也不要把 token 写进报告。

### Step 7：写回报告

在 `ops/cloudflare/edgetunnel-clash-subscription-2026-11-12.md` 末尾追加“校园网复测”小节，包含：

1. 测试时间、校园网直连 `loc` / `colo`。
2. `?clash` 每次请求的 HTTP 状态、大小、proxies/groups/rules 数量。
3. mixed 订阅链接数量和类型分布。
4. 实测可用节点表（节点名、延迟、出口 loc、ChatGPT/Antigravity 状态）。
5. FlClash 更新结果：是否 82 个 proxies、是否成功保存、哪些组被调整。
6. 仍然失败的项目和下一步建议。

报告里不要写 token、UUID、订阅 token、完整服务器 IP。

## 七、验收标准

完成时至少满足：

- `?clash` 能返回 200 并解析出接近 82 个 proxies。
- 至少找到 2 个校园网可用的 US 节点，且 `loc=US`。
- 至少保留 1 个 IT 备用节点（如果实测可用）。
- SG 只有在实测通过时才写入推荐。
- FlClash 已更新，或明确说明为什么无法更新。
- 报告已追加校园网复测结果。
- 没有修改 Azure 资源、没有高频重试 Oracle、没有用公共节点登录重要账号。

## 八、遇到这些情况先停下来问我

- `.secrets/` 或 SSH 密钥缺失，无法安全复现。
- `?clash` 持续 400，且关闭 ECH 后仍无法定位。
- `/sub` 连续 10 分钟以上 503/1102，重试和 pages.dev 都失败。
- 需要修改 Cloudflare `ADD.txt` / `config.json` / 任何账号配置。
- 需要新建 Azure / Oracle 资源，或需要付费。
- FlClash 更新会覆盖我现有配置，而你没有备份成功。
