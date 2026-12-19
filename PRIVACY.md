# ApexScan Privacy Policy / 隐私政策

**Effective Date / 生效日期:** December 19, 2026

## English

ApexScan is built with a **privacy-first** architecture: the current release (`v1.0.5`) collects **no personal data** and processes your scans directly on your device.

1. **No Personal Data Collected**: ApexScan does not collect, transmit, store, or share any personal information, usage telemetry, analytics, crash logs, advertising identifiers (IDFA), or document content.
2. **100% On-Device Processing**: All document scanning, Metal GPU image restoration, ID card formatting, Vision OCR text recognition, searchable PDF generation, electronic signatures, and watermarks are executed strictly locally on your iOS device.
3. **Zero Cloud Uploads & Hardware Encryption**: Your scanned documents and Privacy Vault items never leave your device unless you explicitly choose to export or share them via the iOS share sheet. Local files are stored inside your app's sandbox using Apple iOS hardware-backed file protection and optional Face ID / Touch ID lock.
4. **Permissions Used**:
   - **Camera**: Used solely to capture documents and ID cards on-device.
   - **Photo Library**: Used solely when you explicitly import photos to scan or save exported images.
   - **Face ID**: Used solely by iOS LocalAuthentication to lock and unlock your local Privacy Vault. Biometric data is never accessed by ApexScan.
5. **Open-Source Transparency**: ApexScan is open-source under the MIT License. You can audit the complete source code at https://github.com/xpfyg/ApexScan.
6. **Contact & Support**: For questions or support, please open an issue at https://github.com/xpfyg/ApexScan/issues.

---

## 简体中文

ApexScan 坚持**隐私优先**架构：当前版本（`v1.0.5`）**不收集任何个人数据**，全部扫描与文档处理均在您的本机直接完成。

1. **不收集任何个人数据**：ApexScan 不收集、不上传、不存储、不共享任何个人信息、使用统计、广告标识符（IDFA）或您的任何扫描文档内容。
2. **100% 本机离线运行**：全部文档扫描、Metal GPU 智能高清还原、证件 1:1 拼版、离线 OCR 文字识别、可搜索 PDF 生成、电子签名与防盗水印均完全在您的 iPhone / iPad 本机完成，绝不经过第三方服务器。
3. **零云端上传与硬件加密**：除非您主动通过系统分享或导出功能发送文件，您的文档与隐私保险箱内容绝不会离开本机。本机文档采用 iOS 系统硬件级文件保护存储，并支持面容 ID（Face ID）隐私保险箱加密与退后台自动秒锁。
4. **系统权限说明**：
   - **相机权限**：仅用于本机拍摄纸质文档与证件。
   - **相册权限**：仅在您主动选择导入照片或保存高清成图时使用。
   - **面容 ID 权限**：仅通过系统 LocalAuthentication 框架保护您的本机隐私保险箱，应用无法获取或存储任何生物特征数据。
5. **开源透明**：本项目遵循 MIT 开源协议，全部源码公开接受审计：https://github.com/xpfyg/ApexScan。
6. **技术支持与联系**：如遇任何问题或建议，请访问 https://github.com/xpfyg/ApexScan/issues 反馈。
