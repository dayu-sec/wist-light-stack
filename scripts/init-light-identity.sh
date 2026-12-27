#!/usr/bin/env bash
# 备料灯塔 mTLS 身份（幂等）—— 由 `gx run localize` 在 `init-gateway.sh` / gwlinkd 现场态
# 之后、`init-light-config.sh` 之前调用。
#
# 产物（identity/light/，容器挂 /etc/wist-light-identity）：
#   server.crt.pem / server.key.pem   灯塔 mTLS 服务端叶（本栈网关 CA 签发；SAN 含 PUBLIC_BASE_URL 主机）
#   server-ca.pem                     本栈网关 CA 投影（上报中心；agentd 用它验灯塔服务端）
#   credential.json                   gwlinkd 节点身份投影（`identity/gwlinkd/credential.json`）
#   control-center.pem                中心信任锚投影（`identity/gwlinkd/control-center.pem`）
#   gateway-client-ca.pem             中心 CA-G 根（gwlinkd 落盘投影；缺失时用 credential 自动拉取）
#
# 统一接入链路：本栈的 gateway 节点身份由宿主侧 `wist-gwlinkd` 经 center 的
# `link-upstream` / `register` 建立（与 gateway-stack 同一套），这里只做「投影 + 本栈服务端叶」，
# 不另保存一份独立证书。兼容旧现场：gwlinkd 尚未就位时，沿用已有的 identity/light/credential.json。
set -euo pipefail

trap 'echo "$0 失败：第 ${LINENO} 行（退出码 $?）" >&2' ERR

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STACK_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

# shellcheck source=lib/env-defaults.sh
. "${SCRIPT_DIR}/lib/env-defaults.sh"
load_env_defaults "${STACK_ROOT}"
# shellcheck source=lib/tls-san.sh
. "${SCRIPT_DIR}/lib/tls-san.sh"

IDENTITY_DIR="${STACK_ROOT}/identity/light"
GWLINKD_DIR="${STACK_ROOT}/identity/gwlinkd"
GATEWAY_IDENTITY="${STACK_ROOT}/identity/gateway"
CA_CRT="${GATEWAY_IDENTITY}/public/gateway-ca.crt.pem"
CA_KEY="${GATEWAY_IDENTITY}/private/gateway-ca.key.pem"
SERIAL_FILE="${GATEWAY_IDENTITY}/private/gateway-ca.crt.srl"
TLS_CRT="${IDENTITY_DIR}/server.crt.pem"
TLS_KEY="${IDENTITY_DIR}/server.key.pem"
SERVER_CA="${IDENTITY_DIR}/server-ca.pem"
CLIENT_CA="${IDENTITY_DIR}/gateway-client-ca.pem"
CENTER_CA="${IDENTITY_DIR}/control-center.pem"
CRED_JSON="${IDENTITY_DIR}/credential.json"
CLIENT_CERT="${IDENTITY_DIR}/center-client.crt.pem"
CLIENT_KEY="${IDENTITY_DIR}/center-client.key.pem"
CERT_DAYS="${CERT_DAYS:-397}"

die() { echo "错误：$*" >&2; exit 1; }
note() { echo "  $*"; }

command -v openssl >/dev/null 2>&1 || die "需要 openssl"
command -v python3 >/dev/null 2>&1 || die "需要 python3"

mkdir -p "${IDENTITY_DIR}"

# ── ⓪ 投影 gwlinkd 身份/信任锚（与 gateway-stack 的 scripts/init-light.sh 同一口径）──
project_optional() { # src dst mode
  local src="$1" dst="$2" mode="$3"
  if [ -f "${src}" ] && [ -r "${src}" ] && grep -q . "${src}"; then
    if [ -f "${dst}" ] && cmp -s "${src}" "${dst}"; then
      chmod "${mode}" "${dst}" 2>/dev/null || true
    else
      cp -f "${src}" "${dst}"
      chmod "${mode}" "${dst}" 2>/dev/null || true
      note "已投影：${dst} <- ${src}"
    fi
    return 0
  fi
  return 1
}

