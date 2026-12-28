# Block Anthropic Claude

一键屏蔽 Anthropic Claude 的全部扫描、访问与跳转来源。适配所有 Linux 发行版 + 宝塔面板，自动安装，不影响正常用户。

他们在站长不知情的情况下爬取我们的知识拿去训练，这对开源圈是非常不道德的。这个脚本就是我们的态度。

## 一键安装

```bash
curl -fsSL https://raw.githubusercontent.com/zhangjiabo522/block-anthropic/main/block-anthropic.sh | sudo bash
```

或下载后运行：

```bash
sudo bash block-anthropic.sh
```

## 它做什么

- 自动检测 Nginx / Apache / Caddy（含宝塔面板）
- 自动注入所有站点配置，备份原配置，失败自动回滚
- 拦截 UA：ClaudeBot、anthropic-ai、Claude-Web、Claude-User、Claude-SearchBot
- 拦截跳转来源：claude.ai、anthropic.com
- 拦截页：黑底红字 FUCK ANTHROPIC
- 自动更新所有网站根目录 robots.txt
- 正常用户零影响
- **IP 段封禁**：nftables/iptables 直接 drop Anthropic 官方爬虫 IP 段（data/ips.txt）
- **Cloudflare 规则**：cloudflare/rule.txt 按 ASN 4167/60808/399358/400243/401551 拦截

## 卸载

```bash
sudo bash block-anthropic.sh --uninstall
```

## License

MIT-NC (MIT + NonCommercial) — 非商业使用自由，保留版权声明。
