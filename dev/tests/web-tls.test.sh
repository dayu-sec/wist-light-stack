#!/usr/bin/env bash
# 回归测试：前端站点（web 容器）TLS 证书备料 + nginx 渲染。
#
# 钉住五件事：
#   1. 新装：生成 web CA + 由它签的叶，叶证书 SAN 覆盖 WEB_DOMAIN / localhost / 127.0.0.1；
#   2. 幂等：同域名重跑不重签（CA 与叶的 sha256 都不变）；
#   3. 既有外部 CA（只有 web-ca.crt.pem、没有本地 CA 私钥）签发的站点身份：
#      叶有效且 SAN 匹配时直接复用（不重生成锚，兼容存量现场）；
#   4. 既有外部 CA 无私钥且需要重签 → 明确报错（不是静默 exit 1）；
#   5. nginx 模板/渲染值：443 TLS + /certs 证书路径 + web_domain。
#
#   dev/tests/web-tls.test.sh
set -euo pipefail

SELF="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
STACK_ROOT="$(cd "$(dirname "${SELF}")/../.." && pwd)"
for f in \
  scripts/init-web-tls.sh \
  scripts/init-web-conf.sh \
  scripts/lib/tls-san.sh \
  sys/configs/web/nginx.conf.tpl \
  sys/docker-compose.yml; do
  [[ -f "${STACK_ROOT}/${f}" ]] || {
    echo "找不到 ${STACK_ROOT}/${f}" >&2
    exit 1
  }
done

TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT INT TERM

sha() {
  if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | cut -d' ' -f1
  else
    sha256sum "$1" | cut -d' ' -f1
  fi
}

fail=0
chk() {
  if [[ "$2" == "$3" ]]; then echo "  [OK]   $1"; else echo "  [FAIL] $1（期望 ${2}，实际 ${3}）"; fail=1; fi
}
has() {
  case "$2" in *"$1"*) echo "  [OK]   $3" ;; *) echo "  [FAIL] $3：$2"; fail=1 ;; esac
}

DOMAIN="light-web.example.test"

echo "== 1) 新装：web CA + 叶（SAN 覆盖域名）=="
ID="${TMP}/identity/web"
out="$(env -u WEB_CA_CRT -u WEB_CA_KEY bash "${STACK_ROOT}/scripts/init-web-tls.sh" "${DOMAIN}" "${ID}" 2>&1)" || {
  echo "$out" >&2
  echo "  [FAIL] 新装 exit 0"
  exit 1
}
CA="${ID}/public/web-ca.crt.pem"
CRT="${ID}/public/web-tls.crt.pem"
KEY="${ID}/private/web-tls.key.pem"
chk "CA 证书已生成" "1" "$([[ -f "$CA" ]] && echo 1 || echo 0)"
chk "叶证书已生成" "1" "$([[ -f "$CRT" ]] && echo 1 || echo 0)"
chk "叶私钥已生成" "1" "$([[ -f "$KEY" ]] && echo 1 || echo 0)"
openssl verify -CAfile "$CA" "$CRT" >/dev/null 2>&1 && ok=1 || ok=0
if [[ "$ok" != 1 ]]; then
  echo "  openssl: $(openssl version 2>&1)"
  echo "  verify: $(openssl verify -CAfile "$CA" "$CRT" 2>&1 || true)"
fi
chk "叶证书由 web CA 签发" "1" "$ok"
san="$(openssl x509 -in "$CRT" -noout -text 2>/dev/null || true)"
has "DNS:${DOMAIN}" "$san" "SAN 含 WEB_DOMAIN"
has "DNS:localhost" "$san" "SAN 含 localhost"
has "IP Address:127.0.0.1" "$san" "SAN 含 127.0.0.1"

echo "== 2) 幂等：同域名重跑不重签 =="
ca_before="$(sha "$CA")"
crt_before="$(sha "$CRT")"
env -u WEB_CA_CRT -u WEB_CA_KEY bash "${STACK_ROOT}/scripts/init-web-tls.sh" "${DOMAIN}" "${ID}" >/dev/null 2>&1
chk "CA 不变" "${ca_before}" "$(sha "$CA")"
chk "叶不变" "${crt_before}" "$(sha "$CRT")"