if [ -f "${GWLINKD_DIR}/credential.json" ] && [ ! -r "${GWLINKD_DIR}/credential.json" ]; then
  note "note: ${GWLINKD_DIR}/credential.json 不可读（属主 root 0600）；需 gwlinkd 把它置为 identity_dir 属组可读（0640）后重新 localize"
else
  project_optional "${GWLINKD_DIR}/credential.json" "${CRED_JSON}" 0640 || true
fi
project_optional "${GWLINKD_DIR}/control-center.pem" "${CENTER_CA}" 0644 || true
project_optional "${GWLINKD_DIR}/gateway-client-ca.pem" "${CLIENT_CA}" 0644 || true

# ── ① 服务端叶 + server-ca 投影（需要本栈网关 CA）──────────────────────────
PUBLIC_BASE_URL="${PUBLIC_BASE_URL:-}"
PUBLIC_HOST=""
if [ -n "${PUBLIC_BASE_URL}" ]; then
  PUBLIC_HOST="$(python3 - "${PUBLIC_BASE_URL}" <<'PY'
import sys
from urllib.parse import urlparse

try:
    parsed = urlparse(sys.argv[1])
except ValueError:
    sys.exit(0)
print(parsed.hostname or "")
PY
)"
  [ -n "${PUBLIC_HOST}" ] || die "PUBLIC_BASE_URL 无法解析主机名：'${PUBLIC_BASE_URL}'"
fi

host_kind() {
  case "$1" in
    *[!0-9.]*)
      case "$1" in
        *:*) printf 'ip' ;;
        *) printf 'dns' ;;
      esac
      ;;
    *) printf 'ip' ;;
  esac
}

san_has_ip() { # $1=证书路径 $2=IP；0=含 1=不含 2=读不出
  local entries ip
  if ! entries="$(wist_san_ips "$1")"; then
    return 2
  fi
  while IFS= read -r ip; do
    [ -n "${ip}" ] || continue
    [ "${ip}" = "$2" ] && return 0
  done <<<"${entries}"
  return 1
}

if [ -f "${CA_CRT}" ] && [ -f "${CA_KEY}" ]; then
  leaf_ok=0
  if [ -f "${TLS_CRT}" ] && [ -f "${TLS_KEY}" ] &&
    openssl verify -CAfile "${CA_CRT}" "${TLS_CRT}" >/dev/null 2>&1; then
    ok=1
    san_rc=0
    wist_san_covers_domain "${TLS_CRT}" localhost || san_rc=$?
    [ "${san_rc}" = 0 ] || ok=0
    san_rc=0
    san_has_ip "${TLS_CRT}" 127.0.0.1 || san_rc=$?
    [ "${san_rc}" = 0 ] || ok=0
    if [ -n "${PUBLIC_HOST}" ] && [ "${PUBLIC_HOST}" != "localhost" ] &&
      [ "${PUBLIC_HOST}" != "127.0.0.1" ]; then
      case "$(host_kind "${PUBLIC_HOST}")" in
        dns)
          san_rc=0
          wist_san_covers_domain "${TLS_CRT}" "${PUBLIC_HOST}" || san_rc=$?
          ;;
        ip)
          san_rc=0
          san_has_ip "${TLS_CRT}" "${PUBLIC_HOST}" || san_rc=$?
          ;;
      esac
      [ "${san_rc}" = 0 ] || ok=0
    fi
    [ "${ok}" = 1 ] && leaf_ok=1
  fi

  if [ "${leaf_ok}" = 1 ]; then
    note "灯塔叶证书已由网关 CA 签发且 SAN 覆盖对外主机，跳过：${TLS_CRT}"
  else
    if [ -f "${TLS_CRT}" ]; then
      note "已有灯塔叶证书与网关 CA 不对应或缺 SAN 主机，重签"
    fi
    if [ ! -f "${TLS_KEY}" ]; then
      openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-384 -out "${TLS_KEY}" >/dev/null 2>&1
      note "已生成灯塔服务端私钥：${TLS_KEY}"
    fi
    san_list="DNS:localhost,IP:127.0.0.1,IP:::1"
    cn="localhost"
    if [ -n "${PUBLIC_HOST}" ] && [ "${PUBLIC_HOST}" != "localhost" ] &&
      [ "${PUBLIC_HOST}" != "127.0.0.1" ] && [ "${PUBLIC_HOST}" != "::1" ]; then
      case "$(host_kind "${PUBLIC_HOST}")" in
        dns) san_list="${san_list},DNS:${PUBLIC_HOST}" ;;
        ip) san_list="${san_list},IP:${PUBLIC_HOST}" ;;
      esac
      cn="${PUBLIC_HOST}"
    fi
    ext="$(mktemp "${IDENTITY_DIR}/.leaf.ext.XXXXXX")"
    csr="$(mktemp "${IDENTITY_DIR}/.leaf.csr.XXXXXX")"
    cat >"${ext}" <<EOF
