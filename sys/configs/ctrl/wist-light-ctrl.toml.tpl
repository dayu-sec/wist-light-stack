# wist-light-ctrl 配置模板（handlebars，由 `gops sys localize` 的 `gx run localize` 渲染）。
# src: `sys/configs/ctrl/wist-light-ctrl.toml.tpl`
# dst: `configs/ctrl/wist-light-ctrl.toml`（compose 挂到 /etc/wist-light/wist-light-ctrl.toml）
# 渲染值：`configs/ctrl/wist-light-ctrl.value.json`（由 sys/scripts/init-light-config.sh 生成）
#
# 部署值写成占位符；现场在 `values/<系统>/sys_value.yml` 覆盖。
# 密钥写 `${SEC_...}`（不渲染、不落盘）；当前骨架配置不含密钥。
# 注释里不要写带花括号的变量占位（渲染器会当真实变量）。

[server]
listen_addr = "0.0.0.0:19500"
public_base_url = "{{public_base_url}}"

[vantage]
id = "{{vantage_id}}"
