# LaTeXSnip — 업데이트와 릴리스

다섯 가지 state, 확인·적용 규칙, 승인을 거치는 발행 절차.

## 업데이트

앱은 **릴리스만** 따라갑니다(개발 체크아웃 빌드는 스스로를 교체하지 않습니다).

    LaTeXSnip --update-check [--json]   # 지금 확인 / 기계용
    LaTeXSnip --update-apply            # 내려받기 → 서명·버전·체크섬 검증 → 교체 → 재실행

| state | 뜻 | 자동 설치 |
|---|---|---|
| `up-to-date` | 설치본이 최신 릴리스 | – |
| `available` | 더 새 릴리스가 있고 zip 자산이 있음 | 한다 |
| `development` | 릴리스 태그 없이 체크아웃에서 빌드함 | 하지 않는다 |
| `blocked` | 새 릴리스지만 zip 자산이 없음 | 하지 않는다 |
| `failed` | 피드를 읽지 못함(비공개·없음·네트워크) | 하지 않는다 |

- 확인은 기본 켜짐·6시간 간격, `releases/latest` 를 **익명으로 1회** 읽습니다(토큰 미저장 → 저장소가 공개여야 함). API 가 막으면(시간당 60회/IP) `releases.atom` 으로 한 번 더 묻고, 체크섬은 함께 올린 `…zip.sha256` 자산으로 검증합니다.
- 적용 전 ① 번들 ID ② 버전 ③ 릴리스가 밝힌 sha256 ④ `codesign --verify --deep --strict` ⑤ 서명 팀(`XFC9GKL27H`)을 확인하고, 하나라도 어긋나면 아무것도 바꾸지 않습니다. 같은 번호의 새 빌드도 자산 체크섬(또는 빌드 시각)으로 알아봅니다.
- 릴리스 발행: Mac 에서 `./scripts/release.sh auto` 로 초안을 올리고, GitHub Actions 에서 **승인을 눌러야 공개**됩니다. 릴리스 뒤 커밋이 쌓이면 체크아웃 빌드는 개발 빌드가 됩니다.

자세한 규칙(캐시·폴백·교체 확인)은 아래 「릴리스와 자동 업데이트 — 세부 규칙」 에 있습니다.

## 릴리스와 자동 업데이트 — 세부 규칙

앱은 **릴리스만** 따라간다. 개발 체크아웃에서 빌드한 앱은 스스로를 갈아입지 않는다 — 개발 중에는 `./scripts/install.sh` 로 직접 재설치한다.

    LaTeXSnip --update-check                 # 지금 확인 (사람용)
    LaTeXSnip --update-check --json          # 기계용: state/latestTag/asset/assetDigest/feedSource …
    LaTeXSnip --update-apply                 # 내려받기 → 서명·버전·체크섬 검증 → /Applications 교체 → 재실행
    LaTeXSnip --update-check --release-feed http://127.0.0.1:28471/latest.json   # 피드 바꿔 보기(테스트)
    LaTeXSnip --update-check --release-feed https://github.com/suho-han/latex-snip/releases.atom   # Atom 경로만으로 확인

`--update-check` 는 다섯 가지로만 답한다.

| state | 뜻 | 자동 설치 |
|---|---|---|
| `up-to-date` | 설치본이 최신 릴리스 | – |
| `available` | 더 새 릴리스가 있고 설치 파일(zip)이 있음 | 한다 |
| `development` | 릴리스 태그 없이 체크아웃에서 빌드함 | 하지 않는다 |
| `blocked` | 새 릴리스지만 zip 자산이 없음 | 하지 않는다 |
| `failed` | 피드를 읽지 못함(비공개·없음·네트워크) | 하지 않는다 |

동작 규칙:

