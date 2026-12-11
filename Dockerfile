# 运行时镜像只包含 Nginx 与已构建的静态文件。
# 镜像 tag 与 digest 在 pins.env / compose.yaml 中固定；构建前请核验摘要。
ARG NGINX_IMAGE=nginxinc/nginx-unprivileged:stable-alpine3.24@sha256:f5116ed4606f3eb015dd4a8e28cb9b351476dc0ad4bc6e9f93b19cec130cdf03
FROM ${NGINX_IMAGE}

# 覆盖镜像自带的 default.conf，并加入安全头片段。
COPY nginx/nginx.conf /etc/nginx/nginx.conf
COPY nginx/snippets/ /etc/nginx/snippets/
COPY nginx/conf.d/default.conf /etc/nginx/conf.d/default.conf

# 静态站点（scripts/build-site.sh 生成）
COPY site/ /usr/share/nginx/html/

# 基础镜像已使用非特权用户 101；此处显式声明。
USER 101
EXPOSE 8080
