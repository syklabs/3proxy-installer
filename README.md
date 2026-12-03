# 3proxy Installer

在 Ubuntu 上一键安装 3proxy 1.0.3。脚本会配置 SOCKS5 代理、生成登录密码，并通过 systemd 启动服务和设置开机自启。 [3proxy 上游发布页](https://github.com/3proxy/3proxy/releases/tag/1.0.3)

## 一行命令安装

在使用 systemd 的 Ubuntu x86_64（amd64）服务器上执行。服务器需安装 `curl`，并能访问 GitHub、APT 软件源和公网 IPv4 查询服务。

```bash
sudo bash -c 'bash <(curl -fsSL https://raw.githubusercontent.com/syklabs/3proxy-installer/main/3proxy.sh) -I'
```

已在 `root` 的 Bash 终端中时，可以直接执行。

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/syklabs/3proxy-installer/main/3proxy.sh) -I
```

脚本会自动获取配置模板和安装包，无需克隆仓库。已安装 3proxy 时，脚本会提示并退出。

## 连接 SOCKS5 代理

安装完成后，根据终端摘要填写代理客户端。连接信息还会保存到服务器的 `/root/3proxy_<公网IP>.txt`，文件权限为 `600`。

| 客户端字段 | 填写内容 |
| --- | --- |
| 代理类型 | SOCKS5 |
| 服务器 | 摘要中的公网 IP |
| 端口 | `11080` |
| 用户名和密码 | 摘要中的代理账号和代理密码 |

脚本检测到 UFW 时会添加 `11080/tcp` 和 `11038/tcp` 的放行规则。使用云服务器时，还需在云安全组中允许客户端访问 `11080/tcp`。

## 可选服务

**HTTP 代理（`11038/tcp`）** 默认关闭。需要时，编辑 `/etc/3proxy/3proxy.cfg`，去掉 `#proxy -p11038 -4` 行开头的 `#`，再运行 `sudo systemctl restart 3proxy`。客户端选择 HTTP 代理，使用安装摘要中的代理账号和密码。

**Web 管理（`3080/tcp`）** 使用安装摘要中的管理员账号和密码。安装脚本默认不给该端口添加 UFW 放行规则。可在客户端执行下面的 SSH 转发命令，然后在浏览器打开 `http://127.0.0.1:3080`。将 `SSH_USER` 和 `SERVER_IP` 换成你的 SSH 用户名和服务器地址。

```bash
ssh -N -L 3080:127.0.0.1:3080 SSH_USER@SERVER_IP
```

## 查看状态和日志

```bash
sudo systemctl status 3proxy
sudo journalctl -u 3proxy -n 50 --no-pager
```

## 卸载

```bash
sudo bash -c 'bash <(curl -fsSL https://raw.githubusercontent.com/syklabs/3proxy-installer/main/3proxy.sh) --uninstall'
```

卸载会停止服务、移除软件包、清理代理日志和流量数据，并尝试移除对应的 UFW 规则。如果 `/etc/3proxy` 目录仍存在，脚本会询问是否删除剩余配置和账号数据，默认保留该目录。

## 使用本地配置模板

需要在安装前修改默认配置时，将 `3proxy.sh` 和 `3proxy.cfg` 放在同一目录。编辑 `3proxy.cfg` 后，在该目录下运行下面的命令。 [安装脚本](3proxy.sh) · [配置模板](3proxy.cfg)

```bash
sudo bash ./3proxy.sh -I
```

## 许可证

本项目采用 MIT 许可证。 [LICENSE](LICENSE)
