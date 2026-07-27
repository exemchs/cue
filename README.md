<div align="center">

# Cue

**다른 화면에서 일하는 동안에도 Codex 작업과 앱 알림을 노치에서 바로 확인합니다.**

Cue는 진행 중인 작업과 확인이 필요한 알림을<br>
한곳에 모아 보여주는 macOS 앱입니다.

<img src="Docs/Images/cue-hero.png" width="780" alt="MacBook 노치 아래에 Codex 작업과 앱 알림을 보여주는 Cue">

</div>

> [!IMPORTANT]
> Cue는 아직 직접 빌드해 사용하는 초기 버전입니다. 일부 기능은 공식 API
> 대신 각 앱이 Mac에 저장한 로컬 데이터를 읽습니다. macOS나 앱이
> 업데이트되면 일부 연결이 동작하지 않을 수 있습니다. 권한을 허용하기 전
> [개인정보 처리 방식](PRIVACY.md)을 확인해 주세요.

## 왜 만들었나요

Codex 작업을 여러 개 돌려두고 Mattermost나 다른 앱에서 일하다 보면,
작업이 끝났는지 확인하러 다시 Codex로 돌아가게 됩니다. Cue는 이런 상태를
노치에 모아, 다시 화면을 오가는 일을 줄이려고 만들었습니다.

- 진행 중인 Codex 작업과 확인이 필요한 작업을 구분합니다.
- Mattermost의 미확인 메시지를 대화별로 모아 보여줍니다.
- 카카오톡, Mail, Figma처럼 직접 추가한 앱의 알림도 함께 볼 수 있습니다.
- 항목을 누르면 가능한 경우 원래 Codex 작업이나 대화로 이동합니다.
- 별도 계정이나 서버 없이, 지금 사용하는 Mac 안에서만 동작합니다.

## 소스 관리

Cue 영역을 오른쪽 클릭하면 소스 관리 화면이 열립니다. 여기서 앱을 추가하고
표시 순서를 바꿀 수 있습니다. 잠시 보지 않을 앱은 끄고, 더 이상 쓰지 않는
앱은 제거하면 됩니다.

<p align="center">
  <img src="Docs/Images/cue-sources.png" width="452" alt="앱 추가와 소스별 켜기 및 끄기를 제공하는 Cue 소스 관리 화면">
</p>

스크린샷은 개인 데이터가 없는 Cue 데모 모드로 촬영했습니다.

## 어떻게 동작하나요

1. **평소에는 노치 아래에 얇은 상태 표시만 보입니다.**<br>
   작업이나 알림이 없으면 표시도 사라집니다.

2. **노치에 마우스를 올리면 목록이 열립니다.**<br>
   플랫폼을 누르면 각 플랫폼의 항목을 접거나 펼칠 수 있습니다.

3. **항목을 누르면 원래 화면으로 이동합니다.**<br>
   Codex는 해당 작업으로 이동합니다. Mattermost는 원래 대화 주소를 확인할
   수 있을 때 해당 대화를 열고, 일반 알림은 해당 앱을 엽니다.

4. **플랫폼 순서는 직접 바꿀 수 있습니다.**<br>
   플랫폼을 드래그해 원하는 위치에 놓으면 됩니다. 앱 추가와 삭제는
   오른쪽 클릭으로 여는 소스 관리에서 할 수 있습니다.

### 상태 색상

| 표시 | 의미 |
| --- | --- |
| 파란색 | Codex 작업이 진행 중 |
| 빨간색 | 완료된 작업, 승인 요청, 미확인 메시지처럼 내가 확인할 항목이 있음 |
| 표시 없음 | 진행 중인 작업이나 확인할 알림이 없음 |

## 현재 연결되는 앱

### Codex

Cue는 `/Applications/ChatGPT.app` 안에서 실행 중인 Codex 작업만 표시합니다.
ChatGPT Classic, CLI 실행, 하위 에이전트 작업은 제외합니다. 항목을 누르면
해당 Codex 작업으로 바로 이동합니다.

### Mattermost

macOS 알림 센터에 저장된 Mattermost 알림을 대화별로 묶어 보여줍니다.
Cue를 실행한 뒤 받은 알림은 원래 대화 주소를 확인할 수 있을 때 해당
대화로 바로 이동합니다. 이 연결은 외부 서버 없이 `127.0.0.1`에서만
동작합니다.

### 그 밖의 macOS 앱

소스 관리에서 **앱 추가**를 누르고 설치된 앱을 선택하면 됩니다. Cue는
macOS 알림 센터에 저장된 알림 제목과 내용을 보여줍니다. 앱의 공식 API는
사용하지 않기 때문에, 앱 안에서 진행 중인 작업 상태까지 알 수는 없습니다.
알림 센터의 변경을 로컬에서 감지해 새 알림을 바로 반영합니다.