basicConstraints=critical,CA:FALSE
keyUsage=critical,digitalSignature
extendedKeyUsage=serverAuth
subjectAltName=${san_list}
EOF
    openssl req -new -key "${TLS_KEY}" -out "${csr}" -subj "/CN=${cn}" >/dev/null 2>&1
    openssl x509 -req -in "${csr}" -CA "${CA_CRT}" -CAkey "${CA_KEY}" \
      -CAserial "${SERIAL_FILE}" -CAcreateserial \
      -out "${TLS_CRT}" -days "${CERT_DAYS}" -sha384 -extfile "${ext}" >/dev/null 2>&1
    rm -f "${csr}" "${ext}"
    note "已用本栈网关 CA 签发灯塔叶证书：${TLS_CRT}（SAN: ${san_list}）"
  fi
  chmod 0644 "${TLS_CRT}"
  chmod 0600 "${TLS_KEY}"

  if [ -f "${SERVER_CA}" ] && cmp -s "${CA_CRT}" "${SERVER_CA}"; then
    :
  else
    cp -f "${CA_CRT}" "${SERVER_CA}"
    note "已投影网关 CA → ${SERVER_CA}"
  fi
  chmod 0644 "${SERVER_CA}"
else
  note "note: 网关 CA 尚未就绪（先跑 scripts/init-gateway.sh）；跳过灯塔服务端叶与 server-ca 投影"
fi

# ── ② 中心 CA-G 根：gwlinkd 落盘优先；缺失时用 link 身份自动拉取 ─────────────
site_state_value() { # $1=<identity/gwlinkd/.env 的键>
  local key="$1" file="${GWLINKD_DIR}/.env"
  [ -f "${file}" ] || return 0
  awk -F= -v k="${key}" '
    /^[[:space:]]*#/ || !/=/ { next }
    $1 == k {
      v = substr($0, index($0, "=") + 1)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", v)
      gsub(/^["\047]|["\047]$/, "", v)
      print v
      exit
    }
  ' "${file}"
}

CENTER_ENDPOINT="$(site_state_value GWLINKD_CENTER_ENDPOINT)"
[ -n "${CENTER_ENDPOINT}" ] || CENTER_ENDPOINT="${LIGHT_CENTER_ENDPOINT:-}"

if [ -s "${CLIENT_CA}" ]; then
  note "复用已有中心 CA-G 根：${CLIENT_CA}"
elif [ -z "${CENTER_ENDPOINT}" ]; then
  note "note: 尚无中心地址（gwlinkd 未接入 / LIGHT_CENTER_ENDPOINT 为空）；跳过自动获取中心 CA-G 根"
elif [ ! -f "${CRED_JSON}" ] && { [ ! -f "${CLIENT_CERT}" ] || [ ! -f "${CLIENT_KEY}" ]; }; then
  note "note: 尚无 gateway 节点身份（identity/gwlinkd/credential.json 或 identity/light/center-client.*）；跳过自动获取中心 CA-G 根"
else
  fetch_out=""
  if fetch_out="$(python3 - "${CENTER_ENDPOINT}" "${CLIENT_CA}" "${CENTER_CA}" \
    "${CRED_JSON}" "${CLIENT_CERT}" "${CLIENT_KEY}" 2>&1 <<'PY'
