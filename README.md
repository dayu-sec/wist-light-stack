# wist-light-stack

`wist-light` 套件的部署栈（`gops` / docker-compose）。

需求与设计见 `dayu-sec/wist-design` → `doc/design/center/exposure-reachability-lighthouse.md`。

## 组成

| 服务 | 说明 | 端口（宿主） |
|---|---|---|
| `wist-light-ctrl` | 控制面（Rust/axum）：向中心拉取测试许可、agent `claim`、任务与探测 | `${API_BIND_IP}:${API_HOST_PORT}` → 19500 |
| `web` | 运维控制台：`wist-gateway-web` 的灯塔独立模式（只开灯塔菜单，关闭 agentd / 节点页面；同源反代 `/api/v1/admin/light/*` 到 ctrl 19501） | `${WEB_BIND_IP}:${WEB_HOST_PORT}` → 80 |
| `pg` | 账本（PG） | 仅 compose 网络 |

`ctrl` 支持多租户 mTLS（只用 **A 方案（中心 CA 根）**）—— `identity/light/` 放中心 CA-G 根证书 `gateway-client-ca.pem`，客户端出示 `agent leaf → 网关 agent CA（中心 CA-G 签发）→ CA-G 根` 链，灯塔从中间 CA 的 `wist://gateway/<id>` 读出网关并与许可 `gateway_id` 核对（不再看证书里固定的 `tenant-default`）。旧租户 CA 模式已删除（`LIGHT_TENANT_ID` 不再提供）。

本栈独立部署即共享互联网灯塔：`vantage.kind` 固定 `internet`，`vantage.id` / `lighthouse_id` /
`PUBLIC_BASE_URL` / `LIGHT_CENTER_ENDPOINT` / `LIGHT_CENTER_HOST` 由 `sys/setting/vars.yml` 提供，
拉取间隔与启动登记固定（2s / 开启），不再提供部署变量。

任务与结果落 PG；明文探活（`/livez`、`/healthz`）与只读探测记录 API（`/api/v1/admin/light/probe-records`）走容器内 19501（不对外发布）。控制台使用 `wist-gateway-web`（镜像 `wist-gateway-web:v*`），通过 `/console-config.js` 注入 `{ sections: ["lighthouse"] }` 隐藏 agentd / 节点菜单；不再部署独立的 `wist-light-web`。

只读探测记录需要管理令牌（`Authorization: Bearer`）：配置 `[server].admin_token = "${SEC_ADMIN_TOKEN}"`，密钥由 `sys/scripts/init-stack.sh` 在 `.wist/sec-value.yml` 的 `admin_token` / `SEC_ADMIN_TOKEN` 幂等生成；未配置时接口关闭（fail-closed）。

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
