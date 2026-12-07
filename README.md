# Chrome Remake (for macOS 10.15 Catalina)

macOS 10.15.7 (Catalina)에서 공식 지원이 중단된 **최신 Google Chrome(129+ / 158.x)** 을 실행할 수 있도록 바이너리 변환 및 호환성 심(Shim)을 적용한 프로젝트입니다.

기존 Google Chrome(`com.google.Chrome`, 128.x)의 앱·프로필·키체인을 건드리지 않고 **완전히 독립된 프로세스 및 패키지명**으로 동시에 실행할 수 있습니다.

---

## 다운로드 및 설치 (빌드된 앱 사용)

1. [Releases 페이지](https://github.com/kimkisoo0505/chrome_remake/releases/latest)에서 `Chrome-Remake-*-macOS10.15.zip` 파일을 다운로드합니다.
2. 압축을 해제한 뒤 `Chrome Remake.app`을 `/Applications`(응용 프로그램) 폴더로 이동합니다.
3. 처음 실행 시 macOS 보안 경고가 뜨면:
   - `시스템 환경설정 > 보안 및 개인 정보 보호 > 일반`에서 **"확인 없이 열기"**를 클릭하거나,
   - 터미널에서 `xattr -cr "/Applications/Chrome Remake.app"` 실행 후 여세요.

---

## 주요 특징

- **기존 Chrome과 완전 분리 및 동시 실행**
  - 앱 / 프로세스명: `Chrome Remake`
  - Bundle ID: `com.remake.Chrome`
  - 프로필(데이터) 경로: `~/Library/Application Support/Chrome Remake`
- **키체인 팝업 방지**: 런처에 `--use-mock-keychain` 옵션이 기본 적용되어 macOS 키체인 암호 입력 창이 뜨지 않습니다.
- **Mach-O 하위 호환 패치 (`src/patch_macho_1015.py`)**
  - `LC_BUILD_VERSION` 최소 지원 버전(`minos`)을 `13.0` → `10.15`로 변경
  - macOS 12+ 전용 `LC_DYLD_CHAINED_FIXUPS`를 macOS 10.15 `dyld`가 인식하는 `LC_DYLD_INFO_ONLY` 포맷으로 변환
  - 누락된 macOS 11+ 심볼 및 프레임워크를 호환성 심 라이브러리(`libchrome1015shim.dylib`)로 리바인딩
- **macOS 11+ API 호환 심 (`src/chrome1015shim.mm`)**
  - `UniformTypeIdentifiers` (`UTType`), `AVFAudio` (`AVFoundation` re-export), `Accessibility`, `LocalAuthenticationEmbeddedUI` 브리지/스텁
  - `SecTrustCopyCertificateChain`, `CTFontCopyVariationAxesInternal`, `CVBufferCopyAttachment`, `kIOMainPortDefault`, `sysctl.proc_translated`, `kern.hv_vmm_present` 등 지원
  - AppKit / Metal 호환 카테고리 (`NSImage` SF Symbols, `NSAppearance performAsCurrentDrawingAppearance:`, `NSScreen` ProMotion, `NSWorkspace iconForContentType:` / `URLForApplicationToOpenContentType:`, `MTLDevice` 11+ 메서드)

---

## 직접 빌드하기

macOS 10.15 환경에서 Xcode Command Line Tools(`clang++`, `python3`)가 설치되어 있다면 아래 명령어로 최신 Google Chrome DMG를 내려받아 직접 `Chrome Remake.app`을 빌드할 수 있습니다.

```bash
git clone https://github.com/kimkisoo0505/chrome_remake.git
cd chrome_remake
chmod +x build.sh
./build.sh
```

빌드가 완료되면 현재 폴더에 `Chrome Remake.app`이 생성됩니다.

---

## 제한 사항 및 참고

- 자동 업데이트(`GoogleUpdater`)는 비활성화되어 있습니다. 새 버전이 필요할 경우 새 릴리스를 받거나 `./build.sh`를 다시 실행하세요.
- macOS 10.15에 존재하지 않는 OS 기능(Passkey 플랫폼 인증, `ScreenCaptureKit` 기반 화면 공유, 일부 Metal 3 기능 등)은 스텁 처리되어 제한될 수 있습니다.
- 일반 웹 브라우징에는 **화면 기록 권한**이 필요하지 않습니다(거부해도 정상 작동).
- Google Chrome은 Google LLC의 상표이며, 본 프로젝트는 macOS 10.15 호환성 테스트 및 연구 목적의 패치/런처 코드만 포함합니다.
