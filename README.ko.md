<p align="center"><img src="src/apps/res/Boltflow.png" width="96" alt=""></p>
<h1 align="center">Boltflow</h1>
<p align="center"><strong>One cable. Two Macs. One workspace.</strong></p>
<p align="center">
  <img alt="macOS 15+" src="https://img.shields.io/badge/macOS-15%2B-24292f">
  <img alt="Thunderbolt" src="https://img.shields.io/badge/Thunderbolt-5c43ce">
  <a href="LICENSE"><img alt="GPL-2.0-only" src="https://img.shields.io/badge/license-GPL--2.0--only-11677a"></a>
</p>
<p align="center"><a href="README.md">English</a> · 한국어</p>

키보드와 트랙패드 한 세트로 Mac 두 대를 제어하세요. 작업 중인 창을 옆 Mac으로 끌어가면 그곳에서 바로 이어서 작업할 수 있습니다. 앱은 처음 열었던 Mac에서 계속 실행되고 파일도 그 자리에 남습니다.

![Thunderbolt로 연결한 두 Mac 사이에서 창을 옮기는 모습을 그린 일러스트](docs/assets/boltflow-banner.png)

[빌드하기](docs/building.md) · [두 Mac 연결하기](docs/getting-started.md) · [문제 해결](docs/troubleshooting.md) · [기존 설정 유지하기](docs/migration.md)

## Deskflow에서 확장한 기능

