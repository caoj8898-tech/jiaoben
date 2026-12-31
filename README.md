# BOSS J 一键安装脚本（v1.0.52）

BOSS J 一键安装 / 管理脚本。菜单、安装流程和命令行用法对标常见的 sing-box 一键脚本，但**代码全部是重新写的**，没有复制原版脚本的代码。

> 许可证：本脚本为 MIT 许可（见 `LICENSE`）。sing-box 本身是另一个项目（SagerNet/sing-box，GPL-3.0），本脚本只下载它的官方 release 二进制，不捆绑 sing-box 源码。

## 一键运行

1. 普通安装（出菜单，自己选）：

```bash
bash <(wget -qO- https://raw.githubusercontent.com/caoj8898-tech/jiaoben/main/sing-box.sh)
```

2. 一键快速安装（英文，全部协议默认）：

```bash
bash <(wget -qO- https://raw.githubusercontent.com/caoj8898-tech/jiaoben/main/sing-box.sh) -K
```

3. 一键快速安装（中文）：

```bash
bash <(wget -qO- https://raw.githubusercontent.com/caoj8898-tech/jiaoben/main/sing-box.sh) -L
```

> 注意：仓库必须是公开的才能用这个链接拉到，私有会返回 404。

## ⚠️ 订阅地址带 UUID 前缀（旧 /sub 链接打不开）

**全部订阅地址前面都有一段 UUID**：`http://<服务器>:<端口>/<UUID>/sub`（这个 UUID 就是安装时生成的那个 UUID，`install.env` 里的 `WIZ_UUID`）。分客户端的地址也一样：`/<UUID>/sub/v2rayn`、`/<UUID>/sub/clash`、`/<UUID>/sub/sing-box`、`/<UUID>/sub/auto`、`/<UUID>/sub/qr`、`/<UUID>/sub/index`，全部带前缀。

- **不带 UUID 的旧订阅链接打不开**：nginx 只认带 UUID 的地址，不带 UUID 的返回 404。这是故意的——以前任何人只要知道服务器 IP 和 8080 端口就能拉走全部节点链接，现在不知道 UUID 就拉不到。
- **客户端里还是旧订阅地址时**：跑一次菜单 1（`cj -n`），复制新的订阅地址（带 UUID 的），到客户端里把旧订阅地址换成新的、重新同步一次。只在客户端里点“更新订阅”没用——旧地址本身已经失效了。
- **节点分享链接（`vless://`、`trojan://` 这种）没变**：已经发出去的单个节点链接照常用，不用换；变的是订阅地址。
- **二维码也变了**：`/sub/qr` 的二维码现在扫出来的是带 UUID 的新订阅地址，旧的二维码图片失效，重新生成后用新的。



>
>
>
>
>
>
>

也可以先下载再运行：

```bash
wget https://raw.githubusercontent.com/caoj8898-tech/jiaoben/main/sing-box.sh
bash sing-box.sh
```

装好后直接用快捷命令：

```bash
cj          # 打开菜单
cj -n       # 查看节点信息
cj -s       # 开/关 sing-box
cj -a       # 开/关 Argo
cj -t       # 修改 Argo
cj -d       # 修改配置
cj -v       # 同步 Sing-box 和 Argo 至最新版本
cj -b       # 升级内核、安装BBR、DD脚本
cj -r       # 增删协议
cj -u       # 卸载
```

## 支持的系统

Debian、Ubuntu、CentOS / RHEL、Alpine、Armbian、Fedora、Arch Linux，x86_64 和 aarch64。需要 root 用户运行。支持 systemd 和 OpenRC。

## 主菜单

没装过时（1–9 + 0）：

| 选项 | 说明 |
| --- | --- |
| 1 | 一键快速安装（全部协议） |
| 2 | 安装 + 订阅 + Argo |
| 3 | 安装 + Argo |
| 4 | 安装 + 订阅 |
| 5 | 自定义安装 |
| 6 | 网络测速 |
| 7 | Argo 工具 |
| 8 | 订阅工具 |
| 9 | Hysteria2 工具 |
| 0 | 退出 |

装好后（1–13 + 0）：

| 选项 | 说明 |
| --- | --- |
| 1 | 查看节点信息（`cj -n`） |
| 2 | 客户节点管理 |
| 3 | 关闭 Sing-box（`cj -s`），运行时显示“关闭”，停用时显示“开启” |
| 4 | 关闭 Argo（`cj -a`），运行时显示“关闭”，停用时显示“开启” |
| 5 | 更换 Argo 隧道（`cj -t`） |
| 6 | 修改节点配置（`cj -d`） |
| 7 | 同步 Sing-box 和 Argo 至最新版本（`cj -v`） |
| 8 | 升级内核、安装BBR、DD脚本（`cj -b`） |
| 9 | 增加 / 删除协议（`cj -r`） |
| 10 | 卸载（`cj -u`） |
| 11 | 安装 ArgoX 脚本 (argo + xray) |
| 12 | 安装 sba 脚本 (argo + sing-box) |
| 13 | 安装 TCP brutal |
| 14 | 隧道运行状况测试 |
| 15 | 升级脚本至最新版本（`cj --update-script`） |
| 16 | 恢复上个版本 |
| 0 | 退出 |

菜单顶部会显示脚本版本、系统信息（操作系统 / 内核 / 架构 / 虚拟化）、IPv4 / IPv6，以及 Sing-box / Argo / Nginx 的状态、版本、内存占用和流量，整块系统信息都是加粗绿色，系统信息每行之间空一行，不挤在一起。IPv4 / IPv6 后面会显示国家中文名和网络运营商名，三列对齐（IP、国家、运营商，例如 `170.9.26.154         美国          (Oracle Corporation)`，从公开 IP 库查的 ISP 和国家，查不到就不显示，不影响菜单；显示的是网络运营商，不是 VPS 转售品牌——公开库里这段 IP 登记在 Oracle Corporation 名下）。Argo 那一行会显示隧道类型和当前隧道域名：固定隧道显示「（固定隧道 <隧道域名>）」，临时隧道显示「（临时隧道 xxx.trycloudflare.com）」，没开 Argo 就不显示。状态在中文模式下显示为开启 / 关闭 / 未安装（英文模式 Running / Stopped / Not installed）。主菜单底部右下角显示累计运行次数（中文「累计运行 N 次」，英文 `Total runs: N`），每次进菜单加 1，次数存在 `/etc/sing-box/run_count`，重装脚本不丢；单项命令（`cj -n` 等）不计数；节点列表（菜单 1 / `cj -n`）末尾右下角也显示这个次数，只显示、不计数。菜单选项（主菜单和所有子菜单）都是加粗黄色，子菜单标题是加粗绿色，状态/进度行加粗，「请选择：」提示是绿色。

## 安装向导

按顺序问：服务器名称（必填，如 DD、CC、Oracle）→ 选协议 → 起始端口（默认 8881，连续分配）→ 服务器地址（默认自动探测的公网 IP）→ UUID（默认随机生成）→ 节点名 → 客户端指纹（chrome / firefox）→ Reality 私钥（有 Reality 协议时，留空自动生成）→ Hysteria2 的 Realm、带宽、端口跳跃（只有选了 Hysteria2 才问）→ CDN 优选域名、订阅开关、Argo（只有选了走 Cloudflare 的协议才问）→ nginx 订阅端口。

## 服务器名称：必填，订阅里显示为这台服务器的名字

安装向导第一个就问服务器名称（必填，没有默认值，例如 DD、CC、Oracle）。空输入或只输空格不接受，会警告并重新问，直到输入有效值；最多 20 个字符，不能包含 `# ? / |`、空格或控制字符。服务器名称只用在订阅链接后面：管理员订阅链接是 `.../sub#DD` 这样，客户订阅是 `.../sub#DD-客户名` 这样，导入客户端后订阅列表里就显示这个名字而不是一串链接。`#` 后面的部分客户端自己看，不会发到服务器。已经装好的机器如果没有设过服务器名称，订阅链接保持原样不变（不带 `#`），在菜单 6 里设一次就行。

## CF 节点出口国旗：CF 节点名字前面自动加国旗

