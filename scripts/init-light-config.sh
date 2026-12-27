#!/usr/bin/env bash
# 备料 wist-light-ctrl 配置的渲染值（gx.tpl 的输入）—— 由 `gx run localize` 调用。
#
# 用法：scripts/init-light-config.sh
# 产出（幂等；内容不变就不碰 mtime）：configs/light/wist-light-ctrl.value.json
#
# 值从栈根 `.env`（gops sys localize 生成，现场覆盖来自 values/）读；
# 显式环境变量优先（gops 会把合并值注入流程环境）。
set -euo pipefail

trap 'echo "$0 失败：第 ${LINENO} 行（退出码 $?）" >&2' ERR

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STACK_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

# shellcheck source=lib/env-defaults.sh
. "${SCRIPT_DIR}/lib/env-defaults.sh"
load_env_defaults "${STACK_ROOT}"

CONFIG_DIR="${STACK_ROOT}/configs/light"
VALUE_FILE="${CONFIG_DIR}/wist-light-ctrl.value.json"
IDENTITY_DIR="${STACK_ROOT}/identity/light"

die() { echo "错误：$*" >&2; exit 1; }

text_like() {
  local key="$1" value="$2"
  case "${value}" in
    *'"'* | *\\*) die "${key} 含引号或反斜杠，无法安全写进渲染值：'${value}'" ;;
    *$'\n'*) die "${key} 含换行" ;;
  esac
  printf '%s' "${value}"
}

VANTAGE_ID="$(text_like VANTAGE_ID "${VANTAGE_ID:-}")"
LIGHTHOUSE_ID="$(text_like LIGHTHOUSE_ID "${LIGHTHOUSE_ID:-}")"

