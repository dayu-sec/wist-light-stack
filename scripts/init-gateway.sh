#!/usr/bin/env bash
# 备料 wist-gateway 运行所需的身份材料与渲染值（幂等）—— 由 `gx run localize` 调用。
#
# 生成物：
#   identity/gateway/public/gateway-ca.crt.pem      网关 CA 证书（agent 信任锚；公开）
#   identity/gateway/private/gateway-ca.key.pem     网关 CA 私钥（务必备份）
#   identity/gateway/public/agent-ca.crt.pem        agent CA 证书（签 agent 客户端证书）
#   identity/gateway/private/agent-ca.key.pem       agent CA 私钥（务必备份）
#   identity/gateway/public/agent-ca.csr.pem        agent CA CSR（gwlinkd 向中心签中间 CA 用）
#   identity/gateway/public/admin-tls.crt.pem       网关控制面叶证书（网关 CA 签）
#   identity/gateway/private/admin-tls.key.pem      网关控制面叶证书私钥
#   identity/gateway/public/wist-gateway-pub.toml   接口层现场配置（对外基址 / 归属）
#   configs/gateway/wist-gateway.value.json         模板渲染值
#   configs/gateway/state/                          网关状态目录（SQLite / 运行态）
#
# 不生成 wist-gateway.toml —— 它由 localize 阶段流程从
#   sys/configs/gateway/wist-gateway.toml.tpl 渲染（gx.tpl）。
#
# 用法：scripts/init-gateway.sh
set -euo pipefail

trap 'echo "$0 失败：第 ${LINENO} 行（退出码 $?）" >&2' ERR

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STACK_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

# shellcheck source=lib/env-defaults.sh
. "${SCRIPT_DIR}/lib/env-defaults.sh"
load_env_defaults "${STACK_ROOT}"
# shellcheck source=lib/tls-san.sh
. "${SCRIPT_DIR}/lib/tls-san.sh"

CONFIG_DIR="${STACK_ROOT}/configs/gateway"
STATE_DIR="${CONFIG_DIR}/state"
IDENTITY_DIR="${STACK_ROOT}/identity/gateway"
PUB_DIR="${IDENTITY_DIR}/public"
PRIV_DIR="${IDENTITY_DIR}/private"
VALUE_FILE="${CONFIG_DIR}/wist-gateway.value.json"
PUB_FILE="${PUB_DIR}/wist-gateway-pub.toml"

mkdir -p "${CONFIG_DIR}" "${STATE_DIR}" "${PUB_DIR}" "${PRIV_DIR}"
chmod 0777 "${STATE_DIR}"

command -v openssl >/dev/null 2>&1 || { echo "缺少 openssl，无法生成密钥/证书" >&2; exit 1; }
command -v python3 >/dev/null 2>&1 || { echo "缺少 python3，无法生成接口层配置 / 渲染值" >&2; exit 1; }

CA_KEY="${PRIV_DIR}/gateway-ca.key.pem"
CA_CRT="${PUB_DIR}/gateway-ca.crt.pem"
AGENT_CA_KEY="${PRIV_DIR}/agent-ca.key.pem"
AGENT_CA_CRT="${PUB_DIR}/agent-ca.crt.pem"
AGENT_CA_CSR="${PUB_DIR}/agent-ca.csr.pem"
TLS_KEY="${PRIV_DIR}/admin-tls.key.pem"
TLS_CRT="${PUB_DIR}/admin-tls.crt.pem"
CRT_DAYS="${CERT_DAYS:-397}"
CA_DAYS="${CA_DAYS:-3650}"

# 对外基址：变量优先 → 已有现场态 pub 文件 → 兜底 https://127.0.0.1:<GATEWAY_HOST_PORT>。
PUBLIC_BASE_URL_VALUE="${GATEWAY_PUBLIC_BASE_URL:-}"
if [ -z "${PUBLIC_BASE_URL_VALUE}" ] && [ -f "${PUB_FILE}" ]; then
  PUBLIC_BASE_URL_VALUE="$(python3 - "${PUB_FILE}" <<'PY'
import re
import sys

text = open(sys.argv[1], encoding="utf-8").read()
match = re.search(r'(?m)^\s*public_base_url\s*=\s*"([^"]+)"', text)
print(match.group(1) if match else "")
PY
)"
fi
if [ -z "${PUBLIC_BASE_URL_VALUE}" ]; then
  PUBLIC_BASE_URL_VALUE="https://127.0.0.1:${GATEWAY_HOST_PORT:-19544}"
fi
case "${PUBLIC_BASE_URL_VALUE}" in
  https://*) ;;
  *) echo "错误：GATEWAY_PUBLIC_BASE_URL 必须是 https:// 地址：${PUBLIC_BASE_URL_VALUE}" >&2; exit 1 ;;
esac

HOST="$(python3 - "${PUBLIC_BASE_URL_VALUE}" <<'PY'
import sys
import urllib.parse