小火箭这类客户端优先按节点备注名称匹配国旗：CF 节点名字里有「WS」，会被当成萨摩亚的国家代码 WS，显示萨摩亚旗，和出口 IP 没关系。国旗按出口 IP **自动检测、自动保存**，不用动手：新装机器第一次导出、老机器升级后第一次导出或打开菜单 6，脚本查出口 IP 的国家（Cloudflare trace、ip-api、ip.sb 三个来源），把国旗存进 `install.env` 并显示检测到的 IP 和国家，之后导出不再联网。导出时只给 4 个 CF 节点（VLESS + WS + TLS、Trojan + WS、VMess + WS + TLS、Trojan + HTTP，包括客户节点）的名字最前面自动加国旗前缀，例如「🇺🇸 <J> Trojan-WS」，盖过 WS 的萨摩亚匹配；直连节点名字不动。普通链接、Shadowrocket 订阅、Clash、sing-box 订阅、VMess 的 ps、客户订阅全都带。只有检测不正确时才需要人为修正：广播 IP 或注册地和机房不一致的 IP，数据库可能报出别的国家，这时在菜单 6「CF 节点出口国旗」里输入国家代码（如 `GB`、`US`、`JP`）或国家名（如 英国、美国、日本）修正，脚本自动换成国旗，手动的永远优先、不会被自动检测改回去；输入 `auto` 重新检测，输入 `off` 关闭国旗（关了就一直关，不会自动加回来）。终端里国旗可能显示成方框（字体不支持），菜单里国旗后面带国家代码，看代码就行，手机客户端里旗子是正常的。客户端更新订阅，CF 节点就显示出口国旗了。

## 节点名：默认是 <J>，空格 = 不加前缀

安装向导问节点名时（菜单 6 里改节点名也一样），三种输法：

- **直接回车（什么都不输）**：用默认名 **<J>**，节点显示为「<J> Trojan-WS」「<J> VLESS-WS-TLS」这样。
- **只输一个空格**：不要前缀，节点只显示协议名，例如「Trojan-WS」「VLESS-WS-TLS」，前面没有空格。
- **自己输名字**：就用你输的名字。

只在新安装时用这个默认；已经装好的机器，存着的名字（`install.env` 里的 `WIZ_NODE_NAME`）不会被改掉，菜单 6 里改了才变。

## 协议表（19 种，全称）

协议名用 WS 缩写：WebSocket 写成 WS；Shadowsocks 不写 SS；Hysteria2 不写 Hy2。链接里的 `type=ws`、`type=http`、`ss://` 等是客户端协议格式本身，不能改，不算简写。内部 tag（如 `vless-ws-tls`）只用在配置文件名和 JSON 里。

| 编号 | 字母 | 协议全称 | 内部 tag | 走 Cloudflare | 速度 |
| --- | --- | --- | --- | --- | --- |
| 1 | b | Hysteria2 | hysteria2 | 否 | 442ms（中） |
| 2 | c | VLESS + Reality | vless-reality | 否 | 346ms（中） |
| 3 | d | VLESS + Reality (Vision) / XTLS + Reality | xtls-reality | 否 | 718ms（慢） |
| 4 | e | AnyTLS | anytls | 否 | 462ms（中） |
| 5 | f | TUIC | tuic | 否 | 435ms（中） |
| 6 | g | Trojan | trojan | 否 | 845ms（慢） |
| 7 | h | Shadowsocks | shadowsocks | 否 | 158ms（快） |
| 8 | i | VLESS + WS + TLS (CF) | vless-ws-tls | 是 | 223ms（快） |
| 9 | j | Trojan + WS (CF) | trojan-ws-tls | 是 | 191ms（快） |
| 10 | k | VMess + WS + TLS (CF) | vmess-ws-tls | 是 | 184ms（快） |
| 11 | l | Trojan + HTTP (CF) | trojan-http | 是 | 138ms（快） |
| 12 | m | Shadowsocks 2022 AES-256 | ss2022-256 | 否（直连，不走 CF） | 202ms（快） |
| 13 | n | VLESS + WS + Reality | vless-ws-reality | 否 | 886ms（慢） |
| 14 | o | VLESS + TCP + TLS (Vision) | vless-tls | 否 | 254ms（快） |
| 15 | p | Trojan + Reality | trojan-reality | 否 | 369ms（中） |
| 16 | q | Shadowsocks 2022 | ss2022 | 否 | 659ms（慢） |
| 17 | r | H2 + Reality | h2-reality | 否 | 1232ms（慢） |
| 18 | s | gRPC + Reality | grpc-reality | 否 | 952ms（慢） |
| 19 | t | AnyTLS + Reality | anytls-reality | 否 | 358ms（中） |

速度列是 2026-11-25 用户在 Shadowrocket 上测的参考延迟（<300ms 快，300–600ms 中，>600ms 慢）；实际速度随网络和时间变化。

选协议时：`a` = 全部 19 种；字母 `b`–`t` 对应第 1–19 种；也可以直接输数字 `1`–`19`。可多选，可连写（如 `bcd`）、可空格、可逗号，大写自动转小写。端口按选择顺序从起始端口连续分配（例如起始端口 8881，全选占 8881–8899）。

第 3 号就是 XTLS + Reality（Vision 流控），和第 2 号普通 VLESS + Reality 不重复。


## 替换说明（11–12 号，原来想要的写法在官方 sing-box 上跑不起来）

实测 sing-box 1.14.4 官方二进制：

- **12 号**：原来想要的 Shadowsocks + WS，`shadowsocks` 入站没有 `transport` 字段，写进去 `sing-box check` 会报错。改成官方支持的等价组合 **Shadowsocks 2022 AES-256**（`2022-blake3-aes-256-gcm`，32 字节密钥），菜单和链接都按这个名字写。它不再标注 (CF)、排在 CF 组后面（12 号），因为它没有传输层可供 nginx / Argo 代理，只能直连。
- **11 号**：原来想要的 Trojan + XHTTP，`xhttp` 不是官方 sing-box 的合法传输类型（`unknown transport type: xhttp`，只存在于个别打补丁的 fork 里）。改成官方支持的等价组合 **HTTP 传输**（`type=http`，HTTP/1.1 + H2，路径和 CDN 流程复用 WebSocket 那套），菜单改成 Trojan + HTTP。VLESS + HTTP、VMess + HTTP 本来也是这个替换，但已删掉（走 CF 超时），不在协议表里。

如果坚持要原汁原味的 XHTTP / Shadowsocks + WS，只能换核心（例如带 XHTTP 补丁的 fork 或 Xray-core），不在本脚本“官方 sing-box 二进制”的路线内。其余 17 种已在 sing-box 1.14.4 上逐个 `sing-box check` 通过，19 种合在一起也能通过，实际启动时 19 个入站全部监听。

## CF 节点提速（走 Cloudflare 的 4 个协议）

走 Cloudflare 的 4 个协议（VLESS + WS + TLS、Trojan + WS、VMess + WS + TLS、Trojan + HTTP）的配置全部按原版脚本对齐，目标是和原版 CF 节点一个速度：

