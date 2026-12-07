# 基础镜像：精简版 nginx（约 20MB，远小于 300MB 验收线）
FROM nginx:1.25-alpine

# 用我们自己的 nginx 配置（非 root 监听 8080）
COPY conf/nginx.conf /etc/nginx/nginx.conf
# 修正权限：保证非 root 的 nginx 用户能读取配置（否则报 Permission denied）
RUN chown root:root /etc/nginx/nginx.conf && chmod 644 /etc/nginx/nginx.conf

# 声明容器内端口（只是声明，真正对外靠 compose 的 ports）
EXPOSE 8080

# 健康检查：用 wget（alpine 里没有 curl）
HEALTHCHECK --interval=10s --timeout=3s --retries=3 \
  CMD wget -qO- http://127.0.0.1:8080/ || exit 1

# 非 root 运行（验收会查 whoami）
USER nginx
