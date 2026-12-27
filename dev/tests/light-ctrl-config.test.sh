#!/usr/bin/env bash
# 互联网灯塔（wist-light-stack）`sys/scripts/init-light-config.sh` 的渲染值备料回归。
#
#   dev/tests/light-ctrl-config.test.sh
#
# 钉住的行为：
#   1. 完整身份 + `[center]`：vantage/lighthouse id、credential.json 优先、CA 文件开关（仅 A 方案）；
#   2. 缺身份材料：`identity_enabled=false`；缺 gateway 节点身份时 `center_enabled=false`；
#   3. 只有 cert/key 对而无 credential.json：`center_use_credential_json=false` 且仍可拉取；
#   3b. 旧租户 CA 材料（tenant-agent-ca.pem）不再启用身份；
#   4. 公共基址来自 `PUBLIC_BASE_URL`；
#   5. 已删除的变量（`VANTAGE_KIND` / `LIGHTHOUSE_PUBLIC_ENDPOINT` / `LIGHT_POLL_INTERVAL_SECONDS` /
#      `LIGHT_REGISTER_ON_START` / `LIGHT_TENANT_ID`）不再生效；
#   6. compose 接线：`LIGHT_CENTER_HOST` 的 host-gateway 映射与端口/挂载存在。
set -uo pipefail

S="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT

pass=0
fail=0
ok() { pass=$((pass + 1)); printf '  ok   %s\n' "$*"; }
no() { fail=$((fail + 1)); printf '  FAIL %s\n' "$*" >&2; }

jget() { # jget <value.json> <key>
  python3 - "${1}" "${2}" <<'PY'
import json
import sys

data = json.load(open(sys.argv[1], encoding="utf-8"))
print(json.dumps(data.get(sys.argv[2]), ensure_ascii=False))
PY
}

mk_stack() { # mk_stack <root>
  local root="$1"
  mkdir -p "${root}/sys/scripts/lib" "${root}/identity/light" "${root}/configs/ctrl"
  cp "${S}/sys/scripts/init-light-config.sh" "${root}/sys/scripts/init-light-config.sh"
  cp "${S}/sys/scripts/lib/env-defaults.sh" "${root}/sys/scripts/lib/env-defaults.sh"
  chmod +x "${root}/sys/scripts/init-light-config.sh"
}

add_full_identity() { # add_full_identity <root>
  local d="$1/identity/light"
  for f in credential.json control-center.pem server-ca.pem server.crt.pem server.key.pem gateway-client-ca.pem; do
    printf 'x\n' >"${d}/${f}"
  done
}

run_init() { # run_init <root> [VAR=VAL...]
  local root="$1"
  shift
  (
    cd "${root}" || exit 1
    for kv in "$@"; do
      export "${kv%%=*}=${kv#*=}"
    done
    export WIST_LIGHT_PG_USER="${WIST_LIGHT_PG_USER:-wist_light}"
    export WIST_LIGHT_PG_DB="${WIST_LIGHT_PG_DB:-wist_light}"
    ./sys/scripts/init-light-config.sh
  ) >"${TMP}/init.log" 2>&1
}

echo "① 完整身份 + 中心：值文件全部就绪"
root="${TMP}/full"
mk_stack "${root}"
add_full_identity "${root}"
run_init "${root}" \
  VANTAGE_ID=internet LIGHTHOUSE_ID=internet \
  LIGHT_CENTER_ENDPOINT=https://center.example:3100 \
  PUBLIC_BASE_URL=https://127.0.0.1:19500 \
  || no "完整场景初始化失败：$(cat "${TMP}/init.log")"
json="${root}/configs/ctrl/wist-light-ctrl.value.json"
[[ "$(jget "${json}" vantage_id)" == '"internet"' ]] || no "vantage_id 不对"
[[ "$(jget "${json}" lighthouse_id)" == '"internet"' ]] || no "lighthouse_id 不对"
[[ "$(jget "${json}" lighthouse_id_set)" == 'true' ]] || no "lighthouse_id_set 应为 true"
[[ "$(jget "${json}" identity_enabled)" == 'true' ]] || no "identity_enabled 应为 true"
[[ "$(jget "${json}" center_enabled)" == 'true' ]] || no "center_enabled 应为 true"
[[ "$(jget "${json}" center_use_credential_json)" == 'true' ]] || no "credential.json 应优先"
[[ "$(jget "${json}" center_ca_file)" == 'true' ]] || no "control-center.pem 存在时应启用 ca_file"
[[ "$(jget "${json}" center_public_ca_set)" == 'true' ]] || no "server-ca.pem 存在时应启用 public_ca"
[[ "$(jget "${json}" center_endpoint)" == '"https://center.example:3100"' ]] || no "center_endpoint 不对"
[[ "$(jget "${json}" public_base_url)" == '"https://127.0.0.1:19500"' ]] || no "public_base_url 不对"
for dropped in vantage_kind center_poll_interval_seconds center_register_on_start center_public_endpoint identity_center_root tenant_id; do
  [[ "$(jget "${json}" "${dropped}")" == 'null' ]] || no "${dropped} 不应再输出"
