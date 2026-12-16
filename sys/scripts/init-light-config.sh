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
[ -n "${VANTAGE_ID}" ] || die "VANTAGE_ID 为空：先跑 \`gops sys localize\`（它生成栈根 .env），或看 \`values/<系统>/sys_value.yml\`"

mkdir -p "${CONFIG_DIR}"
tmp="$(mktemp "${CONFIG_DIR}/.value.XXXXXX")"
printf '{\n  "vantage_id": "%s",\n  "public_base_url": "%s"\n}\n' \
  "${VANTAGE_ID}" "${PUBLIC_BASE_URL}" >"${tmp}"
if [ -f "${VALUE_FILE}" ] && cmp -s "${tmp}" "${VALUE_FILE}"; then
  rm -f "${tmp}"
else
  mv "${tmp}" "${VALUE_FILE}"
fi
