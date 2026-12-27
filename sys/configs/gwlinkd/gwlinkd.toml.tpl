# wist-gwlinkd 主配置模板（handlebars，由 gx.tpl 渲染）。
#
# 渲染：gops sys localize（阶段流程 localize）—— tpl=本文件，data=gwlinkd.value.json，
#       dst=configs/gwlinkd/gwlinkd.toml；渲染值由 scripts/init-gwlinkd.sh 写。
#
# gwlinkd 是网关栈**宿主侧**常驻：把本栈接入中心（与 wist-gateway-stack 同一套链路 ——
# 「链接上级」页 / 一次性接入券 → link-upstream → register 拿 CA-G 身份 → 自动续期 / unlink）。
# 现场选择（中心地址 / 网关标识 / 中心信任锚 / 接入券）在 `identity/gwlinkd/`：
#   · 声明 `gwlinkd-pub.toml`（只写 `${VAR}`）；
#   · 值   `.env`（scripts/init-gwlinkd-pub.sh 按缺补齐；「链接上级」页接入时写入）。
state_dir = "{{state_dir}}"
{{#if identity_dir}}
identity_dir = "{{identity_dir}}"
{{/if}}
{{#if gateway_self_endpoint}}
gateway_self_endpoint = "{{gateway_self_endpoint}}"
{{/if}}
{{#if gateway_self_ca}}
gateway_self_ca = "{{gateway_self_ca}}"
{{/if}}
{{#if upgrader_program}}
upgrader_program = "{{upgrader_program}}"
{{/if}}
{{#if upgrade_project_dir}}
upgrade_project_dir = "{{upgrade_project_dir}}"
{{/if}}

# 网关控制台代理中继（中心管理面 → 本机 gateway-api）。
[gateway_proxy]
enabled = true