- **多路复用 + brutal**：这 4 个入站都开了 `multiplex`（多路复用，`padding: true`）和 `brutal`（上行 1000 Mbps / 下行 1000 Mbps）。多路复用让客户端能同时开多条并行流，对高延迟的 Cloudflare 链路很关键；直连协议（其余 15 种）没加，保持原样。brutal 是有条件开：只有内核装了 brutal 模块（`lsmod` 能查到，或 `modprobe brutal` 能加载）才开，没装就不开，和原版的做法一样，不写死 `true`。
- **TLS 只用 1.3**：VLESS + WS + TLS、Trojan + WS、Trojan + HTTP 这 3 个入站的 TLS 改成 `min_version: 1.3, max_version: 1.3`；nginx 里这 4 个 CF 位置也加了 `proxy_ssl_protocols TLSv1.3;`；nginx 里原来写的 `proxy_ssl_session_reuse off` 删掉了（用默认的开，WS 长连接建连时可以会话复用）。
- **VMess + WS + TLS 走明文回源**：这个入站的 TLS 关掉了，nginx 到 sing-box 这一跳改成明文 `http://127.0.0.1:端口`（原来是 `https://`）。客户端看到的链接完全没变（还是 `security=tls` / `tls: true`，客户端到 Cloudflare 边缘还是 TLS），只是本机 nginx → sing-box 这一跳不再多做一次 TLS。VLESS + WS + TLS、Trojan + WS、Trojan + HTTP 这 3 个入站的 TLS 保持开启，没动。
- **cloudflared 隧道强制走 HTTP/2（关键）**：cloudflared 启动时加了 `--edge-ip-version auto --protocol http2`（三个分支：Token、JSON、临时隧道，全部都加）。原版就是这么写的；不加这个参数时 cloudflared 默认 `auto`，优先走 QUIC（UDP 7844），Oracle 到 Cloudflare 边缘这条 UDP 路径有损耗/限速，QUIC 一丢包就退让，速度就从 300 Mbps 掉到 200 Mbps；强制 HTTP/2 走 TCP + BBR，扛丢包能力强得多，能稳住速度。
- **其余对齐原版的小项**：`max_early_data` 是 2560（4 个 CF 入站、客户端 JSON、ShadowRocket 链接里的 `?ed=` 参数都是 2560）；4 个 CF 入站的 `listen` 是 `"::"`；nginx 的 CF 位置有 `X-Real-IP`、`X-Forwarded-For`、`proxy_redirect off`，3 个 WS 位置还有 WS 守卫（非 WebSocket 请求直接返回 404）。

上面协议表里的速度列还是 2026-11-25 在 Shadowrocket 上测的旧数据（CF 节点测速时还没做这个提速）；提速后的实际速度需要重新实测。2026-11-27 早上用户在 Oracle 服务器上用 v1.0.20 的 VLESS + WS + TLS 在 fast.com 上测出 **1.1 Gbps**，和原版 CF 节点的峰值持平；服务端 CF 配置自 v1.0.20 起没改，这个速度就是当前版本的水平。

**客户端订阅里的多路复用**：服务端入站的多路复用从 v1.0.19 就有了，但订阅文件里一直没给客户端配，导致用 sing-box 官方客户端（SFI / SFA / SFM）和 Clash / Mihomo 时，CF 节点不开多路复用。订阅文件里这一块也按原版补上了：

- **sing-box JSON（`/<UUID>/sub/sing-box`）**：4 个 CF 出站（VLESS + WS + TLS、Trojan + WS、VMess + WS + TLS、Trojan + HTTP）都加了 `"multiplex": {"enabled": true, "protocol": "h2mux", "max_streams": 16, "padding": true, "brutal": {"enabled": <是否可用>, "up_mbps": 1000, "down_mbps": 1000}}`，和原版的格式一样；直连协议的出站没有 multiplex（只在服务端入站里有，见下面说明）。
- **Clash YAML（`/<UUID>/sub/clash`、`/<UUID>/sub/clash2`）**：4 个 CF 代理都加了 `smux: { enabled: true, protocol: 'h2mux', padding: true, max-connections: '8', min-streams: '16', statistic: true, only-tcp: false }` 和 `brutal-opts: { enabled: <是否可用>, up: '1000 Mbps', down: '1000 Mbps' }`；直连代理没有 smux（只在服务端入站里有多路复用，见下面说明）。
- **brutal 开关和服务端一致**：订阅里的 brutal 开关用的是同一个判定（`check_brutal()`：内核有 brutal 模块才开，没有就不开），不是写死的 `true`；每次重新生成订阅（菜单 1 / `cj -n`、菜单 6、菜单 9、菜单 15 升级、`cj --sync-argo`）之前都会先刷新一次这个判定，所以订阅里的值永远和服务端入站里的值一致。
- **分享链接没动**：`vless://`、`vmess://`、`trojan://` 这些链接里原版也没有 mux 参数，我们的也没加，ShadowRocket / V2rayN 用的链接和以前完全一样。

**直连协议入站的多路复用**：以前 Shadowsocks、Trojan、H2 + Reality、gRPC + Reality 这 4 个直连协议的服务端入站完全没有 `multiplex`，现在入站里带了 `multiplex`（brutal 开关同样看内核有没有 brutal 模块，有才开 1000/1000）。**订阅文件没变**：sing-box JSON / Clash YAML 里还是只有 4 个 CF 节点带 multiplex / smux，直连协议的订阅出站不带——订阅里给直连节点加 multiplex 是另一项（原版对齐清单里的中优先级），这次没做。XTLS 多路复用开关（菜单 6 第 15 项）切换时不再把 brutal 丢掉，切回 Vision 时 padding 也不残留。分享链接还是没动。

## 固定隧道域名自动识别

固定隧道（Token 方式）的域名不用再手动填、脚本里也不写死任何域名。配好 Token、Argo 启动后，脚本自动从 Argo 日志里读最新的 `Updated to new configuration` 那一行，取出 ingress 里的 `hostname`（一个 Token 对应一个隧道、一个域名，换 Token 就换域名），存到 `install.env` 的 `WIZ_ARGO_DOMAIN` 和 `/etc/sing-box/argo_domain`，再重新输出节点列表。菜单里 Argo 那一行就会显示「（固定隧道 <隧道域名>）」。如果日志里读不到域名，就保持原来的值不变，不影响安装流程。

> 注意：Cloudflare 后台那个隧道的 Public Hostname 的 Service 必须填 `http://localhost:8080`（nginx 订阅端口），填成别的端口（例如后台随机显示的端口）订阅会返回 502，CF 节点不通。这是后台设置，不是脚本能改的。

## Hysteria2：带宽和端口跳跃

选了 Hysteria2 后，安装向导中途（Realm 问完、进 CDN / 订阅之前）会依次问：

1. **带宽**：上行/下行，单位 Mbps，例如 `200/1000`，直接回车用默认 200/1000（新安装才用这个默认；已装好的机器存着的 100/100 不变）。装好后用 `cj -d` 第 12 项也能改。
2. **端口跳跃**：直接问范围，例如 `20000:21000`，**直接回车跳过，不用端口跳跃**。输了范围才开启，范围须在 10000–65535 之间、起始小于结束，支持 `起始:结束` 和 `起始-结束` 两种写法。

问范围之前会先打印一页说明：有些运营商会限速或阻断单个 UDP 端口，端口跳跃把流量分散到一段 UDP 端口上；推荐用 1000 个左右的端口；NAT 小鸡能用的端口一般只有 20–30 个，填了没开放的端口会导致节点不通，请慎用；默认不开启。

## Argo 凭证指引

选 Token / JSON / Cloudflare API 时，脚本会先打印分步指引：去 https://dash.cloudflare.com/ ，Zero Trust > 网络 > 连接器，创建隧道并选择 Cloudflared，Token 就显示在那里；或者用已建隧道的 JSON 凭证；或者用 Cloudflare API 令牌（https://dash.cloudflare.com/profile/api-tokens > 创建令牌 > 创建自定义令牌），授予：帐户 > Cloudflare One 连接器：Cloudflared > 编辑，以及区域 > DNS > 编辑；帐户资源包括你的账户，区域资源包括特定区域的域名。权限不够时 API 调用会失败。

## 订阅和 Clash

- 订阅链接：`http://<服务器地址>:<nginx 端口>/<UUID>/sub`，文件在 `/etc/sing-box/subscribe/`（明文 `list_plain.txt`、base64 `list.txt`、Clash `clash.yaml`）。**全部订阅地址前面都有一段 UUID**（就是安装时生成的那个 UUID），旧的 `/sub` 地址不再能打开——见上面「⚠️ 订阅地址带 UUID 前缀」。
- **订阅链接后面带服务器名（v1.0.43）**：设了服务器名称后，菜单 1 显示的订阅链接后面会多一段 `#服务器名`，例如 `http://<服务器>:<端口>/<UUID>/sub#DD`，隧道形式的订阅链接 `https://<隧道域名>/<UUID>/sub#DD` 也一样，分客户端地址（`/v2rayn`、`/clash`、`/sing-box`、`/auto` 等）、订阅中心页里的地址、终端二维码和 `/sub/qr` 二维码里的地址都带上。导入客户端后，订阅列表里显示的就是 `DD` 而不是一串链接；客户订阅显示 `DD-客户名`。`#` 后面的部分不会发到服务器，nginx 和隧道测试用的还是不带 `#` 的地址。没设服务器名称时链接和以前一模一样，不带 `#`。
- `clash.yaml` 是逐协议完整展开版：`proxies` 里按协议逐个写 VLESS / VMess / Trojan / Hysteria2 / Shadowsocks / TUIC / AnyTLS 等条目，`proxy-groups` 里有 PROXY 分组，`rules` 是 `MATCH,PROXY`。
- 动态订阅（`--SUBSCRIBE dynamic` 或 `cj -d` 第 10 项）：nginx 通过 fcgiwrap 按请求 Host 实时渲染，直连节点的 server 跟随访问地址，WebSocket / CDN / Argo 节点保持原地址不变；开启时会先探测动态端点，探测不过就自动回退到静态订阅，不会留一个打不开的订阅。

