# Waytell 寻路流程

使用者说出或输入目的地后，Waytell 通过后置相机观察环境，尝试识别房间号、目录、箭头和设施标识。应用结合目标、沿途线索和设备姿态，尝试更新观察、转向、前进或停下的语音提示。

场景理解使用 Apple Intelligence 的设备端模型，文字和图像识别使用 Vision，设备姿态和空间观测使用 ARKit。语音与触觉反馈帮助使用者接收提示。

当前应用入口为 `Feasibility/FieldTest.xcodeproj`。环境识别和路线判断仍在开发和测试中，更多项目说明见[README](../README.md)。
