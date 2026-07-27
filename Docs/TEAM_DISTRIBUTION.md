# 팀원에게 Cue 공유하기

Cue는 GitHub 저장소를 공유하고, 각자의 Mac에서 직접 빌드해 설치합니다.

한 Mac에서 로컬 서명한 `Cue.app`을 그대로 다른 사람에게 보내면 macOS가
다른 앱으로 인식하거나 권한을 다시 요청할 수 있습니다. 완성된 앱 파일보다
저장소 주소와 설치 명령을 전달하는 편이 안정적입니다.

## 처음 설치할 때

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
Terminal에서 실행해야 합니다. 입력한 암호는 저장하지 않습니다.

앱을 실행한 뒤에는 다음 항목만 설정합니다.

1. Cue 영역을 오른쪽 클릭하고 **앱 추가**를 누릅니다.
2. ChatGPT, Mattermost 또는 알림을 확인할 앱을 추가합니다.
3. **시스템 설정 → 개인정보 보호 및 보안 → 전체 디스크 접근 권한**에서
   `/Applications/Cue.app`을 켭니다.
4. macOS가 요청하는 경우 Cue를 한 번 다시 실행합니다.

전체 디스크 접근 권한은 Cue에 한 번만 허용합니다. 이후 Figma, 카카오톡,
Mail 같은 소스를 추가할 때 앱마다 별도 권한을 허용할 필요는 없습니다.
아이콘도 설치된 앱에서 자동으로 가져옵니다.

## 업데이트할 때

기존 저장소에서 최신 코드를 받은 뒤 같은 명령으로 다시 빌드합니다.

```sh
git pull
./Scripts/build-app.sh
ditto dist/Cue.app /Applications/Cue.app
open /Applications/Cue.app
```

권한 요청이 반복되지 않도록 처음 만든 로컬 서명 인증서와
`/Applications/Cue.app` 경로를 계속 사용합니다.

## 회사에서 관리하는 Mac

회사 IT 관리자는 고정된 번들 식별자와 서명 정보를 사용해 개인정보 보호
정책 프로파일을 배포할 수 있습니다. Cue가 직접 시스템 설정을 누르거나
macOS 권한 절차를 우회하도록 만들지는 않습니다.

## 일반 앱에서 확인할 수 있는 범위

일반 앱은 macOS 알림 센터에 저장된 제목, 내용, 시각, 아이콘을 보여줍니다.
알림에 이동 주소가 저장된 경우에만 원래 화면을 열 수 있습니다. 일반
연결만으로 앱 내부의 `작업 중` 상태나 정확한 화면 이동까지 보장할 수는
없습니다.

Codex나 Mattermost처럼 더 자세한 동작이 필요한 앱은 별도의 로컬 연결
방식이 필요합니다. 이 경우에도 외부 API나 Cue 서버를 사용하지 않는
원칙은 유지합니다.
