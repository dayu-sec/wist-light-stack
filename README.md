# wist-light-stack

`wist-light` 套件的部署栈（`gops` / docker-compose）。

需求与设计见 `dayu-sec/wist-design` → `doc/design/center/exposure-reachability-lighthouse.md`。

## 组成

| 服务 | 说明 | 端口（宿主） |
|---|---|---|
| `wist-light-ctrl` | 控制面（Rust/axum）：center/agent API、任务与探测 | `${API_BIND_IP}:${API_HOST_PORT}` → 19500 |
| `web` | `wist-light-web` 运维控制台（nginx 静态 + 同源反代 `/api`、`/healthz`） | `${WEB_BIND_IP}:${WEB_HOST_PORT}` → 80 |
| `pg` | 账本（PG） | 仅 compose 网络 |

`ctrl` 支持多租户 mTLS（`identity/light/` 备齐服务器证书 / center CA / 租户 agent CA 后渲染 `[identity]`），任务与结果落 PG；明文探活（`/livez`、`/healthz`）走容器内 19501，供 compose healthcheck 与 web 反代使用。

## 部署

```bash
gops sys localize          # 生成 .env + 渲染 configs/（需要 gx）
gops run start             # docker compose up
```

本地联调（**仅开发**，自签证书、不用于生产）：`./dev/gen-dev-identity.sh` 会在 `identity/light/`
生成服务器证书、center CA/客户端证书、租户 agent CA/客户端证书（`LIGHT_TENANT_ID=tenant-dev` 等），
之后 `gx run localize` 会渲染 `[identity]`。

## 门禁

```bash
./dev/lint.sh
bash dev/tests/env-example-drift.test.sh
docker compose --env-file .env.example -f sys/docker-compose.yml --project-directory . config >/dev/null
gops sys localize
```

## 发布

镜像只来自 CI（`wist-light-ctrl` / `wist-light-web` 各自推 `v*.*.*` tag，流水线推 ghcr.io/dayu-sec）；
本栈只发部署包（`git archive`，不含现场态）。升级前见 `sys-prj.yml` 的 `protect` / `contract` / `backup` 声明。
