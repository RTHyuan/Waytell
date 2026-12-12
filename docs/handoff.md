# Waytell 开发说明

Waytell 的设备端版本使用 `Feasibility/FieldTest.xcodeproj`。打开工程后选择自己的签名团队，在支持 Apple Intelligence 的 iPhone 上构建运行。工程最低部署版本为 iOS 27.0。

## 主要目录

- `Feasibility/`：应用入口、设备端场景分析、导航会话和界面。
- `Core/`：寻路状态、标识解析、空间信息和提示逻辑。
- `App/`：相机、视觉识别、语音输入及反馈等共享组件。
- `Tests/PathSenseCoreTests/`：核心测试。部分回放依赖保存在本机的现场素材，未提供素材时会跳过。
- `docs/` 与 `output/` 中保留了旧版资料。了解当前版本请以[README](../README.md)与上述工程为准。

运行核心测试：

```sh
swift test
```

当前开发版会在设备本地记录相机画面和寻路日志，用于调试。请在分享记录前检查现场信息。
