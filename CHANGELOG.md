# CHANGELOG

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
