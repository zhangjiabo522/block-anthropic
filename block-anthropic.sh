#!/usr/bin/env bash
# ============================================================
#  Block Anthropic Claude - One-Click Universal Installer
#  一键屏蔽 Anthropic Claude 全部扫描 / 访问 / 跳转来源
#  适配所有 Linux 发行版 + 宝塔面板，自动安装。从 Claude 跳转进入的真人访客也会被拒绝，这是预期行为
#
#  Usage:  curl -fsSL <url> | sudo bash
#          sudo bash block-anthropic.sh [--uninstall]
#
#  License: MIT-NC (MIT + NonCommercial)
#  Copyright (c) 2026 Icy Network
#  Permission is hereby granted, free of charge, to any person
#  obtaining a copy of this software, to use, copy, modify and
#  distribute it for NON-COMMERCIAL purposes only, subject to
#  including this copyright and permission notice in all copies.
#  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND.
#
#  他们在站长不知情的情况下爬取我们的知识拿去训练，
#  这对开源圈是非常不道德的。这个脚本就是我们的态度。
# ============================================================
set -u

UA_PATTERN='ClaudeBot|anthropic-ai|Claude-Web|Claude-User|Claude-SearchBot'
REFERER_PATTERN='claude\.ai|anthropic\.com'
BLOCK_DIR="/var/www/block-page"
MARKER="# block-anthropic (MIT-NC)"
BACKUP_DIR="/root/.block-anthropic-backup-$(date +%Y%m%d%H%M%S)"

BLOCK_PAGE_HTML='<!DOCTYPE html><html><head><meta charset="utf-8"><title>403 Forbidden</title><style>body{background:#0d0d0d;color:#eee;font-family:monospace;display:flex;align-items:center;justify-content:center;height:100vh;margin:0;text-align:center}h1{font-size:4em;color:#ff4444}p{font-size:1.2em;color:#aaa}</style></head><body><div><h1>FUCK ANTHROPIC</h1><p>You crawled our knowledge without asking.<br>Now you get nothing. 403.</p><p>- Open Source Community</p></div></body></html>'

[ "$(id -u)" -ne 0 ] && { echo "[!] 请用 root / sudo 运行"; exit 1; }

# 数据来源: Anthropic 官方爬虫 IP 清单 + ASN 4167/60808/399358/400243/401551
ANTHROPIC_IPS_V4="34.152.124.140/32 34.153.21.190/32 34.162.27.34/32 34.162.86.102/32 34.162.90.102/32 34.162.111.78/32 34.162.153.71/32 34.162.191.81/32 34.162.230.222/32 34.186.252.4/32 136.79.143.251/32 136.83.20.215/32 153.61.208.0/20 160.79.104.0/21 209.249.57.0/24 216.73.216.0/22 34.162.244.71/32"
ANTHROPIC_IPS_V6="2607:6bc0::/48 2607:6bc0:11::/48"

