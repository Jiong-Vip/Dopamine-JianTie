# 简贴 JianTie V0.1.0

简贴只在 SpringBoard 中轮询系统剪贴板，保存最近 50 条文字或链接。面板支持点选复制后手动粘贴、左滑删除、二次确认清空和复制诊断日志。控制中心模块与键盘区域上滑手势都打开同一面板。图片、富文本、文件、网络同步和自动粘贴不在范围内。

## 安装

在具备 Theos rootless 环境中运行 `make package FINALPACKAGE=1`，把 `packages/*.deb` 安装到 Dopamine/Sileo。依赖由 `control` 声明，安装后 respring。

## 验证清单

- 设置 → 控制中心添加「简贴」，点击模块能显示面板。
- 在微信、备忘录或浏览器复制文字，确认新记录置顶，重复记录去重。
- 键盘区域单指上滑，确认面板出现且输入、选词、滑动输入和收键盘不受影响。
- 点记录后到目标位置手动粘贴，测试左滑删除和清空二次确认。
- 复制图片、锁屏解锁和 respring 后确认不崩溃且历史仍在。
- 检查 `/var/mobile/Library/JianTie/history.json` 权限为 600，目录权限为 700。

## 卸载

通过 Sileo 卸载。`postrm` 在 `remove` 或 `purge` 删除 `/var/mobile/Library/JianTie`，升级操作保留该目录。