## 分客户端订阅

除了通用订阅 `/<UUID>/sub`（base64 链接列表，所有客户端都能导入），还按客户端分了订阅地址，都在同一个订阅服务器上（端口还是 nginx 订阅端口，默认 8080）：

| 客户端 | 订阅地址 | 格式 |
| --- | --- | --- |
| 订阅中心（索引页） | `http://<服务器>:<端口>/<UUID>/sub/index` | 网页，列出下面所有地址 + 二维码 |
| 通用 / V2rayN | `http://<服务器>:<端口>/<UUID>/sub/v2rayn` | base64 链接列表（和 `/<UUID>/sub` 一样） |
| Throne | `http://<服务器>:<端口>/<UUID>/sub/throne` | base64 链接列表 |
| ShadowRocket | `http://<服务器>:<端口>/<UUID>/sub/shadowrocket` | base64 链接列表（ShadowRocket 专用格式，WS 节点带 obfs/peer 参数） |
| Clash / Mihomo | `http://<服务器>:<端口>/<UUID>/sub/clash` | Clash YAML（`proxies` + PROXY 分组） |
| Clash 2 | `http://<服务器>:<端口>/<UUID>/sub/clash2` | Clash YAML（加自动测速分组 + TUN + DNS） |
| sing-box（SFI / SFA / SFM） | `http://<服务器>:<端口>/<UUID>/sub/sing-box` | sing-box 客户端 JSON（TUN + 混合入站 + proxy 选择器 + direct/block 出站 + 路由） |
| 自适应 | `http://<服务器>:<端口>/<UUID>/sub/auto` | 按客户端 User-Agent 自动返回对应格式（见下） |
| 二维码 | `http://<服务器>:<端口>/<UUID>/sub/qr` | 订阅二维码图片（纯黑白，见下） |

- **为什么要分客户端**：通用 base64 订阅在 ShadowRocket / V2rayN 里直接能导入，但 Clash / Mihomo 读不了 base64 链接，必须给 YAML；sing-box 客户端用专用 JSON 更稳。所以补了这套，通用订阅本身不动。
- **自适应 `/<UUID>/sub/auto` 的识别规则**（按请求里的 User-Agent）：含 `clash` 或 `mihomo` → Clash YAML；含 `sing-box`、`sfa`、`sfi`、`sfm` → sing-box JSON；含 `shadowrocket` → ShadowRocket 格式；含 `throne` → Throne（base64）；其他（包括没带 User-Agent 的）→ 通用 base64。匹配不区分大小写。
- **节点链接格式**：V2rayN / Throne 用标准链接（和通用订阅一样）；ShadowRocket 用 base64 编码的链接，VLESS + WS + TLS 和 Trojan + WS 这两个 WS 节点额外带 `obfs=websocket&obfsParam=<隧道域名>&tls=1&peer=<隧道域名>&path=...?ed=2560`；Clash / Mihomo 用 YAML proxy 条目（WS 的 `ws-opts` 路径 + Host 头、`max-early-data 2560`、`early-data-header-name Sec-WebSocket-Protocol`），4 个 CF 代理还带 `smux` + `brutal-opts`（多路复用，见上面「CF 节点提速」一节）；sing-box JSON 的 4 个 CF 出站带 `multiplex`（同样见上）。
- **CF 节点地址永远用优选域名**：不管装没装直连协议、是不是只装了 CF 协议，分客户端链接里的服务器都用优选域名；只有优选域名为空时才回退用隧道域名（地址不会是空的）；SNI/Host 始终是隧道域名。和通用订阅、Clash、客户节点链接的逻辑完全一致。
- **订阅中心页**：`/<UUID>/sub/index` 是个网页，列出上面所有订阅地址，点开就能复制；下面有个订阅二维码，扫码导入通用订阅。
- **二维码要求**：纯黑（#000000）白（#FFFFFF）高对比，没有灰色抗锯齿、没有模糊，边缘锐利；用 `qrencode` 生成，图片里只有 0 和 255 两种灰度值；生成后会用解码工具验证能扫出正确的订阅地址。
- **qrencode 自动安装**：脚本启动时检查 `qrencode` 在不在，没有就自动装（Debian/Ubuntu 用 apt-get，CentOS/Fedora 用 dnf/yum，Alpine 用 apk，Arch 用 pacman）；装不上也不报错、不中断脚本，只是二维码那时还显示不出来，和以前一样。
- **自动刷新同样适用**：临时隧道域名变了，`cj --sync-argo`（和每 5 分钟的定时器）重新生成订阅时，分客户端的文件（Clash / Clash 2 / sing-box JSON / ShadowRocket / 索引页 / 二维码）会一起重新生成，不只是 `list.txt`。
- **节点列表里也能看到**：菜单 1 / `cj -n` 的节点列表末尾，在通用订阅链接下面有一节「Per-client subscriptions:」，列出上面这些地址。

## 每个节点的分客户端链接

菜单 1 / `cj -n` 的节点列表里，除了上面那一节订阅地址，还多了一节「Per-node links by client:」：每个已装节点按客户端分组列出自己的链接，方便直接复制单个节点的链接，不用再去订阅里找：

- **V2rayN**：标准链接（和节点列表顶部的主列表一样）。
- **ShadowRocket**：base64 编码的链接（ShadowRocket 专用格式；VLESS + WS + TLS 和 Trojan + WS 这两个 WS 节点带 `obfs=websocket&obfsParam=<隧道域名>&tls=1&peer=<隧道域名>&path=...?ed=2560`）。
- **Clash**：Mihomo YAML proxy 条目（和 `/<UUID>/sub/clash` 里同一个节点的条目一样）。

每组前面有客户端名标题，组和组之间、各节之间都空好几行，不挤在一起；所有链接（节点链接、订阅地址、分客户端链接）都是绿色加粗显示。这一节只影响终端显示，不改订阅文件：`list.txt` / `list_plain.txt` 里还是只有标准链接，没有分客户端内容。

## 升级脚本（菜单 15 / `cj --update-script`）

菜单 7（`cj -v`）只同步 sing-box 和 Argo（cloudflared）的**二进制**，不更新脚本本身——所以以前菜单 7 跑完，脚本版本永远不变。现在脚本升级是独立的菜单项：