# ---------------- 卸载 ----------------
if [ "${1:-}" = "--uninstall" ]; then
    echo "[*] 卸载中..."
    rm -f /etc/nginx/conf.d/block-anthropic.conf \
          /www/server/nginx/conf/block-anthropic.conf \
          /etc/apache2/conf-available/block-anthropic.conf \
          /etc/httpd/conf.d/block-anthropic.conf
    for f in $(grep -rl "$MARKER" /etc/nginx /www/server/panel/vhost /etc/apache2 /etc/httpd 2>/dev/null); do
        sed -i "/$MARKER/d; /block_claude/d" "$f"
    done
    # Apache 启用链接
    command -v a2disconf >/dev/null 2>&1 && a2disconf block-anthropic >/dev/null 2>&1
    rm -f /etc/apache2/conf-enabled/block-anthropic.conf
    # Caddy 片段
    if [ -f /etc/caddy/Caddyfile ]; then
        sed -i '/# block-anthropic begin/,/# block-anthropic end/d' /etc/caddy/Caddyfile
        systemctl reload caddy 2>/dev/null || caddy reload --config /etc/caddy/Caddyfile 2>/dev/null || true
    fi
    # nftables
    if command -v nft >/dev/null 2>&1; then
        nft delete table inet block_anthropic 2>/dev/null || true
    fi
    # iptables / ip6tables
    if command -v iptables >/dev/null 2>&1; then
        for ip in $ANTHROPIC_IPS_V4; do
            while iptables -D INPUT -s "$ip" -j DROP 2>/dev/null; do :; done
        done
    fi
    if command -v ip6tables >/dev/null 2>&1; then
        for ip in $ANTHROPIC_IPS_V6; do
            while ip6tables -D INPUT -s "$ip" -j DROP 2>/dev/null; do :; done
        done
    fi
    # robots.txt 托管区块（路径与安装段一致）
    for root in /var/www/html /var/www /usr/share/nginx/html /srv/www /www/wwwroot/*; do
        [ -f "$root/robots.txt" ] && sed -i '/# block-anthropic begin/,/# block-anthropic end/d' "$root/robots.txt"
    done
    # 拦截页
    rm -rf "$BLOCK_DIR"
    nginx -t 2>/dev/null && (systemctl reload nginx 2>/dev/null || /etc/init.d/nginx reload 2>/dev/null || nginx -s reload 2>/dev/null)
    systemctl reload apache2 2>/dev/null; systemctl reload httpd 2>/dev/null
    echo "[✓] 已卸载，恢复正常。"
    exit 0
fi

mkdir -p "$BLOCK_DIR" "$BACKUP_DIR"
printf '%s' "$BLOCK_PAGE_HTML" > "$BLOCK_DIR/403.html"
echo "[*] 拦截页已生成: $BLOCK_DIR/403.html"
echo "[*] 配置备份目录: $BACKUP_DIR"

INSTALLED=0

# ---------------- Nginx（含宝塔） ----------------
NGINX_BIN="$(command -v nginx || echo /www/server/nginx/sbin/nginx)"
if [ -x "$NGINX_BIN" ]; then
    echo "[+] 检测到 Nginx: $NGINX_BIN"
    # 找主配置 include 的 conf.d 目录
    NGINX_PREFIX="$($NGINX_BIN -V 2>&1 | grep -oE 'prefix=[^ ]+' | cut -d= -f2)"
    MAP_CONF=""
    for d in /etc/nginx/conf.d "${NGINX_PREFIX}conf" /www/server/nginx/conf; do
        [ -d "$d" ] && { MAP_CONF="$d/block-anthropic.conf"; break; }
    done
    cat > "$MAP_CONF" <<EOF
$MARKER
map \$http_user_agent \$block_claude_ua {
    default 0;
    "~*($UA_PATTERN)" 1;
}
map \$http_referer \$block_claude_ref {
    default 0;
    "~*($REFERER_PATTERN)" 1;
}
EOF
    # 宝塔主配置若未 include 该文件，自动补上
    MAIN_CONF="$($NGINX_BIN -t 2>&1 | grep -oE '/[^ ]*nginx\.conf' | head -1)"
    if [ -n "$MAIN_CONF" ] && ! grep -q "block-anthropic.conf" "$MAIN_CONF"; then
        cp "$MAIN_CONF" "$BACKUP_DIR/"
        awk -v inc="    include $MAP_CONF; $MARKER" '/^[[:space:]]*http[[:space:]]*\{?[[:space:]]*$/ && !done {print; if ($0 !~ /\{/) {getline; print} print inc; done=1; next} {print}' "$MAIN_CONF" > "$MAIN_CONF.tmp" && mv "$MAIN_CONF.tmp" "$MAIN_CONF"
    fi
    # 自动注入所有站点 server 块（宝塔 vhost + 标准 sites-enabled/conf.d）
    SNIPPET="    if (\$uri = /403.html) { set \$block_claude_ua 0; set \$block_claude_ref 0; } $MARKER
    if (\$block_claude_ua) { return 403; } $MARKER
    if (\$block_claude_ref) { return 403; } $MARKER
    error_page 403 /403.html; $MARKER
    location = /403.html { root $BLOCK_DIR; internal; } $MARKER"
    for f in /www/server/panel/vhost/nginx/*.conf /etc/nginx/sites-enabled/* /etc/nginx/conf.d/*.conf; do
        [ -f "$f" ] || continue
        case "$f" in *block-anthropic.conf) continue;; esac
        grep -q "server[[:space:]]*{" "$f" || continue
        grep -q "$MARKER" "$f" && continue
        cp "$f" "$BACKUP_DIR/"
        awk -v snip="$SNIPPET" '
            /server[[:space:]]*{/ && !done { print; print snip; done=1; next }
            { print }' "$f" > "$f.tmp" && mv "$f.tmp" "$f"
        echo "    已注入站点: $f"
    done
    if $NGINX_BIN -t 2>/dev/null; then
        systemctl reload nginx 2>/dev/null || /etc/init.d/nginx reload 2>/dev/null || $NGINX_BIN -s reload 2>/dev/null
        echo "[✓] Nginx 拦截生效"
        INSTALLED=1
    else
        echo "[!] Nginx 配置测试失败，正在回滚..."
        for bf in "$BACKUP_DIR"/*.conf; do
            bn="$(basename "$bf")"
            [ "$bn" = "nginx.conf" ] && continue
            [ -f "/www/server/panel/vhost/nginx/$bn" ] && cp "$bf" "/www/server/panel/vhost/nginx/$bn"
            [ -f "/etc/nginx/sites-enabled/$bn" ] && cp "$bf" "/etc/nginx/sites-enabled/$bn"
        done
        [ -f "$BACKUP_DIR/nginx.conf" ] && [ -n "$MAIN_CONF" ] && cp "$BACKUP_DIR/nginx.conf" "$MAIN_CONF"
        $NGINX_BIN -t 2>/dev/null && $NGINX_BIN -s reload 2>/dev/null
        echo "[!] 已回滚，未影响正常服务。请把 nginx -t 输出发给作者。"
    fi
fi

# ---------------- Apache ----------------
if command -v apache2 >/dev/null 2>&1 || command -v httpd >/dev/null 2>&1; then
    echo "[+] 检测到 Apache"
    APACHE_DIR="/etc/apache2/conf-available"; [ -d "$APACHE_DIR" ] || APACHE_DIR="/etc/httpd/conf.d"
    cat > "$APACHE_DIR/block-anthropic.conf" <<EOF
$MARKER
RewriteEngine On
RewriteCond %{HTTP_USER_AGENT} ($UA_PATTERN) [NC,OR]
RewriteCond %{HTTP_REFERER} ($REFERER_PATTERN) [NC]
RewriteRule .* - [F,L]
ErrorDocument 403 /403.html
Alias /403.html $BLOCK_DIR/403.html
EOF
    command -v a2enconf >/dev/null 2>&1 && a2enconf block-anthropic >/dev/null 2>&1
    command -v a2enmod  >/dev/null 2>&1 && a2enmod rewrite >/dev/null 2>&1
    systemctl reload apache2 2>/dev/null || systemctl reload httpd 2>/dev/null || service apache2 reload 2>/dev/null
    echo "[✓] Apache 拦截生效"
    INSTALLED=1
fi

# ---------------- Caddy ----------------
if command -v caddy >/dev/null 2>&1 && [ -f /etc/caddy/Caddyfile ]; then
    echo "[+] 检测到 Caddy"
    cp /etc/caddy/Caddyfile "$BACKUP_DIR/"
    if grep -q "# block-anthropic begin" /etc/caddy/Caddyfile; then
        echo "    Caddy 片段已存在，跳过"
    else
        cat >> /etc/caddy/Caddyfile <<EOF

# block-anthropic begin
(claude-block) {
    @claude_ua header_regexp User-Agent (?i)($UA_PATTERN)
    @claude_ref header_regexp Referer (?i)($REFERER_PATTERN)

    respond @claude_ua "FUCK ANTHROPIC - You crawled our knowledge without asking. 403." 403
    respond @claude_ref "FUCK ANTHROPIC - You crawled our knowledge without asking. 403." 403
}
# block-anthropic end
EOF
    fi
    echo "    已写入 (claude-block) 片段，在每个站点块里加一行 import claude-block 即可"
    systemctl reload caddy 2>/dev/null || caddy reload --config /etc/caddy/Caddyfile 2>/dev/null
    INSTALLED=1
fi


# ---------------- Anthropic IP 段封禁（nftables / iptables） ----------------
if command -v nft >/dev/null 2>&1; then
    echo "[+] nftables 封禁 Anthropic IP 段"
    nft add table inet block_anthropic 2>/dev/null
    nft delete table inet block_anthropic 2>/dev/null
    if nft -f - <<NFT_EOF
table inet block_anthropic {
    set source_ipv4 { type ipv4_addr; flags interval; elements = { $(echo $ANTHROPIC_IPS_V4 | sed 's/ /, /g') } }
    set source_ipv6 { type ipv6_addr; flags interval; elements = { $(echo $ANTHROPIC_IPS_V6 | sed 's/ /, /g') } }
    chain input {
        type filter hook input priority -10; policy accept;
        ip saddr @source_ipv4 counter drop
        ip6 saddr @source_ipv6 counter drop
    }
}
NFT_EOF
    then
        echo "[✓] nftables IP 封禁生效"
    else
        echo "[!] nftables 规则加载失败，IP 封禁未生效"
    fi
elif command -v iptables >/dev/null 2>&1; then
    echo "[+] iptables 封禁 Anthropic IP 段"
    for ip in $ANTHROPIC_IPS_V4; do iptables -C INPUT -s "$ip" -j DROP 2>/dev/null || iptables -I INPUT -s "$ip" -j DROP; done
    for ip in $ANTHROPIC_IPS_V6; do ip6tables -C INPUT -s "$ip" -j DROP 2>/dev/null || ip6tables -I INPUT -s "$ip" -j DROP 2>/dev/null; done
    echo "[✓] iptables IP 封禁生效"
fi

# ---------------- robots.txt（自动找所有网站根目录） ----------------
for ROOT in /var/www/html /var/www /usr/share/nginx/html /srv/www /www/wwwroot/*; do
    [ -d "$ROOT" ] || continue
    grep -q "ClaudeBot" "$ROOT/robots.txt" 2>/dev/null && continue
    cat >> "$ROOT/robots.txt" <<'EOF'

# block-anthropic begin
User-agent: ClaudeBot
Disallow: /
User-agent: anthropic-ai
Disallow: /
User-agent: Claude-Web
Disallow: /
User-agent: Claude-User
Disallow: /
User-agent: Claude-SearchBot
Disallow: /
# block-anthropic end
EOF
    echo "[+] robots.txt 已更新: $ROOT/robots.txt"
done

if [ "$INSTALLED" -eq 1 ]; then
    echo ""
    echo "[✓] 全部完成。Claude 扫描 / 访问 / 跳转来源一律 403，从 Claude 跳转进入的真人访客也会被拒绝。"
    echo "    验证: curl -A 'ClaudeBot/1.0' https://你的域名/  应返回 403 拦截页"
    echo "    卸载: sudo bash block-anthropic.sh --uninstall"
    echo "    Fuck Anthropic."
else
    echo "[!] 未检测到 Nginx/Apache/Caddy，robots.txt 已更新。其他服务器请联系作者适配。"
fi