- **확인은 기본 켜짐, 6시간 간격**(앱을 켜고 20초 뒤 첫 확인). `https://api.github.com/repos/suho-han/latex-snip/releases/latest` 한 번을 **익명으로** 읽는다 — 앱은 GitHub 토큰을 저장하지 않는다. 그래서 저장소가 공개여야 하고, 비공개면 `failed`("릴리스가 없거나 저장소가 비공개입니다")로 정직하게 끝난다.
- **API 가 막으면 Atom 피드로 한 번 더 묻는다.** GitHub 의 익명 API 는 **시간당 60회/IP** 라, 확인이 잦거나 같은 주소를 쓰는 사람이 많으면 `403` 이 온다. 그때는 웹 프런트가 주는 `https://github.com/suho-han/latex-snip/releases.atom`(API 한도 밖)으로 다시 확인한다. Atom 은 파일 목록을 주지 않으므로 자산 경로는 릴리스 규칙(`releases/download/<태그>/LaTeXSnip-<버전>.zip`)으로 만들고, **체크섬은 함께 올리는 `…zip.sha256` 자산**으로 검증한다. `--update-check --json` 의 `feedSource` 가 `api`/`atom` 중 무엇이 답했는지 알려 준다.
- **적용은 기본 켜짐.** 새 릴리스가 있으면 zip 을 임시 폴더에 받아 ① `CFBundleIdentifier` ② `CFBundleShortVersionString` ③ 릴리스가 밝힌 `sha256` 체크섬 ④ `codesign --verify --deep --strict` ⑤ 서명 팀(`XFC9GKL27H`) 을 확인한 뒤에만 `/Applications/LaTeXSnip.app` 을 교체하고 다시 실행한다. 하나라도 어긋나면 아무것도 바꾸지 않고 로그에 이유를 남긴다. 설정 창에서 끌 수 있고, 캡처가 진행 중이면 미룬다.
- **받은 파일이 체크섬과 다르면 설치하지 않는다.** 같은 번호로 릴리스를 다시 올리면 GitHub 의 배포 캐시가 몇 분 동안 이전 zip 을 내려 주기도 한다. 그때는 "내려받은 파일이 릴리스 체크섬과 다릅니다"로 멈추고 다음 확인에서 다시 시도한다(이전 파일이 설치되는 일은 없다).
- **교체가 실제로 됐는지는 다음 실행에서 확인한다.** 교체 직전에 받은 자산의 체크섬을 `updatePendingDigest` 로 적어 두고, 다시 실행됐을 때 빌드 도장이 바뀌었으면 `updateInstalledDigest` 로 확정한다. 도장이 그대로면 교체가 실패한 것이므로 기록을 버리고 다음 확인에서 같은 릴리스를 다시 제안한다.
- **답을 못 받은 확인은 10분 뒤 다시 한다**(연속 실패마다 20·30…분, 최대 1시간). 릴리스 교체 중의 404, 저장소 일시 장애, GitHub 익명 API 한도(시간당 60회) 같은 일시 오류로 6시간을 그냥 기다리지 않는다.
- **같은 버전의 새 빌드도 알아본다.** 설치한 자산의 체크섬을 알고 있으면 그것으로, 모르면 설치본 빌드 시각(`CFBundleVersion`, `yyyyMMddHHmm`)과 릴리스 게시 시각을 비교한다(90초 여유). 그래서 같은 zip 을 다시 내려 주는 캐시 상태에서는 재설치를 반복하지 않는다.
- **개발 빌드는 절대 교체되지 않는다.** `scripts/build-app.sh` 는 HEAD 가 정확히 `v*` 태그 위에 있을 때만 `Info.plist` 의 `LaTeXSnipReleaseTag` 를 채운다. 태그가 없으면 `development` 로 보고하고 자동 설치는 물론 `--update-apply` 도 거부한다.
- 설치본은 자기를 빌드한 커밋(`LaTeXSnipSourceCommit`)과 릴리스 태그(`LaTeXSnipReleaseTag`)를 들고 있다. `--update-check` 가 둘 다 보여 준다.
- 로그: `~/Library/Logs/LaTeXSnip.log` 에 `update: check state=… current=… latest=… canApply=…` 한 줄과 교체 스크립트 경로가 남는다. 설정 ▸ **고급** ▸ **로그 열기** 로 연다.
- 메뉴 막대: 새 릴리스가 있으면 "업데이트 설치 — 새 버전 0.2.0 이 있습니다" 항목이 생긴다. 없으면 "업데이트 확인" 에 마지막 결과가 붙는다.
- **릴리스 노트는 읽기 전용이다.** 설정 ▸ **업데이트** 가 마지막으로 확인한 릴리스의 노트(`releases/latest` 의 `body`, Atom 피드에서는 `<content>`)를 그대로 보여 준다 — 선택·복사만 되고 앱 안에서 고칠 수 없다. 같은 카드의 **GitHub 저장소** 버튼이 저장소 페이지를 열고, 주소는 피드에서 나온다(포크 빌드는 자기 저장소). 고급 ▸ **릴리스 피드** 도 같은 이유로 고정값이다 — 다른 피드로 시험하려면 `LaTeXSnip --release-feed <url>` 로 실행한다.

