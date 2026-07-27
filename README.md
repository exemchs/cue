<div align="center">

# Cue

**지금 봐야 할 것만, MacBook 노치에 조용히 모읍니다.**

Codex 작업 상태와 Mattermost를 비롯한 macOS 앱 알림을<br>
하나의 미니멀한 로컬 인터페이스에서 확인하세요.

<img
  src="Docs/Images/cue-activity.png"
  width="452"
  alt="Codex 작업과 Mattermost, 카카오톡 알림을 보여주는 Cue 활동 화면"
>

</div>

> [!IMPORTANT]
> Cue는 현재 소스 프리뷰 단계의 커뮤니티 프로젝트입니다. macOS와 각
> 애플리케이션의 비공개 로컬 데이터 구조를 읽기 때문에, 운영체제나 앱
> 업데이트에 따라 연결 방식이 달라질 수 있습니다. 권한을 허용하기 전에
> [개인정보 처리 방식](PRIVACY.md)을 확인해 주세요.

## Cue가 하는 일

여러 Codex 작업을 돌리는 동안 다른 앱에 머물러 있어도, Cue는 MacBook
노치 아래에서 현재 상태를 조용히 보여줍니다. 확인할 것이 생겼을 때만
노치에 얇은 상태 표시가 나타나고, 마우스를 올리면 플랫폼과 항목 목록이
펼쳐집니다.

- 실행 중인 Codex 작업과 확인이 필요한 작업을 구분합니다.
- Mattermost의 미확인 메시지를 대화별로 묶어 보여줍니다.
- 카카오톡, Mail, Figma처럼 사용자가 선택한 macOS 앱 알림을 모읍니다.
- 항목을 누르면 가능한 경우 원래 Codex 작업이나 대화 화면으로 이동합니다.
- 모든 데이터는 현재 Mac 안에서만 처리합니다.

## 소스 관리

노치를 오른쪽 클릭하면 소스 관리 화면이 열립니다. 설치된 앱을 추가하고,
표시 여부와 순서를 관리하거나 더 이상 사용하지 않는 소스를 제거할 수
있습니다.

<p align="center">
  <img
    src="Docs/Images/cue-sources.png"
    width="452"
    alt="앱 추가와 소스별 켜기 및 끄기를 제공하는 Cue 소스 관리 화면"
  >
</p>

두 스크린샷은 실제 앱의 데모 모드로 촬영했으며 개인 대화나 업무 데이터는
포함하지 않습니다.

## 작동 방식

1. **평소에는 조용하게**<br>
   확인할 상태가 없으면 노치 주변에 아무것도 표시하지 않습니다. 작업이나
   알림이 있을 때만 노치 아래에 얇은 slit 형태의 상태 표시가 나타납니다.

2. **노치에 마우스를 올려 확인**<br>
   노치에 마우스를 올리면 등록한 플랫폼 목록이 펼쳐집니다. 플랫폼을 누르면
   해당 목록을 접거나 펼칠 수 있습니다.

3. **필요한 화면으로 바로 이동**<br>
   Codex 항목을 누르면 해당 작업으로, Mattermost 알림을 누르면 가능한 경우
   원래 대화로 이동합니다. 일반 앱 알림은 해당 앱을 엽니다.

4. **내 방식대로 정리**<br>
   플랫폼은 드래그해서 순서를 바꿀 수 있습니다. 노치를 오른쪽 클릭하면
   소스 관리 화면에서 앱을 추가하거나 끄고 제거할 수 있습니다.

### 상태 표현

| 표시 | 의미 |
| --- | --- |
| 파란색 | Codex가 작업 중 |
| 빨간색 | 완료, 승인, 미확인 메시지처럼 확인이 필요함 |
| 표시 없음 | 지금 확인할 상태가 없음 |

## 지원 소스

### Codex

`/Applications/ChatGPT.app`의 Codex 작업만 읽습니다. ChatGPT Classic,
CLI 실행, 하위 에이전트 작업은 제외하고 사용자가 앱에서 볼 수 있는 작업의
상태와 제목을 표시합니다.

### Mattermost

macOS 알림 센터에 저장된 Mattermost 알림을 대화별로 묶습니다. 로컬
브리지가 연결된 이후의 알림은 가능한 경우 원래 대화 주소도 함께 저장합니다.
브리지는 `127.0.0.1`에서만 동작합니다.

### 그 밖의 macOS 앱

소스 관리의 **앱 추가**에서 설치된 `.app`을 선택할 수 있습니다. Cue는
해당 앱이 macOS 알림 센터에 전달한 제목과 본문을 보여줍니다. 일반 소스의
경우 앱 내부의 작업 상태까지 추측하지 않습니다.

