# wist-light-stack 运维控制台（wist-gateway-web 的灯塔独立模式；nginx 静态 + 反代网关）
# src: sys/configs/web/nginx.conf.tpl
# dst: configs/web/nginx.conf（compose 挂到 /etc/nginx/conf.d/default.conf:ro；
#      站点身份目录 identity/web 挂到 /certs）
# 渲染值：configs/web/nginx.value.json（scripts/init-web-conf.sh 从环境变量 WEB_DOMAIN 生成）
# 职责：443 上终止 TLS + 托管前端静态产物 + SPA 深链回退 + 把 /api 反代到网关容器。
# 证书用**本页自己的**（scripts/init-web-tls.sh 生成），与网关证书分开 —— 网关私钥不进 web 容器。
server {
    listen 443 ssl;
    server_name {{web_domain}};

    ssl_certificate     /certs/public/web-tls.crt.pem;
    ssl_certificate_key /certs/private/web-tls.key.pem;

    root /usr/share/nginx/html;
    index index.html;

    # Docker 内嵌 DNS：upstream 名在**运行时**解析（配合下面的变量式 proxy_pass）。
    # valid=3s：网关重建 / 换 IP 后最多 3s 生效，不需要重启 web 容器。
    resolver 127.0.0.11 valid=3s ipv6=off;

    # 运行态配置：只开「灯塔」「节点」分类（关闭 agentd 页面；节点管理复用 gateway-web）。
    # index.html 在加载主 bundle 前同步引入 /console-config.js。
    location = /console-config.js {
        default_type application/javascript;
        add_header Cache-Control "no-store";
        return 200 'window.__WIST_GATEWAY_CONSOLE__ = Object.assign({}, window.__WIST_GATEWAY_CONSOLE__ || {}, { sections: ["lighthouse", "node"] });';
    }

    location = /index.html {
        add_header Cache-Control "no-cache, max-age=0, must-revalidate";
    }

    location / {
        try_files $uri $uri/ /index.html;
    }

    # 管理面 / 节点 API 反代到网关（容器内 3000，自签 HTTPS）。
    # 必须走变量：字面量 proxy_pass 只在 nginx 启动时解析一次，网关未起/换 IP 会直接退出。
    # `/api/v1/admin/light/probe-records` 也由网关代理到同栈 wist-light-ctrl:19501；
    # `/api/v1/version` 由网关返回（含挂载的 version.txt）。
    location /api/ {
        set $gateway_upstream https://gateway:3000;
        proxy_pass $gateway_upstream;
        proxy_http_version 1.1;
        proxy_ssl_server_name on;
        proxy_ssl_verify off; # 网关是自签证书，内网直连，不做证书链校验
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header Authorization $http_authorization;
        proxy_read_timeout 60s;
    }

    location = /healthz {
        set $light_ctrl_live http://wist-light-ctrl:19501;
        rewrite ^ /healthz break;
        proxy_pass $light_ctrl_live;
        proxy_http_version 1.1;
        proxy_set_header Host $host;
        proxy_read_timeout 10s;
    }
}