import json
import os
import ssl
import sys
import tempfile
import urllib.error
import urllib.request

endpoint, out_path, ca_file, cred_json, client_cert, client_key = sys.argv[1:7]
url = endpoint.rstrip("/") + "/api/v1/gateway/agent-ca/root"


def load_identity():
    if os.path.isfile(cred_json):
        try:
            with open(cred_json, encoding="utf-8") as handle:
                doc = json.load(handle)
            return doc["bundle"]["certificate"], doc["private_key_pem"]
        except (OSError, ValueError, KeyError) as err:
            raise SystemExit(f"parse credential.json failed: {err}")
    if os.path.isfile(client_cert) and os.path.isfile(client_key):
        try:
            with open(client_cert, encoding="utf-8") as handle:
                cert = handle.read()
            with open(client_key, encoding="utf-8") as handle:
                key = handle.read()
            return cert, key
        except OSError as err:
            raise SystemExit(f"read center client files failed: {err}")
    raise SystemExit("no gateway identity")


cert_pem, key_pem = load_identity()

ctx = ssl.create_default_context()
if os.path.isfile(ca_file):
    try:
        ctx.load_verify_locations(cafile=ca_file)
    except (OSError, ssl.SSLError) as err:
        raise SystemExit(f"load control-center CA failed: {err}")

with tempfile.TemporaryDirectory() as tmp:
    cert_path = os.path.join(tmp, "client.crt.pem")
    key_path = os.path.join(tmp, "client.key.pem")
    fd = os.open(cert_path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as handle:
        handle.write(cert_pem)
    fd = os.open(key_path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as handle:
        handle.write(key_pem)
    try:
        ctx.load_cert_chain(cert_path, key_path)
    except (OSError, ssl.SSLError) as err:
        raise SystemExit(f"load client identity failed: {err}")
    try:
        request = urllib.request.Request(
            url, headers={"accept": "application/json"}, method="GET"
        )
        with urllib.request.urlopen(request, context=ctx, timeout=10) as response:
            payload = json.load(response)
    except urllib.error.HTTPError as err:
        raise SystemExit(f"HTTP {err.code}: {err.read().decode('utf-8', 'replace')[:200]}")
    except (urllib.error.URLError, OSError, ValueError) as err:
        raise SystemExit(str(err))

pem = str(payload.get("certificate_pem") or "").strip()
if "-----BEGIN CERTIFICATE-----" not in pem or "-----END CERTIFICATE-----" not in pem:
    raise SystemExit("response has no certificate_pem")
pem += "\n"

existing = ""
if os.path.isfile(out_path):
    try:
        with open(out_path, encoding="utf-8") as handle:
            existing = handle.read().strip()
    except OSError:
        existing = ""
if existing:
    print("different" if existing != pem.strip() else "unchanged")
    raise SystemExit(0)

directory = os.path.dirname(os.path.abspath(out_path))
os.makedirs(directory, exist_ok=True)
fd, tmp_out = tempfile.mkstemp(dir=directory, prefix=".gateway-client-ca-", suffix=".pem")
with os.fdopen(fd, "w", encoding="utf-8") as handle:
    handle.write(pem)
os.chmod(tmp_out, 0o644)
os.replace(tmp_out, out_path)
print("fetched")
PY
  )"; then
    case "${fetch_out}" in
      fetched) note "已从中心获取 CA-G 根并写入：${CLIENT_CA}" ;;
      unchanged) note "中心 CA-G 根已最新：${CLIENT_CA}" ;;
      different) note "warn: 已有 ${CLIENT_CA} 与中心 CA-G 根不同，保留现场文件（轮换请人工替换）" ;;
      *) note "warn: 获取中心 CA-G 根失败（保留现状）：${fetch_out}" ;;
    esac
  else
    note "warn: 获取中心 CA-G 根失败（保留现状）：$(printf '%s' "${fetch_out}" | tr '\n' ' ' | cut -c1-240)"
  fi
fi

echo "init-light-identity 完成：${IDENTITY_DIR}"
