#!/usr/bin/env bash
# 管理面网关身份材料与渲染值备料（`sys/scripts/init-gateway.sh`）回归。
#
#   dev/tests/gateway-init.test.sh
#
# 钉住的行为：
#   1. 首次运行生成网关 CA / agent CA / agent CA CSR / 控制面叶证书 / pub.toml / value.json；
#   2. 再次运行幂等：CA 不重生成、既有 pub.toml 现场值保留；
#   3. 非 https 的 GATEWAY_PUBLIC_BASE_URL 直接拒绝；
#   4. agent-ca.center.pem 存在时 value.json 的 agent_ca_chain_set 翻为 true。
set -uo pipefail

S="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT

pass=0
fail=0
ok() { pass=$((pass + 1)); printf '  ok   %s\n' "$*"; }
no() { fail=$((fail + 1)); printf '  FAIL %s\n' "$*" >&2; }

mk_stack() { # mk_stack <root>
  local root="$1"
  mkdir -p "${root}/sys/scripts/lib"
  cp "${S}/sys/scripts/init-gateway.sh" "${root}/sys/scripts/init-gateway.sh"
  cp "${S}/sys/scripts/init-gateway-pub.sh" "${root}/sys/scripts/init-gateway-pub.sh"
  cp "${S}/sys/scripts/lib/env-defaults.sh" "${root}/sys/scripts/lib/env-defaults.sh"
  cp "${S}/sys/scripts/lib/tls-san.sh" "${root}/sys/scripts/lib/tls-san.sh"
  chmod +x "${root}/sys/scripts/init-gateway.sh" "${root}/sys/scripts/init-gateway-pub.sh"
}

jget() { # jget <value.json> <key>
  python3 - "${1}" "${2}" <<'PY'
import json
import sys

data = json.load(open(sys.argv[1], encoding="utf-8"))
print(json.dumps(data.get(sys.argv[2]), ensure_ascii=False))
PY
}

echo "① 首次运行：身份 / pub / value 全部生成"
root="${TMP}/first"
mk_stack "${root}"
if ! (cd "${root}" && GATEWAY_PUBLIC_BASE_URL=https://gw.example.com ./sys/scripts/init-gateway.sh) >"${TMP}/init.log" 2>&1; then
  no "首次初始化失败：$(cat "${TMP}/init.log")"
fi
id="${root}/identity/gateway"
for f in public/gateway-ca.crt.pem private/gateway-ca.key.pem \
  public/agent-ca.crt.pem private/agent-ca.key.pem public/agent-ca.csr.pem \
  public/admin-tls.crt.pem private/admin-tls.key.pem public/wist-gateway-pub.toml; do
  [[ -f "${id}/${f}" ]] || no "缺少身份产物：${f}"
done
pub="${id}/public/wist-gateway-pub.toml"
grep -q 'public_base_url = "https://gw.example.com"' "${pub}" || no "pub.toml 缺 public_base_url"
grep -q 'tenant_id = "tenant-default"' "${pub}" || no "pub.toml 缺 tenant_id"
grep -q 'environment_id = "env-default"' "${pub}" || no "pub.toml 缺 environment_id"
json="${root}/configs/gateway/wist-gateway.value.json"
[[ "$(jget "${json}" agent_ca_chain_set)" == 'null' ]] || no "value.json 不应再输出 agent_ca_chain_set"
[[ "$(jget "${json}" victoria_metrics_url)" == '"http://victoria-metrics:8428"' ]] \
  || no "victoria_metrics_url 默认值不对"
ca_before="$(openssl x509 -in "${id}/public/gateway-ca.crt.pem" -noout -fingerprint -sha256)"
leaf_before="$(openssl x509 -in "${id}/public/admin-tls.crt.pem" -noout -fingerprint -sha256)"
ok "首次生成"

echo "② 再次运行幂等：CA 不重生成、现场归属值保留"
root="${TMP}/first"
# 现场修改 pub 的归属（脚本必须保留已有键）
perl -pi -e 's/^tenant_id = .*/tenant_id = "SITE-TENANT"/' "${root}/identity/gateway/public/wist-gateway-pub.toml"
mkdir -p "${root}/identity/gateway/public"
printf 'x\n' >"${root}/identity/gateway/public/agent-ca.center.pem"
if ! (cd "${root}" && GATEWAY_PUBLIC_BASE_URL=https://gw.example.com ./sys/scripts/init-gateway.sh) >"${TMP}/init2.log" 2>&1; then
  no "二次初始化失败：$(cat "${TMP}/init2.log")"
fi
id="${root}/identity/gateway"
[[ "$(openssl x509 -in "${id}/public/gateway-ca.crt.pem" -noout -fingerprint -sha256)" == "${ca_before}" ]] \
  || no "网关 CA 不应重生成"
[[ "$(openssl x509 -in "${id}/public/admin-tls.crt.pem" -noout -fingerprint -sha256)" == "${leaf_before}" ]] \
  || no "叶证书未变化时不应重签"
grep -q 'tenant_id = "SITE-TENANT"' "${id}/public/wist-gateway-pub.toml" \
  || no "现场 tenant_id 被覆盖"
[[ "$(jget "${root}/configs/gateway/wist-gateway.value.json" agent_ca_chain_set)" == 'null' ]] \
  || no "value.json 不应再输出 agent_ca_chain_set"
ok "幂等与现场值保留"

echo "③ GATEWAY_PUBLIC_BASE_URL 变化：pub 基址同步且叶证书重签"
root="${TMP}/first"
if ! (cd "${root}" && GATEWAY_PUBLIC_BASE_URL=https://new-gw.example.com ./sys/scripts/init-gateway.sh) >"${TMP}/init3.log" 2>&1; then
  no "URL 变化场景失败：$(cat "${TMP}/init3.log")"
fi
pub="${root}/identity/gateway/public/wist-gateway-pub.toml"
id="${root}/identity/gateway"
grep -q 'public_base_url = "https://new-gw.example.com"' "${pub}" \
  || no "变量变化后 pub.toml 的 public_base_url 未同步"
grep -q 'tenant_id = "SITE-TENANT"' "${pub}" \
  || no "同步 public_base_url 时不应覆盖现场 tenant_id"
[[ "$(openssl x509 -in "${id}/public/admin-tls.crt.pem" -noout -fingerprint -sha256)" != "${leaf_before}" ]] \
  || no "主机名变化后叶证书应重签"
if ! openssl x509 -in "${id}/public/admin-tls.crt.pem" -noout -text 2>/dev/null \
  | tr ',' '\n' | sed 's/^[[:space:]]*//' | grep -Fxq 'DNS:new-gw.example.com'; then
  no "新叶证书 SAN 缺 DNS:new-gw.example.com"
fi
ok "URL 变化同步"

echo "④ 非法 public_base_url 拒绝"
root="${TMP}/bad"
mk_stack "${root}"
if (cd "${root}" && GATEWAY_PUBLIC_BASE_URL=http://gw.example.com ./sys/scripts/init-gateway.sh) >"${TMP}/bad.log" 2>&1; then
  no "非 https 的 GATEWAY_PUBLIC_BASE_URL 应失败"
fi
ok "非 https 拒绝"

printf '\n通过 %d，失败 %d\n' "${pass}" "${fail}"
[[ ${fail} -eq 0 ]]
