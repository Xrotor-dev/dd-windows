# DD Windows

把 Linux VPS 通过 DD 重装为 Windows（调用 InstallNET.sh）。重装会清除整个系统盘。

## 准备

- 支持系统（重装前）：Debian 12 / 13，Ubuntu 22.04 / 24.04 / 26.04，AlmaLinux 9 / 10，其他系统无法运行
- 仅支持 x86_64
- 备份数据，并确认服务商控制台（VNC）可用
- 将要安装的镜像上传到自己的下载地址（见[镜像](#镜像)）
- 建议在 `tmux` 或 `screen` 中运行，防止 SSH 断线中断重装

## 运行

以 root 登录后执行：

```bash
wget -O dd-windows.sh https://raw.githubusercontent.com/Xrotor-dev/dd-windows/main/dd-windows.sh && bash dd-windows.sh
```

没有 wget 时：

```bash
curl -fsSL -o dd-windows.sh https://raw.githubusercontent.com/Xrotor-dev/dd-windows/main/dd-windows.sh && bash dd-windows.sh
```

脚本依次询问网络与镜像，显示配置摘要（含默认密码）。输入 `y` 确认后：

1. 安装缺少的依赖（不升级系统）
2. 检查 GRUB 配置；AlmaLinux 会关闭 BLS 并重新生成 `grub.cfg`，供 InstallNET.sh 读取
3. 下载 InstallNET.sh，HTTPS 证书校验失败时停止
4. 开始重装

确认之前不修改系统。

## 网络

- 当前系统使用静态 IP 时，自动沿用静态 IP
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

脚本不提供镜像下载，镜像需放在自己的下载地址。选择 1～9 后输入镜像目录地址，脚本把文件名拼接在后面：

```text
? 镜像目录地址（例如 https://your-domain.example/folder_name/）: https://your-domain.example/folder_name/
→ https://your-domain.example/folder_name/Teddysun.com_Windows10_LTSC_CN.xz
```

- 地址须以 `http://` 或 `https://` 开头，可以只填域名；末尾的 `/` 自动补齐，文件名中的空格自动转为 `%20`
- 只检查所选的那个文件能否访问，只需上传要安装的镜像
- 运行前设置 `IMAGE_PREFIX` 可跳过询问：`IMAGE_PREFIX=https://your-domain.example/folder_name/ bash dd-windows.sh`

### 启动模式

脚本会显示本机的启动模式（`Legacy` 或 `UEFI`），请选择名称中带有相同标签的镜像。两者不一致时，重装后可能无法启动，脚本会要求再次确认。自定义镜像不做此项检查。

其他标签：`aliyun` 为阿里云专用；`cxthhhhh`、`teddysun`、`nat.ee` 为镜像来源。

## 注意事项

- **默认密码是公开的。** 重装完成后须立即登录并修改密码；修改前，建议在服务商云防火墙 / 安全组中仅对自己的 IP 放行 TCP 3389
- 阿里云优先选择编号 `6`（阿里云专用驱动）；netcup 建议选择编号 `8`
- Oracle Cloud 选择 `UEFI` 镜像
- Google Cloud 上检测到的子网掩码可能是 `255.255.255.255`，请改为正确值（例如 `255.255.255.0`），否则重装后可能无法联网
- 镜像来自第三方，请自行评估安全性与授权

## 致谢

感谢 MoeClub、Vicer、cxt、hiCasper、Minijer 等前辈的脚本与思路。
