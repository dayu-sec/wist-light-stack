# wist-light-ctrl 配置模板（handlebars，由 `gops sys localize` 的 `gx run localize` 渲染）。
# src: `sys/configs/ctrl/wist-light-ctrl.toml.tpl`
# dst: `configs/ctrl/wist-light-ctrl.toml`（compose 挂到 /etc/wist-light/wist-light-ctrl.toml）
# 渲染值：`configs/ctrl/wist-light-ctrl.value.json`（由 sys/scripts/init-light-config.sh 生成）
#
# 部署值写成占位符；现场在 `values/<系统>/sys_value.yml` 覆盖。
# 密钥写 SEC_ 占位（不渲染、不落盘），由 ctrl 启动时从 `.wist/sec-value.yml` 展开。
# 注释里不要写带花括号的变量占位（渲染器会当真实变量）。

[server]
listen_addr = "0.0.0.0:19500"
# 明文探活监听（只服务 /livez、/healthz）：mTLS 下供 compose healthcheck / web 反代探活。
health_listen_addr = "0.0.0.0:19501"
public_base_url = "{{public_base_url}}"

[vantage]
id = "{{vantage_id}}"

[probe]
connect_timeout_ms = 2000
default_task_ttl_secs = 120
max_task_ttl_secs = 900
max_targets_per_task = 16

# 每租户 / 每 agent 限流与配额（0 = 不限制）。
[limits]
register_per_tenant_per_minute = 60
claims_per_agent_per_minute = 30
max_active_probes_per_tenant = 4
max_active_probes_per_agent = 2
max_active_tasks_per_tenant = 100
max_active_tasks_per_agent = 8

[storage]
# 口令是 SEC_ 占位（不渲染）；库名 / 用户是部署值。
database_url = "postgres://{{pg_user}}:${SEC_WIST_LIGHT_PG_PASSWORD}@pg:5432/{{pg_db}}"
retention_after_expiry_secs = 300

{{#if identity_enabled}}
# 多租户 mTLS 身份材料由现场放到栈根 identity/light/：
#   server.crt.pem / server.key.pem      本服务服务器证书与私钥
#   center-ca.pem                        CA-I：center 服务客户端证书信任锚
#   tenant-agent-ca.pem                  该租户 agent CA 信任锚
# 挂到独立路径 /etc/wist-light-identity（不能嵌在只读的 /etc/wist-light 下）。
[identity]
server_cert_path = "/etc/wist-light-identity/server.crt.pem"
server_key_path = "/etc/wist-light-identity/server.key.pem"
center_ca_path = "/etc/wist-light-identity/center-ca.pem"

[[identity.centers]]
service = "{{center_service}}"
tenant_id = "{{tenant_id}}"
scopes = ["{{center_scopes}}"]

[[identity.tenant_agent_cas]]
tenant_id = "{{tenant_id}}"
ca_path = "/etc/wist-light-identity/tenant-agent-ca.pem"
{{/if}}
