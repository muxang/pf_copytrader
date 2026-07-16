#!/usr/bin/env bash
# pf_copytrader Ubuntu 在线一键安装。用法:
#   curl -fsSL https://raw.githubusercontent.com/muxang/pf_copytrader/main/install.sh | sudo bash
# 安装后所有配置都在 Web 面板里做, 无需编辑任何文件。
set -euo pipefail

REPO="muxang/pf_copytrader"
APP_DIR="/opt/pf_copytrader"
SVC_USER="pfcopy"
BASE="https://github.com/$REPO/releases/latest/download"

[ "$(id -u)" -eq 0 ] || { echo "请用 sudo 运行:  curl -fsSL .../install.sh | sudo bash"; exit 1; }

# 架构校验:Release 只提供 x86_64/amd64 二进制。
ARCH="$(uname -m)"
case "$ARCH" in
  x86_64|amd64) ;;
  *) echo "!! 不支持的架构 $ARCH(Release 仅 x86_64)。请在 amd64 主机部署。"; exit 1 ;;
esac

echo "== 安装 pf_copytrader → $APP_DIR =="
command -v curl >/dev/null || { apt-get update && apt-get install -y curl ca-certificates; }
id "$SVC_USER" &>/dev/null || useradd --system --home "$APP_DIR" --shell /usr/sbin/nologin "$SVC_USER"
# 面板「日志」查看器需要读 journald(namespace 日志同样受 systemd-journal 组限制)。幂等。
usermod -aG systemd-journal "$SVC_USER" 2>/dev/null || true
mkdir -p "$APP_DIR"

echo "== 下载最新 Release 二进制 + 校验 =="
curl -fsSL "$BASE/pf_copytrader"     -o "$APP_DIR/pf_copytrader"
curl -fsSL "$BASE/pf_copytrader_web" -o "$APP_DIR/pf_copytrader_web"
curl -fsSL "$BASE/SHA256SUMS"        -o "$APP_DIR/SHA256SUMS"
( cd "$APP_DIR" && sha256sum -c SHA256SUMS ) || { echo "!! SHA256 校验失败, 中止"; exit 1; }
chmod 0755 "$APP_DIR/pf_copytrader" "$APP_DIR/pf_copytrader_web"
# 服务用户须拥有整个目录(升级要替换二进制 + 写数据库)
chown -R "$SVC_USER:$SVC_USER" "$APP_DIR"

# 面板鉴权 token:已装过则复用旧值(幂等), 否则生成随机值。作为 web 服务的环境变量注入,
# 默认部署即带鉴权(公网 0.0.0.0 也安全), 无需任何文件配置。
WEB_UNIT=/etc/systemd/system/pf_copytrader_web.service
if [ -f "$WEB_UNIT" ] && grep -q 'PF_WEB_TOKEN=' "$WEB_UNIT"; then
  WEB_TOKEN="$(grep -oP 'PF_WEB_TOKEN=\K\S+' "$WEB_UNIT" | head -1)"
else
  WEB_TOKEN="$(head -c18 /dev/urandom | base64 | tr -dc 'a-zA-Z0-9' | head -c 20)"
fi

# 独立日志命名空间 + 大小上限:两个服务的日志进 journal namespace "pfcopy",
# 只对本程序限流/限容(不影响系统其它日志), 防止日志无限增长撑爆磁盘。
echo "== 配置日志上限(journal namespace pfcopy, ≤200M / 保留14天)=="
cat > /etc/systemd/journald@pfcopy.conf <<'EOF'
[Journal]
Storage=persistent
SystemMaxUse=200M
SystemMaxFileSize=50M
MaxRetentionSec=14day
EOF

echo "== 写 systemd 单元 =="
write_unit() {  # $1=名字 $2=可执行文件 $3=额外Environment行
  cat > "/etc/systemd/system/$1.service" <<EOF
[Unit]
Description=$1
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
WorkingDirectory=$APP_DIR
ExecStart=$APP_DIR/$2
Restart=always
RestartSec=3
Environment=RUST_LOG=info
$3
LogNamespace=pfcopy
User=$SVC_USER
Group=$SVC_USER

[Install]
WantedBy=multi-user.target
EOF
}
write_unit pf_copytrader     pf_copytrader     ""
write_unit pf_copytrader_web pf_copytrader_web "Environment=PF_WEB_TOKEN=$WEB_TOKEN"
systemctl daemon-reload
systemctl restart systemd-journald@pfcopy 2>/dev/null || true
systemctl enable --now pf_copytrader pf_copytrader_web

IP="$(hostname -I 2>/dev/null | awk '{print $1}')"; [ -n "${IP:-}" ] || IP="<服务器IP>"
cat <<EOF

============================================================
 ✅ 安装完成 — bot/web 已启动(当前"未配置"空转状态)
============================================================
 打开面板(带鉴权 token, 请收好此链接):
   http://$IP:8888/?token=$WEB_TOKEN

 全部配置都在面板「⚙ 设置」里填(无需改任何文件):
   · 顶层私钥 / predict.fun API / polymarket / Predexon key
   · BSC 节点(WSS/RPC)/ 链 / Web 端口
   · 交易参数(fak价/止盈/跟卖/节流/市场约束)
   · 自升级仓库(默认 $REPO, 公开无需 token)
 目标地址:面板右侧「+ 添加」逐个配。
 填好后 → 设置里点「⟳ 重启 bot」生效。

 常用命令(日志在独立命名空间 pfcopy, ≤200M):
   journalctl --namespace pfcopy -u pf_copytrader -f   # 看 bot 日志
   systemctl restart pf_copytrader                      # 重启 bot
============================================================
EOF
