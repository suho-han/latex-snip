# LaTeXSnip — 설치 · 서명 · 권한

빠른 설치 한 줄은 [README](../README.md#설치) 에 있습니다. 이 문서는 네 가지 설치 경로, 서명·권한이 왜 이렇게 동작하는지, 첫 실행·타임아웃·cask 검증까지 담습니다.

## 설치 경로 네 가지

**공개 릴리스**

    curl -L -o /tmp/LaTeXSnip-0.1.0.zip https://github.com/suho-han/latex-snip/releases/latest/download/LaTeXSnip-0.1.0.zip
    unzip /tmp/LaTeXSnip-0.1.0.zip -d /Applications
    xattr -dr com.apple.quarantine /Applications/LaTeXSnip.app && open /Applications/LaTeXSnip.app

**직접 빌드**

    ./scripts/build-app.sh          # dist/LaTeXSnip.app + zip + cask
    ./scripts/install.sh            # /Applications 설치 + quarantine 제거 + 실행

`build-app.sh` 는 키체인의 Apple Development 인증서로 서명하고, 없으면 ad-hoc 으로 떨어집니다(공증은 하지 않습니다).

**Homebrew cask** — `dist/latexsnip.rb` 를 tap 의 `Casks/` 에 넣고 릴리스 zip 을 올리면:

    brew install --cask suho-han/tap/latexsnip

Homebrew 는 `curl` 로 받으므로 quarantine 이 붙지 않고, Gatekeeper 는 quarantine 이 붙은 앱만 검사합니다.

**다른 Mac에서** — 저장소를 클론해 그 기기에서 빌드합니다. 필요한 것: macOS 14+, Swift 툴체인(`xcode-select --install`), 기본 엔진을 쓰려면 Apple Intelligence. 인증서가 없는 기기는 ad-hoc 서명이 되고, 그 경우 **리빌드할 때마다 화면 기록 권한을 다시 켜야 합니다**.

## 서명 없이 동작하는 이유

| 요소 | 상태 |
| --- | --- |
| 코드 서명 | `build-app.sh`가 키체인의 **Apple Development 인증서를 자동 사용**, 없으면 ad-hoc |
| 공증 | 없음 (`spctl`은 거부 — 정상) |
| quarantine | 번들에 없음 → Gatekeeper 검사 대상 아님 |
| 설치 경로 | `/Applications/LaTeXSnip.app` |

### 화면 기록 권한이 "켰는데도 계속 물어보는" 문제

ad-hoc 서명은 designated requirement가 `cdhash H"<바이너리 해시>"`입니다. 즉 **리빌드할 때마다 권한이 무효화**되고,
시스템 설정에는 예전 바이너리의 항목이 켜진 채로 남아 "켜져 있는데도 계속 묻는" 상태가 됩니다.

그래서 `build-app.sh`는 이제 인증서 서명을 우선 사용합니다. designated requirement가 바이너리 해시와 무관해집니다:

    designated => identifier "dev.suhohan.LaTeXSnip" and anchor apple generic and certificate leaf[subject.CN] = "Apple Development: ..."

정리 순서(한 번만):

1. 설정 ▸ **고급** ▸ **권한 초기화** — 예전 cdhash 항목까지 지우고 앱이 다시 뜹니다
2. 시스템 설정 > 개인정보 보호 및 보안 > 화면 기록 에서 LaTeXSnip 토글 ON
3. 메뉴 ▸ **다시 시작** — 권한은 실행 중인 프로세스에 즉시 반영되지 않습니다(권한이 꺼져 있을 때만 이 항목이 보입니다)

- 다른 인증서를 쓰려면: `LATEXSNIP_SIGN_IDENTITY="..." ./scripts/build-app.sh`
- 앱 자신의 신원으로 권한/서명 점검: `open -na /Applications/LaTeXSnip.app --args --permission`
- 로그: `~/Library/Logs/LaTeXSnip.log` launch 줄에 `cdhash`, `requirement`, `adhoc-pinned` 값이 남습니다

## 첫 실행 · 타임아웃 · cask 설치

**첫 실행 안내** — 처음 실행할 때 한 번만 뜹니다: 단축키, 인식 엔진(기기 내/네트워크), 화면 기록 권한 상태를 알려주고, 권한이 없으면 바로 설정 화면을 엽니다.

**모델 워밍업** — 앱이 시작되면 작은 이미지로 모델을 미리 한 번 돌립니다(`Warmup`). 측정: 같은 프로세스에서 첫 호출 **0.91초** → 두 번째 **0.19초**, 실제 수식 크롭에서는 2.4초 → 1.3초. 워밍업이 없으면 사용자의 첫 캡처가 그 값을 냅니다. `--no-warmup` 으로 그 실행에서만 끌 수 있습니다(설정 스위치는 없음).

정확히는: 콜드 비용은 **모델 데몬이 아직 안 떠 있을 때**입니다. 데몬이 이미 로드된 상태(예: 바로 재실행)에서는 `--warmup` 이 `cold=0.24s warm=0.21s` 로 나옵니다. 즉 이득은 로그인/부팅 뒤 첫 실행에 집중됩니다.

**모델 타임아웃** — 한 번의 호출에 **15초** 데드라인을 걸고(`AsyncDeadline`), 넘으면 한 번 재시도한 뒤 명확한 메시지로 실패합니다. 예전에는 모델이 멈추면 캡처 HUD가 끝없이 돌았습니다. `--deadline <초>` 로 조정.

**cask 설치** — Homebrew는 경로에 있는 cask 파일을 설치하지 못하므로 `scripts/cask-verify.sh` 가 임시 tap을 만들어 실제로 설치·검증합니다. 검증 항목: 서명 체인, quarantine 제거(postflight), 셀프테스트, 그리고 제거 후 `install.sh` 로 복구.

```
signature: ok / Authority=Apple Development / quarantine: absent / 14/14 checks passed
```

Homebrew는 받은 cask에 quarantine을 붙이고, 그 상태로는 미공증 앱이 실행되지 않습니다. 그래서 cask에 `postflight`로 `xattr -dr com.apple.quarantine` 을 넣었습니다(넣기 전 실측: quarantine PRESENT).
