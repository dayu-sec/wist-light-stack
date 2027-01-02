# CHANGELOG

## [0.4.16-beta] - 2027-01-03

与 `0.4.16-alpha` 内容相同，推进到 beta 通道（代码与制品内容无变化）。

## [0.4.16-alpha] - 2027-01-03

### 跟版

- `GATEWAY_TAG` `v0.102.0-alpha` → **`v0.106.0-alpha`**：Agent 数据面上送目标改为部署配置
  派生，下线管理面上送写接口与 `agent_uplink` 表，取消部署级上送开关。
- `WEB_TAG` `v0.82.6-alpha` → **`v0.83.0-alpha`**：节点配置页只读展示上送地址与改配置指引
  （同主机只显端口），移除上送设置表单；知识库读取失败时透出底层原因。

## [0.4.15-beta] - 2027-01-02

与 `0.4.15-alpha` 内容相同，推进到 beta 通道（代码与制品内容无变化）。

## [0.4.15-alpha] - 2026-12-30

### 跟版

- `GATEWAY_TAG` `v0.101.2-alpha` → **`v0.102.0-alpha`**：日志采集恢复配置即授权；
  自定义文件指标对齐正式采集面 `ApplicationMetrics`；修复批量安装码多机注册撞号
  （`duplicate_agent_registration`）。
- `WEB_TAG` `v0.82.5-alpha` → **`v0.82.6-alpha`**：指标采集页对齐 `ApplicationMetrics`
  并增加常用应用模板（WarpParse monitor / 含租户网关 / 通用 JSONL）。

### 升级注意

- 应用指标采集依赖知识库 ≥ 1.1.0（`catalog_version` 47，含 `ApplicationMetrics` 采集面）。

## [0.4.14-alpha] - 2026-12-30

### 跟版

- `GATEWAY_TAG` `v0.101.1-alpha` → **`v0.101.2-alpha`**：修复跨仓知识库目录版本断言
  （`v0.101.1-alpha` 发布门禁未通过、未产出镜像，平台用本版）。

## [0.4.13-alpha] - 2026-12-30

### 跟版

- `WEB_TAG` `v0.82.3-alpha` → **`v0.82.5-alpha`**：新增「客户端证书」页（到期时间、剩余天数，
  单台 / 全部「更新证书」）与机队面板「更新客户端证书」入口。
- `GATEWAY_TAG` `v0.100.0-alpha` → **`v0.101.1-alpha`**：新增批量强制续期客户端证书接口
  `POST /api/v1/admin/agents/credentials:refresh`，供「更新证书」调用。

## [0.4.12-alpha] - 2026-12-29

### 跟版

- `WEB_TAG` `v0.82.2-alpha` → **`v0.82.3-alpha`**：调查报告详情识别外部可达性的
  「证明 / 证伪 / 未决 / 证据」行并降一档展示。

## [0.4.11-alpha] - 2026-12-29

### 跟版

- `LIGHT_TAG` `v0.8.1-alpha` → **`v0.8.2-alpha`**：外部探测按目标派生 TTL/DSCP 信标并回传
  `source_ip` / `probe_marker`。
- `WEB_TAG` `v0.82.1-alpha` → **`v0.82.2-alpha`**：调查证据表展示外部归属 `not_exposed`、
  `inbound_match` / `marker_hops` / `dscp_cleared`。

## [0.4.10-alpha] - 2026-12-29

### 跟版

- `WEB_TAG` `v0.82.0-alpha` → **`v0.82.1-alpha`**：调查证据表补充「入站 SYN 归属」
  （`inbound_ambiguous`）标签与取值翻译。

## [0.4.9-alpha] - 2026-12-28

### 跟版

- `LIGHT_TAG` `v0.8.0-alpha` → **`v0.8.1-alpha`**：外部目标探测绑定独立本地源端口并回传
  `source_port`，供 agentd 将本机入站 SYN 唯一归属到外部目标，避免并发探测复用同一 SYN。

## [0.4.8-alpha] - 2026-12-28

### 新增

- `wist-light-ctrl` 配置模板新增 `[external_scan].sync_interval_seconds`（默认 60s）：
  互联网灯塔周期同步客户外部地址清单并在后台扫描，claim 不再同步冷扫描。

### 跟版

- `LIGHT_TAG` `v0.7.0-alpha` → **`v0.8.0-alpha`**：周期同步客户外部地址、全量替换注册表、
  后台扫描与 `pending` 状态返回（修复外部地址冷扫描拖过 agentd 15s 认领超时）。

## [0.4.7-alpha] - 2026-12-28

### 新增

- `wist-light-ctrl` 配置模板新增 `[external_scan]` 默认段（互联网灯塔接收中心下发的客户外部
  地址并做开放端口扫描）；是否扫描由中心许可的 `port_scan_enabled` 决定。

### 跟版

