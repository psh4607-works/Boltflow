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

## 화면 경계를 넘으면 어떻게 되나요?

| 옮기는 대상 | 상대 Mac에서 일어나는 일 |
| --- | --- |
| **포인터** | 키보드와 트랙패드 입력이 포인터를 따라갑니다. 활성 Mac의 제스처 설정에 따라 데스크탑 공간을 전환할 수 있습니다. |
| **창 제목 막대** | 실시간 뷰어가 열립니다. 원래 앱을 클릭하거나 글자를 입력하고 스크롤할 수 있습니다. 뷰어에서 **⌘W**를 누르면 창이 돌아갑니다. |
| **Finder에서 선택한 항목** | 파일이나 폴더를 상대 Mac의 Finder에 놓으면 복사됩니다. 클립보드 공유를 켜면 **⌘C**와 **⌘V**도 사용할 수 있습니다. |

> [!IMPORTANT]
> 공유 화면 안의 빨간 닫기 버튼을 누르면 원본 문서가 닫힐 수 있습니다. 공유만 끝내려면 뷰어에서 **⌘W**를 누르세요.

## 두 Mac 연결하기

1. 신뢰하는 두 Mac에서 [같은 버전의 Boltflow를 빌드](docs/building.md)하고 Thunderbolt 케이블로 연결합니다. 창 공유에는 macOS 15 이상이 필요합니다.
2. 두 Mac에서 Boltflow를 열고 손쉬운 사용 권한을 허용합니다. 키보드가 연결된 Mac을 **서버**, 나머지를 **클라이언트**로 지정하고 양쪽 모두 **Thunderbolt 자동 연결**을 선택합니다.
3. 상대 Mac의 인증서 지문을 대조한 뒤 연결을 승인합니다. 서버의 **서버 설정 → 컴퓨터**에서 화면을 배치합니다.
4. 창 제목 막대를 잡고 초록색 경계를 넘어 끌어 보세요. 화면 기록 권한을 요청하면 창을 보내는 Mac에서 허용한 뒤 다시 시도합니다.

### 책상 위 모니터 위치에 맞춰 배치하기

아래 예시에서 포인터를 왼쪽으로 움직이면 상대 Mac의 내장 화면으로, 위로 움직이면 상대 Mac의 외장 모니터로 이동합니다. Boltflow는 모니터 조합별로 배치를 기억합니다. macOS의 디스플레이 배치는 그대로 유지됩니다.

<p align="center"><img src="docs/assets/displays.png" width="600" alt="서버 왼쪽과 위에 있는 클라이언트 화면으로 넘어갈 수 있는 구간을 초록색으로 표시한 배치 예시"></p>

[뷰어 단축키와 제스처·전원 설정](docs/features.md) · [Finder 전송 제한](src/lib/window-share/README.md#finder-file-transfers)

## 어떤 환경에 어울리나요?

| 도구 | 사용 환경 | 주요 기능 |
| --- | --- | --- |
| [유니버설 컨트롤](https://support.apple.com/ko-kr/102459) | 같은 Apple 계정으로 로그인한 근처 Mac과 iPad | 키보드와 포인터를 공유하고 기기 사이에서 콘텐츠를 드래그합니다. |
| [Deskflow](https://github.com/deskflow/deskflow) | 네트워크로 연결한 Windows, Linux, macOS 컴퓨터 | 운영체제가 다른 컴퓨터 사이에서 입력과 클립보드를 공유합니다. |
| **Boltflow** | Thunderbolt 브리지로 연결한 Mac 두 대. 서로 다른 Apple 계정도 사용 가능 | 개별 창을 제어하고 Finder 항목을 복사하며 포인터가 넘어갈 화면을 지정합니다. |

## 연결 방식

Bonjour로 상대 Mac을 찾고 TLS 인증서를 확인합니다. 입력, 창 제어, 영상, 파일은 각각 별도의 연결을 사용합니다. 케이블을 뽑으면 창 공유가 끝나며 다시 연결해도 직접 창을 끌기 전까지 공유가 재개되지 않습니다.

[통신 구조와 포트](docs/architecture.md) · [테스트 및 릴리스 점검 항목](docs/roadmap.md)

## 기여자와 라이선스

Boltflow는 [Deskflow](https://github.com/deskflow/deskflow)를 기반으로 개발했습니다. [Synergy와 Deskflow 기여자](https://github.com/deskflow/deskflow/wiki/History) 여러분께 감사드립니다.

Boltflow의 라이선스는 [GNU GPL 버전 2(GPL-2.0-only)](LICENSE)이며 [OpenSSL 링크 예외](LICENSES/LicenseRef-OpenSSL-Exception.txt)가 있습니다. 개별 파일의 라이선스 표기는 그대로 유지됩니다.
