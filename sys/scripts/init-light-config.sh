#!/usr/bin/env bash
# 备料 wist-light-ctrl 配置的渲染值（gx.tpl 的输入）—— 由 `gx run localize` 调用。
#
# 用法：sys/scripts/init-light-config.sh
# 产出（幂等；内容不变就不碰 mtime）：configs/ctrl/wist-light-ctrl.value.json
#
# 值从栈根 `.env`（gops sys localize 生成，现场覆盖来自 values/）读；
# 显式环境变量优先（gops 会把合并值注入流程环境）。
set -euo pipefail

trap 'echo "$0 失败：第 ${LINENO} 行（退出码 $?）" >&2' ERR

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STACK_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"

# shellcheck source=lib/env-defaults.sh
. "${SCRIPT_DIR}/lib/env-defaults.sh"
load_env_defaults "${STACK_ROOT}"

CONFIG_DIR="${STACK_ROOT}/configs/ctrl"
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
VANTAGE_KIND="$(text_like VANTAGE_KIND "${VANTAGE_KIND:-internet}")"
LIGHTHOUSE_ID="$(text_like LIGHTHOUSE_ID "${LIGHTHOUSE_ID:-}")"
PUBLIC_BASE_URL="$(text_like PUBLIC_BASE_URL "${PUBLIC_BASE_URL:-}")"
PG_USER="$(text_like WIST_LIGHT_PG_USER "${WIST_LIGHT_PG_USER:-}")"
PG_DB="$(text_like WIST_LIGHT_PG_DB "${WIST_LIGHT_PG_DB:-}")"
TENANT_ID="$(text_like LIGHT_TENANT_ID "${LIGHT_TENANT_ID:-tenant-dev}")"
CENTER_ENDPOINT="$(text_like LIGHT_CENTER_ENDPOINT "${LIGHT_CENTER_ENDPOINT:-}")"
CENTER_PUBLIC_ENDPOINT="$(text_like LIGHTHOUSE_PUBLIC_ENDPOINT "${LIGHTHOUSE_PUBLIC_ENDPOINT:-}")"
CENTER_POLL_INTERVAL="${LIGHT_POLL_INTERVAL_SECONDS:-2}"
CENTER_REGISTER_ON_START="${LIGHT_REGISTER_ON_START:-true}"

[ -n "${VANTAGE_ID}" ] || die "VANTAGE_ID 为空：先跑 \`gops sys localize\`（它生成栈根 .env），或看 \`values/<系统>/sys_value.yml\`"
[ -n "${PG_USER}" ] || die "WIST_LIGHT_PG_USER 为空：先跑 \`gops sys localize\`"
[ -n "${PG_DB}" ] || die "WIST_LIGHT_PG_DB 为空：先跑 \`gops sys localize\`"

case "${VANTAGE_KIND}" in
  internet | internal) ;;
  *) die "VANTAGE_KIND 只支持 internet | internal：'${VANTAGE_KIND}'" ;;
esac
case "${CENTER_POLL_INTERVAL}" in
  '' | *[!0-9]*) die "LIGHT_POLL_INTERVAL_SECONDS 必须是正整数：'${CENTER_POLL_INTERVAL}'" ;;
esac
if [ "${CENTER_POLL_INTERVAL}" -lt 1 ] || [ "${CENTER_POLL_INTERVAL}" -gt 60 ]; then
  die "LIGHT_POLL_INTERVAL_SECONDS 必须在 1..=60：'${CENTER_POLL_INTERVAL}'"
fi
case "${CENTER_REGISTER_ON_START}" in
  true | false) ;;
  *) die "LIGHT_REGISTER_ON_START 只支持 true | false：'${CENTER_REGISTER_ON_START}'" ;;
esac

bool_json() { if [ "$1" = "true" ]; then printf 'true'; else printf 'false'; fi; }