- `LIGHT_TAG` `v0.5.1-alpha` → **`v0.7.0-alpha`**：接收客户外部地址并扫描开放端口（P2）；
  claim 对 `external_targets[]` 做 TCP 握手实测并回填 `results[]` 与时间窗（P3）。
- `WEB_TAG` `v0.80.1-alpha` → **`v0.82.0-alpha`**：调查证据表支持外部地址可达性展示。

## [0.4.6-alpha] - 2026-12-28

### 跟版

- `WEB_TAG` `v0.80.0-alpha` → **`v0.80.1-alpha`**：调查证据表把 `side_effect=tcp_handshake_only`
  展示为「探测方式：仅 TCP 连接尝试（成功则握手即关，不发送应用层数据）」。

## [0.4.5-alpha] - 2026-12-28

### 修复

- 灯塔侧网段不再对互联网灯塔自动探测：`scripts/init-light-config.sh` 去掉从宿主默认路由网卡取
  IPv4 CIDR 的初值，`LIGHT_NETWORK_CIDR` 留空即不渲染 `[vantage].network`；避免云主机 VPC 私网
  被显示成 `internet（灯塔侧 10.168.0.0/24 → 本机 …）`。新增 `dev/tests/light-network.test.sh`。

### 跟版

- `LIGHT_TAG` `v0.5.0-alpha` → **`v0.5.1-alpha`**：`kind=internet` 忽略 `[vantage].network` 并打告警。

## [0.4.4-alpha] - 2026-12-28

### 跟版

- `LIGHT_TAG` `v0.4.0-alpha` → **`v0.5.0-alpha`**：灯塔侧网段 `[vantage].network` 上报与校验。
- `GATEWAY_TAG` `v0.99.1-alpha` → **`v0.100.0-alpha`**：白名单透传并校验 lighthouse 网段 CIDR。

### 新增

- 灯塔配置模板新增可选 `[vantage].network`；`scripts/init-light-config.sh` 优先取
  `LIGHT_NETWORK_CIDR`，留空时从宿主默认路由网卡探测 IPv4 CIDR（不从容器网卡猜测），
  非法 CIDR 在 localize 阶段直接报错退出。

## [0.4.3-alpha] - 2026-12-27

### 跟版

- `LIGHT_TAG` `v0.3.0-alpha` → **`v0.4.0-alpha`**：单任务端口上限提升到 256、双栈观测源 IP 归一为 IPv4。

### 变更

- 灯塔配置模板 `probe.max_targets_per_task` 从 16 调整为 256（与组件默认安全上限对齐）。

## [0.4.2-alpha] - 2026-12-27

### 修复

- `scripts/init-gateway.sh` 的网关 CA / agent CA 自签同样改用 CSR + `x509 -req -signkey -extfile`：
  避免 OpenSSL 1.1.1 下 basicConstraints 重复导致 `openssl verify` 失败（与 0.4.1 的 web CA 同口径）。

## [0.4.1-alpha] - 2026-12-27

### 新增

- 运维控制台 `web` 默认启用 HTTPS（容器 443，宿主端口由 `WEB_HOST_PORT` 决定）：
  nginx 终止 TLS（站点证书挂载 `identity/web` 到 `/certs`），新增 `WEB_DOMAIN` 变量，
  `scripts/init-web-tls.sh` 幂等备料 web CA + 叶证书，`scripts/init-web-conf.sh` 写渲染值；
  既有外部 CA（如中心 CA）签发且有效的站点证书会直接复用，不重生成锚。
  `gops sys localize` 会渲染新模板；升级后控制台入口为 `https://<WEB_DOMAIN>:<WEB_HOST_PORT>`。

### 修复

- web CA 改用 CSR + `x509 -req -signkey -extfile` 自签（不再用 `req -x509 -addext`）：
  避免 OpenSSL 1.1.1 下 basicConstraints 重复导致 `openssl verify` 失败、每次 localize 重签。

## [0.3.2-alpha] - 2026-12-27

### 跟版

- `WEB_TAG` `v0.79.0-alpha` → **`v0.80.0-alpha`**：调查证据表结论先行、状态与证据备注可读性整理。

## [0.3.1-alpha] - 2026-12-27

### 修复

- `scripts/init-gateway.sh`：agent CA CSR 改用 `-sha384`（P-384 密钥的签名摘要必须与曲线匹配）；
  已有 CSR 若公钥曲线与签名摘要不匹配则自动重建（同 key / 同 subject）。
  此前 P-384 密钥用默认 SHA-256 签的 CSR 会被中心按签名算法 OID 推断成 `prime256v1`，
  签出 SPKI OID 与公钥（P-384）不符的不可用 `agent-ca.center.pem`，互联网灯塔 mTLS
  握手报 `UnknownCA`（`invalid peer certificate: UnknownIssuer`）。