- **菜单 15「升级脚本至最新版本」**（或命令行 `cj --update-script`）：从仓库拉最新 `sing-box.sh`（`https://raw.githubusercontent.com/caoj8898-tech/jiaoben/main/sing-box.sh`），用 `bash -n` 校验语法、确认版本号和**装在机器上的**版本不一样，才备份当前 `/etc/sing-box/installer.sh`（备份名带旧版本号），替换成新版，再**重新生成全部配置**（全部入站 + nginx 配置，校验通过后重载 sing-box 和 nginx），最后重新输出一次节点列表、重新生成订阅；已经是最新版就直接提示，不动任何文件。
- **重新生成用的是新版代码**：替换完脚本文件后，重新生成这一步是重新执行**新版**脚本来做的（内部入口 `--post-update`），不是用内存里还没换掉的旧代码。以前是旧代码在内存里直接重新生成，新版的格式改动（例如订阅里的 multiplex）要等下次运行 `cj -n` 才生效，升级当时生成的订阅还是旧格式；现在升级完立刻就是新格式。
- **重新生成失败会回滚、不假装成功**：重新生成的每一步（写全部入站、写 nginx 配置、保存配置、校验配置、重载、重新生成订阅）都检查结果；`sing-box check` 校验不过、或任何一步失败，都会把失败原因打出来、把备份的旧脚本和旧配置（入站配置、订阅文件、端口记录、nginx 配置）恢复回来，再明确提示「本次升级已回滚，当前仍是旧版脚本」，绝不打印成功提示。如果机器上还没有已装的配置（没有协议），只换脚本文件，提示没有配置需要重新生成。
- **升级前先冒烟测试、拒绝降级**：替换之前先跑一遍新脚本的冒烟测试，不过就中止升级、不动已装脚本；版本号按 `sort -V` 比，同版拒绝、旧版也拒绝（以前只比字符串相等，旧版脚本也能“升级”上去）。
- **重新生成调新版的全部写入器**：重新生成时会重写基础配置、Argo daemon、HTTP 客户端（以前升级脚本时从不重写 Argo daemon）；升级时对账 Argo 凭证，Token 和 JSON 双份文件只留一个；新版本和旧配置不兼容时有修复路径，不会直接报错走人。
- **升级脚本不丢配置**：`install.env` / `selected.env` / `ports.env`、UUID、端口、隧道都不动，只换脚本文件本身；新脚本下次运行 `cj` 时生效。
- **14 比的是装在机器上的版本**：以前拿下载的新版本号跟**正在运行的**脚本版本比。用一键命令跑时，正在运行的脚本就是刚从仓库下载的最新版，两个版本号一样，14 就以为“已经是最新版”直接退出，机器上装的旧脚本根本没换（实测：机器上还是 1.0.18，14 却显示“已经是 19”）。现在 14 直接读机器上装的那个文件的版本号来比，不一样就换；换完还会重新生成配置（不只是重新生成订阅链接），这样多路复用、TLS 1.3 这些配置层面的改动升级后立刻生效，不用再手动重装或进菜单 6/9/5 触发一次。
- **下载失败不破坏**：仓库没公开、网络不通或下载到的文件校验不过，都会直接提示失败、保持当前版本，不会把脚本换成坏的。
- **菜单头显示的是装在机器上的版本**：以前菜单头显示的是正在运行的脚本版本；用一键命令跑时，正在运行的脚本就是刚从仓库下载的最新版，所以机器上装的还是旧版、升级还没成功时，菜单头就已经显示新版本号了，看着像升级成功了（“没更新成功怎么能显示新版本号呢”）。现在菜单头读机器上装的那个文件（`/etc/sing-box/installer.sh`）里的版本号来显示；只有全新安装（机器上还没有这个文件）时才显示正在运行的版本。如果正在运行的版本比装的新，菜单头会在版本号下面明确提示「已有新版本 vX.Y.Z 未安装，选 14 升级」，不会再假装已经升级了。
- 菜单 7 的行为没变：还是只同步二进制，不碰脚本。

## Argo 升级下载修复

菜单 7 里同步 Argo（cloudflared）时，旧版把下载地址拼成了 `.../releases/download/v<版本号>/cloudflared-linux-amd64`，多加了一个 `v`；但 Cloudflare 官方 release 的 tag 本来就没有 `v`（例如 `2026.11.2`），所以那个地址一直返回 404，显示「下载失败」。现在直接用 GitHub API 返回的 `tag_name`（原样，不加 `v`），优先用 API 里对应文件的 `browser_download_url`；菜单上「最新版本」那一行也不再多写一个 `v`。修正后的地址实测返回 302（文件存在），旧的带 `v` 地址返回 404。

Argo 升级不再先停服务再下载：先下载新版并校验、再停服务、备份旧版、升级完验证服务活着，失败恢复旧版（以前下载失败就剩一个停掉的 Argo）。最新版本查不到时也不再悄悄当成 1.14.4：菜单 7 明确提示查不到、拒绝“升级”到旧版。

## 修改配置（`cj -d`）

和原版一样是动态菜单，只显示和当前安装有关的项，按原版顺序排，每项后面都显示当前值（中文模式下写成「（当前：X）」）；子菜单选项列表加粗黄色显示，「请选择：」提示是绿色；一次改一项，改完回主菜单，输错数字显示“未做任何修改”并返回：

1. 优选域名/IP（只有装了 WebSocket 类协议才显示；进去后列表里当前用的后面标「（当前）」，直接回车保持不变；候选共 13 个：skk.moe、ip.sb、time.is、bestcf.top、cdn.2020111.xyz、cf.090227.xyz、cf.xreak.top、cf.3666888.xyz（默认）、cfsaas.080112.xyz、cf.92555.xyz、xn--b6gac.eu.org、cfvip.cf.3666888.xyz、fn.130519.xyz）
2. Reality SNI（只有装了 Reality 类协议才显示）
3. 监听端口（当前值）
4. 节点名称（当前值）
5. 服务器名称（当前值；直接回车保持不变，单个空格清除）
6. CF 节点出口国旗（当前值带国家代码；默认按出口 IP 自动检测，不对时输入国家代码或国家名修正，auto 重新检测，off 关闭；直接回车保持不变）
7. UUID / 密码 / PSK（当前值）
8. 服务器地址（当前值）
9. 客户端指纹（当前值）
10. 指定网络出口（当前值，默认不指定）
11. 开启/关闭订阅（按当前状态动态显示）
12. 开启/关闭动态订阅（只有订阅已开启时才显示）
13. Hysteria2 拥塞控制切换（只有装了 Hysteria2 才显示；声明的 up/down 和强制 BBR 之间切换）
14. Hysteria2 带宽（只有装了 Hysteria2、且未开启强制 BBR 时才显示；先问上行、再问下行）
15. 开启/关闭 Realm（只有装了 Hysteria2 才显示；和端口跳跃互斥，开启前会先确认）
16. Hysteria2 端口跳跃（只有装了 Hysteria2 才显示；留空禁用，和 Realm 互斥）
17. XTLS reality 切换为多路复用 / vision（只有装了 XTLS + Reality 才显示）
18. 自定义 warp-ep 出站路由规则（只有配了 WARP 账户才显示）
19. 更换 WARP 账户（只有配了 WARP 账户才显示）

端口那一项进去后先选方式：1. 修改开始端口（各协议按顺序占用，默认），2. 修改为各协议独立端口；改开始端口会先预览“起始端口 A -> B：N 个协议端口将变为 B - C”，再问是否应用；改独立端口先按字母选协议（`a` = 全部，回车跳过），逐个问新端口，再预览确认。

自定义路由进去后显示“自定义 warp-ep 出站路由规则（规则数：N）”，再选 1. 添加规则、2. 查看规则、3. 删除规则、0. 返回；添加时先选类型（`domain_suffix` 或 `rule_set`），域名后缀支持逗号分隔、会校验格式，规则集名称会自动补 `geosite-` 前缀，**并且会联网去 SagerNet / MetaCubeX 仓库校验这个规则集存不存在，查不到就拒绝写入**；删除按条目编号删，删的只能是自定义规则，不会误删基础规则。规则写进独立的 `08_custom_route.json`，出站是 `warp-ep`。输错会显示“未做任何修改”并返回。

更换 WARP 账户进去后选：1. 重新注册免费账户、2. 手动输入信息、0. 返回；手动输入依次问 WARP IPv6 地址、Private Key、reserved 保留值（格式 `123,456,789`）。**私钥会校验格式**（43 位 base64url，或 44 位带 `=` 的都行，存的时候转成标准 base64）；换账户先备份、校验通过才热加载，失败恢复旧账户。注册新账户需要机器有 TUN 设备，没有就提示不可用。

每改一项后脚本都会 `sing-box check` 校验，通过才重载 / 重启，不通过报错不重启。

## 增删协议（`cj -r`）

