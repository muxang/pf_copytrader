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

echo "== 安装 pf_copytrader → $APP_DIR =="
command -v curl >/dev/null || { apt-get update && apt-get install -y curl ca-certificates; }
id "$SVC_USER" &>/dev/null || useradd --system --home "$APP_DIR" --shell /usr/sbin/nologin "$SVC_USER"
mkdir -p "$APP_DIR"

echo "== 下载最新 Release 二进制 + 校验 =="
curl -fsSL "$BASE/pf_copytrader"     -o "$APP_DIR/pf_copytrader"
curl -fsSL "$BASE/pf_copytrader_web" -o "$APP_DIR/pf_copytrader_web"
curl -fsSL "$BASE/SHA256SUMS"        -o "$APP_DIR/SHA256SUMS"
( cd "$APP_DIR" && sha256sum -c SHA256SUMS ) || { echo "!! SHA256 校验失败, 中止"; exit 1; }
chmod 0755 "$APP_DIR/pf_copytrader" "$APP_DIR/pf_copytrader_web"
# 服务用户须拥有整个目录(升级要替换二进制 + 写数据库)
chown -R "$SVC_USER:$SVC_USER" "$APP_DIR"

echo "== 写 systemd 单元 =="
write_unit() {  # $1=名字 $2=可执行文件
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
User=$SVC_USER
Group=$SVC_USER

[Install]
WantedBy=multi-user.target
EOF
}
write_unit pf_copytrader     pf_copytrader
write_unit pf_copytrader_web pf_copytrader_web
systemctl daemon-reload
systemctl enable --now pf_copytrader pf_copytrader_web

IP="$(hostname -I 2>/dev/null | awk '{print $1}')"; [ -n "${IP:-}" ] || IP="<服务器IP>"
cat <<EOF

============================================================
 ✅ 安装完成 — bot/web 已启动(当前"未配置"空转状态)
============================================================
 打开面板:  http://$IP:8888/

 全部配置都在面板「⚙ 设置」里填(无需改任何文件):
   · 顶层私钥 / predict.fun API / polymarket / Predexon key
   · BSC 节点(WSS/RPC)/ 链 / Web 端口
   · 交易参数(fak价/止盈/跟卖/节流/市场约束)
   · 自升级仓库(默认 $REPO, 公开无需 token)
 目标地址:面板右侧「+ 添加」逐个配。
 填好后 → 设置里点「⟳ 重启 bot」生效。

 常用命令:
   journalctl -u pf_copytrader -f        # 看 bot 日志
   systemctl restart pf_copytrader        # 重启 bot
============================================================
EOF
