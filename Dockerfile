
ARG WORDPRESS_VERSION=6.4.0

FROM wordpress:${WORDPRESS_VERSION}-php8.1-apache

# ==========================================
# 1. 安装固定版本的 WP-CLI
# ==========================================

COPY bin/wp-cli-3.0.1.phar /usr/local/bin/wp-cli.phar

RUN set -eu; \
    php /usr/local/bin/wp-cli.phar --info >/dev/null; \
    chmod 755 /usr/local/bin/wp-cli.phar

# ==========================================
# 2. 复制自定义初始化脚本
# ==========================================

COPY docker-entrypoint.sh /usr/local/bin/docker-entrypoint-custom.sh

RUN chmod +x /usr/local/bin/docker-entrypoint-custom.sh

# ==========================================
# 3. 容器启动
# ==========================================

ENTRYPOINT ["sh", "-c", "/usr/local/bin/docker-entrypoint-custom.sh & exec docker-entrypoint.sh apache2-foreground"]