先列已装的协议和端口，再问删除（字母多选，回车跳过），再问增加（字母多选，回车跳过）。改完按起始端口重新连续分配，删掉的入站文件删除、新增的写入，校验通过后重启服务、同步防火墙、重新输出节点链接。如果一个协议都没保留（全部删掉、或原来就一个都没装），重新生成时会像全新安装一样再问一遍起始端口、UUID、节点名：UUID 那一步默认就是新随机生成的，回车就换新 UUID，旧 UUID 立刻失效（旧节点链接连不上，旧订阅地址也打不开了）；想留着旧 UUID 就在那一步直接输入旧 UUID。只增减个别协议时不问 UUID，UUID 不变；只看节点（`cj -n`）也不会换 UUID。

## 命令行参数

```
cj -s    开/关 sing-box        cj -a    开/关 Argo
cj -t    修改 Argo             cj -d    修改配置
cj -u    卸载                  cj -n    查看节点信息
cj -v    同步 Sing-box 和 Argo 至最新版本   cj -b    升级内核、安装BBR、DD脚本
cj -r    增删协议
cj --update-script    升级脚本至最新版本（菜单 15）
-E / -C / --LANGUAGE en|zh    语言
-K / -L                       一键快速安装（-L 为中文）
-f / -F FILE                  从 KEY=VALUE 配置文件读安装答案
--CHOOSE_PROTOCOLS a|b c ...  按协议表选协议（a=全部 19 种）
--START_PORT / --PORT_NGINX / --SERVER_IP / --CDN / --UUID_CONFIRM /
--NODE_NAME_CONFIRM / --SUBSCRIBE yes|no|dynamic / --ARGO true|false /
--ARGO_DOMAIN / --ARGO_AUTH / --HY2_PORT_HOPPING_RANGE /
--HY2_REALM / --BIND_INTERFACE / --REALITY_PRIVATE
```

例子：

```bash
bash sing-box.sh -K
bash sing-box.sh --CHOOSE_PROTOCOLS b --START_PORT 8881 --SERVER_IP 1.2.3.4
bash sing-box.sh -f /root/install.conf
```

## 文件位置（装好后）

- 二进制：`/etc/sing-box/sing-box`，配置：`/etc/sing-box/conf/`（`00_base.json`、`01_<tag>_inbounds.json`、`02_outbounds.json`、`02_endpoints.json`（WARP 出站，有 WARP 账户时才有）、`03_route.json`、`04_experimental.json`、`07_http_clients.json`、`08_custom_route.json`（自定义路由，有自定义路由时才有））
- 节点列表：`/etc/sing-box/list`，订阅：`/etc/sing-box/subscribe/`（动态订阅时还有 `/etc/sing-box/subscribe/dynamic/`：`render.sh`、`meta.env`、fcgiwrap 套接字）
- 服务：`sing-box.service`、`argo.service`；快捷命令：`/usr/local/bin/cj`（都指向 `/etc/sing-box/installer.sh` 的副本，第一次运行脚本进菜单时就创建）
- 防火墙记录：`/etc/sing-box/firewall/service_ports.list`

## 卸载

菜单选 10 或运行 `cj -u`。和原版一样，卸载本身不做“确定吗”确认，停服务、删服务文件、清端口跳跃 NAT、按记录删防火墙规则、删 nginx 订阅配置、删 `/etc/sing-box` 和快捷命令 `/usr/local/bin/cj` 后直接完成；卸载还会停掉并删掉 `sb-sync-argo` 定时器（以前卸载后定时器还留着，每 5 分钟跑一次已经删掉的脚本）、删掉 cloudflared 和 wgcf 二进制、清掉防火墙持久化记录。注意：如果 ArgoX / sba 用的是同一个 `/usr/local/bin/cloudflared`，卸载后它们也要重装一次。过程中只问两件事（都默认不删）：装了 Nginx 时问是否一并卸载 Nginx，装了 fcgiwrap / spawn-fcgi 时问是否一并卸载。`cj -u` 命令行方式跳过这两问。

## v1.0.52 改了什么

只改一件事：**VMess 链接改 URI 格式，名字和其它协议一样放链接尾部**，解决小火箭里 VMess 名字前多显示一个国旗的问题。

- 旧格式是 base64 JSON，名字在 ps 字段里；小火箭只吃名字位置（链接尾部 # 后面）开头的国旗变成图标，ps 里的国旗不吃、直接显示，所以四个 CF 节点里只有 VMess 名字前多一个国旗。新格式 `vmess://UUID@域名:端口?encryption=auto&security=tls&type=ws&host=…&path=/vmess-ws-tls&sni=…#国旗 名字`，小火箭显示干净名字 + 出口国图标，和 VLESS-WS、Trojan-WS 一致。
- 真机验证过四种写法：URI 格式名字干净、图标美国旗；名字开头放 US 代码图标对但名字带 US；国旗放结尾或 ps 不放国旗，图标都按 WS 匹配成萨摩亚。所以定版 URI 格式。
- 普通订阅、Shadowrocket 订阅、客户订阅的 VMess 链接都换新格式；Clash、sing-box 订阅不变。合并订阅（sub-merge）同步改了 VMess 输出格式，合并后的订阅同样干净。

测试记录：沙箱里抽出真函数跑，5 项断言全部通过——VMess URI 链接精确格式（国旗只出现一次、编码正确），Shadowrocket 订阅同格式，关闭国旗时无国旗，无 Argo 时域名/端口正确；其余 18 个协议和 Clash、sing-box 输出与 v1.0.51 逐字节相同。

## v1.0.51 改了什么

只改一件事：**修 Shadowrocket 订阅里 VMess 和 Trojan-HTTP 国旗重复两次的 bug**。

- Shadowrocket 订阅生成时国旗被加了两次：VMess 的 ps 里是「🇺🇸 🇺🇸 <J> VMess-WS-TLS」，Trojan-HTTP 名字里也是两个国旗。原因是 Shadowrocket 链接生成和普通链接生成各加了一次。现在只加一次，四个 CF 节点名字都只有一个国旗。
- 说明：小火箭会把名字开头的国旗吃掉变成左侧图标，所以 VLESS-WS、Trojan-WS 名字里看不到国旗、图标是出口国；VMess 的名字当时在 ps 字段里，小火箭不吃，名字前会显示一个国旗。v1.0.52 已改 VMess 链接格式解决，见下。

测试记录：沙箱里抽出真函数跑，7 项断言全部通过——Shadowrocket 订阅四个 CF 节点国旗都只出现一次（VMess ps 名字精确为「🇺🇸 <J> VMess-WS-TLS」），直连节点无国旗，空节点名也只加一次；普通链接和 Clash 输出与 v1.0.50 逐字节相同，关闭国旗与 v1.0.46 相同。

## v1.0.50 改了什么

只改一件事：**修正国旗不用粘贴国旗 Emoji，输入国家代码或国家名就行**。

- 菜单 6「CF 节点出口国旗」修正时输入两字母国家代码（`GB`、`US`、`JP`，大小写都行）或中文国家名（英国、美国、日本、香港、台湾、新加坡等常用国家），脚本自动换成国旗保存，并显示保存的国家代码。粘贴国旗 Emoji 的旧方式仍然可用。
- 菜单里国旗后面带国家代码，如「🇬🇧 (GB)」：FinalShell 这类终端没有国旗字体、显示成方框时，看代码就知道是哪国。手机客户端里旗子显示正常。

测试记录：沙箱里抽出真函数跑，33 项断言全部通过——国旗和国家代码双向转换正确（含边界 AA/ZZ），关闭/空/垃圾值不产生代码；中文国家名映射（50 个常用国家）全部能换成合法国旗并读回原代码；导出输出和 v1.0.49（设国旗）、v1.0.46（无国旗）逐字节相同。真机已验证自动检测：伦敦机升级 v1.0.49 后打开菜单 6 自动检测到 GB 并保存；手机订阅里旗子显示待确认。

## v1.0.49 改了什么

只改一件事：**CF 节点出口国旗全自动**，少人为干预，只有不正确时才人为修正。

- 国旗没设过时（新装、或从 v1.0.46 以前升级），第一次导出或打开菜单 6，脚本自动按出口 IP 检测国家（Cloudflare trace、ip-api、ip.sb 三个来源，导出时每个最多等 4 秒），自动保存并显示检测到的 IP 和国家，节点名字立刻带上国旗。不用进菜单、不用确认。
- 保存过的国旗（自动检测的或手动粘贴的）永不被覆盖，之后导出不再联网检测。检测失败不做任何修改，下次导出自动重试。
- 人为修正只在不正确时用：菜单 6 粘贴正确国旗覆盖（广播 IP 检测错了就这样修），输入 `auto` 重新检测并直接保存，输入 `off` 或单个空格关闭国旗（关了不会自动加回来），直接回车保持不变。