# 灯塔侧网段（可选）：现场 `LIGHT_NETWORK_CIDR` 优先；否则从**宿主**默认路由网卡取 IPv4 CIDR 初值。
# 不能在容器内自动猜（容器看到的往往是 docker bridge）。取不到就留空（不渲染 [vantage].network）。
normalize_cidr() {
  local raw="$1"
  if command -v python3 >/dev/null 2>&1; then
    python3 - "${raw}" <<'PY'
import ipaddress, sys
try:
    print(ipaddress.ip_interface(sys.argv[1]).network)
except Exception:
    sys.exit(1)
PY
  else
    case "${raw}" in
      */*) printf '%s' "${raw}" ;;
      *) return 1 ;;
    esac
  fi
}
resolve_network_cidr() {
  local raw="${LIGHT_NETWORK_CIDR:-}" iface=""
  if [ -z "${raw}" ]; then
    iface="$(ip -4 route show default 2>/dev/null | awk '{for (i = 1; i <= NF; i++) if ($i == "dev") { print $(i + 1); exit }}' || true)"
    if [ -n "${iface}" ]; then
      raw="$(ip -4 addr show dev "${iface}" 2>/dev/null | awk '{for (i = 1; i <= NF; i++) if ($i == "inet") { print $(i + 1); exit }}' || true)"
    fi
  fi
  [ -n "${raw}" ] || return 0
  normalize_cidr "${raw}"
}
REQUESTED_NETWORK_CIDR="${LIGHT_NETWORK_CIDR:-}"
if ! LIGHT_NETWORK_CIDR="$(resolve_network_cidr)"; then
  die "LIGHT_NETWORK_CIDR 不是合法 CIDR：'${REQUESTED_NETWORK_CIDR:-（宿主默认路由自动探测）}'"
fi
LIGHT_NETWORK_CIDR="$(text_like LIGHT_NETWORK_CIDR "${LIGHT_NETWORK_CIDR}")"
PUBLIC_BASE_URL="$(text_like PUBLIC_BASE_URL "${PUBLIC_BASE_URL:-}")"
PG_USER="$(text_like WIST_LIGHT_PG_USER "${WIST_LIGHT_PG_USER:-}")"
PG_DB="$(text_like WIST_LIGHT_PG_DB "${WIST_LIGHT_PG_DB:-}")"

# 中心地址：与 gateway-stack 同一口径 —— 优先取 gwlinkd 现场态（链接上级页 / `.env`），
# `LIGHT_CENTER_ENDPOINT` 仅作向后兼容的兜底。
GWLINKD_DIR="${STACK_ROOT}/identity/gwlinkd"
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
CENTER_ENDPOINT_RAW="$(site_state_value GWLINKD_CENTER_ENDPOINT)"
[ -n "${CENTER_ENDPOINT_RAW}" ] || CENTER_ENDPOINT_RAW="${LIGHT_CENTER_ENDPOINT:-}"
CENTER_ENDPOINT="$(text_like LIGHT_CENTER_ENDPOINT "${CENTER_ENDPOINT_RAW}")"

[ -n "${VANTAGE_ID}" ] || die "VANTAGE_ID 为空：先跑 \`gops sys localize\`（它生成栈根 .env），或看 \`values/<系统>/sys_value.yml\`"
[ -n "${PG_USER}" ] || die "WIST_LIGHT_PG_USER 为空：先跑 \`gops sys localize\`"
[ -n "${PG_DB}" ] || die "WIST_LIGHT_PG_DB 为空：先跑 \`gops sys localize\`"

bool_json() { if [ "$1" = "true" ]; then printf 'true'; else printf 'false'; fi; }

# 身份材料齐备才渲染 [identity]；缺件走无 mTLS 灰度（认领 API 全部拒绝，探活照常）。
#
# 共享灯塔只用 A 方案（中心 CA-G 根）：identity/light/gateway-client-ca.pem = 中心 CA-G 根证书；
# 客户端出示 `leaf → 网关 agent CA（中心 CA-G 签发）→ CA-G 根` 链，租户/网关由中间 CA 的
# `wist://gateway/<id>` SAN 决定。
IDENTITY_ENABLED=false
if [ -f "${IDENTITY_DIR}/server.crt.pem" ] &&
  [ -f "${IDENTITY_DIR}/server.key.pem" ] &&
  [ -f "${IDENTITY_DIR}/gateway-client-ca.pem" ]; then
  IDENTITY_ENABLED=true
else
  echo "  note: ${IDENTITY_DIR} 未备齐 A 方案 mTLS 材料（server.crt/key.pem + gateway-client-ca.pem），不渲染 [identity]（agent 认领会被拒绝）" >&2
fi

# 中心拉取：需要中心地址 + gateway 节点身份（credential.json 或 center-client cert/key）。
CENTER_ENABLED=false
CENTER_USE_CREDENTIAL_JSON=false
CENTER_HAS_IDENTITY=false
if [ -f "${IDENTITY_DIR}/credential.json" ]; then
  CENTER_USE_CREDENTIAL_JSON=true
  CENTER_HAS_IDENTITY=true
elif [ -f "${IDENTITY_DIR}/center-client.crt.pem" ] &&
  [ -f "${IDENTITY_DIR}/center-client.key.pem" ]; then
  CENTER_HAS_IDENTITY=true
fi
if [ -n "${CENTER_ENDPOINT}" ] && [ "${CENTER_HAS_IDENTITY}" = "true" ]; then
  CENTER_ENABLED=true
elif [ -n "${CENTER_ENDPOINT}" ]; then
  echo "  note: LIGHT_CENTER_ENDPOINT 已设，但 ${IDENTITY_DIR} 缺少 gateway 节点身份（credential.json 或 center-client.*）；不渲染 [center]" >&2
else
  echo "  note: LIGHT_CENTER_ENDPOINT 为空；不渲染 [center]（灯塔不会向中心拉许可）" >&2
fi

CENTER_CA_FILE=false
[ -f "${IDENTITY_DIR}/control-center.pem" ] && CENTER_CA_FILE=true
CENTER_PUBLIC_CA_SET=false
[ -f "${IDENTITY_DIR}/server-ca.pem" ] && CENTER_PUBLIC_CA_SET=true

LIGHTHOUSE_ID_SET=false
[ -n "${LIGHTHOUSE_ID}" ] && LIGHTHOUSE_ID_SET=true
LIGHT_NETWORK_SET=false
[ -n "${LIGHT_NETWORK_CIDR}" ] && LIGHT_NETWORK_SET=true

mkdir -p "${CONFIG_DIR}"
tmp="$(mktemp "${CONFIG_DIR}/.value.XXXXXX")"
printf '{\n  "vantage_id": "%s",\n  "lighthouse_id": "%s",\n  "lighthouse_id_set": %s,\n  "light_network": "%s",\n  "light_network_set": %s,\n  "public_base_url": "%s",\n  "pg_user": "%s",\n  "pg_db": "%s",\n  "identity_enabled": %s,\n  "center_enabled": %s,\n  "center_endpoint": "%s",\n  "center_use_credential_json": %s,\n  "center_ca_file": %s,\n  "center_public_ca_set": %s\n}\n' \
  "${VANTAGE_ID}" "${LIGHTHOUSE_ID}" "$(bool_json "${LIGHTHOUSE_ID_SET}")" \
  "${LIGHT_NETWORK_CIDR}" "$(bool_json "${LIGHT_NETWORK_SET}")" \
  "${PUBLIC_BASE_URL}" "${PG_USER}" "${PG_DB}" \
  "$(bool_json "${IDENTITY_ENABLED}")" \
  "$(bool_json "${CENTER_ENABLED}")" "${CENTER_ENDPOINT}" \
  "$(bool_json "${CENTER_USE_CREDENTIAL_JSON}")" "$(bool_json "${CENTER_CA_FILE}")" \
  "$(bool_json "${CENTER_PUBLIC_CA_SET}")" >"${tmp}"
if [ -f "${VALUE_FILE}" ] && cmp -s "${tmp}" "${VALUE_FILE}"; then
  rm -f "${tmp}"
else
  mv "${tmp}" "${VALUE_FILE}"
fi
