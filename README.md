<p align="center"><strong>简体中文</strong> | <a href="README.en.md">English</a></p>

# 简贴 JianTie

极简剪贴板历史插件，为 Dopamine rootless 越狱环境开发，目标 iOS 16.0+（iphoneos-arm64）。
只记录文字与链接，最近 50 条，去重置顶；无网络、无同步、不处理图片。

## 功能（V0.2.7）

- **两个入口**：控制中心模块，或键盘弹出时在键盘区域快速上滑，打开同一块面板（标题「粘贴板 V 0.2.7 By Jiong」）。
- **点选自动输入**：点一条记录，自动写入剪贴板并模拟 Cmd+V 输入到当前输入框；长按只复制、不上屏。
- **左滑操作**：私密 / 固定 / 删除。固定记录置顶带图钉，清空保留固定，50 条上限不淘汰固定。
- **私密保护**：私密条目在列表中显示 `>>> 已开启 私密保护 By Jiong <<<` 并带紫色锁图标，防旁人瞄屏；点选与长按仍使用真实内容，再次左滑可取消。这是遮罩，不是加密。
- **粘贴弹窗自动放行**：简贴自己读取剪贴板触发的「允许粘贴」弹窗会被自动放行（仅自己那一次），其他 App 的弹窗不受影响。
- 复制图片等无文字内容不读取、不记录、不弹窗。

## 安全边界

- 只注入 SpringBoard，不注入其他 App；不修改系统文件。
- 不重建图标缓存/LaunchServices 数据库，不操纵应用注册。
- 无任何网络请求；历史仅存本机 `/var/mobile/Library/JianTie/history.json`（文件 600、目录 700 权限）。
- 日志不记录剪贴板内容，只记事件与长度。
- 卸载删除全部数据；覆盖升级保留历史。

## 安装

从 [Releases](https://github.com/Jiong-Vip/Dopamine-JianTie/releases) 下载 `.deb`，用 Sileo 或 Filza 安装，然后 respring。
设置 → 控制中心添加「简贴」模块即可使用。

自行构建：GitHub Actions（macos-15）自动构建，或在 Theos rootless 环境运行 `make package FINALPACKAGE=1`。

## 卸载

通过 Sileo 卸载，`/var/mobile/Library/JianTie` 会被一并删除。

## 联系方式

问题与反馈可通过 Telegram 双向机器人联系：[@Drzo_Talk_Bot](https://t.me/Drzo_Talk_Bot)
（消息会转发给我本人；请勿发送密码、Token 等敏感信息。回复不保证时效。）

## 免责声明

本项目与 Apple Inc. 无任何关联。iPhone、iOS 等商标归 Apple Inc. 所有。
本软件使用私有 API，仅供个人学习与研究；越狱与安装插件的风险由使用者自行承担，
作者不对设备、数据或 TrollStore/Dopamine 环境的任何损坏负责。

## 许可

[MITNC-1.1](LICENSE)（MIT + No Capture License，source-available，非 OSI 开源许可）。

设计细节见 [SPEC.md](SPEC.md)。
