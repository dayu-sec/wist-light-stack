#!/usr/bin/env bash
# agent CA CSR 的签名摘要必须与密钥曲线匹配（P-384 → -sha384）。
#
# 中心按 CSR 的签名算法 OID 推断公钥曲线（rcgen 0.13/0.14）：P-384 密钥用默认 SHA-256
# 签的 CSR 会被签出 `prime256v1` OID + P-384 公钥的不可用中间证书，互联网灯塔 mTLS
# 报 `UnknownCA`。本测试钉住：
#   1. 新装生成的 agent CA CSR 是 SHA-384；
#   2. 已有合规 CSR 重跑不重写（幂等）；
#   3. 存量坏 CSR（P-384 + SHA-256）重跑 localize 自动重建为 SHA-384。
#
#   dev/tests/agent-ca-csr.test.sh
set -euo pipefail

SELF="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
STACK_ROOT="$(cd "$(dirname "${SELF}")/../.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT INT TERM

MIN_PATH="/usr/bin:/bin:/usr/sbin:/sbin"
command -v openssl >/dev/null 2>&1 || { echo "SKIP：没有 openssl"; exit 0; }
command -v python3 >/dev/null 2>&1 || { echo "SKIP：没有 python3"; exit 0; }

sha() {
  if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | cut -d' ' -f1
  else
    sha256sum "$1" | cut -d' ' -f1
  fi
}

mk_stack() {
  local d="$1"
  mkdir -p "${d}/scripts/lib" "${d}/configs/gateway" "${d}/.wist" "${d}/identity"
  cp "${STACK_ROOT}/scripts/init-gateway.sh" "${d}/scripts/"
  cp "${STACK_ROOT}/scripts/init-gateway-pub.sh" "${d}/scripts/"
  cp "${STACK_ROOT}/scripts/lib/env-defaults.sh" "${d}/scripts/lib/"
  cp "${STACK_ROOT}/scripts/lib/tls-san.sh" "${d}/scripts/lib/"
}

run_gw() {
  local d="$1"
  ( cd "${d}" && env -i HOME="${HOME}" PATH="${MIN_PATH}" \
    GATEWAY_PUBLIC_BASE_URL="https://127.0.0.1:19544" bash ./scripts/init-gateway.sh 2>&1 )
}

fail=0
chk() { if [[ "$2" == "$3" ]]; then echo "  [OK]   $1"; else echo "  [FAIL] $1（期望 ${2}，实际 ${3}）"; fail=1; fi; }
has() { case "$2" in *"$1"*) echo "  [OK]   $3" ;; *) echo "  [FAIL] $3：$2"; fail=1 ;; esac; }
csr_sig() { env -i PATH="${MIN_PATH}" openssl req -in "$1" -noout -text 2>/dev/null | grep 'Signature Algorithm' || true; }

S="${TMP}/fresh"
mk_stack "${S}"
rc=0; run_gw "${S}" >/dev/null || rc=$?
chk "新装 exit 0" "0" "${rc}"
CSR="${S}/identity/gateway/public/agent-ca.csr.pem"
AGENT_KEY="${S}/identity/gateway/private/agent-ca.key.pem"
chk "agent CA CSR 已生成" "1" "$([[ -f "${CSR}" ]] && echo 1 || echo 0)"
has "SHA384" "$(csr_sig "${CSR}")" "新装 agent CA CSR 用 SHA-384 签"

echo "== 已有合规 CSR 重跑（幂等）=="
csr_good="$(sha "${CSR}")"
rc=0; run_gw "${S}" >/dev/null || rc=$?
chk "重跑 exit 0" "0" "${rc}"
chk "合规 CSR 不被重写" "${csr_good}" "$(sha "${CSR}")"

echo "== 存量坏 CSR（P-384 + 默认 SHA-256）自动重建 =="
env -i PATH="${MIN_PATH}" openssl req -new -key "${AGENT_KEY}" -subj "/CN=Wist Agent CA" -out "${CSR}" >/dev/null 2>&1
has "SHA256" "$(csr_sig "${CSR}")" "坏 CSR 已注入（SHA256）"
rc=0; run_gw "${S}" >/dev/null || rc=$?
chk "坏 CSR 重跑 exit 0" "0" "${rc}"
has "SHA384" "$(csr_sig "${CSR}")" "坏 CSR 自动重建为 SHA384"

exit "${fail}"
