# DD Windows

把 Linux VPS 通过 DD 重装为 Windows（调用 InstallNET.sh）。重装会清除整个系统盘。

## 准备

安装依赖，并在 `screen` 中运行，避免 SSH 断开导致中断：

```bash
# Debian / Ubuntu
apt-get install -y xz-utils openssl gawk file wget screen && screen -S os

# RedHat / CentOS
yum install -y xz openssl gawk file glibc-common wget screen && screen -S os
```

依赖安装失败时，先刷新软件源缓存：Debian / Ubuntu 执行 `apt-get update`，RedHat / CentOS 执行 `yum makecache`。

## 运行

以 root 执行：

```bash
wget -O dd-windows.sh https://raw.githubusercontent.com/Xrotor-dev/dd-windows/main/dd-windows.sh && bash dd-windows.sh
```

系统 CA 证书过旧、下载报证书错误时：

```bash
wget --no-check-certificate -O dd-windows.sh https://raw.githubusercontent.com/Xrotor-dev/dd-windows/main/dd-windows.sh && bash dd-windows.sh
```

脚本依次询问网络与镜像，显示配置摘要（含默认密码），输入 `y` 确认后才下载 InstallNET.sh 并开始重装。

## 网络

- 当前系统使用静态 IP 时（可识别 Debian / Ubuntu / CentOS / AlmaLinux 的网络配置），自动沿用静态 IP
- 否则询问是否使用 DHCP；选择不使用时，脚本检测当前的 IP、网关、子网掩码供确认，也可手动输入
- 网络配置错误会导致重装后无法联网，请仔细核对

## 镜像

| 编号 | 系统 | 文件名 | 默认密码 |
|------|------|--------|----------|
| 1 | Windows Server 2022 [X64-Legacy-cxthhhhh] | `cxthhhhh.com_Windows_Server_2022_DataCenter_CN_v2.12.vhd.gz` | `cxthhhhh.com` |
| 2 | Windows Server 2022 [X64-UEFI-cxthhhhh] | `cxthhhhh.com_Windows_Server_2022_DataCenter_CN_v2.12_UEFI.vhd.gz` | `cxthhhhh.com` |
| 3 | Windows 10 LTSC [X64-Legacy-teddysun] | `Teddysun.com_Windows10_LTSC_CN.xz` | `Teddysun.com` |
| 4 | Windows 10 LTSC [X64-UEFI-teddysun] | `Teddysun.com_Windows10_LTSC_CN_UEFI.xz` | `Teddysun.com` |
| 5 | Windows 10 LTSC Lite [X64-Legacy-nat.ee] | `nat.ee_Windows 10_Enterprise_LTSC_2021_x64_CN.vhd.gz` | `nat.ee` |
| 6 | Windows 10 LTSC Lite [X64-Legacy-aliyun-nat.ee] | `nat.ee_Windows 10_Enterprise_LTSC_2021_x64_CN_aliyun.vhd.gz` | `nat.ee` |
| 7 | Windows 10 LTSC Lite [X64-UEFI-nat.ee] | `nat.ee_Windows 10_Enterprise_LTSC_2021_x64_CN_UEFI.vhd.gz` | `nat.ee` |
| 8 | Windows Server 2022 Lite [X64-Legacy-nat.ee] | `nat.ee_Windows_Server_2022_DataCenter_x64_CN.vhd.gz` | `nat.ee` |
| 9 | Windows Server 2022 Lite [X64-UEFI-nat.ee] | `nat.ee_Windows_Server_2022_DataCenter_x64_CN_UEFI.vhd.gz` | `nat.ee` |
| 99 | 自定义镜像 | 输入完整 URL | 由镜像决定 |

脚本只保存文件名，镜像需放在自己的下载地址。选择 1～9 后输入镜像目录前缀，脚本把文件名拼接在后面：

```text
? 镜像目录前缀（例如 https://your-domain.example/folder_name/）: https://your-domain.example/folder_name/
→ https://your-domain.example/folder_name/Teddysun.com_Windows10_LTSC_CN.xz
```

- 前缀须以 `http://` 或 `https://` 开头，可以只填域名；末尾的 `/` 自动补齐，文件名中的空格自动转为 `%20`
- 只检查所选的那个文件能否访问，只需上传要安装的镜像
- 运行前设置 `IMAGE_PREFIX` 可跳过询问：`IMAGE_PREFIX=https://your-domain.example/folder_name/ bash dd-windows.sh`

标签说明：`Legacy` 为传统 BIOS 启动，`UEFI` 为 UEFI 启动（UEFI 机器选带 `UEFI` 的镜像）；`aliyun` 为阿里云专用；`cxthhhhh`、`teddysun`、`nat.ee` 为镜像来源。

## 注意事项

- 运行前备份数据，并确认服务商控制台（VNC）可用
- 阿里云优先选择编号 `6`（阿里云专用驱动）；netcup 建议选择编号 `8`
- Oracle Cloud 选择 `UEFI` 镜像，原系统建议为 Ubuntu（CentOS 可能失败）
- Google Cloud 上检测到的子网掩码可能是 `255.255.255.255`，请改为正确值（例如 `255.255.255.0`），否则重装后可能无法联网
- 镜像来自第三方，请自行评估安全性与授权

## 常见问题

**`Error! grub.cfg`**：执行下面的命令后重新运行脚本：

```bash
mkdir -p /boot/grub2 && grub-mkconfig -o /boot/grub2/grub.cfg
```

## 致谢

感谢 MoeClub、Vicer、cxt、hiCasper、Minijer 等前辈的脚本与思路。
