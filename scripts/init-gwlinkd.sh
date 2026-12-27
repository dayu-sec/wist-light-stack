#!/usr/bin/env bash
# 生成 gwlinkd **主配置**的渲染值 `configs/gwlinkd/gwlinkd.value.json`（localize 里 gx.tpl 的输入）。
#
# gwlinkd 是宿主侧常驻（与 wist-gateway-stack 同一套）：主配置由本栈渲染；
# 现场选择（中心地址 / 网关标识 / 中心信任锚 / 一次性接入券）在 `identity/gwlinkd/`
# （声明 `gwlinkd-pub.toml` + 值 `.env`），本脚本不碰现场态。
#
# 用法：scripts/init-gwlinkd.sh [输出目录]        # 默认 configs/gwlinkd
set -euo pipefail

trap 'echo "$0 失败：第 ${LINENO} 行（退出码 $?）" >&2' ERR

OUT_DIR="${1:-configs/gwlinkd}"
VALUE_JSON="${OUT_DIR}/gwlinkd.value.json"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STACK_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

command -v python3 >/dev/null 2>&1 || { echo "缺少 python3，无法生成 ${VALUE_JSON}" >&2; exit 1; }
mkdir -p "${OUT_DIR}"

STATE_DIR="${GWLINKD_STATE_DIR:-./configs/gwlinkd/state}"
IDENTITY_DIR="${GWLINKD_IDENTITY_DIR:-./identity/gwlinkd}"
# 环回面默认指本栈 gateway 的宿主发布端口；信任锚默认就是网关 CA。
SELF_ENDPOINT="${GATEWAY_SELF_ENDPOINT:-https://127.0.0.1:${GATEWAY_HOST_PORT:-19544}}"
SELF_CA="${GATEWAY_SELF_CA:-${STACK_ROOT}/identity/gateway/public/gateway-ca.crt.pem}"

python3 - "${VALUE_JSON}" \
  "${STATE_DIR}" "${IDENTITY_DIR}" "${SELF_ENDPOINT}" "${SELF_CA}" \
  "${GWLINKD_UPGRADER_PROGRAM:-}" "${GWLINKD_UPGRADE_PROJECT_DIR:-}" <<'PY'
import json
import os
import sys
import tempfile

path = sys.argv[1]
state, identity, self_ep, self_ca, upgrader, upgrade_dir = sys.argv[2:8]
value = {
    "state_dir": state,
    "identity_dir": identity,
    "gateway_self_endpoint": self_ep,
    "gateway_self_ca": self_ca,
    "upgrader_program": upgrader,
    "upgrade_project_dir": upgrade_dir,
}
text = json.dumps(value, ensure_ascii=False, indent=2) + "\n"
if os.path.exists(path):
    with open(path, encoding="utf-8") as handle:
        if handle.read() == text:
            print(f"  渲染值与当前一致，跳过：{path}")
            sys.exit(0)
directory = os.path.dirname(os.path.abspath(path))
fd, tmp = tempfile.mkstemp(dir=directory, prefix=".gwlinkd-value-", suffix=".json")
with os.fdopen(fd, "w", encoding="utf-8") as handle:
    handle.write(text)
os.chmod(tmp, 0o644)
os.replace(tmp, path)
print(f"  已写渲染值：{path}")
PY
