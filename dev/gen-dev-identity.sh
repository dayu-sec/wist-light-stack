#!/usr/bin/env bash
# 生成本地联调用的 mTLS 身份材料（**仅开发/测试**，不要用于生产）。
#
# 产出目录（默认 `identity/light/`，已 gitignore）：
#   server-ca.pem / server-ca.key.pem                    客户端信任的服务端 CA
#   server.crt.pem / server.key.pem                      本服务服务器证书（SAN: localhost / 127.0.0.1 / ::1）
#   tenant-agent-ca.pem / tenant-agent-ca.key.pem        租户 agent CA
#   tenant-agent-client.crt.pem / tenant-agent-client.key.pem
#                                                        agent 客户端证书（URI SAN: spiffe://<tenant>/<env>/agent/<agent>）
#
# 注意：向中心拉许可所需的 gateway 节点身份（credential.json 或 center-client.crt/key.pem，
# CA-G 签）不在本脚本生成 —— 它来自网关节点注册（gwlinkd enrollment），由部署提供。
#
# 用法：
#   dev/gen-dev-identity.sh [输出目录] [--force]
#
# 环境变量（可选）：LIGHT_TENANT_ID / LIGHT_DEV_ENV_ID / LIGHT_DEV_AGENT_ID
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STACK_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

OUT_DIR="${STACK_ROOT}/identity/light"
FORCE=0
for arg in "$@"; do
  case "${arg}" in
    --force) FORCE=1 ;;
    -*) echo "未知参数：${arg}" >&2; exit 2 ;;
    *) OUT_DIR="${arg}" ;;
  esac
done

TENANT_ID="${LIGHT_TENANT_ID:-tenant-dev}"
ENV_ID="${LIGHT_DEV_ENV_ID:-env-dev}"
AGENT_ID="${LIGHT_DEV_AGENT_ID:-agent-dev-1}"

command -v openssl >/dev/null 2>&1 || { echo "错误：需要 openssl" >&2; exit 1; }

if [ "${FORCE}" != "1" ] && [ -f "${OUT_DIR}/server.key.pem" ]; then
  echo "错误：${OUT_DIR} 已有身份材料；加 --force 覆盖（会覆盖本地开发证书）" >&2
  exit 1
fi

mkdir -p "${OUT_DIR}"
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT

key() {
  local out="$1"
  openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-384 -out "${out}" >/dev/null 2>&1
  chmod 0600 "${out}"
}

ca() {
  local name="$1" cn="$2" key_out="$3" cert_out="$4"
  key "${key_out}"
  openssl req -x509 -new -key "${key_out}" -sha384 -days 3650 \
    -subj "/CN=${cn}" \
    -addext "basicConstraints=critical,CA:TRUE" \
    -addext "keyUsage=critical,keyCertSign,cRLSign" \
    -out "${cert_out}" >/dev/null 2>&1
  chmod 0644 "${cert_out}"
  : "${name}"
}

issued() {
  local label="$1" ca_cert="$2" ca_key="$3" cert_out="$4" key_out="$5" ext_file="$6"
  local csr="${TMP}/${label}.csr"
  local srl="${TMP}/${label}.srl"
  key "${key_out}"
  openssl req -new -key "${key_out}" -subj "/CN=${label}" -out "${csr}" >/dev/null 2>&1
  openssl x509 -req -in "${csr}" -CA "${ca_cert}" -CAkey "${ca_key}" \
    -CAcreateserial -CAserial "${srl}" -out "${cert_out}" \
    -days 365 -sha384 -extfile "${ext_file}" >/dev/null 2>&1
  chmod 0644 "${cert_out}"
}

ca server "wist-light-dev-server-ca" \
  "${OUT_DIR}/server-ca.key.pem" "${OUT_DIR}/server-ca.pem"
ca tenant "wist-light-dev-tenant-${TENANT_ID}-agent-ca" \
  "${OUT_DIR}/tenant-agent-ca.key.pem" "${OUT_DIR}/tenant-agent-ca.pem"

cat >"${TMP}/server.ext" <<'EOF'
basicConstraints=CA:FALSE
keyUsage=digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
subjectAltName=DNS:localhost,IP:127.0.0.1,IP:::1
EOF
issued server "${OUT_DIR}/server-ca.pem" "${OUT_DIR}/server-ca.key.pem" \
  "${OUT_DIR}/server.crt.pem" "${OUT_DIR}/server.key.pem" "${TMP}/server.ext"

cat >"${TMP}/agent.ext" <<EOF
basicConstraints=CA:FALSE
keyUsage=digitalSignature
extendedKeyUsage=clientAuth
subjectAltName=URI:spiffe://${TENANT_ID}/${ENV_ID}/agent/${AGENT_ID}
EOF
issued tenant-agent-client "${OUT_DIR}/tenant-agent-ca.pem" "${OUT_DIR}/tenant-agent-ca.key.pem" \
  "${OUT_DIR}/tenant-agent-client.crt.pem" "${OUT_DIR}/tenant-agent-client.key.pem" "${TMP}/agent.ext"

echo "本地开发身份材料已生成到 ${OUT_DIR}："
 echo "  agent 客户端：    ${OUT_DIR}/tenant-agent-client.crt.pem (tenant=${TENANT_ID} env=${ENV_ID} agent=${AGENT_ID})"
echo "  服务端信任锚：    ${OUT_DIR}/server-ca.pem"
echo "  （向中心拉许可的 gateway 节点身份需由部署另行提供：credential.json 或 center-client.*）"
echo "警告：这些是本地开发证书（自签 CA、不轮换），不要用于生产。"
