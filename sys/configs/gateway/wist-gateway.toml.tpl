# wist-gateway 运行配置模板（handlebars，由 `gops sys localize` 的 `gx.tpl` 渲染）。
# src: `sys/configs/gateway/wist-gateway.toml.tpl`
# dst: `configs/gateway/wist-gateway.toml`（compose 挂到 /config/wist-gateway.toml:ro）
# 渲染值：`configs/gateway/wist-gateway.value.json`（由 sys/scripts/init-gateway.sh 生成）
#
# 接口层（现场态，dev/prod 共用）`identity/gateway/public/wist-gateway-pub.toml` 提供
# `server.public_base_url` 与 `agent.tenant_id` / `agent.environment_id`，与本文件分层合并。
# 密钥写 SEC_ 占位（不渲染、不落盘），由网关启动时从 `.wist/sec-value.yml` 展开。
# 注释里不要写带花括号的变量占位（渲染器会当真实变量）。

[server]
listen_addr = "0.0.0.0:3000"
tls_cert_file = "identity/public/admin-tls.crt.pem"
tls_key_file = "identity/private/admin-tls.key.pem"
admin_api_token = "${SEC_ADMIN_TOKEN}"
victoria_metrics_url = "{{victoria_metrics_url}}"

[agent]
# 网关 CA（agent 信任锚）与 agent CA（给 agent 签客户端证书）由 init-gateway.sh 生成。
ca_cert_file = "identity/public/agent-ca.crt.pem"
ca_key_file = "identity/private/agent-ca.key.pem"
# 中心 CA-G 签发的 agent CA 中间证书（gwlinkd 接入上级后写入）；文件缺失/为空时网关只发 leaf。
ca_chain_file = "identity/public/agent-ca.center.pem"
store_file = "state/wist-gateway-store.json"
trust_bundle_file = "identity/public/gateway-ca.crt.pem"

# 办公灯塔只读探测记录代理：目标为同栈 ctrl 的容器内明文 19501（不发布宿主端口）。
# 出站鉴权复用同一份 SEC_ADMIN_TOKEN（与 wist-light-ctrl.toml 的 admin_token 同源）。
[light]
probe_records_url = "http://wist-light-ctrl:19501"