done
ok "完整渲染值正确"

echo "② 缺身份材料：identity 与 center 都降级（不硬失败）"
root="${TMP}/empty"
mk_stack "${root}"
run_init "${root}" \
  VANTAGE_ID=internet \
  LIGHT_CENTER_ENDPOINT=https://center.example:3100 \
  PUBLIC_BASE_URL=https://127.0.0.1:19500 \
  || no "缺身份时不该失败：$(cat "${TMP}/init.log")"
json="${root}/configs/ctrl/wist-light-ctrl.value.json"
[[ "$(jget "${json}" identity_enabled)" == 'false' ]] || no "identity_enabled 应为 false"
[[ "$(jget "${json}" center_enabled)" == 'false' ]] || no "缺节点身份时 center_enabled 应为 false"
[[ "$(jget "${json}" lighthouse_id_set)" == 'false' ]] || no "空 lighthouse_id 不应渲染该键"
ok "缺材料降级"

echo "③ cert/key 对（无 credential.json）与公共基址"
root="${TMP}/certpair"
mk_stack "${root}"
printf 'x\n' >"${root}/identity/light/server.crt.pem"
printf 'x\n' >"${root}/identity/light/server.key.pem"
printf 'x\n' >"${root}/identity/light/gateway-client-ca.pem"
printf 'x\n' >"${root}/identity/light/center-client.crt.pem"
printf 'x\n' >"${root}/identity/light/center-client.key.pem"
run_init "${root}" \
  VANTAGE_ID=internet \
  LIGHT_CENTER_ENDPOINT=https://center.example:3100 \
  PUBLIC_BASE_URL=https://light.example.com \
  || no "cert/key 场景失败：$(cat "${TMP}/init.log")"
json="${root}/configs/ctrl/wist-light-ctrl.value.json"
[[ "$(jget "${json}" identity_enabled)" == 'true' ]] || no "有 gateway-client-ca.pem 时 identity_enabled 应为 true"
[[ "$(jget "${json}" center_enabled)" == 'true' ]] || no "cert/key 场景 center_enabled 应为 true"
[[ "$(jget "${json}" center_use_credential_json)" == 'false' ]] || no "应回落 cert/key"
[[ "$(jget "${json}" center_ca_file)" == 'false' ]] || no "缺 control-center.pem 时 ca_file 应为 false"
[[ "$(jget "${json}" center_public_ca_set)" == 'false' ]] || no "缺 server-ca.pem 时 public_ca 应为 false"
[[ "$(jget "${json}" public_base_url)" == '"https://light.example.com"' ]] \
  || no "public_base_url 不对：$(jget "${json}" public_base_url)"
ok "cert/key 与公共基址"

echo "③b 旧租户 CA 材料不再启用身份"
root="${TMP}/legacy-tenant"
mk_stack "${root}"
printf 'x\n' >"${root}/identity/light/server.crt.pem"
printf 'x\n' >"${root}/identity/light/server.key.pem"
printf 'x\n' >"${root}/identity/light/tenant-agent-ca.pem"
run_init "${root}" VANTAGE_ID=internet \
  || no "旧租户 CA 场景不该硬失败：$(cat "${TMP}/init.log")"
json="${root}/configs/ctrl/wist-light-ctrl.value.json"
[[ "$(jget "${json}" identity_enabled)" == 'false' ]] \
  || no "只有 tenant-agent-ca.pem 时不应启用 identity_enabled"
ok "旧租户 CA 不再启用身份"

echo "④ 中心地址为空：不渲染 [center]"
root="${TMP}/nocenter"
mk_stack "${root}"
add_full_identity "${root}"
run_init "${root}" VANTAGE_ID=internet \
  || no "无中心地址时不该失败：$(cat "${TMP}/init.log")"
json="${root}/configs/ctrl/wist-light-ctrl.value.json"
[[ "$(jget "${json}" center_enabled)" == 'false' ]] || no "无 endpoint 时 center_enabled 应为 false"
ok "center 关闭"

echo "⑤ 已删除的变量不再生效"
root="${TMP}/legacy-vars"
mk_stack "${root}"
add_full_identity "${root}"
run_init "${root}" \
  VANTAGE_ID=internet LIGHTHOUSE_ID=internet \
  LIGHT_CENTER_ENDPOINT=https://center.example:3100 \
  PUBLIC_BASE_URL=https://light.example.com \
  VANTAGE_KIND=office LIGHTHOUSE_PUBLIC_ENDPOINT=https://ignored.example \
  LIGHT_POLL_INTERVAL_SECONDS=abc LIGHT_REGISTER_ON_START=maybe \
  LIGHT_TENANT_ID=DEV-X4 \
  || no "旧变量不应影响初始化：$(cat "${TMP}/init.log")"
