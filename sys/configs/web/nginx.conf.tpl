# wist-light-stack 运维控制台（wist-gateway-web 的灯塔独立模式；nginx 静态 + 反代 light-ctrl）
# src: sys/configs/web/nginx.conf.tpl
# dst: configs/web/nginx.conf（compose 挂到 /etc/nginx/conf.d/default.conf:ro）
# 静态渲染（无渲染值）：`gx.tpl` data 传 `{}`。
server {
    listen 80;
    server_name _;

    root /usr/share/nginx/html;
    index index.html;

    resolver 127.0.0.11 valid=10s ipv6=off;

    # 运行态配置：只开「灯塔」分类（关闭 agentd / 节点页面）。
    # index.html 在加载主 bundle 前同步引入 /console-config.js。
    location = /console-config.js {
        default_type application/javascript;
        add_header Cache-Control "no-store";
        return 200 'window.__WIST_GATEWAY_CONSOLE__ = Object.assign({}, window.__WIST_GATEWAY_CONSOLE__ || {}, { sections: ["lighthouse"] });';
    }

    location = /index.html {
        add_header Cache-Control "no-cache, max-age=0, must-revalidate";
    }

    location / {
        try_files $uri $uri/ /index.html;
    }

    # 网关前端调用 `/api/v1/admin/light/probe-records`；灯塔只读面在容器内明文 19501 的
    # `/api/v1/admin/probe-records`（不对外发布端口）。这里做路径重写并透传 Authorization。
    location /api/v1/admin/light/ {
        set $light_ctrl_upstream http://wist-light-ctrl:19501;
        rewrite ^/api/v1/admin/light/(.*)$ /api/v1/admin/$1 break;
        proxy_pass $light_ctrl_upstream;
        proxy_http_version 1.1;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header Authorization $http_authorization;
        proxy_read_timeout 60s;
    }

    # 页面左下角版本块调 `/api/v1/version`：映射到灯塔的 `/healthz`（有 version，无 stack_version）。
    location = /api/v1/version {
        set $light_ctrl_health http://wist-light-ctrl:19501;
        rewrite ^ /healthz break;
        proxy_pass $light_ctrl_health;
        proxy_http_version 1.1;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_read_timeout 10s;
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
