
#!/bin/sh

# 遇到未处理的错误或未定义变量时退出
set -eu

# ==========================================
# 配置
# ==========================================

WP_ROOT="/var/www/html"
WP_CLI="/usr/local/bin/wp-cli.phar"

PLUGIN_NAME="${PLUGIN_NAME:-}"
PLUGIN_VERSION="${PLUGIN_VERSION:-}"
SITE_URL="${SITE_URL:-http://localhost:8080}"
# wordpress 管理员账户信息，默认值为 admin / 123456
WP_ADMIN_USER="${WP_ADMIN_USER:-admin}"
WP_ADMIN_PASSWORD="${WP_ADMIN_PASSWORD:-123456}"
WP_ADMIN_EMAIL="${WP_ADMIN_EMAIL:-admin@example.com}"

# WP-CLI 命令封装
wp() {
    php "$WP_CLI" --path="$WP_ROOT" --allow-root "$@"
}

# ==========================================
# 1. 检查 WP-CLI
# ==========================================

echo "[init] 检查 WP-CLI ..."

if [ ! -f "$WP_CLI" ]; then
    echo "[error] WP-CLI 文件不存在: $WP_CLI" >&2
    exit 1
fi

if ! php "$WP_CLI" --info >/dev/null 2>&1; then
    echo "[error] WP-CLI 无法正常运行" >&2
    exit 1
fi

echo "[init] WP-CLI OK"

# ==========================================
# 2. 等待 WordPress 核心文件就绪
# ==========================================

echo "[init] 等待 WordPress 核心文件就绪 ..."

i=0

while [ ! -f "$WP_ROOT/wp-settings.php" ] && [ "$i" -lt 90 ]; do
    sleep 2
    i=$((i + 1))
done

if [ ! -f "$WP_ROOT/wp-settings.php" ]; then
    echo "[error] 等待 WordPress 核心文件超时" >&2
    exit 1
fi

# ==========================================
# 3. 等待 wp-config.php
# ==========================================

echo "[init] 等待 wp-config.php ..."

i=0

while [ ! -f "$WP_ROOT/wp-config.php" ] && [ "$i" -lt 90 ]; do
    sleep 2
    i=$((i + 1))
done

if [ ! -f "$WP_ROOT/wp-config.php" ]; then
    echo "[error] 等待 wp-config.php 超时" >&2
    exit 1
fi

# ==========================================
# 4. 等待数据库连接就绪
# ==========================================

echo "[init] 等待数据库连接 ..."

DB_HOST="${WORDPRESS_DB_HOST:-db:3306}"
DB_NAME="${WORDPRESS_DB_NAME:-wordpress}"
DB_USER="${WORDPRESS_DB_USER:-wp}"
DB_PASSWORD="${WORDPRESS_DB_PASSWORD:-}"

# 解析数据库主机和端口
case "$DB_HOST" in
    *:*)
        DB_HOSTNAME="${DB_HOST%:*}"
        DB_PORT="${DB_HOST##*:}"
        ;;
    *)
        DB_HOSTNAME="$DB_HOST"
        DB_PORT="3306"
        ;;
esac

# 提供给 PHP 子进程使用
export DB_HOSTNAME DB_PORT DB_NAME DB_USER DB_PASSWORD

i=0

until php -r '
$mysqli = @new mysqli(
    getenv("DB_HOSTNAME"),
    getenv("DB_USER"),
    getenv("DB_PASSWORD"),
    getenv("DB_NAME"),
    (int)getenv("DB_PORT")
);

if ($mysqli->connect_errno) {
    exit(1);
}

$mysqli->close();
exit(0);
' 2>/dev/null; do

    i=$((i + 1))

    if [ "$i" -ge 60 ]; then
        echo "[error] 等待数据库连接超时" >&2
        exit 1
    fi

    sleep 2
done

echo "[init] 数据库连接成功"

# ==========================================
# 5. 安装 WordPress
# ==========================================

if wp core is-installed >/dev/null 2>&1; then

    echo "[init] WordPress 已安装，跳过初始化"

else

    echo "[init] 执行 WordPress 安装 ..."

    wp core install \
    --url="$SITE_URL" \
    --title="WordPress" \
    --admin_user="$WP_ADMIN_USER" \
    --admin_password="$WP_ADMIN_PASSWORD" \
    --admin_email="$WP_ADMIN_EMAIL" \
    --skip-email

    # 验证安装结果
    if ! wp core is-installed >/dev/null 2>&1; then
        echo "[error] WordPress 安装验证失败" >&2
        exit 1
    fi

    echo "[init] WordPress 安装完成"

fi

# ==========================================
# 6. 插件安装与启用
# ==========================================

if [ -n "$PLUGIN_NAME" ]; then

    echo "[init] 检查插件: $PLUGIN_NAME"

    NEED_INSTALL=0

    if wp plugin is-installed "$PLUGIN_NAME" >/dev/null 2>&1; then

        if [ -n "$PLUGIN_VERSION" ]; then

            INSTALLED_VER=$(wp plugin get "$PLUGIN_NAME" --field=version)

            if [ "$INSTALLED_VER" != "$PLUGIN_VERSION" ]; then

                echo "[init] 插件版本不匹配"
                echo "[init] 当前版本: $INSTALLED_VER"
                echo "[init] 目标版本: $PLUGIN_VERSION"

                NEED_INSTALL=1

            fi
        fi

    else

        NEED_INSTALL=1

    fi

    # 需要安装或切换版本
    if [ "$NEED_INSTALL" -eq 1 ]; then

        # 如果插件已经安装，先卸载
        if wp plugin is-installed "$PLUGIN_NAME" >/dev/null 2>&1; then

            echo "[init] 卸载旧版本插件 ..."

            wp plugin deactivate "$PLUGIN_NAME" || true
            wp plugin uninstall "$PLUGIN_NAME"

        fi

        echo "[init] 安装插件 ${PLUGIN_NAME} ${PLUGIN_VERSION:-latest} ..."

        if [ -n "$PLUGIN_VERSION" ]; then

            wp plugin install "$PLUGIN_NAME" --version="$PLUGIN_VERSION"

        else

            wp plugin install "$PLUGIN_NAME"

        fi

    fi

    # 确保插件处于启用状态
    if ! wp plugin is-active "$PLUGIN_NAME" >/dev/null 2>&1; then

        echo "[init] 启用插件: $PLUGIN_NAME"

        wp plugin activate "$PLUGIN_NAME"

    else

        echo "[init] 插件已经启用，跳过"

    fi

else

    echo "[init] 未指定插件，跳过插件安装"

fi

echo "[init] 初始化完成"