Boltflow는 [Deskflow](https://github.com/deskflow/deskflow)의 키보드·마우스 공유, 클립보드, TLS 연결을 기반으로 합니다. 두 Mac을 Thunderbolt로 연결하면 **상대 Mac의 창을 실시간으로 조작**하고, **Finder에서 파일을 복사**하고, **포인터가 있는 Mac의 데스크탑 공간을 전환**할 수 있습니다.

| 기능 | Deskflow | Boltflow |
| --- | :---: | :---: |
| 키보드·마우스 공유 | ✅ | ✅ |
| 클립보드 공유 | ✅ | ✅ |
| TLS 암호화 | ✅ | ✅ |
| Thunderbolt 브리지에서 상대 Mac 자동 탐색 | — | ✅ |
| 개별 창 실시간 영상 전송 | — | ✅ |
| 공유한 창 원격 조작 | — | ✅ |
| 상대 Mac의 모니터별 포인터 이동 경로 설정 | — | ✅ |
| 손가락 움직임에 따른 원격 Mac의 데스크탑 공간 전환 | — | ✅ |
| 두 Mac 사이에서 Finder 파일 드래그 앤 드롭 | — | ✅ |
| Thunderbolt 연결 시 화면 깨우기와 잠자기 제어 | — | ✅ |

[macOS용 Deskflow `df2e604`](https://github.com/deskflow/deskflow/tree/df2e604e7853a2d43d125d0e0d0216435cbb54a2)와 두 Mac에서 **Thunderbolt 자동 연결**을 사용하는 Boltflow를 비교했습니다. ‘—’는 해당 구성에서 기본 제공하지 않는 기능입니다.

## 화면 경계를 넘으면 어떻게 되나요?

| 화면 경계를 넘는 대상 | 상대 Mac에서 일어나는 일 |
| --- | --- |
| 포인터 | 포인터가 도착한 화면으로 키보드와 트랙패드 입력이 따라갑니다. |
| 창 제목 막대 | 조작할 수 있는 뷰어가 열립니다. 원래 앱은 처음 실행한 Mac에서 계속 동작합니다. |
| Finder에서 선택한 항목 | Finder에 놓으면 파일이나 폴더가 복사됩니다. 원본은 그대로 남습니다. |

### Thunderbolt 케이블로 직접 연결하기

양쪽 Mac에서 **Thunderbolt 자동 연결**을 선택하면 Bonjour가 Thunderbolt 브리지에서 서버를 찾습니다. IP 주소를 직접 입력하거나 같은 Apple 계정으로 로그인할 필요가 없습니다. 연결이 끊기면 상대 Mac을 다시 찾고, IPv6 경로가 사라지면 직접 연결된 IPv4 경로로 전환할 수 있습니다.

수동 연결에서는 기존 컴퓨터 배치도를 사용합니다. 모니터별 배치, 창 공유, Finder 파일 전송을 사용하려면 자동 연결을 선택하세요.

### 상대 Mac의 창을 내 화면에서 조작하기

창 제목 막대를 잡고 초록색 경계를 넘어 끌어 보세요. 상대 Mac이 첫 화면을 받으면 원래 창이 화면 구석으로 이동합니다. 뷰어에서 버튼을 클릭하거나 글자를 입력하고, 스크롤하거나 드래그해서 텍스트를 선택할 수 있습니다. **두 Mac이 동시에 창을 하나씩 보낼 수 있습니다.** 같은 방향으로 새 창을 보내면 이전 창의 공유가 끝납니다.

원래 창의 크기와 Retina 화면의 픽셀 밀도에 맞춰 영상을 캡처합니다. **⌘1**로 실제 픽셀 크기로 보고, **Option을 누른 채 드래그**해 가려진 부분을 살펴보세요. **⌘0**을 누르면 창에 맞춰 표시됩니다. JPEG 압축과 [캡처 크기 제한](src/lib/window-share/README.md#viewer-controls)에 따라 세밀한 부분은 다르게 보일 수 있습니다.

뷰어를 원래 Mac 쪽 경계로 다시 끌거나 **⌘W**를 누르면 창이 돌아갑니다. 연결이 끊기면 Boltflow가 창을 원래 위치와 크기로 복원합니다. 앱을 강제 종료하면 복원되지 않을 수 있습니다. 케이블을 다시 연결한 뒤에는 직접 창을 끌어야 공유가 시작됩니다.

> [!IMPORTANT]
> 뷰어 안의 빨간 닫기 버튼을 누르면 원본 문서가 닫힐 수 있습니다. 공유만 끝내려면 뷰어에서 **⌘W**를 누르세요.

### 책상 위 모니터 위치에 맞춰 배치하기

아래 예시에서 포인터를 왼쪽으로 움직이면 상대 Mac의 내장 화면으로, 위로 움직이면 상대 Mac의 외장 모니터로 이동합니다. 초록색 선은 포인터와 창이 넘어갈 수 있는 구간입니다.

<p align="center"><img src="docs/assets/displays.png" width="600" alt="서버 왼쪽과 위에 있는 클라이언트 화면으로 넘어갈 수 있는 구간을 초록색으로 표시한 배치 예시"></p>

Boltflow는 모니터 조합별로 배치를 기억하고 외장 모니터를 다시 연결하면 해당 배치를 복원합니다. 클라이언트에 직접 연결한 마우스는 기존 macOS 디스플레이 배치를 따릅니다.

### 트랙패드로 데스크탑 공간 전환하기

서버에서 **Trackpad shortcuts**를 켜면 현재 제어 중인 Mac의 세 손가락 또는 네 손가락 쓸어넘기기 설정을 따릅니다. 좌우로 쓸어넘기면 손가락을 따라 상대 Mac의 데스크탑 공간이 움직입니다. 도중에 멈추거나, 반대 방향으로 되돌려 취소하거나, 손을 떼어 전환을 마칠 수 있습니다. 연결이 끊기면 진행 중이던 제스처도 취소됩니다.

### Finder 파일 복사와 클립보드 방향 설정

필요한 방향으로 클립보드 공유를 켜세요. 각 Mac에서 클립보드 보내기와 받기를 따로 차단할 수 있습니다.

- **복사·붙여넣기** — Finder에서 파일이나 폴더를 선택하고 **⌘C**를 누릅니다. 상대 Mac에서 대상 폴더를 열고 **⌘V**를 누르면 그때 파일 내용을 요청합니다.
- **드래그 앤 드롭** — 서버의 마우스나 트랙패드를 사용하면 어느 Mac에서든 반대편으로 파일을 끌어갈 수 있습니다. 상대 Mac의 Finder 폴더, 창 또는 데스크탑에 놓으세요. 놓기 전에 **Esc**를 누르면 취소됩니다.
- **진행률과 취소** — 전송 패널에서 진행률을 확인하거나 복사를 취소할 수 있습니다. 이름이 겹치면 번호를 붙이고, 전송을 취소하거나 연결이 끊기면 복사 중이던 임시 데이터를 정리합니다.

방향마다 한 번에 한 건씩 전송할 수 있습니다. 폴더 구조와 파일 내용은 유지되지만 권한, 타임스탬프, 확장 속성은 복사되지 않습니다. 자세한 조건은 [Finder 전송 제한](src/lib/window-share/README.md#finder-file-transfers)을 참고하세요.

### 화면 깨우기와 자동 잠자기 설정

자동 연결 모드에서 각 Mac의 **전원 설정…**을 여세요. 케이블을 연결할 때 화면을 깨우거나, 원격 포인터가 들어올 때 클라이언트 화면을 깨울 수 있습니다. 연결 중에는 Mac이 유휴 상태에서 잠들지 않도록 설정할 수 있고, 전원 어댑터를 연결했을 때만 적용할 수도 있습니다. 화면 잠금은 그대로 유지됩니다.

### 원격 입력 세부 설정

**편집 → macOS**에서 서버가 원격 화면의 Caps Lock 입력을 **Control-Space**로 보내도록 설정할 수 있습니다. 클라이언트에서는 포인터가 다른 Mac으로 넘어갈 때 Dock 아이콘이 계속 강조되지 않도록 포인터를 Dock 밖으로 옮기는 옵션을 제공합니다. 설정 변경 후 Boltflow를 다시 시작하세요.

클라이언트에서 UTM이 활성화돼 있으면 Shift를 누른 상태에서도 가상 머신에 세로 휠 입력을 전달합니다. Shift 키는 별도로 전달됩니다.

## 통신 구조와 보안

Bonjour로 상대 Mac을 찾으면 TLS 인증서 지문을 대조한 뒤 연결을 승인합니다. 입력, 창 제어, 영상, 파일은 각각 별도의 TCP 연결을 사용합니다. 아래 숫자는 서버의 기본 포트입니다.

```mermaid
flowchart LR
    S["서버 Mac"] <-->|"24800 · 입력과 클립보드"| C["클라이언트 Mac"]
    S <-->|"24860 · 창 제어"| C
    S <-->|"24861 · 창 영상"| C
    S <-->|"24862 · Finder 파일"| C
```

창을 공유하면 상대 Mac에서 원본 문서를 직접 수정할 수 있습니다. 신뢰하는 Mac에만 공유하세요. 연결이 끊기면 세션이 종료되고, Finder에서 복사한 항목도 다시 선택해 복사해야 합니다.

[통신 구조 자세히 보기](docs/architecture.md) · [뷰어 조작법과 제한 사항](src/lib/window-share/README.md#viewer-controls)

## 두 Mac 연결하기

1. 신뢰하는 두 Mac에서 [같은 버전의 Boltflow를 빌드](docs/building.md)하고 Thunderbolt 케이블로 연결합니다. 창 공유에는 macOS 15 이상이 필요합니다.
2. 두 Mac에서 Boltflow를 열고 손쉬운 사용 권한을 허용합니다. 키보드가 연결된 Mac을 **서버**, 나머지를 **클라이언트**로 지정하고 양쪽 모두 **Thunderbolt 자동 연결**을 선택합니다.
3. 상대 Mac의 인증서 지문을 대조한 뒤 연결을 승인합니다. 서버의 **서버 설정 → 컴퓨터**에서 화면을 배치합니다.
4. 창 제목 막대를 잡고 초록색 경계를 넘어 끌어 보세요. 화면 기록 권한을 요청하면 창을 보내는 Mac에서 허용한 뒤 다시 시도합니다.

## 어떤 환경에 어울리나요?

| 도구 | 사용 환경 | 주요 기능 |
| --- | --- | --- |
| [유니버설 컨트롤](https://support.apple.com/ko-kr/102459) | 같은 Apple 계정으로 로그인한 근처 Mac과 iPad | 키보드와 포인터를 공유하고 기기 사이에서 콘텐츠를 드래그합니다. |
| [Deskflow](https://github.com/deskflow/deskflow) | 네트워크로 연결한 Windows, Linux, macOS 컴퓨터 | 운영체제가 다른 컴퓨터 사이에서 입력과 클립보드를 공유합니다. |
| **Boltflow** | Thunderbolt 브리지로 연결한 Mac 두 대. 서로 다른 Apple 계정도 사용 가능 | 개별 창을 제어하고 Finder 항목을 복사하며 포인터가 넘어갈 화면을 지정합니다. |

## 관련 문서

[기능 가이드](docs/features.md) · [문제 해결](docs/troubleshooting.md) · [기존 설정 유지하기](docs/migration.md) · [테스트 및 릴리스 점검 항목](docs/roadmap.md)

## 기여자와 라이선스

Boltflow는 [Deskflow](https://github.com/deskflow/deskflow)를 기반으로 개발했습니다. [Synergy와 Deskflow 기여자](https://github.com/deskflow/deskflow/wiki/History) 여러분께 감사드립니다.

Boltflow의 라이선스는 [GNU GPL 버전 2(GPL-2.0-only)](LICENSE)이며 [OpenSSL 링크 예외](LICENSES/LicenseRef-OpenSSL-Exception.txt)가 있습니다. 개별 파일의 라이선스 표기는 그대로 유지됩니다.
