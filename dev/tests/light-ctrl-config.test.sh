#!/usr/bin/env bash
# 互联网灯塔（wist-light-stack）`sys/scripts/init-light-config.sh` 的渲染值备料回归。
#
#   dev/tests/light-ctrl-config.test.sh
#
# 钉住的行为：
#   1. 完整身份 + `[center]`：vantage/lighthouse id、kind、credential.json 优先、CA 文件开关；
#   2. 缺身份材料：`identity_enabled=false`；缺 gateway 节点身份时 `center_enabled=false`；
#   3. 只有 cert/key 对而无 credential.json：`center_use_credential_json=false` 且仍可拉取；
#   4. `LIGHTHOUSE_PUBLIC_ENDPOINT` 空时回落 `PUBLIC_BASE_URL`；
#   5. 非法 `VANTAGE_KIND` / `LIGHT_POLL_INTERVAL_SECONDS` 明确拒绝；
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
  for f in credential.json control-center.pem server-ca.pem server.crt.pem server.key.pem tenant-agent-ca.pem; do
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
  VANTAGE_ID=internet VANTAGE_KIND=internet LIGHTHOUSE_ID=internet \
  LIGHT_TENANT_ID=DEV-X4 \
  LIGHT_CENTER_ENDPOINT=https://center.example:3100 \
  LIGHTHOUSE_PUBLIC_ENDPOINT=https://127.0.0.1:19500 \
  LIGHT_POLL_INTERVAL_SECONDS=3 LIGHT_REGISTER_ON_START=false \
  || no "完整场景初始化失败：$(cat "${TMP}/init.log")"
json="${root}/configs/ctrl/wist-light-ctrl.value.json"
[[ "$(jget "${json}" vantage_id)" == '"internet"' ]] || no "vantage_id 不对"
[[ "$(jget "${json}" vantage_kind)" == '"internet"' ]] || no "vantage_kind 不对"
[[ "$(jget "${json}" lighthouse_id)" == '"internet"' ]] || no "lighthouse_id 不对"
[[ "$(jget "${json}" lighthouse_id_set)" == 'true' ]] || no "lighthouse_id_set 应为 true"
[[ "$(jget "${json}" tenant_id)" == '"DEV-X4"' ]] || no "tenant_id 不对"
[[ "$(jget "${json}" identity_enabled)" == 'true' ]] || no "identity_enabled 应为 true"
[[ "$(jget "${json}" center_enabled)" == 'true' ]] || no "center_enabled 应为 true"
[[ "$(jget "${json}" center_use_credential_json)" == 'true' ]] || no "credential.json 应优先"
[[ "$(jget "${json}" center_ca_file)" == 'true' ]] || no "control-center.pem 存在时应启用 ca_file"
[[ "$(jget "${json}" center_public_ca_set)" == 'true' ]] || no "server-ca.pem 存在时应启用 public_ca"
[[ "$(jget "${json}" center_endpoint)" == '"https://center.example:3100"' ]] || no "center_endpoint 不对"
[[ "$(jget "${json}" center_poll_interval_seconds)" == '3' ]] || no "poll interval 不对"
[[ "$(jget "${json}" center_register_on_start)" == 'false' ]] || no "register_on_start 不对"
[[ "$(jget "${json}" center_public_endpoint)" == '"https://127.0.0.1:19500"' ]] || no "public endpoint 不对"
ok "完整渲染值正确"

echo "② 缺身份材料：identity 与 center 都降级（不硬失败）"
root="${TMP}/empty"
mk_stack "${root}"
run_init "${root}" \
  VANTAGE_ID=internet VANTAGE_KIND=internet \
  LIGHT_CENTER_ENDPOINT=https://center.example:3100 \
  LIGHTHOUSE_PUBLIC_ENDPOINT=https://127.0.0.1:19500 \
  || no "缺身份时不该失败：$(cat "${TMP}/init.log")"
json="${root}/configs/ctrl/wist-light-ctrl.value.json"
[[ "$(jget "${json}" identity_enabled)" == 'false' ]] || no "identity_enabled 应为 false"
[[ "$(jget "${json}" center_enabled)" == 'false' ]] || no "缺节点身份时 center_enabled 应为 false"
[[ "$(jget "${json}" lighthouse_id_set)" == 'false' ]] || no "空 lighthouse_id 不应渲染该键"
ok "缺材料降级"

echo "③ cert/key 对（无 credential.json）与 PUBLIC_BASE_URL 回落"
root="${TMP}/certpair"
mk_stack "${root}"
printf 'x\n' >"${root}/identity/light/server.crt.pem"
printf 'x\n' >"${root}/identity/light/server.key.pem"
printf 'x\n' >"${root}/identity/light/tenant-agent-ca.pem"
printf 'x\n' >"${root}/identity/light/center-client.crt.pem"
printf 'x\n' >"${root}/identity/light/center-client.key.pem"
run_init "${root}" \
  VANTAGE_ID=internet VANTAGE_KIND=internet \
  LIGHT_CENTER_ENDPOINT=https://center.example:3100 \
  PUBLIC_BASE_URL=https://light.example.com \
  || no "cert/key 场景失败：$(cat "${TMP}/init.log")"
json="${root}/configs/ctrl/wist-light-ctrl.value.json"
[[ "$(jget "${json}" center_enabled)" == 'true' ]] || no "cert/key 场景 center_enabled 应为 true"
[[ "$(jget "${json}" center_use_credential_json)" == 'false' ]] || no "应回落 cert/key"
[[ "$(jget "${json}" center_ca_file)" == 'false' ]] || no "缺 control-center.pem 时 ca_file 应为 false"
[[ "$(jget "${json}" center_public_ca_set)" == 'false' ]] || no "缺 server-ca.pem 时 public_ca 应为 false"
[[ "$(jget "${json}" center_public_endpoint)" == '"https://light.example.com"' ]] \
  || no "应回落 PUBLIC_BASE_URL：$(jget "${json}" center_public_endpoint)"
ok "cert/key 与公共地址回落"

echo "④ 中心地址为空：不渲染 [center]"
root="${TMP}/nocenter"
mk_stack "${root}"
add_full_identity "${root}"
run_init "${root}" VANTAGE_ID=internet VANTAGE_KIND=internet \
  || no "无中心地址时不该失败：$(cat "${TMP}/init.log")"
json="${root}/configs/ctrl/wist-light-ctrl.value.json"
[[ "$(jget "${json}" center_enabled)" == 'false' ]] || no "无 endpoint 时 center_enabled 应为 false"
ok "center 关闭"

echo "⑤ 非法值拒绝：VANTAGE_KIND / poll interval"
for bad in "VANTAGE_KIND=office" "LIGHT_POLL_INTERVAL_SECONDS=0" "LIGHT_POLL_INTERVAL_SECONDS=61" "LIGHT_POLL_INTERVAL_SECONDS=abc"; do
  root="${TMP}/bad-${bad%%=*}-${bad#*=}"
  mk_stack "${root}"
  if run_init "${root}" VANTAGE_ID=internet "VANTAGE_KIND=internet" "${bad}"; then
    no "${bad} 应该被拒绝"
  else
    ok "${bad} 被拒绝"
  fi
done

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
ok "compose 接线"

printf '\n通过 %d，失败 %d\n' "${pass}" "${fail}"
[[ ${fail} -eq 0 ]]
