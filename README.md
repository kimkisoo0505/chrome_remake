# Chrome Remake (macOS 10.15 Catalina Compatibility Patch)

최신 Google Chrome(129+ / 158.x 등)을 macOS 10.15.7(Catalina)에서 독립된 앱(`Chrome Remake.app`, Bundle ID: `com.remake.Chrome`)으로 실행할 수 있도록 패치 및 빌드하는 도구입니다.

## 주요 기능
- **기존 Chrome과 독립 실행**: 프로세스명(`Chrome Remake`), Bundle ID(`com.remake.Chrome`), 프로필 경로(`~/Library/Application Support/Chrome Remake`)를 분리해 기존 Chrome 128과 동시에 사용 가능
- **Keychain 팝업 방지**: `--use-mock-keychain` 기본 적용
- **Mach-O 하위 호환 변환**:
  - `LC_BUILD_VERSION` 최소 OS 버전(`minos`)을 `10.15`로 하향
  - macOS 12+ 전용 `LC_DYLD_CHAINED_FIXUPS`를 macOS 10.15 `dyld`가 읽을 수 있는 `LC_DYLD_INFO_ONLY`로 변환
- **macOS 11+ API 호환 심 (`libchrome1015shim.dylib`)**:
  - `UniformTypeIdentifiers` (`UTType`), `AVFAudio` (re-export `AVFoundation`), `Accessibility`, `LocalAuthenticationEmbeddedUI` 브리지/스텁
  - `SecTrustCopyCertificateChain`, `CTFontCopyVariationAxesInternal`, `CVBufferCopyAttachment`, `kIOMainPortDefault`, `sysctl.proc_translated`, `kern.hv_vmm_present` 등 지원
  - AppKit/Metal 호환 카테고리 (`NSImage` SF Symbols, `NSAppearance performAsCurrentDrawingAppearance:`, `NSScreen` ProMotion, `NSWorkspace iconForContentType:` / `URLForApplicationToOpenContentType:`, `MTLDevice` 11+ 메서드)

## 빌드 방법

```bash
chmod +x build.sh
./build.sh
```

빌드가 완료되면 현재 디렉터리에 `Chrome Remake.app`이 생성됩니다.

## 참고
- macOS 10.15 환경에서 일부 최신 OS 전용 기능(Passkey 플랫폼 API, `ScreenCaptureKit` 기반 화면 공유 등)은 스텁 처리되어 제한될 수 있습니다.