echo "== 3) 既有外部 CA（无本地 CA 私钥）签发的站点身份：直接复用 =="
EXT="${TMP}/identity/web-ext"
mkdir -p "${EXT}/public" "${EXT}/private"
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-384 -nodes \
  -keyout "${TMP}/ext-ca.key" -out "${EXT}/public/web-ca.crt.pem" \
  -days 365 -subj "/CN=External Test CA" >/dev/null 2>&1
openssl req -newkey ec -pkeyopt ec_paramgen_curve:P-384 -nodes \
  -keyout "${EXT}/private/web-tls.key.pem" -out "${TMP}/ext.csr" \
  -subj "/CN=${DOMAIN}" >/dev/null 2>&1
printf 'subjectAltName=DNS:%s,DNS:localhost,IP:127.0.0.1\n' "${DOMAIN}" >"${TMP}/ext.ext"
openssl x509 -req -in "${TMP}/ext.csr" -CA "${EXT}/public/web-ca.crt.pem" \
  -CAkey "${TMP}/ext-ca.key" -CAcreateserial -out "${EXT}/public/web-tls.crt.pem" \
  -days 365 -sha384 -extfile "${TMP}/ext.ext" >/dev/null 2>&1
rm -f "${TMP}/ext-ca.key" "${TMP}/ext.csr" "${TMP}/ext.ext"
ext_ca_before="$(sha "${EXT}/public/web-ca.crt.pem")"
ext_crt_before="$(sha "${EXT}/public/web-tls.crt.pem")"
env -u WEB_CA_CRT -u WEB_CA_KEY bash "${STACK_ROOT}/scripts/init-web-tls.sh" "${DOMAIN}" "${EXT}" >/dev/null 2>&1
chk "外部 CA 证书不被重写" "${ext_ca_before}" "$(sha "${EXT}/public/web-ca.crt.pem")"
chk "既有叶证书被复用" "${ext_crt_before}" "$(sha "${EXT}/public/web-tls.crt.pem")"

echo "== 4) 外部 CA 无私钥且需重签 → 明确报错 =="
err="$(env -u WEB_CA_CRT -u WEB_CA_KEY bash "${STACK_ROOT}/scripts/init-web-tls.sh" "other.example.test" "${EXT}" 2>&1)" && status=0 || status=$?
chk "需要重签时非零退出" "1" "$([[ "$status" != 0 ]] && echo 1 || echo 0)"
has "web CA 私钥不可用" "$err" "错误信息指出缺 web CA 私钥"

echo "== 5) nginx 模板 / 渲染值 / compose =="
CONF="${TMP}/configs/web"
bash "${STACK_ROOT}/scripts/init-web-conf.sh" "${DOMAIN}" "${CONF}" >/dev/null
has "\"web_domain\": \"${DOMAIN}\"" "$(cat "${CONF}/nginx.value.json")" "渲染值写入 web_domain"
TPL="$(cat "${STACK_ROOT}/sys/configs/web/nginx.conf.tpl")"
has "listen 443 ssl;" "$TPL" "nginx 模板监听 443 TLS"
has "server_name {{web_domain}};" "$TPL" "nginx 模板使用渲染域名"
has "/certs/public/web-tls.crt.pem" "$TPL" "nginx 模板引用站点证书"
has "/certs/private/web-tls.key.pem" "$TPL" "nginx 模板引用站点私钥"
COMPOSE="$(cat "${STACK_ROOT}/sys/docker-compose.yml")"
has "identity/web:/certs:ro" "$COMPOSE" "compose 只读挂载站点身份"
has "\"\${WEB_BIND_IP}:\${WEB_HOST_PORT}:443\"" "$COMPOSE" "compose 映射到容器 443"

if [[ "${fail}" -ne 0 ]]; then
  echo "web tls test failed" >&2
  exit 1
fi
echo "web tls test passed"
