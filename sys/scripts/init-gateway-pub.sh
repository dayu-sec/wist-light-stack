#!/usr/bin/env bash
# 生成/补齐 wist-gateway 的接口层（现场态）配置 `identity/gateway/public/wist-gateway-pub.toml`。
#
# 承载「这台网关对外是什么」（对外基址 / 归属），与模板渲染的主配置分文件：
# 主配置是交付物（升级重渲会覆盖），本文件是现场态（contract，升级保留）。
# 幂等：`public_base_url` 以传入值为准（变量改了会同步，保证与网关证书 SAN 一致）；
# `tenant_id` / `environment_id` 按缺补齐，已存在的现场值一律保留；内容没变就不碰文件。
#
# 用法：
#   sys/scripts/init-gateway-pub.sh [目标目录] [public_base_url]
#   默认目录 identity/gateway/public。
set -euo pipefail

trap 'echo "$0 失败：第 ${LINENO} 行（退出码 $?）" >&2' ERR

DIR="${1:-identity/gateway/public}"
PUBLIC_BASE_URL_VALUE="${2:-}"
OUT="${DIR}/wist-gateway-pub.toml"

command -v python3 >/dev/null 2>&1 || { echo "缺少 python3，无法生成 ${OUT}" >&2; exit 1; }
mkdir -p "${DIR}"

python3 - "${OUT}" "${PUBLIC_BASE_URL_VALUE}" <<'PY'
import os
import re
import sys
import tempfile

out, public_base_url = sys.argv[1], sys.argv[2].strip()

desired = [
    ("server", "public_base_url", public_base_url, True),
    ("agent", "tenant_id", "tenant-default", False),
    ("agent", "environment_id", "env-default", False),
]

text = ""
if os.path.exists(out):
    with open(out, encoding="utf-8") as handle:
        text = handle.read()
lines = text.splitlines()


def find_section(name):
    header = f"[{name}]"
    for index, line in enumerate(lines):
        if line.strip() == header:
            return index
    return None


def key_line_index(section_index, key):
    pattern = re.compile(rf"^\s*{re.escape(key)}\s*=")
    for line_index in range(section_index + 1, len(lines)):
        stripped = lines[line_index].strip()
        if stripped.startswith("[") and stripped.endswith("]"):
            return None
        if pattern.match(lines[line_index]):
            return line_index
    return None


changed = False
for section, key, value, overwrite in desired:
    if not value:
        continue
    index = find_section(section)
    if index is None:
        if lines and lines[-1].strip() != "":
            lines.append("")
        lines.append(f"[{section}]")
        index = len(lines) - 1
        changed = True
    line_index = key_line_index(index, key)
    if line_index is not None:
        if overwrite:
            current = lines[line_index].split("=", 1)[1].strip()
            if current != f'"{value}"':
                lines[line_index] = f'{key} = "{value}"'
                changed = True
        continue
    lines.insert(index + 1, f'{key} = "{value}"')
    changed = True

if not changed and os.path.exists(out):
    print(f"  接口层配置已是所需形态，跳过：{out}")
    sys.exit(0)

text_out = "\n".join(lines).rstrip("\n") + "\n"
directory = os.path.dirname(os.path.abspath(out))
fd, tmp = tempfile.mkstemp(dir=directory, prefix=".pub-", suffix=".toml")
with os.fdopen(fd, "w", encoding="utf-8") as handle:
    handle.write(text_out)
os.chmod(tmp, 0o644)
os.replace(tmp, out)
print(f"  已写接口层配置：{out}")
PY