try:
    parsed = urllib.parse.urlparse(sys.argv[1])
    host = parsed.hostname or ""
except ValueError:
    host = ""
print(host)
PY
)"
[ -n "${HOST}" ] || { echo "错误：无法从 ${PUBLIC_BASE_URL_VALUE} 解析主机名" >&2; exit 1; }

SAN_EXTRA=""
case "${HOST}" in
  localhost | 127.0.0.1 | ::1) ;;
  *[!0-9.]*) SAN_EXTRA=",DNS:${HOST}" ;;
  *) SAN_EXTRA=",IP:${HOST}" ;;
esac

# 自签 CA：CSR + `x509 -req -signkey -extfile`（不用 `req -x509 -addext`：
# OpenSSL 1.1.1 会从默认配置再塞一份 basicConstraints，重复扩展导致 `openssl verify`
# 报 `unable to get local issuer certificate`）。
make_self_signed_ca() { # key out subject days
  local key="$1" crt="$2" subject="$3" days="$4"
  local ext="${key}.ext.tmp" csr="${key}.csr.tmp"
  cat >"$ext" <<EOF
basicConstraints=critical,CA:TRUE,pathlen:0
keyUsage=critical,keyCertSign,cRLSign
subjectKeyIdentifier=hash
EOF
  openssl req -new -key "$key" -out "$csr" -subj "$subject" >/dev/null 2>&1
  openssl x509 -req -in "$csr" -signkey "$key" -sha384 \
    -days "$days" -extfile "$ext" -out "$crt" >/dev/null 2>&1
  rm -f "$csr" "$ext"
}

# ① 网关 CA（agent 信任锚）：只建一次，绝不重生成。
if [ -f "${CA_KEY}" ] && [ -f "${CA_CRT}" ]; then
  echo "  note: 复用已有网关 CA：${CA_CRT}"
elif [ -f "${CA_KEY}" ] || [ -f "${CA_CRT}" ]; then
  echo "错误：${IDENTITY_DIR} 的网关 CA 材料不完整（key/cert 需成对）；请人工确认后移除再重建" >&2
  exit 1
else
  openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-384 -out "${CA_KEY}" >/dev/null 2>&1
  make_self_signed_ca "${CA_KEY}" "${CA_CRT}" "/CN=Wist Gateway CA" "${CA_DAYS}"
  chmod 0600 "${CA_KEY}"
  chmod 0644 "${CA_CRT}"
  echo "  note: 已生成网关 CA：${CA_CRT}"
fi

# ② agent CA（签 agent 客户端证书；与网关 CA 分开两把）：只建一次，绝不重生成。
if [ -f "${AGENT_CA_KEY}" ] && [ -f "${AGENT_CA_CRT}" ]; then
  echo "  note: 复用已有 agent CA：${AGENT_CA_CRT}"
elif [ -f "${AGENT_CA_KEY}" ] || [ -f "${AGENT_CA_CRT}" ]; then
  echo "错误：${IDENTITY_DIR} 的 agent CA 材料不完整（key/cert 需成对）；请人工确认后移除再重建" >&2
  exit 1
else
  openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-384 -out "${AGENT_CA_KEY}" >/dev/null 2>&1
  make_self_signed_ca "${AGENT_CA_KEY}" "${AGENT_CA_CRT}" "/CN=Wist Agent CA" "${CA_DAYS}"
  chmod 0600 "${AGENT_CA_KEY}"
  chmod 0644 "${AGENT_CA_CRT}"
  echo "  note: 已生成 agent CA：${AGENT_CA_CRT}"
fi

# ③ agent CA CSR：gwlinkd 拿它向中心 CA-G 签中间 CA（agent-ca.center.pem），
#    形成 `中心 CA-G → 网关 agent CA → agent leaf` 链。
#    签名摘要必须与密钥曲线匹配：P-384 密钥用 `-sha384` 签 CSR。中心按 CSR 的
#    **签名算法 OID** 推断公钥曲线（rcgen 0.13/0.14）；P-384 密钥用默认 SHA-256 签的
#    CSR 会被签成 `prime256v1` OID + P-384 公钥的不可用中间证书（灯塔 mTLS UnknownCA）。
#    已有的坏 CSR（曲线与摘要不匹配）在这里自动重建（同 key / 同 subject）。
agent_ca_csr_ok() {
  local text
  text="$(openssl req -in "$1" -noout -text 2>/dev/null)" || return 1
  if printf '%s\n' "${text}" | grep -qE 'Public-Key: \(384 bit\)|P-384|secp384r1' &&
    ! printf '%s\n' "${text}" | grep -q 'SHA384'; then
    return 1
  fi
  if printf '%s\n' "${text}" | grep -qE 'Public-Key: \(256 bit\)|P-256|prime256v1' &&
    ! printf '%s\n' "${text}" | grep -q 'SHA256'; then
    return 1
  fi
  return 0
}
csr_needs_regen=0
if [ ! -f "${AGENT_CA_CSR}" ] || ! agent_ca_csr_ok "${AGENT_CA_CSR}"; then
  csr_needs_regen=1