测试记录：沙箱里抽出真函数跑，20 项断言全部通过——国旗开/关/未设三种状态下 CF 和直连名字正确；保存国旗只改 `install.env` 一行、其它内容不动、权限保持 600、读回一致；未设时自动检测并保存，手动国旗和关闭状态下不联网、不覆盖，检测失败不保存；临时目录完整导出验证自动检测应用到订阅文件且只检测一次、手动和关闭都尊重、检测失败导出照常；导出输出和 v1.0.48（设国旗）、v1.0.46（无国旗）逐字节相同。未在真机验证：菜单 15 升级后跑一次 `cj -n`，看是否自动检测出正确国家并保存，手机更新订阅看 CF 节点旗子。

## v1.0.48 改了什么

只改一件事：**CF 节点出口国旗可以按出口 IP 自动检测**（v1.0.47 是手动粘贴）。

- 菜单 6「CF 节点出口国旗」里输入 `auto`：脚本按顺序查 Cloudflare trace、ip-api、ip.sb 三个来源（每个最多等 8 秒），把检测到的出口 IP、国家代码和国旗显示出来，你输入 `y` 确认才保存并重新导出；不确认、或三个来源都查不到，都不做任何修改。
- 广播 IP / 注册地和机房不一致的 IP，数据库可能报出别的国家，所以检测结果必须你确认才保存；不对就手动粘贴国旗，手动的永远优先。检测走服务器自己的默认出口，不经过 sing-box，WARP 或自定义路由的出口不会带偏结果。
- 导出时不联网检测，保存的国旗是唯一依据，不会自己变。手动粘贴、清除、回车保持的旧行为全部不变。

测试记录：沙箱里抽出真函数跑，21 项断言全部通过——国家代码转国旗（US/GB/JP/CN/HK/TW/SG/DE/KR 及边界 AA/ZZ）正确，非法代码拒绝；自动检测用桩模拟三个来源：Cloudflare trace 正常、loc=XX 时转 ip-api、Cloudflare 不通转 ip-api、ip-api 失败转 ip.sb、全部不通和返回垃圾数据时干净失败不保存；设国旗的导出输出和 v1.0.47 逐字节相同，不设国旗和 v1.0.46 逐字节相同。未在真机验证：菜单 15 升级后菜单 6 输入 `auto`，看检测出的 IP/国家对不对，确认保存后更新订阅看 CF 节点旗子。

## v1.0.47 改了什么

只改一件事：**CF 节点名字前面自动加出口国旗**，解决小火箭把 CF 节点名字里的「WS」当成萨摩亚国家代码、显示萨摩亚旗的问题（出口 IP 没变，是备注匹配的问题）。

- 菜单 6 新增「CF 节点出口国旗」：粘贴一个国旗 Emoji（如 🇺🇸、🇬🇧）保存，每台机器设一次，存在 `install.env` 的 `WIZ_EXIT_FLAG` 里，升级不丢；直接回车保持不变，单个空格清除，清除后不加前缀、和以前一模一样。旧机器升级后没设过就是空，不受影响。
- 导出时只给 4 个 CF 节点（VLESS + WS + TLS、Trojan + WS、VMess + WS + TLS、Trojan + HTTP，包括客户节点）的名字最前面加国旗前缀，如「🇺🇸 <J> Trojan-WS」；直连节点名字不动。普通链接、Shadowrocket 订阅（链接片段和 remarks）、Clash / Clash2（代理名和分组名一致）、sing-box 订阅（outbound tag 和 selector 一致）、VMess 的 ps、客户订阅全都带。节点名为空时是「🇺🇸 Trojan-WS」这样。
- 顺带修了链接名字的 URL 编码：以前在 UTF-8 环境下按字符编码，国旗和中文名会编成 `%1F1FA` 这种客户端解不出来的形式；现在按 UTF-8 字节逐字节编码，国旗编成 `%F0%9F%87%BA%F0%9F%87%B8`，中文名也正确。纯英文名字的编码不变。
- 顺带修了一个提示文案 bug：服务器名称无效的中文提示前面会多出半截英文（文案里多了一个 `|` 把中英文分隔弄错了），新加的国旗提示同类问题一并修了。

测试记录：沙箱里抽出真函数跑（去掉 `main "$@"` 后 source），50 项断言全部通过——国旗/中文/空格/`<J>` 编码在 UTF-8 和 C 两种环境都正确；设国旗后 4 个 CF 节点在普通链接、Shadowrocket、Clash、sing-box、VMess ps 里名字都以国旗开头，直连节点没有；Clash 代理名和分组名逐个一致；不设国旗时全部输出和 v1.0.46 逐字节相同；国旗校验接受 🇺🇸/🇬🇧/🇯🇵、拒绝空格和 `# ? / |` 等；`install.env` 保存/读取往返不丢国旗，旧版 `install.env`（没有这一行）加载为空；临时目录里完整跑了一遍导出，管理员和客户的订阅文件里 CF 节点都带国旗、直连不带。未在真机验证：菜单 15 升级后在菜单 6 设国旗、重新导出、手机更新订阅看 CF 节点旗子是否变出口国旗，需要在已部署机器上确认。

## v1.0.45 改了什么

只改一件事：**CF 类节点（VLESS + WS + TLS、Trojan + WS、VMess + WS + TLS、Trojan + HTTP）的地址永远用优选域名**，与是否装了直连协议无关。

- 以前（v1.0.16 起）有个自动切换规则：全部已装协议都是 CF 协议时，CF 节点地址改用隧道域名，优选域名不生效；混装了直连协议才用优选域名。这一版把这个规则去掉了，只装 CF 节点也自动走优选域名，不用为了让优选生效再加一个直连协议。
- **优选域名为空时回退隧道域名**，不会生成空地址（以前优选为空、只装 CF 时地址是隧道域名；优选为空、混装时地址会拼成服务器 IP，这一版统一回退隧道域名）。
- **SNI/Host 不变**，始终是隧道域名；端口不变（走隧道时 443）。
- 通用链接、Clash、ShadowRocket、sing-box JSON、客户节点链接全部同一规则。
- 其他功能、菜单、文案、参数一个没变。

测试记录：沙箱里抽出真函数跑（去掉 `main "$@"` 后 source），21 项断言全部通过——全 CF + 有优选 → 地址优选域名；全 CF + 优选空 → 地址隧道域名；混装（TUIC + CF）→ 地址优选域名、TUIC 直连不变；混装 + 优选空 → 地址隧道域名；SNI/Host 始终隧道域名；没开隧道时行为和以前一样；`bash -n` 通过。未在真机验证：升级后跑一次 `cj -n` 重新导出、手机更新订阅后看 CF 节点地址是否为优选域名，需要在已部署机器上确认。

## v1.0.44 改了什么

本版是安全修复版，只堵缺口和漏洞，不改功能、不改参数、不改菜单、不改默认值（修旧如旧）：

