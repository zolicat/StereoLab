# 0.2.0 验收记录

- 本地处理器五种采样率与外部音效曲线单元测试通过。Android 16 ARM64 模拟器从 0.1.0 覆盖安装，核对 APK 签名、对齐与已安装包摘要。
- 独立测试播放器在自己的进程中播放 48 kHz 双声道合成信号。开启会话广播后，通过系统 AudioFlinger 核对了播放轨与 Dynamics Processing 效果器的会话号一致，效果已经启用且没有挂起。实测低频衰减与平衡调节。关闭会话后释放控制。
- 测试播放器不广播会话时，手动选择全局兼容。系统报告会话 0 上的 Equalizer 已启用。最后一轮切换模式，点击关闭后效果器计数从 1 回到 0。
- 官网提供的网易云 Android 安装包入口返回 HTTP 403。本轮未安装网易云，未验证其会话广播或音频输出方式。模拟器禁用宿主音频，以上检查覆盖系统状态与参数回读，未进行主观听音或测量处理后的波形。
- 参考 [Android AudioEffect](https://developer.android.com/reference/android/media/audiofx/AudioEffect)、[DynamicsProcessing](https://developer.android.com/reference/android/media/audiofx/DynamicsProcessing) 和 [Equalizer](https://developer.android.com/reference/android/media/audiofx/Equalizer)。

# 0.1.0 历史记录

## 构建与完整性

- 使用 JDK 21、Android SDK 36、Build Tools 35.0.0 构建通用 APK。最低 API 26，目标 API 36。
- zipalign、APK v2 与 v3 签名核验通过。Android 16 ARM64 模拟器全新安装初版后覆盖安装交付版，交付版本冷启动成功。模拟器已安装 base.apk 的 SHA-256 与 SHA256.txt 一致。
- 清单仅申请前台服务与媒体播放前台服务权限。

## 音频与交互

| 项目 | 结果 |
| --- | --- |
| 本地算法 | 22.05、44.1、48、96、192 kHz 测试通过。包含左右互换、平衡、单声道、EQ 增益、旁路、延时、低频串音、混响、削峰、双耳频差和静音。 |
| 混响回归 | 先产生脉冲，将混响比例降至 0 再开启。修复前可测到残留，修复后五种采样率、五种空间均通过。 |
| Android 16 模拟器 | 实际通过系统文件选择器打开本机合成的双声道 AAC/M4A、FLAC、16 位 WAV，均以 44.1 kHz 输出至 Android 音频服务。内置试听与纯节拍音轨为 48 kHz。 |
| 播放控制 | 切换清晰人声、左右互换、影院、叠加节拍及纯节拍，检查仪表及播放状态。AAC 拖动、暂停、继续、退至后台与系统媒体按键测试通过。 |
| 一分钟定时 | 初版停止声音后媒体状态仍停留在 PLAYING。交付版到时界面显示定时已结束，MediaSession 为 STOPPED，前台播放服务已解除，无活动播放音轨。 |
| 未验证 | 模拟器关闭宿主机扬声器输出，未进行主观听音。未连接真机蓝牙、模拟耳机、USB 或验证不同手机的后台省电策略。 |

旧版截图保留在 0.1.0 交付目录。