### 升级注意

- 已有栈升级后 `gops sys localize` 会自动重建坏 CSR；还需让 gwlinkd 重签
  `identity/gateway/public/agent-ca.center.pem`（删除旧文件后重启 gwlinkd 或等下一轮重签），
  并让 agent 重新签发/续期客户端证书，才能带上新的中间 CA 链。

## [0.3.0-alpha] - 2026-12-27

### 跟版

- `GATEWAY_TAG` `v0.99.0-alpha` → **`v0.99.1-alpha`**：弱口令字典包解析限制 tar 成员大小。

### 变更

- 结构对齐 `wist-gateway-stack`：复制其 gwlinkd 接入链路（链接上级 / enroll / 续期 / unlink）、
  compose 与脚本布局；移除数据平台（wparse / harvest / victoria-metrics）及对应配置、脚本、测试。
- 运维控制台（wist-gateway-web 灯塔独立模式）仍通过 nginx `console-config.js` 只开
  `["lighthouse", "node"]`，禁止 agentd 页面。
- 新增 `scripts/init-light-identity.sh`：用本栈网关 CA 签灯塔服务端叶、投影 gwlinkd 身份与中心信任锚，
  缺失时用 gateway 节点 mTLS 身份自动拉取中心 CA-G 根；`scripts/lib/tls-san.sh` 补 `wist_san_ips`。
- `sys/sys_model.yml` / `compat.json` / `version.txt` 修正为 `wist-light-stack`；CI 去除 stackcheck 与数据面检查。

## [0.2.0-alpha] - 2026-12-27

- 新增管理面网关 `wist-gateway`（`v0.99.0-alpha`）服务：节点管理 / 节点配置 / 链接上级 / 制品管理 API；
  新增 `GATEWAY_BIND_IP` / `GATEWAY_HOST_PORT` / `GATEWAY_PUBLIC_BASE_URL` /
  `GATEWAY_VICTORIA_METRICS_URL` 变量，`init-gateway.sh` 幂等生成网关 CA / agent CA / 叶证书 /
  接口层 `wist-gateway-pub.toml`。
- 运维控制台升级到 `wist-gateway-web` `v0.79.0-alpha`（`WIST_LIGHT_WEB_IMAGE_TAG` 跟版）：
  左侧保留「灯塔 + 节点」菜单（仅禁用 agentd），支持探测灯塔运行态开关与暴露面等级 Tab。
- `nginx` 将 `/api/` 统一反代到同栈 `gateway:3000`；网关代理灯塔只读探测记录到 `wist-light-ctrl:19501`
  并复用同一份 `SEC_ADMIN_TOKEN`；`/api/v1/version` 改由网关返回（含 `version.txt` 全栈版本）。
- 新增 `dev/tests/gateway-init.test.sh` 与 compose/nginx 接线断言，覆盖网关身份初始化、
  `pub.toml` 对外基址同步、SAN 校验与脚本静态检查。

## [0.1.1-alpha] - 2026-12-27

- 跟版 `WIST_LIGHT_CTRL_IMAGE_TAG` `v0.1.0-alpha` → **`v0.3.0-alpha`**：支持以中心网关客户端 CA
  作为唯一信任锚（A 方案）、从中间证书链读取 `gateway_id` 校验身份，测试许可新增 `gateway_id`。
- 身份初始化支持 A 方案：`identity/light/gateway-client-ca.pem` 存在时自动渲染
  `identity.gateway_agent_ca_root_path`（中心 CA 根），否则保留旧 `tenant-agent-ca.pem` 模式。
- 运维控制台改用 `wist-gateway-web` 的灯塔独立模式（只开灯塔分类）；nginx 将
  `/api/v1/admin/light/*` 反代到 `wist-light-ctrl` 只读探测记录 API。
- 新增中心拉取与上报相关变量：`LIGHT_CENTER_ENDPOINT` / `LIGHT_CENTER_HOST` /
  `LIGHTHOUSE_PUBLIC_ENDPOINT` / `LIGHT_POLL_INTERVAL_SECONDS` / `LIGHT_REGISTER_ON_START`；
  compose 增加 `LIGHT_CENTER_HOST` 的 host-gateway 映射；`init-stack.sh` 生成管理令牌
  `SEC_ADMIN_TOKEN`。
- 本地开发身份脚本改为 P-384，新增 `dev/tests/light-ctrl-config.test.sh`；
  `.env.example` 与 `sys/merged_vars.yml` 同步。

## [0.1.0] - 2026-12-16

- 初始化 `wist-light-stack` 标准栈骨架：`_gal` + localize、`sys/configs/*.tpl`、`sys-prj.yml` 四段、ctrl/web/pg compose。
- ctrl 配置接入 PG 账本、限流配额与条件渲染的 `[identity]`（mTLS）；新增独立明文探活端口 19501。