fi
if [ -f "${AGENT_CA_KEY}" ] && [ -f "${AGENT_CA_CRT}" ] && [ "${csr_needs_regen}" = 1 ]; then
  agent_subject="$(openssl x509 -in "${AGENT_CA_CRT}" -noout -subject -nameopt RFC2253 2>/dev/null | sed 's/^subject=//')"
  [ -n "${agent_subject}" ] || agent_subject="CN=Wist Agent CA"
  if openssl req -new -sha384 -key "${AGENT_CA_KEY}" -subj "/${agent_subject}" -out "${AGENT_CA_CSR}" >/dev/null 2>&1; then
    chmod 0644 "${AGENT_CA_CSR}"
    echo "  note: 已生成 agent CA CSR：${AGENT_CA_CSR}"
  else
    rm -f "${AGENT_CA_CSR}"
    echo "  note: 生成 agent CA CSR 失败，跳过（leaf 暂不带中心中间链）" >&2
  fi
fi

# ④ 网关控制面叶证书（网关 CA 签；缺 / 与当前 CA 不对应 / SAN 不含主机名 → 重签）。
leaf_ok=0
if [ -f "${TLS_CRT}" ] && [ -f "${TLS_KEY}" ] &&
  openssl verify -CAfile "${CA_CRT}" "${TLS_CRT}" >/dev/null 2>&1; then
  case "${HOST}" in
    *[!0-9.:]*)
      if wist_san_covers_domain "${TLS_CRT}" "${HOST}"; then leaf_ok=1; fi
      ;;
    *)
      san_ips="$(wist_san_ips "${TLS_CRT}" 2>/dev/null || true)"
      while IFS= read -r san_ip; do
        if [ "${san_ip}" = "${HOST}" ]; then leaf_ok=1; fi
      done <<<"${san_ips}"
      ;;
  esac
fi
if [ "${leaf_ok}" != "1" ]; then
  if [ ! -f "${TLS_KEY}" ]; then
    openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-384 -out "${TLS_KEY}" >/dev/null 2>&1
    chmod 0600 "${TLS_KEY}"
  fi
  ext="${PRIV_DIR}/.admin-tls.ext"
  csr="${PRIV_DIR}/.admin-tls.csr"
  cat >"${ext}" <<EOF
basicConstraints=critical,CA:FALSE
keyUsage=critical,digitalSignature
extendedKeyUsage=serverAuth
subjectAltName=DNS:localhost,IP:127.0.0.1${SAN_EXTRA}
EOF
  openssl req -new -key "${TLS_KEY}" -out "${csr}" -subj "/CN=${HOST}" >/dev/null 2>&1
  openssl x509 -req -in "${csr}" -CA "${CA_CRT}" -CAkey "${CA_KEY}" \
    -CAserial "${PRIV_DIR}/gateway-ca.crt.srl" -CAcreateserial \
    -out "${TLS_CRT}" -days "${CRT_DAYS}" -sha384 -extfile "${ext}" >/dev/null 2>&1
  rm -f "${csr}" "${ext}"
  chmod 0644 "${TLS_CRT}"
  echo "  note: 已签网关控制面叶证书：${TLS_CRT}（SAN: localhost,127.0.0.1${SAN_EXTRA}）"
fi

# ⑤ 接口层现场配置（对外基址 / 归属）：对外基址以本轮解析值为准（变量改了会同步），
#    归属（tenant_id / environment_id）按缺补齐，已有现场值保留。
"${SCRIPT_DIR}/init-gateway-pub.sh" "${PUB_DIR}" "${PUBLIC_BASE_URL_VALUE}"

# ⑥ 模板渲染值（不含 admin token：密钥走 .wist/sec-value.yml 的 ${SEC_ADMIN_TOKEN}）。
VM_URL="${GATEWAY_VICTORIA_METRICS_URL:-http://victoria-metrics:8428}"
python3 - "${VALUE_FILE}" "${VM_URL}" <<'PY'
import json
import os
import sys
import tempfile

path, vm_url = sys.argv[1], sys.argv[2].strip()
value = {
    "victoria_metrics_url": vm_url,
}
if os.path.exists(path):
    with open(path, encoding="utf-8") as handle:
        if json.load(handle) == value:
            print(f"  渲染值已是最新：{path}")
            sys.exit(0)
directory = os.path.dirname(os.path.abspath(path))
fd, tmp = tempfile.mkstemp(dir=directory, prefix=".value-", suffix=".json")
with os.fdopen(fd, "w", encoding="utf-8") as handle:
    json.dump(value, handle, ensure_ascii=False, indent=2)
    handle.write("\n")
os.chmod(tmp, 0o600)
os.replace(tmp, path)
print(f"  已写渲染值：{path}")
PY

echo "init-gateway 完成：${CONFIG_DIR}（锚 = ${CA_CRT}；agent CA = ${AGENT_CA_CRT}）"
