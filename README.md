# wist-light-stack

`wist-light` 套件的部署栈（`gops` / docker-compose）。

需求与设计见 `dayu-sec/wist-design` → `doc/design/center/exposure-reachability-lighthouse.md`。

## 组成

| 服务 | 说明 | 端口（宿主） |
|---|---|---|
| `wist-light-ctrl` | 控制面（Rust/axum）：向中心拉取测试许可、agent `claim`、任务与探测 | `${API_BIND_IP}:${API_HOST_PORT}` → 19500 |
| `gateway` | 管理面网关（`wist-gateway`）：节点管理 / 节点配置 / 链接上级 / 制品管理 API；同源代理灯塔探测记录到 ctrl 19501 | `${GATEWAY_BIND_IP}:${GATEWAY_HOST_PORT}` → 3000（HTTPS 自签） |
| `web` | 运维控制台：`wist-gateway-web` 的灯塔独立模式（只开灯塔 + 节点分类，关闭 agentd 页面；`/api/` 整体反代到 gateway） | `${WEB_BIND_IP}:${WEB_HOST_PORT}` → 80 |
| `pg` | 账本（PG） | 仅 compose 网络 |

`ctrl` 支持多租户 mTLS（只用 **A 方案（中心 CA 根）**）—— `identity/light/` 放中心 CA-G 根证书 `gateway-client-ca.pem`，客户端出示 `agent leaf → 网关 agent CA（中心 CA-G 签发）→ CA-G 根` 链，灯塔从中间 CA 的 `wist://gateway/<id>` 读出网关并与许可 `gateway_id` 核对（不再看证书里固定的 `tenant-default`）。旧租户 CA 模式已删除（`LIGHT_TENANT_ID` 不再提供）。

本栈独立部署即共享互联网灯塔：`vantage.kind` 固定 `internet`，`vantage.id` / `lighthouse_id` /
`PUBLIC_BASE_URL` / `LIGHT_CENTER_ENDPOINT` / `LIGHT_CENTER_HOST` 由 `sys/setting/vars.yml` 提供，
拉取间隔与启动登记固定（2s / 开启），不再提供部署变量。

任务与结果落 PG；明文探活（`/livez`、`/healthz`）与只读探测记录 API（`/api/v1/admin/light/probe-records`）走容器内 19501（不对外发布）。控制台使用 `wist-gateway-web`（镜像 `wist-gateway-web:v*`），通过 `/console-config.js` 注入 `{ sections: ["lighthouse", "node"] }` 关闭 agentd 页面（保留灯塔与节点菜单），`/api/` 统一反代到同栈 `gateway`；不再部署独立的 `wist-light-web`。

`gateway` 的运行配置由 `sys/configs/gateway/wist-gateway.toml.tpl` 渲染，密钥写 `${SEC_ADMIN_TOKEN}`（与 `wist-light-ctrl` 的 `admin_token` 同源，由 `sys/scripts/init-stack.sh` 幂等生成在 `.wist/sec-value.yml`）。`sys/scripts/init-gateway.sh` 幂等备料网关身份与接口层配置：

- `identity/gateway/{public,private}/gateway-ca.*.pem` 网关 CA（agent 信任锚）；
- `identity/gateway/{public,private}/agent-ca.*.pem` agent CA，以及给 gwlinkd 向中心签发中间 CA 的 `agent-ca.csr.pem`；
- `identity/gateway/{public,private}/admin-tls.*.pem` 网关控制面叶证书（网关 CA 签）；
- `identity/gateway/public/wist-gateway-pub.toml` 接口层现场配置（对外基址跟随 `GATEWAY_PUBLIC_BASE_URL`，未设变量时沿用已有值 / 兜底回环地址；`tenant_id` / `environment_id` 已有值保留）；
- `configs/gateway/wist-gateway.value.json` 渲染值。

`gateway` 的 `[light].probe_records_url` 指向同栈 `http://wist-light-ctrl:19501`，所以 `/api/v1/admin/light/probe-records` 由网关代理并复用同一份 `SEC_ADMIN_TOKEN`。节点页面需要 `wist-gateway` 镜像包含 `/api/v1/admin/light/settings` 等最新管理面接口（本地联调可用 stack-dev 热替换二进制）。

灯塔只在**出站方向**联系中心：启动时（`register_on_start`）向中心登记本灯塔节点，随后按 `poll_interval_seconds`
拉取发给自己的测试许可（`[center]` 段）。拉许可复用网关节点 mTLS 身份（`identity/light/credential.json`，或
`center-client.crt/key.pem` ＋ 可选的中心信任锚 `control-center.pem`）。中心不会主动连灯塔；agent 由调查命令
拿到灯塔地址与取件号后再向灯塔 `claim`。

## 部署

```bash
gops sys localize          # 生成 .env + 渲染 configs/（需要 gx）
gops run start             # docker compose up
```

本地联调（**仅开发**，自签证书、不用于生产）：`./dev/gen-dev-identity.sh` 会在 `identity/light/`
生成服务器 CA/服务器证书与 A 方案的开发证书链（中心 CA-G 根 `gateway-client-ca.pem`、网关 agent CA 中间证书、
agent 客户端证书 `gateway-agent-client.crt.pem`），之后 `gx run localize` 会渲染 `[identity]`。向中心拉许可所需的网关节点身份（`credential.json` 或
`center-client.crt/key.pem`）不由该脚本生成 —— 由网关节点注册（gwlinkd enrollment）提供。
`identity/gateway/` 的网关 CA / agent CA / 叶证书由 `gops sys localize`（`sys/scripts/init-gateway.sh`）自动生成；
其中 CA 私钥不可再生，升级/迁移时需随 `identity/` 一起备份。agent CA 要接入共享灯塔时，由 gwlinkd 拿
`identity/gateway/public/agent-ca.csr.pem` 向中心签 `agent-ca.center.pem`；网关配置始终指向该文件，写入后新签发的 agent 证书会自动带上中间链（文件缺失时只发 leaf）。

生产共享灯塔（A 方案）：把中心主机 `identity/center/gateway-client-ca.pem`（CA-G 根证书公钥）
复制到本栈 `identity/light/gateway-client-ca.pem`；`init-light-config.sh` 检测到它会自动渲染
`gateway_agent_ca_root_path`。

## 门禁

```bash
./dev/lint.sh
bash dev/tests/env-example-drift.test.sh
docker compose --env-file .env.example -f sys/docker-compose.yml --project-directory . config >/dev/null
gops sys localize
```

## 发布

镜像只来自 CI（`wist-light-ctrl` 推 `v*.*.*` tag，流水线推 ghcr.io/dayu-sec）；
本栈只发部署包（`git archive`，不含现场态）。升级前见 `sys-prj.yml` 的 `protect` / `contract` / `backup` 声明。
