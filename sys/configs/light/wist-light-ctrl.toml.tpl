# wist-light-ctrl 配置模板（handlebars，由 `gops sys localize` 的 `gx run localize` 渲染）。
# src: `sys/configs/light/wist-light-ctrl.toml.tpl`
# dst: `configs/light/wist-light-ctrl.toml`（compose 挂到 /etc/wist-light/wist-light-ctrl.toml）
# 渲染值：`configs/light/wist-light-ctrl.value.json`（由 scripts/init-light-config.sh 生成）
#
# 部署值写成占位符；现场在 `values/<系统>/sys_value.yml` 覆盖。
# 密钥写 SEC_ 占位（不渲染、不落盘），由 ctrl 启动时从 `.wist/sec-value.yml` 展开。
# 注释里不要写带花括号的变量占位（渲染器会当真实变量）。

[server]
listen_addr = "0.0.0.0:19500"
# 明文探活监听（只服务 /livez、/healthz）：mTLS 下供 compose healthcheck / web 反代探活。
health_listen_addr = "0.0.0.0:19501"
public_base_url = "{{public_base_url}}"
# 运维控制台只读 API（/api/v1/admin/probe-records）的管理令牌（Bearer）；
# 缺省 = 只读 API 关闭（fail-closed）。密钥文件键 `admin_token` → `${SEC_ADMIN_TOKEN}`。
admin_token = "${SEC_ADMIN_TOKEN}"

[vantage]
id = "{{vantage_id}}"
# 本栈独立部署即共享互联网灯塔，kind 固定 internet。
kind = "internet"
{{#if lighthouse_id_set}}
lighthouse_id = "{{lighthouse_id}}"
{{/if}}
{{#if light_network_set}}
# 灯塔侧网段（仅现场显式配置；互联网灯塔不自动探测）：用于报告明确「与哪个网络之间」。
network = "{{light_network}}"
{{/if}}

[probe]
connect_timeout_ms = 2000
default_task_ttl_secs = 120
max_task_ttl_secs = 900
max_targets_per_task = 256

# 客户外部地址开放端口扫描（P2）：互联网灯塔接收中心下发的 external_addresses。
# 无 enabled 开关——是否扫描由中心许可的 external_target_policy.port_scan_enabled 决定。
[external_scan]
profile = "common"
concurrency = 16
connect_timeout_ms = 500
max_ports_per_address = 64
interval_seconds = 300
# 向中心周期同步客户外部地址清单的间隔（秒）。
sync_interval_seconds = 60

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

{{#if center_enabled}}
# 向中心拉取测试许可（复用 gateway 节点 mTLS 身份；由 gwlinkd 建链/续期后投影）。
# 身份材料在栈根 identity/light/：
#   credential.json 或 center-client.crt/key.pem   gateway 节点客户端证书（CA-G 签）
#   control-center.pem                              中心服务端信任锚（可选）
[center]
endpoint = "{{center_endpoint}}"
{{#if center_use_credential_json}}
credential_json_path = "/etc/wist-light-identity/credential.json"
{{else}}
client_cert_path = "/etc/wist-light-identity/center-client.crt.pem"
client_key_path = "/etc/wist-light-identity/center-client.key.pem"
{{/if}}
{{#if center_ca_file}}
ca_file = "/etc/wist-light-identity/control-center.pem"
{{/if}}
poll_interval_seconds = 2
timeout_seconds = 10
register_on_start = true
{{#if center_public_ca_set}}
public_ca_path = "/etc/wist-light-identity/server-ca.pem"
{{/if}}
{{/if}}

{{#if identity_enabled}}
# agent mTLS 身份材料在栈根 identity/light/：
#   server.crt.pem / server.key.pem        本服务服务器证书与私钥
#   gateway-client-ca.pem                  中心 CA-G 根证书（共享灯塔只信这一把）
# 挂到独立路径 /etc/wist-light-identity（不能嵌在只读的 /etc/wist-light 下）。
[identity]
server_cert_path = "/etc/wist-light-identity/server.crt.pem"
server_key_path = "/etc/wist-light-identity/server.key.pem"
# 客户端出示 leaf + 中心 CA-G 签发的网关 agent CA 中间证书；
# 租户/网关从中间 CA 的 wist://gateway/<id> URI SAN 读出并与许可 gateway_id 核对。
gateway_agent_ca_root_path = "/etc/wist-light-identity/gateway-client-ca.pem"
{{/if}}