### 언제 올리나

- 평소 작업은 `dev` 에 모은다. `main` 은 `dev` 에서만, 올릴 변경이 모였을 때만 옮긴다(`main-gate` 검사).
- **세 번째 숫자**(0.1.0 → 0.1.1): 작은 기능·수정이나 꼭 내보내야 하는 변경이 있을 때. `feat`·`fix`·`perf`·호환이 깨지는 커밋이 하나는 있어야 하고, 문서·정리만으로는 올리지 않는다.
- **두 번째 숫자**(0.1.x → 0.2.0): 중요한 기능 변경일 때만. 자동으로 올라가지 않으므로 버전을 직접 적는다.

### 릴리스 만들기

    ./scripts/next-version.sh             # 다음 버전 미리 보기
    ./scripts/release.sh auto --dry-run   # 무엇을 할지 먼저 확인
    ./scripts/release.sh auto             # 빌드·서명 → zip → 초안 → 승인 요청
    ./scripts/release.sh 0.2.0            # 두 번째 숫자를 올릴 때

1. 서명 인증서가 Mac 에만 있으므로 빌드는 `main` 을 체크아웃한 Mac 에서 한다. 스크립트는 `release/v<버전>` 브랜치와 **초안 릴리스**까지만 만든다.
2. GitHub ▸ Actions ▸ **release** 실행을 열어 요약을 보고 **Review deployments ▸ Approve and deploy** 를 누른다.
3. 승인하면 워크플로가 `main` 을 버전 커밋으로 옮기고, 태그를 붙이고, 초안을 공개한다. Mac 에서는 `git pull` 로 맞추고, 버전 커밋이 들어오도록 `main` 을 `dev` 에 병합한다.

승인 전에는 `main`·태그·공개 릴리스가 바뀌지 않아서 설치본이 새 빌드를 받지 않는다. 거절하면 초안과 `release/v<버전>` 브랜치만 남고, 같은 버전으로 다시 실행하면 교체된다.

**처음 한 번 설정:** Settings ▸ Environments ▸ `release` 를 만들고 **Required reviewers** 에 자신을 넣는다. **Prevent self-review** 는 꺼 둔다(혼자 쓰는 저장소에서는 켜면 아무도 승인할 수 없다). 승인자가 없으면 스크립트와 워크플로가 모두 멈춘다.

릴리스는 **① 버전이 올라간 커밋 ② 그 커밋에 붙은 `v<버전>` 태그 ③ `LaTeXSnip-<버전>.zip` 자산** 세 가지가 함께 있어야 성립한다. Homebrew cask 는 같은 zip 을 가리키므로 `packaging/latexsnip.rb.template` 의 `version`/`sha256` 만 갱신하면 된다.

### 같은 번호로 다시 올리기

잘못 올린 빌드를 바로잡을 때처럼 번호를 올리지 않고 교체하려면 지금 버전을 그대로 적는다(예: `./scripts/release.sh 0.1.0`). 이것도 승인해야 진행되며, 승인하면 기존 릴리스와 태그를 지우고 새 빌드로 바꾼다. 설치본은 버전이 같아도 자산 체크섬(또는 빌드 시각)이 다르면 "새 빌드"로 보고 스스로 갱신한다.

HEAD 가 릴리스 태그 위에 있지 않은 체크아웃 빌드는 개발 빌드라서 자동 업데이트 대상이 아니다. 릴리스 빌드로 만들고 싶으면 `LATEXSNIP_RELEASE_TAG=v0.1.0 ./scripts/build-app.sh` 처럼 태그를 직접 준다.