- **下载全部恢复证书校验**：删掉全脚本 4 处 `--no-check-certificate`（cj 包装器、Xray 版本探测、Xray 下载、菜单 8 测速）。测速小工具现在先下载到临时文件、过 `bash -n` 再执行，用完删除；Xray 下载改走 `fetch_file` + GitHub release 摘要校验。
- **凭证文件全部 600**：`install.env`、`customers.env`、`argo_token`、`argo.json`、`conf/*.json` 写入时显式 `chmod 600`；每次运行（包括 5 分钟定时任务）都会把已存在的旧凭证文件加固一遍；订阅文件本身权限不动（nginx 还要读）。
- **Argo token 不再进进程列表**：token 分支改走 `TUNNEL_TOKEN` 环境变量（Cloudflare 官方文档的机制），`ps` 里看不到 token；JSON 凭证分支（`--config argo.json`）不变；OpenRC 的 argo 服务同样改走环境变量。
- **注入堵住**：写入 `install.env` 时所有值单引号转义，带撇号的节点名也能正常加载且不执行注入命令；服务器名校验新增禁掉 `'`、`"`。
- **下载加校验**：菜单 15 升级时核对随版本发布的 `sing-box.sha256`（校验值对不上直接拒绝升级；校验文件缺失时警告但继续升级，永不卡住升级）；sing-box / cloudflared / jq / Xray / wgcf 二进制下载后核对 GitHub release API 的 `digest` 字段（对不上直接拒绝安装；API 拿不到时警告继续，不卡安装）。
- **订阅地址精确匹配**：nginx 里管理员和客户订阅都改成 `location = /<UUID>/sub`；`location /` 改返回 404，不再暴露服务标识。
- **功能、菜单、参数一个没变**：监听地址、端口、镜像回退、cj / 定时任务的下载流程、菜单顺序、默认值全部保持原样。相对 v1.0.43-new 只有 28 个 diff hunk（版本号、新 tr_text、校验函数、转义函数、加固函数、token 环境变量、nginx 精确匹配）；菜单 1-16 顺序不变。

### 遗留项（真正有风险、但修了会改功能参数，所以不动）

- **L1 — cj / 定时任务仍每次重新下载脚本**：仓库被盗用时，下次运行就会执行恶意脚本。改成本地副本会冻结版本、改变“每次运行都是最新版”的更新流程，所以保留下载（现在证书校验已恢复，网络中间人改不了内容）。
- **L2 — 第三方镜像回退保留**（ghproxy / accel）：镜像被污染时可能下发恶意脚本/二进制。删掉会在 GitHub 直连不通时（国内网络常见）装不上、升不了级，所以保留；直连优先、证书校验、升级 SHA 校验都在。
- **L3 — nginx 仍绑 0.0.0.0:8080，订阅走明文 HTTP**：路径上的被动监听者能嗅到 UUID 和全部节点凭证。改绑 127.0.0.1 会断掉直连订阅（sub-merge agent 也用直连 IP 拉订阅），所以保留；主要分发走 Argo 隧道（https），UUID 是 128 位不可猜。

### 已部署机器手动加固（代码升级不等于旧文件自动变安全）

升到 v1.0.44 后，脚本每次运行会自动把凭证文件改成 600；但升级前就已存在的文件、以及旧版 `cj` 包装器，需要手动处理一次：

```bash
chmod 600 /etc/sing-box/install.env /etc/sing-box/customers.env 2>/dev/null
chmod 600 /etc/sing-box/argo_token /etc/sing-box/argo.json 2>/dev/null
chmod 600 /etc/sing-box/conf/*.json 2>/dev/null
# 旧版 cj 包装器还在用 --no-check-certificate，跑一次菜单就自动换成新版：
cj
```

## v1.0.44 测试记录

测试方法是在沙箱里抽出真的函数跑（脚本里的原函数，`main "$@"` 去掉后 source），再加源码对照和端到端假仓库测试，不写 `/etc/sing-box`、不改系统、不装到真机。**本版测试：83 项断言，全部通过，0 失败。**

- **`bash -n` 通过**；全文件 `--no-check-certificate` 零可执行命中（只剩注释里的一处说明）；镜像回退和 nginx 监听方式有意保留（遗留项 L2/L3）。
- **注入**：带单引号的节点名 `'; touch /tmp/sb-test-pwned; echo '` 写入 `install.env` 后两次 source 加载都原样还原、注入命令一次都没执行；JSON 形式的 Argo 凭证同样原样还原；服务器名含 `'`、`"`、反引号、`$`、`\`、`;`、空格、`#` 全部被拒绝。
- **凭证 600**：`save_install_env` / `save_customers` 写出的文件是 600；`harden_credential_files` 把旧的 644 凭证文件（`install.env`、`customers.env`、`argo_token`、`argo.json`、`conf/*.json`）改成 600，订阅文件不动，目录不存在时返回 0。
- **Argo token**：生成的 `argo-daemon` 和 OpenRC `/etc/init.d/argo` 里 token 分支用 `TUNNEL_TOKEN` 环境变量、可执行行里没有 `--token`、不含 token 值；JSON 分支仍是 `--config /etc/sing-box/argo.json run`；try 分支不变；OpenRC 脚本 `bash -n` 通过。
- **nginx**：`listen 8080` / `listen [::]:8080` 不变；管理员和客户订阅都是 `location = /<UUID>/sub` 精确匹配，前缀形式消失；`location /` 返回 404，服务标识消失；`nginx -t` 通过。
- **校验**：`verify_sha256_file` 匹配/不匹配/非法值；`github_asset_digest` 从模拟的 GitHub API 响应里正确取到 digest、缺失资产返回空；`verify_github_digest` 匹配过、不匹配拒绝、API 拿不到时警告放行；`get_xray_latest_version` 解析 atom feed；测速小工具执行下载的脚本、用完删临时文件、语法坏的脚本拒绝执行且保留退出码。
- **菜单 15 升级端到端**（假仓库 `file://`）：SHA 匹配时成功升到 v1.0.45、旧版备份 `installer.sh.bak-v1.0.43` 保留；SHA 不匹配时拒绝、`installer.sh` 原样不动；SHA 文件缺失时警告但继续升级成功。
- **入口冒烟**：`bash sing-box.sh --help` 退出 0；`--sync-argo` 无安装状态时退出 0；5 分钟定时任务仍是 `installer.sh --sync-argo`；`cj` 仍执行本地 `installer.sh`；一键安装生成的包装器含证书校验的 wget/curl 分支、无可执行 `--no-check-certificate`、`bash -n` 通过。
- **未在真机上验证**：以上全部是沙箱验证；菜单在真机上打开、菜单 15 在真机上升级，需要在已部署机器上确认。

## 已知限制

- 自定义路由和更换 WARP 账户这两项，原版只在 TUN + warp-ep 出站存在时显示；本版改成“配了 WARP 账户才显示”，规则写进 `08_custom_route.json`、出站为 warp-ep（和原版一样）；注册 WARP 账户需要机器有 TUN 设备（`/dev/net/tun`），没有就提示不可用。
- 节点导出（`cj -n`）仍是简化渲染（链接 + 订阅 + Clash + 二维码），没有原版那种远程模板拉取和双订阅二维码链接。
- `cj -d` 一次改一项后回主菜单（原版改完直接退出脚本）；Argo 修改时输错返回主菜单（原版直接退出脚本）。
- 安装向导里指纹选择放在 Reality 提问之前（原版是在 Reality 流程里问），不影响结果。
- 外部小工具（ArgoX、sba、TCP brutal）是按原版的做法下载并运行第三方脚本，不是本仓库的代码。
- 动态订阅：开启时如果机器上没有 fcgiwrap / spawn-fcgi，探测失败、自动回退到静态订阅并提示；动态模式下只有分客户端端点（v2rayn / Throne / ShadowRocket / Clash / Clash2 / sing-box / auto / auto2）是实时渲染的，通用订阅 `/<UUID>/sub` 本身还是静态文件（`list.txt`）。
- ShellCheck 只跑了 error 级（0 个 error，53 条 warning，多为未使用变量），warning 没逐条修。
- `ports.env` 可能出现重复行：`write_inbound()` 每调一次就往 `ports.env` 追加一行，如果某段流程写了入站但没经过 `save_install_env()`（它会先清空再重写），`ports.env` 里就会有重复行。v1.0.27 起 `load_install_env()` 读端口时只取第一个匹配（`grep -m1`），重复行不会再把端口读成多行；客户配置重生成也会调 `save_install_env()` 把 `ports.env` 重写干净。正常安装和菜单 9 流程都是先写后存，本来就不会触发。
- 菜单 9 里刚删掉的协议不能在同一次里再加回来（增加列表是按进菜单时的已装列表算的）。
- 已装好的机器证书还是旧的 RSA 2048（新装用 EC P-256 + SAN），删掉 `/etc/sing-box/cert.pem` 和 `key.pem` 后重新生成订阅才会换成新的。
- ufw / firewalld / ip6tables 的端口跳跃 NAT 命令只在沙箱里用桩测过，没有在装了这些防火墙的真机上跑过。