## 설치

현재는 Apple Developer 유료 계정 없이 사용할 수 있는 **로컬 소스 빌드**
방식으로 배포합니다. Pretendard Light, Regular, Medium이 Cue에 포함되어
있어 폰트를 별도로 설치할 필요가 없습니다.

### 필요한 환경

- 노치가 있는 MacBook
- macOS 14 이상
- Swift 6을 포함한 Xcode Command Line Tools
- 필요한 경우 ChatGPT, Mattermost 및 추가할 앱
- 선택 사항: Mattermost의 정확한 대화 이동을 위한 Homebrew Node.js

Command Line Tools가 없다면 먼저 설치합니다.

```sh
xcode-select --install
```

Cue를 내려받아 로컬 서명 후 설치합니다.

```sh
git clone https://github.com/exemchs/cue.git
cd cue
./Scripts/setup-signing-identity.sh
./Scripts/allow-local-signing.sh
./Scripts/build-app.sh
ditto dist/Cue.app /Applications/Cue.app
open /Applications/Cue.app
```

`allow-local-signing.sh`는 macOS 로그인 키체인 암호를 화면에 표시하거나
저장하지 않고 직접 입력받기 때문에, 사용자가 Terminal에서 실행해야 합니다.
생성된 로컬 인증서는 각 Mac에만 보관되며 저장소에 올라가지 않습니다.

설치 후 다음 순서로 연결합니다.

1. Cue를 오른쪽 클릭하고 **앱 추가**를 선택합니다.
2. ChatGPT, Mattermost 또는 다른 앱을 추가합니다.
3. Cue가 로컬 접근 권한을 요청하면 **시스템 설정 → 개인정보 보호 및 보안
   → 전체 디스크 접근 권한**에서 `/Applications/Cue.app`을 켭니다.
4. macOS가 요청하는 경우 Cue를 한 번 다시 실행합니다.

권한 승인이 유지되도록 Cue를 `/Applications`에 두고, 업데이트할 때도 같은
로컬 서명 인증서를 사용하세요.

## 개인정보 보호

- Cue 계정이 없습니다.
- 제공사 API 키를 요구하지 않습니다.
- 분석 도구나 Cue 서버가 없습니다.
- 알림과 작업 데이터는 외부로 전송하지 않습니다.
- 설정과 확인 상태는 현재 사용자 Mac에만 저장합니다.

Cue가 읽고 저장하는 파일의 정확한 범위는
[PRIVACY.md](PRIVACY.md)에서 확인할 수 있습니다.

## 개발

일반 개발 빌드:

```sh
swift build
```

개인 데이터 없이 화면을 확인하는 프리뷰:

```sh
swift run Cue --preview-regular-app --preview-many-platforms \
  --preview-session-overflow --preview-short-content
```

서명된 앱 번들 생성:

```sh
./Scripts/build-app.sh
```

주요 구성:

- `CueModel`: 소스 설정, 상태 집계, 로컬 저장
- `LocalActivityMonitor`: Codex 및 macOS 알림 센터 읽기
- `MattermostBridgeSupervisor`: 로컬 전용 Mattermost 이동 경로 연결
- `CueNotchView`: 노치, 활동 목록, 소스 관리, 드래그 순서 변경
- `NotchPanelController`: 멀티 디스플레이 노치 위치와 패널 동작

팀 배포와 Apple 공증에 관한 내용은
[팀 배포 문서](Docs/TEAM_DISTRIBUTION.md), 배포 방식의 차이는
[배포 전략](Docs/DISTRIBUTION_STRATEGY.md)을 참고하세요.

## 참여하기

이슈와 Pull Request를 환영합니다. 변경을 시작하기 전에
[기여 가이드](CONTRIBUTING.md)를 읽어 주세요. 보안 문제는
[보안 정책](SECURITY.md)에 따라 비공개로 제보할 수 있습니다.

## 라이선스

Cue 소스 코드는 [MIT License](LICENSE)로 배포합니다.

앱에 포함된 Pretendard 1.3.9 폰트는 SIL Open Font License 1.1을 따릅니다.
라이선스 원문은
`Sources/Cue/Resources/Licenses/Pretendard-OFL-1.1.txt`에 포함되어
있습니다.

ChatGPT, OpenAI, Mattermost, macOS 및 각 애플리케이션의 명칭과 설치된
앱 아이콘은 해당 권리자에게 속합니다. Cue는 이들과 제휴하거나 공식 승인을
받은 제품이 아닙니다.
