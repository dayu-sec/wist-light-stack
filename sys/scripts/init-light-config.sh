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
PUBLIC_BASE_URL="$(text_like PUBLIC_BASE_URL "${PUBLIC_BASE_URL:-}")"
PG_USER="$(text_like WIST_LIGHT_PG_USER "${WIST_LIGHT_PG_USER:-}")"
PG_DB="$(text_like WIST_LIGHT_PG_DB "${WIST_LIGHT_PG_DB:-}")"
CENTER_SERVICE="$(text_like LIGHT_CENTER_SERVICE "${LIGHT_CENTER_SERVICE:-wist-center}")"
TENANT_ID="$(text_like LIGHT_TENANT_ID "${LIGHT_TENANT_ID:-tenant-dev}")"
CENTER_SCOPES="$(text_like LIGHT_CENTER_SCOPES "${LIGHT_CENTER_SCOPES:-probe:write}")"
[ -n "${VANTAGE_ID}" ] || die "VANTAGE_ID 为空：先跑 \`gops sys localize\`（它生成栈根 .env），或看 \`values/<系统>/sys_value.yml\`"
[ -n "${PG_USER}" ] || die "WIST_LIGHT_PG_USER 为空：先跑 \`gops sys localize\`"
[ -n "${PG_DB}" ] || die "WIST_LIGHT_PG_DB 为空：先跑 \`gops sys localize\`"

# 身份材料齐备才渲染 [identity]；缺任一件就走无 mTLS 灰度（业务 API 全部拒绝，探活照常）。
IDENTITY_ENABLED=false
if [ -f "${IDENTITY_DIR}/server.crt.pem" ] &&
  [ -f "${IDENTITY_DIR}/server.key.pem" ] &&
  [ -f "${IDENTITY_DIR}/center-ca.pem" ] &&
  [ -f "${IDENTITY_DIR}/tenant-agent-ca.pem" ]; then
  IDENTITY_ENABLED=true
else
  echo "  note: ${IDENTITY_DIR} 未备齐 mTLS 材料，不渲染 [identity]（API 将拒绝所有请求）" >&2
fi

mkdir -p "${CONFIG_DIR}"
tmp="$(mktemp "${CONFIG_DIR}/.value.XXXXXX")"
printf '{\n  "vantage_id": "%s",\n  "public_base_url": "%s",\n  "pg_user": "%s",\n  "pg_db": "%s",\n  "identity_enabled": %s,\n  "center_service": "%s",\n  "tenant_id": "%s",\n  "center_scopes": "%s"\n}\n' \
  "${VANTAGE_ID}" "${PUBLIC_BASE_URL}" "${PG_USER}" "${PG_DB}" \
  "${IDENTITY_ENABLED}" "${CENTER_SERVICE}" "${TENANT_ID}" "${CENTER_SCOPES}" >"${tmp}"
if [ -f "${VALUE_FILE}" ] && cmp -s "${tmp}" "${VALUE_FILE}"; then
  rm -f "${tmp}"
else
  mv "${tmp}" "${VALUE_FILE}"
fi
