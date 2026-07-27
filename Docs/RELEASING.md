# Cue 업데이트 배포

Cue의 자동 업데이트는 두 서명을 함께 사용합니다.

- `Cue Local Signing`: 모든 배포 앱의 코드 서명을 동일하게 유지합니다.
- Sparkle 계정 `cue`: 내려받는 업데이트 파일이 Cue에서 만든 파일인지
  EdDSA로 확인합니다.

둘 중 하나를 잃어버리거나 새로 만들면 기존 설치본이 다음 업데이트를
받지 못할 수 있습니다. 로그인 키체인과 Sparkle 개인 키는 별도의 안전한
저장소에 백업해 주세요. 개인 키 파일은 저장소에 올리지 않습니다.

```sh
.build/artifacts/sparkle/Sparkle/bin/generate_keys \
  --account cue \
  -x /안전한/외부/경로/cue-sparkle.key
```

## 새 버전 배포

1. `Info.plist`의 표시 버전과 빌드 번호를 올립니다.
2. 업데이트 앱과 appcast를 만듭니다.

```sh
./Scripts/build-update.sh
```

3. 코드 변경과 새 `appcast.xml`을 `main`에 반영합니다.
4. 같은 버전의 GitHub Release를 만들고 생성된 ZIP을 올립니다.

```sh
CUE_RELEASE_VERSION=0.8.7
gh release create "v$CUE_RELEASE_VERSION" \
  "dist/Cue-$CUE_RELEASE_VERSION-macos.zip" \
  --title "Cue $CUE_RELEASE_VERSION" \
  --notes-file /path/to/release-notes.md
```

`appcast.xml`의 다운로드 주소와 GitHub Release의 태그·파일명이 정확히
같아야 합니다. `build-update.sh`는 앱 코드 서명, ZIP 무결성, EdDSA 서명을
확인한 뒤 파일을 만듭니다.

## 배포 후 확인

```sh
CUE_RELEASE_VERSION=0.8.7
curl -fsSL \
  https://raw.githubusercontent.com/exemchs/cue/main/appcast.xml

curl -I -L \
  "https://github.com/exemchs/cue/releases/download/v$CUE_RELEASE_VERSION/Cue-$CUE_RELEASE_VERSION-macos.zip"
```

릴리스 ZIP을 다시 내려받아 압축을 풀고 코드 서명도 확인합니다.

```sh
codesign --verify --deep --strict /path/to/Cue.app
```
