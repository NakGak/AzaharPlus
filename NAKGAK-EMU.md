# NakGak EMU

아이폰과 아이패드에서 3DS 게임을 실행하고, **윈도우·안드로이드의 AzaharPlus와 같은 방에서 멀티플레이**하기 위해 만든 앱입니다.

*NakGak EMU is an iPhone and iPad app based on AzaharPlus. It joins the same multiplayer rooms as AzaharPlus on Windows and Android. It was made by NakGak through vibe coding with Claude.*

## 어떻게 만들어졌나

이 앱은 **낙각(NakGak)과 Anthropic의 AI Claude가 바이브 코딩으로 함께 만들었습니다.**

- **낙각**: 기획, 기능과 화면 결정, 실제 기기에서 시험
- **Claude (Claude Code)**: 코드와 문서 작성, 빌드 설정, 오류 분석

에뮬레이터의 핵심은 새로 만든 것이 아니라 [Azahar](https://github.com/azahar-emu/azahar)와 [AzaharPlus](https://github.com/AzaharPlus/AzaharPlus), 그리고 그 바탕이 된 Citra 개발자들의 작업입니다. NakGak EMU는 여기에 아이폰·아이패드용 화면과 연결 코드를 더했습니다. 원래 개발팀과는 관련이 없으니, 이 앱의 문제를 그쪽에 문의하지 말아 주세요.

## 기능

- 멀티플레이 방에 들어가거나 직접 만들기, 채팅
- 3DS·CCI·CXI·3DSX 실행, CIA 설치(게임, 업데이트, DLC)
- 가로 모드 화면 배치 세 가지: 나란히, 위 화면 크게, 위아래로
- 터치 버튼을 여섯 묶음으로 나누어 위치와 크기 조절
- 배속(1x, 1.5x, 2x, 3x, 최대)과 속도 표시. 방에서는 항상 1배속
- 세이브 내보내기와 가져오기, 상태 저장
- 한국어 화면과 한국어 시스템 글꼴 대체본

## 필요한 것

- iOS 또는 iPadOS 16 이상
- 직접 가지고 있는 게임에서 덤프한 파일. **게임, 펌웨어, 암호화 키는 들어 있지 않으며 제공하지도 않습니다.**

JIT를 쓰지 않아서 기기 성능에 따라 게임이 느릴 수 있습니다. 카메라, 마이크, 치트, amiibo, 게임 컨트롤러는 아직 지원하지 않습니다.

## 설치

1. [Actions의 ios-app](https://github.com/NakGak/AzaharPlus/actions/workflows/ios-app.yml)에서 성공한 최신 빌드를 열고 `NakGak-EMU`를 받습니다. GitHub 로그인이 필요합니다.
2. 압축을 풀어 나온 `NakGak-EMU.ipa`를 사이드로딩 도구로 설치합니다. 서명되지 않은 파일이라 자신의 Apple 계정으로 서명해야 합니다.

업데이트할 때는 기존 앱을 지우지 말고 그 위에 설치하세요. 앱을 지우면 게임과 세이브도 사라집니다.

## 소스 코드

| 위치 | 내용 |
|---|---|
| `src/ios/app` | 화면 (SwiftUI) |
| `src/ios/native` | 화면과 에뮬레이터 연결 (Objective-C++) |
| `src/ios/icons`, `tools/make_ios_icon.py` | 앱 아이콘 |
| `.github/workflows/ios-app.yml` | 앱 빌드 |
| `.github/workflows/ios-app-preview.yml` | 시뮬레이터 화면 캡처 |

## 라이선스

NakGak EMU는 **GNU General Public License 버전 3 또는 그 이후 버전**으로 배포합니다. 전문은 [LICENSE.txt](LICENSE.txt)에 있습니다. 앱을 다른 사람에게 나눠줄 때는 이 라이선스를 지키고, 해당 버전의 소스 코드도 받을 수 있게 해야 합니다.

앱에 들어 있는 모든 구성 요소의 저작권과 라이선스 전문은 **[THIRD-PARTY-LICENSES.md](THIRD-PARTY-LICENSES.md)** 에 있습니다. 앱의 **설정 → 오픈소스 라이선스**에서도 볼 수 있습니다.

| 라이선스 | 구성 요소 |
|---|---|
| GPL-3.0 이상 / GPL-2.0 이상 | Azahar, AzaharPlus, Citra, FAAD2, yuzu·Dolphin·PPSSPP·SkyEye의 일부 코드 |
| LGPL-2.1 | SoundTouch |
| Apache-2.0 | MoltenVK, SPIRV-Cross, SPIRV-Tools, Vulkan-Headers |
| MIT | cpp-httplib, ENet, {fmt}, JSON for Modern C++, mcl, microtar, oaknut, robin-map, SPIRV-Headers, Teakra, Vulkan Memory Allocator, amiitool, Anime4K, CityHash, ScaleForce, 3GX plugin loader |
| BSD | cereal, dds-ktx, glslang(일부는 다른 라이선스), libzip, nihstro, sirit, xxHash, Zstandard |
| BSL-1.0 | Boost, Crypto++ |
| 0BSD / Zlib / Unlicense | dynarmic / LodePNG / MicroProfile |
| ISC, OpenSSL, SSLeay | LibreSSL |
| OFL-1.1 | Noto Sans KR |

## 상표

Nintendo 3DS는 Nintendo의 상표입니다. 이 앱은 Nintendo, Apple, Anthropic과 제휴하거나 이들의 승인을 받은 것이 아닙니다.
