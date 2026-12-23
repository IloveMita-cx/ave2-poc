# AVE2Probe

iOS 探针 App：测试 `AppleAVE2`（H264 Video Encoder kext）的用户态接口可达性。

## 做什么

打开后点 **Run AVE2 probe**，App 会：

1. 枚举 IORegistry 里 class/name 含 `AVE` 的服务（iOS sandbox 下可能受限）
2. 对匹配到的服务依次尝试 `IOServiceOpen(type=1..5)`（type 低 4 位 1..5 在驱动里是允许的，无 entitlement）
3. 打开成功后，按 selector 1..8 用对应大小的零填充结构体调用
   `IOConnectCallStructMethod`，把 `kern_return_t` 打到屏幕上

## 背景（静态分析结论）

- 服务：`IOClass=AppleAVE2Driver`，`IONameMatch=ave2`，`IOUserClientClass=AppleAVE2UserClient`
- 8 个 IO_ 方法 selector 与结构大小：
  - 1 Open (0x768/0x38) · 2 Close (0x28/0x20) · 3 Config (0x38/0x20)
  - 4 Prepare (0x12c10/0x20) · 5 Start (0x12c20/0x150)
  - 6 Process (推断) (0x30/0x20) · 7 Flush · 8 Reset
- `AppleAVE2UserClient::Create`：`(type & 0xf) in 1..5` 不需要 entitlement

## 构建

GitHub Actions：`.github/workflows/build.yml`，用 xcodegen 生成工程 + `xcodebuild`
（禁用签名），产物 `AVE2Probe.ipa` 在 artifact `ave2probe-ipa`。

本机构建（需要 Xcode + xcodegen）：

```bash
brew install xcodegen
xcodegen generate
xcodebuild -project AVE2Probe.xcodeproj -scheme AVE2Probe -configuration Release \
  -sdk iphoneos -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build
mkdir -p Payload && cp -R build/Build/Products/Release-iphoneos/AVE2Probe.app Payload/
zip -r AVE2Probe.ipa Payload
```

未签名 IPA 需自签安装（Sideloadly / 爱思等）。