json="${root}/configs/ctrl/wist-light-ctrl.value.json"
[[ "$(jget "${json}" public_base_url)" == '"https://light.example.com"' ]] || no "公共基址应只读 PUBLIC_BASE_URL"
[[ "$(jget "${json}" center_public_endpoint)" == 'null' ]] || no "LIGHTHOUSE_PUBLIC_ENDPOINT 不应再输出"
[[ "$(jget "${json}" vantage_kind)" == 'null' ]] || no "VANTAGE_KIND 不应再输出"
[[ "$(jget "${json}" center_poll_interval_seconds)" == 'null' ]] || no "LIGHT_POLL_INTERVAL_SECONDS 不应再输出"
[[ "$(jget "${json}" center_register_on_start)" == 'null' ]] || no "LIGHT_REGISTER_ON_START 不应再输出"
[[ "$(jget "${json}" tenant_id)" == 'null' ]] || no "LIGHT_TENANT_ID 不应再输出"
ok "旧变量被忽略"

echo "⑥ compose 接线：host-gateway + 挂载 + 端口"
compose="${S}/sys/docker-compose.yml"
grep -q 'LIGHT_CENTER_HOST:-center.invalid}:host-gateway' "${compose}" \
  || no "compose 缺 LIGHT_CENTER_HOST host-gateway 映射"
grep -q '\./configs/ctrl:/etc/wist-light:ro' "${compose}" \
  || no "compose 缺 configs/ctrl 挂载"
grep -q '\./identity/light:/etc/wist-light-identity:ro' "${compose}" \
  || no "compose 缺 identity/light 挂载"
grep -q '\${API_BIND_IP}:\${API_HOST_PORT}:19500' "${compose}" \
  || no "compose 缺 19500 端口映射"
grep -q 'WIST_LIGHT_CONFIG: /etc/wist-light/wist-light-ctrl.toml' "${compose}" \
  || no "compose 缺配置路径"
grep -q 'wist-gateway-web:${WIST_LIGHT_WEB_IMAGE_TAG}' "${compose}" \
  || no "compose 缺 gateway-web 控制台服务"
grep -q './configs/web/nginx.conf:/etc/nginx/conf.d/default.conf:ro' "${compose}" \
  || no "web 缺 nginx 配置挂载"
grep -q 'wist-gateway:${WIST_LIGHT_GATEWAY_IMAGE_TAG}' "${compose}" \
  || no "compose 缺 wist-gateway 管理面服务"
grep -q './configs/gateway/wist-gateway.toml:/config/wist-gateway.toml:ro' "${compose}" \
  || no "gateway 缺运行配置挂载"
grep -q './identity/gateway:/config/identity:ro' "${compose}" \
  || no "gateway 缺 identity/gateway 挂载"
grep -q './.wist:/secrets:ro' "${compose}" \
  || no "gateway 缺密钥目录挂载"
grep -q 'GATEWAY_BIND_IP}:${GATEWAY_HOST_PORT}:3000' "${compose}" \
  || no "gateway 缺 3000 端口映射"
grep -q 'WIST_GATEWAY_CONFIG: /config/wist-gateway.toml' "${compose}" \
  || no "gateway 缺配置路径"
nginx_tpl="${S}/sys/configs/web/nginx.conf.tpl"
grep -q 'sections: \["lighthouse", "node"\]' "${nginx_tpl}" \
  || no "console-config 应保留灯塔 + 节点菜单（只禁用 agentd）"
if grep -q 'sections: \["lighthouse"\]' "${nginx_tpl}"; then
  no "console-config 仍只开灯塔分类（会隐藏节点管理）"
fi
grep -q 'set \$gateway_upstream https://gateway:3000;' "${nginx_tpl}" \
  || no "nginx 缺 /api/ 到 gateway 的反向代理"
gateway_tpl="${S}/sys/configs/gateway/wist-gateway.toml.tpl"
grep -q 'probe_records_url = "http://wist-light-ctrl:19501"' "${gateway_tpl}" \
  || no "gateway 缺 light probe_records_url 指向 ctrl"
grep -q 'admin_api_token = "${SEC_ADMIN_TOKEN}"' "${gateway_tpl}" \
  || no "gateway 应复用 SEC_ADMIN_TOKEN"
grep -q 'ca_chain_file = "identity/public/agent-ca.center.pem"' "${gateway_tpl}" \
  || no "gateway 应固定配置 agent CA 中间链文件（文件缺失时只发 leaf）"
ok "compose 接线"

printf '\n通过 %d，失败 %d\n' "${pass}" "${fail}"
[[ ${fail} -eq 0 ]]
