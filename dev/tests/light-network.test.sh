#!/usr/bin/env bash
# 互联网灯塔（wist-light-stack，kind=internet）的灯塔侧网段渲染口径。
#
#   dev/tests/light-network.test.sh
#
# 钉住三件事：
#   1. 未配置 LIGHT_NETWORK_CIDR 时**不**从宿主默认路由网卡自动探测网段
#      （云主机默认路由网卡是 VPC 私网，填进报告会变成 `internet（灯塔侧 10.168.0.0/24 …）`）；
#   2. 显式配置 LIGHT_NETWORK_CIDR 时规范化为网络 CIDR；
#   3. 非法 CIDR 在 localize 阶段直接失败。
set -uo pipefail

S="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT

pass=0
fail=0
ok() { pass=$((pass + 1)); printf '  ok   %s\n' "$*"; }
no() { fail=$((fail + 1)); printf '  FAIL %s\n' "$*" >&2; }

command -v python3 >/dev/null 2>&1 || { echo "SKIP：没有 python3"; exit 0; }

mk_root() { # $1=目录
  local root="$1"
  mkdir -p "${root}/scripts/lib"
  cp "${S}/scripts/init-light-config.sh" "${root}/scripts/init-light-config.sh"
  cp "${S}/scripts/lib/env-defaults.sh" "${root}/scripts/lib/env-defaults.sh"
  chmod +x "${root}/scripts/init-light-config.sh"
}

# 假 `ip`：如果脚本仍然从默认路由自动探测，就会拿到 10.168.0.0/24。
FAKE_BIN="${TMP}/fake-bin"
mkdir -p "${FAKE_BIN}"
cat > "${FAKE_BIN}/ip" <<'SH'
#!/usr/bin/env bash
case "$*" in
  *"route show default"*) echo "default via 10.168.0.1 dev eth0" ;;
  *"addr show dev eth0"*) echo "2: eth0    inet 10.168.0.193/24 scope global eth0" ;;
esac
SH
chmod +x "${FAKE_BIN}/ip"

run_localize() { # run_localize <root> [VAR=VAL...]
  local root="$1"
  shift
  (
    cd "${root}" || exit 1
    for kv in "$@"; do
      export "${kv%%=*}=${kv#*=}"
    done
    export PATH="${FAKE_BIN}:${PATH}"
    export VANTAGE_ID="vantage-test-1"
    export WIST_LIGHT_PG_USER="wist_light"
    export WIST_LIGHT_PG_DB="wist_light"
    ./scripts/init-light-config.sh
  ) >"${TMP}/init.log" 2>&1
}

jget() { # jget <value.json> <key>
  python3 - "${1}" "${2}" <<'PY'
import json
import sys

data = json.load(open(sys.argv[1], encoding="utf-8"))
print(json.dumps(data[sys.argv[2]], ensure_ascii=False))
PY
}

echo "① 未配置：不从宿主默认路由网卡自动探测网段"
root="${TMP}/default"
mk_root "${root}"
run_localize "${root}" || { no "默认场景 init-light-config.sh 失败：$(cat "${TMP}/init.log")"; }
j="${root}/configs/light/wist-light-ctrl.value.json"
[[ "$(jget "${j}" light_network)" == '""' ]] || no "默认 light_network 应为空：$(jget "${j}" light_network)"
[[ "$(jget "${j}" light_network_set)" == 'false' ]] || no "默认 light_network_set 应为 false：$(jget "${j}" light_network_set)"
ok "默认不产生灯塔侧网段"

echo "② 显式配置：规范化为网络 CIDR"
root="${TMP}/explicit"
mk_root "${root}"
run_localize "${root}" LIGHT_NETWORK_CIDR=10.168.0.193/24 || { no "显式配置场景失败：$(cat "${TMP}/init.log")"; }
j="${root}/configs/light/wist-light-ctrl.value.json"
[[ "$(jget "${j}" light_network)" == '"10.168.0.0/24"' ]] \
  || no "light_network 应规范化为 10.168.0.0/24：$(jget "${j}" light_network)"
[[ "$(jget "${j}" light_network_set)" == 'true' ]] || no "显式配置时 light_network_set 应为 true"
ok "显式网段渲染值正确"

echo "③ 非法 CIDR：localize 阶段失败"
root="${TMP}/bad"
mk_root "${root}"
if run_localize "${root}" LIGHT_NETWORK_CIDR=not-a-cidr; then
  no "非法 LIGHT_NETWORK_CIDR 应在 localize 失败"
else
  ok "非法网段 localize 拒绝"
fi

echo
if [[ "${fail}" -ne 0 ]]; then
  echo "失败 ${fail} 项（通过 ${pass} 项）" >&2
  exit 1
fi
echo "通过 ${pass}，失败 0"