# 身份材料齐备才渲染 [identity]；缺任一件就走无 mTLS 灰度（认领 API 全部拒绝，探活照常）。
#
# 两种 agent 信任模式：
#   - A 方案（推荐，共享灯塔）：identity/light/gateway-client-ca.pem = 中心 CA-G 根证书；
#     客户端出示 `leaf → 网关 agent CA（中心 CA-G 签发）→ CA-G 根` 链，租户由中间 CA 的
#     `wist://gateway/<id>` SAN 决定（不再用证书里的 tenant 串）。
#   - 旧租户 CA 模式（兼容）：identity/light/tenant-agent-ca.pem + LIGHT_TENANT_ID。
IDENTITY_ENABLED=false
IDENTITY_CENTER_ROOT=false
if [ -f "${IDENTITY_DIR}/server.crt.pem" ] &&
  [ -f "${IDENTITY_DIR}/server.key.pem" ] &&
  [ -f "${IDENTITY_DIR}/gateway-client-ca.pem" ]; then
  IDENTITY_ENABLED=true
  IDENTITY_CENTER_ROOT=true
elif [ -f "${IDENTITY_DIR}/server.crt.pem" ] &&
  [ -f "${IDENTITY_DIR}/server.key.pem" ] &&
  [ -f "${IDENTITY_DIR}/tenant-agent-ca.pem" ]; then
  IDENTITY_ENABLED=true
else
  echo "  note: ${IDENTITY_DIR} 未备齐 agent mTLS 材料，不渲染 [identity]（agent 认领会被拒绝）" >&2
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

# 对外报到地址：显式 LIGHTHOUSE_PUBLIC_ENDPOINT 优先，否则回落 PUBLIC_BASE_URL。
if [ -z "${CENTER_PUBLIC_ENDPOINT}" ] && [ -n "${PUBLIC_BASE_URL}" ]; then
  CENTER_PUBLIC_ENDPOINT="${PUBLIC_BASE_URL}"
fi

LIGHTHOUSE_ID_SET=false
[ -n "${LIGHTHOUSE_ID}" ] && LIGHTHOUSE_ID_SET=true

mkdir -p "${CONFIG_DIR}"
tmp="$(mktemp "${CONFIG_DIR}/.value.XXXXXX")"
printf '{\n  "vantage_id": "%s",\n  "vantage_kind": "%s",\n  "lighthouse_id": "%s",\n  "lighthouse_id_set": %s,\n  "public_base_url": "%s",\n  "pg_user": "%s",\n  "pg_db": "%s",\n  "identity_enabled": %s,\n  "identity_center_root": %s,\n  "tenant_id": "%s",\n  "center_enabled": %s,\n  "center_endpoint": "%s",\n  "center_use_credential_json": %s,\n  "center_ca_file": %s,\n  "center_poll_interval_seconds": %s,\n  "center_register_on_start": %s,\n  "center_public_endpoint": "%s",\n  "center_public_ca_set": %s\n}\n' \
  "${VANTAGE_ID}" "${VANTAGE_KIND}" "${LIGHTHOUSE_ID}" "$(bool_json "${LIGHTHOUSE_ID_SET}")" \
  "${PUBLIC_BASE_URL}" "${PG_USER}" "${PG_DB}" \
  "$(bool_json "${IDENTITY_ENABLED}")" "$(bool_json "${IDENTITY_CENTER_ROOT}")" "${TENANT_ID}" \
  "$(bool_json "${CENTER_ENABLED}")" "${CENTER_ENDPOINT}" \
  "$(bool_json "${CENTER_USE_CREDENTIAL_JSON}")" "$(bool_json "${CENTER_CA_FILE}")" \
  "${CENTER_POLL_INTERVAL}" "$(bool_json "${CENTER_REGISTER_ON_START}")" \
  "${CENTER_PUBLIC_ENDPOINT}" "$(bool_json "${CENTER_PUBLIC_CA_SET}")" >"${tmp}"
if [ -f "${VALUE_FILE}" ] && cmp -s "${tmp}" "${VALUE_FILE}"; then
  rm -f "${tmp}"
else
  mv "${tmp}" "${VALUE_FILE}"
fi
