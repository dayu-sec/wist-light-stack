#!/usr/bin/env bash
# 栈根运行态备料（幂等）—— 由 `gx run localize` 在渲染完 configs/ 之后调用；
# 也可以人工单跑（它自己读栈根 `.env`，显式环境变量优先）。
#
# 只做“不能渲染、只能备料”的东西：目录 / 密钥文件。
# configs/ 是 `sys/configs/*.tpl` 的渲染产物，由 `gx run localize` 的 gx.tpl 生成。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STACK_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

note() { echo "  $*"; }

# shellcheck source=lib/env-defaults.sh
. "${SCRIPT_DIR}/lib/env-defaults.sh"
load_env_defaults "${STACK_ROOT}"

CONTAINER_GID="${CONTAINER_GID:-10001}"

align_ro_perms() {
  local path="$1" kind="$2"
  if chgrp "${CONTAINER_GID}" "${path}" 2>/dev/null; then
    if [ "${kind}" = "dir" ]; then chmod 2750 "${path}"; else chmod 0640 "${path}"; fi
    return 0
  fi
  if [ "${kind}" = "dir" ]; then chmod 0755 "${path}"; else chmod 0640 "${path}"; fi
  note "⚠ 无法把 ${path} 的属组改成 ${CONTAINER_GID}（需要 root 或属于该组）"
  note "  → 已保持 0640；Linux 上请以 root 执行 gops sys perms --apply，否则容器（uid 10001）读不到"
  return 1
}

# 1) 运行态目录（栈根）
mkdir -p \
  "${STACK_ROOT}/configs/light" \
  "${STACK_ROOT}/configs/web" \
  "${STACK_ROOT}/configs/gateway/state" \
  "${STACK_ROOT}/configs/gwlinkd/state" \
  "${STACK_ROOT}/identity/light" \
  "${STACK_ROOT}/identity/gateway/public" \
  "${STACK_ROOT}/identity/gateway/private" \
  "${STACK_ROOT}/identity/gwlinkd" \
  "${STACK_ROOT}/.wist"
chmod 0777 "${STACK_ROOT}/configs/gateway/state"
note "runtime dirs: ${STACK_ROOT}/configs, ${STACK_ROOT}/.wist"

# 2) 密钥文件：sys-prj.yml 声明了 secrets.file，缺文件 gops run start 直接拒启。
SEC_FILE="${STACK_ROOT}/.wist/sec-value.yml"
if [ -f "${SEC_FILE}" ]; then
  align_ro_perms "${SEC_FILE}" file || true
else
  : >"${SEC_FILE}"
  align_ro_perms "${SEC_FILE}" file || true
  note "已创建 ${SEC_FILE}"
fi
align_ro_perms "${STACK_ROOT}/.wist" dir || true

gen_secret() {
  if command -v openssl >/dev/null 2>&1; then
    openssl rand -hex 16
    return 0
  fi
  printf '%s' "$(date +%s)$$$1" | shasum -a 256 | cut -c1-32
}

ensure_secret() {
  local name existing
  name="$(printf '%s' "$1" | tr '[:lower:]' '[:upper:]')"
  case "${name}" in SEC_*) ;; *) name="SEC_${name}" ;; esac
  for existing in "${name}" "${name#SEC_}"; do
    if grep -qi "^${existing}[[:space:]]*:" "${SEC_FILE}"; then
      return 1
    fi
  done
  printf '%s: %s\n' "${name}" "$(gen_secret "${name}")" >>"${SEC_FILE}"
  align_ro_perms "${SEC_FILE}" file || true
  return 0
}

if ensure_secret SEC_WIST_LIGHT_PG_PASSWORD; then
  note "已生成账本口令 SEC_WIST_LIGHT_PG_PASSWORD（写入 .wist/sec-value.yml）"
fi
if ensure_secret admin_token; then
  note "已生成管理令牌 SEC_ADMIN_TOKEN（写入 .wist/sec-value.yml；探测记录只读 API 鉴权用）"
fi