## 설치

현재는 각자의 Mac에서 직접 빌드해 설치합니다. Pretendard Light, Regular,
Medium은 Cue에 포함되어 있어 따로 설치하지 않아도 됩니다.

### 필요한 환경

- 노치가 있는 MacBook
- macOS 14 이상
- Swift 6을 포함한 Xcode Command Line Tools
- 상태나 알림을 확인할 ChatGPT, Mattermost 또는 다른 앱
- Homebrew Node.js (Mattermost 알림을 원래 대화로 연결할 때만 필요)

Command Line Tools가 없다면 먼저 설치합니다.

```sh
xcode-select --install
```

Cue를 내려받아 빌드하고 `/Applications`에 설치합니다.

```sh
git clone https://github.com/exemchs/cue.git
cd cue
./Scripts/setup-signing-identity.sh
./Scripts/allow-local-signing.sh
./Scripts/build-app.sh
ditto dist/Cue.app /Applications/Cue.app
open /Applications/Cue.app
```

`allow-local-signing.sh`는 로그인 키체인 암호를 직접 입력받기 때문에
Terminal에서 실행해야 합니다. 입력한 암호는 화면에 표시되거나 저장되지
않습니다. 만들어진 로컬 인증서도 각 Mac에만 남습니다.

설치 후에는 다음 항목만 연결하면 됩니다.

1. 노치의 Cue 영역을 오른쪽 클릭한 뒤 **앱 추가**를 누릅니다.
2. ChatGPT, Mattermost 또는 알림을 볼 앱을 추가합니다.
3. 전체 디스크 접근 권한 안내가 보이면 **시스템 설정 → 개인정보 보호 및
   보안 → 전체 디스크 접근 권한**에서 `/Applications/Cue.app`을 켭니다.
4. macOS가 요청하는 경우 Cue를 한 번 다시 실행합니다.

권한을 반복해서 요청하지 않도록 Cue는 `/Applications`에 두고, 업데이트할
때도 같은 로컬 서명 인증서를 사용합니다.

## 데이터는 어떻게 처리하나요

- 별도 Cue 계정이 필요하지 않습니다.
- API 키를 입력하지 않습니다.
- 분석 도구를 사용하지 않습니다.
- 작업과 알림 데이터를 외부 서버로 보내지 않습니다.
- 설정과 확인 기록은 현재 Mac에만 저장합니다.

Cue가 어떤 파일을 읽고 무엇을 저장하는지는
[PRIVACY.md](PRIVACY.md)에 정리해두었습니다.

## 개발

일반 빌드:

```sh
swift build
```

데모 데이터로 화면 확인:

```sh
swift run Cue --preview-regular-app --preview-many-platforms \
  --preview-session-overflow --preview-short-content
```

서명된 앱 만들기:

```sh
./Scripts/build-app.sh
```

주요 구성:

- `CueModel`: 소스 설정, 상태 정리, 로컬 저장
- `LocalActivityMonitor`: Codex와 macOS 알림 센터 읽기
- `NotificationDatabaseWatcher`: 새 macOS 알림을 감지해 목록 갱신
- `MattermostBridgeSupervisor`: Mattermost의 원래 대화로 이동하기 위한 로컬 연결
- `CueNotchView`: 노치, 활동 목록, 소스 관리, 순서 변경
- `NotchPanelController`: 노치 위치와 멀티 디스플레이 동작

팀원에게 공유하는 방법은
[팀원 공유 문서](Docs/TEAM_DISTRIBUTION.md)에 정리해두었습니다.

## 함께 만들기

문제가 있거나 추가하고 싶은 기능이 있다면 Issue로 남겨주세요. 코드
변경은 [기여 가이드](CONTRIBUTING.md)를 확인한 뒤 Pull Request로 보낼 수
있습니다. 보안과 관련된 내용은 [보안 정책](SECURITY.md)에 따라 비공개로
제보해 주세요.

## 라이선스

Cue는 [MIT License](LICENSE)로 배포합니다.

앱에 포함된 Pretendard 1.3.9는 SIL Open Font License 1.1을 따릅니다.
라이선스 원문은
`Sources/Cue/Resources/Licenses/Pretendard-OFL-1.1.txt`에 포함되어
있습니다.

ChatGPT, OpenAI, Mattermost, macOS와 각 앱의 이름 및 아이콘은 해당
권리자에게 속합니다. Cue는 해당 회사의 공식 제품이 아닙니다.
